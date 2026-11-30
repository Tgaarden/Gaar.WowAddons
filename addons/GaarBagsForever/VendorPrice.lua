-- GaarBagsForever: vendor sell price on every bag item button (since 1.14.0).
--
-- A small coin amount in the bottom-left corner of each item button that has a sell value: the
-- price of ONE item (not the stack), the largest coin only, floored - "1g", "35s", "8c" - in the
-- coin's colour (the auction price is above it, top-left). Items without a sell price (or not cached yet) show nothing.
--
-- Lives in its own file because GaarBagsForever.lua is close to Lua's limit of 200 locals. The
-- main file calls ns.Vendor.Update(button, bag, slot) from its existing button refresh (the one
-- that draws the padlocks), so it follows every bag, bank and Combined Backpack button, and
-- ns.Vendor.IsOn is bound to the saved setting. No Blizzard function is replaced and nothing is
-- set on a Blizzard frame; we only create an overlay frame of our own on the button.
local ADDON_NAME, ns = ...
if type(ns) ~= "table" then ns = {} end

local _G = _G
local Vendor = {}
ns.Vendor = Vendor

local COPPER_PER_SILVER, COPPER_PER_GOLD = 100, 10000

-- Label colours (since 1.17). The number takes the label colour (default white, ffffff; the player
-- can change it, the main file binds Vendor.GetColor to the saved setting); the coin is an inline
-- coin icon after the number, not a letter.
Vendor.DEFAULT_COLOR = { 1, 1, 1 }
Vendor.GetColor = function() return Vendor.DEFAULT_COLOR end
local COIN_ICON = { g = "UI-GoldIcon", s = "UI-SilverIcon", c = "UI-CopperIcon" }

-- A saved {r, g, b} (each 0-1) or a copy of the default; anything else is not a colour.
function Vendor.SanitizeColor(c, default)
    local function ok(v) return type(v) == "number" and v == v and v >= 0 and v <= 1 end
    if type(c) == "table" and ok(c[1]) and ok(c[2]) and ok(c[3]) then return { c[1], c[2], c[3] } end
    return { default[1], default[2], default[3] }
end
-- Font sizes (since 1.20): the player's choice, saved by the main file, which binds Vendor.GetFontSize /
-- Vendor.GetHoverFontSize / Vendor.BackgroundOn to the saved settings. The outline is always THICKOUTLINE.
local FONT_FLAGS = "THICKOUTLINE"
Vendor.FONT_MIN, Vendor.FONT_MAX, Vendor.FONT_DEFAULT = 8, 16, 11
Vendor.HOVER_MIN, Vendor.HOVER_MAX, Vendor.HOVER_DEFAULT = 10, 20, 14
Vendor.GetFontSize = function() return Vendor.FONT_DEFAULT end
Vendor.GetHoverFontSize = function() return Vendor.HOVER_DEFAULT end
Vendor.BackgroundOn = function() return true end
local BACKDROP_ALPHA, HOVER_ALPHA, LEFT_INSET, BACKDROP_PAD = 0.6, 0.65, 2, 3

-- A whole-number size clamped to lo..hi; the default when it is not a number.
function Vendor.ClampSize(v, lo, hi, default)
    if type(v) ~= "number" or v ~= v then return default end
    return math.max(lo, math.min(hi, math.floor(v + 0.5)))
end

-- The font sizes to try, biggest first: the normal size down to the smallest (8); in stack mode on
-- hover the hover size down to the normal size (just the hover size when that is not bigger).
function Vendor.SizeSteps(big)
    local normal = Vendor.ClampSize(Vendor.GetFontSize(), Vendor.FONT_MIN, Vendor.FONT_MAX, Vendor.FONT_DEFAULT)
    local top, bottom = normal, Vendor.FONT_MIN
    if big then
        top = Vendor.ClampSize(Vendor.GetHoverFontSize(), Vendor.HOVER_MIN, Vendor.HOVER_MAX, Vendor.HOVER_DEFAULT)
        bottom = math.min(normal, top)
    end
    local steps = {}
    for sz = top, bottom, -1 do steps[#steps + 1] = sz end
    return steps
end

-- "13g" + "g" -> "13" followed by the gold coin icon (inline texture, font height).
-- size: the font height in px (the icon follows it), default the normal label size.
function Vendor.Format(text, key, size)
    size = size or Vendor.GetFontSize()
    return text:sub(1, -2) .. "|TInterface\\MoneyFrame\\" .. COIN_ICON[key] .. ":" .. size .. ":" .. size .. ":1:0|t"
end

-- Compact format: copper -> "1g" / "35s" / "8c" and the colour key; nil for nothing to show.
function Vendor.Compact(copper)
    if type(copper) ~= "number" or copper ~= copper or copper < 1 then return nil end
    copper = math.floor(copper)
    if copper >= COPPER_PER_GOLD then return math.floor(copper / COPPER_PER_GOLD) .. "g", "g" end
    if copper >= COPPER_PER_SILVER then return math.floor(copper / COPPER_PER_SILVER) .. "s", "s" end
    return copper .. "c", "c"
end

-- A value the client hides comes back secret and can be neither compared nor used.
local function Plain(v)
    local f = _G.issecretvalue
    if type(f) == "function" and f(v) then return nil end
    return v
end

local function PlainNumber(v)
    v = Plain(v)
    if type(v) == "number" then return v end
    return nil
end

Vendor.IsOn = function() return true end   -- replaced by the main file once the DB is bound
Vendor.QueueRefresh = function() end       -- replaced by the main file (Lock.Refresh)
-- What the hover did last (/gbf hover, since 1.18.6): buttons hooked, overlays made, enters seen via
-- the button's OnEnter and via the item tooltip, leaves, redraws, the last stack mode and any error.
Vendor.diag = { hooked = 0, overlays = 0, enters = 0, tipEnters = 0, leaves = 0, redraws = 0 }

local priceCache = {}                      -- itemID -> sell price in copper (known values only)
local pending = {}                         -- itemID -> true while the item is not cached yet
local fontStrings = setmetatable({}, { __mode = "k" })
Vendor.auctionFS = setmetatable({}, { __mode = "k" })   -- button -> the auction label (AuctionPrice.lua)
local strips = setmetatable({}, { __mode = "k" })
local stacked

-- Outlined copies of the number font, one per size (9 for the normal labels, 12/11/10 on hover).
local fonts = {}
function Vendor.PriceFont(size)
    size = size or Vendor.GetFontSize()
    if fonts[size] ~= nil then return fonts[size] or nil end
    fonts[size] = false
    if type(_G.CreateFont) == "function" then
        local ok, font = pcall(_G.CreateFont, "GaarBagsForeverPriceFont" .. size)
        local base = _G.NumberFontNormalSmall
        if ok and type(font) == "table" and type(base) == "table" and type(base.GetFont) == "function" then
            local ok2, path = pcall(base.GetFont, base)
            if ok2 and path and pcall(font.SetFont, font, path, size, FONT_FLAGS) then fonts[size] = font end
        end
    end
    return fonts[size] or nil
end

-- A fontstring for one label (shared by the vendor and auction price): own font, top layer.
-- The labels and the dark backdrop live on one overlay child frame per button (since 1.18.4): it covers
-- the button, sits a couple of frame levels above it (so everything on it draws above every region of
-- the button, the stack count and the padlock included) and takes no mouse input, so clicks, drags and
-- tooltips go straight to the button. A child frame, so it follows the button's visibility and scale.
-- Falls back to the button itself when a child frame cannot be made.
local overlays = setmetatable({}, { __mode = "k" })

-- In combat a frame anchored to a protected frame is protected too: then Show, Hide and SetFrameLevel
-- on it are left alone (the regions on it still change).
local function Locked(f)
    local icl = _G.InCombatLockdown
    if type(icl) ~= "function" or not icl() then return false end
    if type(f.IsProtected) ~= "function" then return true end
    local ok, p = pcall(f.IsProtected, f)
    return not ok or p and true or false
end

-- Since 1.18.6 the overlay is kept purely visual on every refresh: no mouse (and, should the client
-- ever make it a mouse target anyway, motion and clicks pass through to the button, the way the lock
-- guard does it), and back above the button when the client has re-levelled the button over it.
function Vendor.KeepOverlay(button, f)
    if f == button or Locked(f) then return end
    if type(f.IsMouseEnabled) == "function" then
        local ok, on = pcall(f.IsMouseEnabled, f)
        if ok and on == true and type(f.EnableMouse) == "function" then pcall(f.EnableMouse, f, false) end
    end
    if type(button.GetFrameLevel) == "function" and type(f.GetFrameLevel) == "function"
        and type(f.SetFrameLevel) == "function" then
        local ok1, bl = pcall(button.GetFrameLevel, button)
        local ok2, ol = pcall(f.GetFrameLevel, f)
        bl, ol = ok1 and PlainNumber(bl), ok2 and PlainNumber(ol)
        if bl and ol and ol <= bl then pcall(f.SetFrameLevel, f, bl + 2) end
    end
end

function Vendor.Overlay(button)
    local o = overlays[button]
    if o then return o end
    -- A protected button in combat: its overlay would be protected the moment it is anchored, so it is
    -- made on the first refresh after combat instead (the labels wait for it).
    if Locked(button) then return nil end
    local f
    if type(_G.CreateFrame) == "function" then
        local ok, made = pcall(_G.CreateFrame, "Frame", nil, button)
        if ok and type(made) == "table" and type(made.CreateFontString) == "function"
            and type(made.CreateTexture) == "function" then f = made end
    end
    if f then
        -- Mouse first, while the frame is not anchored yet (so never protected): no clicks, no motion,
        -- and pass-through should the client make it a mouse target anyway. Each call on its own.
        for _, call in ipairs({ { "EnableMouse", false }, { "SetMouseClickEnabled", false },
                { "SetMouseMotionEnabled", false }, { "SetPropagateMouseMotion", true },
                { "SetPropagateMouseClicks", true } }) do
            if type(f[call[1]]) == "function" then pcall(f[call[1]], f, call[2]) end
        end
        if type(f.SetAllPoints) == "function" then pcall(f.SetAllPoints, f, button) end
        if type(f.SetFrameLevel) == "function" and type(button.GetFrameLevel) == "function" then
            local ok, bl = pcall(button.GetFrameLevel, button)
            pcall(f.SetFrameLevel, f, (ok and PlainNumber(bl) or 0) + 2)
        end
        Vendor.diag.overlays = Vendor.diag.overlays + 1
    end
    o = f or button
    overlays[button] = o
    return o
end

-- Both labels are left-justified on the left of the button (since 1.19): the auction price at the
-- top (TOPLEFT 2,-2), the vendor price at the bottom (BOTTOMLEFT 2,2). point/y say which.
function Vendor.NewLabel(button, point, y, justify)
    local parent = Vendor.Overlay(button)
    if not parent or type(parent.CreateFontString) ~= "function" then return nil end
    local ok, fs = pcall(parent.CreateFontString, parent, nil, "OVERLAY", "NumberFontNormalSmall")
    if not ok or not fs then return nil end
    local font = Vendor.PriceFont()
    if font and type(fs.SetFontObject) == "function" then pcall(fs.SetFontObject, fs, font) end
    if type(fs.SetDrawLayer) == "function" then fs:SetDrawLayer("OVERLAY", 7) end
    fs:SetPoint(point, button, point, LEFT_INSET, y)
    fs:SetJustifyH(justify)
    if type(fs.SetWordWrap) == "function" then fs:SetWordWrap(false) end
    fs:Hide()
    return fs
end

local function Width(region)
    local f = region and type(region.GetWidth) == "function" and region.GetWidth
    local ok, w = false, nil
    if f then ok, w = pcall(f, region) end
    return ok and PlainNumber(w) or 0
end

local function TextWidth(fs)
    if not fs or type(fs.GetStringWidth) ~= "function" then return 0 end
    local ok, w = pcall(fs.GetStringWidth, fs)
    return ok and PlainNumber(w) or 0
end

-- Decides what is drawn on a button once both labels have said what they want (fs.wanted). The two
-- labels sit on separate rows (auction top-left, vendor bottom-left), so they never compete. One
-- black backdrop covers the LEFT HALF of the button, full height, in normal and hover mode; a label
-- wider than that widens it to the widest label plus its inset and 3px; hovering a stack fills the whole
-- button instead and uses the (bigger) hover font size. Each label steps down in size until it fits the
-- button's width minus 4. The backdrop shows only when a label does and the setting is on. Called from both Update functions; harmless to call twice.
function Vendor.Finish(button)
    local v, a = fontStrings[button], Vendor.auctionFS[button]
    local vOn, aOn = v and v.wanted and true or false, a and a.wanted and true or false
    local bw = Width(button)
    local big = stacked[button] and true or false
    local sizes = Vendor.SizeSteps(big)
    local widest
    for _, sz in ipairs(sizes) do
        for _, fs in ipairs({ v or false, a or false }) do
            if fs and fs.wanted and fs.raw then
                local font = Vendor.PriceFont(sz)
                if font and type(fs.SetFontObject) == "function" then pcall(fs.SetFontObject, fs, font) end
                fs:SetText(Vendor.Format(fs.raw, fs.key, sz))
            end
        end
        widest = math.max(vOn and TextWidth(v) or 0, aOn and TextWidth(a) or 0)
        if bw <= 0 or widest <= bw - 4 then break end
    end
    if bw > 0 then
        if v and type(v.SetWidth) == "function" then v:SetWidth(bw - 4) end
        if a and type(a.SetWidth) == "function" then a:SetWidth(bw - 4) end
    end
    if v then if vOn then v:Show() else v:Hide() end end
    if a then if aOn then a:Show() else a:Hide() end end
    local overlay = overlays[button] or (v or a) and Vendor.Overlay(button) or nil
    local strip = strips[button]
    local bgOn = (vOn or aOn) and Vendor.BackgroundOn()
    if bgOn and not strip and overlay and type(overlay.CreateTexture) == "function" then
        local ok, t = pcall(overlay.CreateTexture, overlay, nil, "BACKGROUND")
        if ok and t then
            strip = t
            strips[button] = t
        end
    end
    if strip then
        if bgOn then
            -- Hovering a stack: the backdrop fills the whole button (the count and padlock dimmed beneath
            -- it). Otherwise the left half, widened to the widest label. Anchors change only on a switch.
            local mode = big and "full" or "half"
            if strip.mode ~= mode then
                strip.mode = mode
                if type(strip.ClearAllPoints) == "function" then strip:ClearAllPoints() end
                if big and type(strip.SetAllPoints) == "function" then
                    strip:SetAllPoints(overlay)
                else
                    strip:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
                    strip:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 0, 0)
                end
            end
            if type(strip.SetColorTexture) == "function" then
                strip:SetColorTexture(0, 0, 0, big and HOVER_ALPHA or BACKDROP_ALPHA)
            end
            if not big and bw > 0 and type(strip.SetWidth) == "function" then
                strip:SetWidth(math.max(bw / 2, (widest or 0) + LEFT_INSET + BACKDROP_PAD))
            end
            strip:Show()
        else strip:Hide() end
    end
    if overlay and overlay ~= button then
        Vendor.KeepOverlay(button, overlay)
        if not Locked(overlay) then
            if vOn or aOn then overlay:Show() else overlay:Hide() end
        end
    end
end

-- Sell price of an item in copper, or nil when it is not cached yet.
local function SellPrice(id, link)
    local cached = priceCache[id]
    if cached ~= nil then return cached end
    local getInfo = (type(_G.C_Item) == "table" and _G.C_Item.GetItemInfo) or _G.GetItemInfo
    if type(getInfo) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g, h, i, j, k = pcall(getInfo, link or id)
    if not ok then return nil end
    local price
    if type(a) == "table" then            -- a client that returns a table
        price = PlainNumber(a.sellPrice)
    elseif Plain(a) ~= nil then
        price = PlainNumber(k)
    end
    if price == nil then
        pending[id] = true
        return nil
    end
    pending[id] = nil
    priceCache[id] = price
    return price
end

local function GetFontString(button)
    local fs = fontStrings[button]
    if fs then return fs end
    fs = Vendor.NewLabel(button, "BOTTOMLEFT", 2, "LEFT")
    fontStrings[button] = fs
    return fs
end

local function HideText(button)
    local fs = fontStrings[button]
    if fs then fs.wanted = false end
    Vendor.Finish(button)
end

-- Hovering a button (since 1.18.1): both labels on THAT button show the value of the whole stack
-- (per-unit price x stack count) until the mouse leaves. The bag/slot of each button is remembered so
-- the redraw on enter/leave needs nothing from the main file.
--
-- Since 1.18.6 the hover has two sources, so it does not hang on one script reaching us:
--   hook     HookScript OnEnter/OnLeave on the button, put on (once per button) by every refresh
--            that draws it, from either label's Update;
--   tooltip  the item tooltip: when GameTooltip shows a bag item (hooksecurefunc SetBagItem, and the
--            TooltipDataProcessor item post-call) and its owner is one of our buttons, that button
--            is hovered; when the tooltip hides and the mouse is no longer over the button, it is not.
-- Both only set Vendor.hovered and redraw that one button; nothing is set on a Blizzard frame.
Vendor.hovered = nil
local slotOf = setmetatable({}, { __mode = "k" })
local hooked = setmetatable({}, { __mode = "k" })

local function Redraw(button)
    local at = slotOf[button]
    if not at then return end
    Vendor.diag.redraws = Vendor.diag.redraws + 1
    local ok, err = pcall(Vendor.Update, button, at[1], at[2])
    if not ok then Vendor.lastError = tostring(err) end
    if ns.Auction then
        ok, err = pcall(ns.Auction.Update, button, at[1], at[2])
        if not ok then Vendor.lastError = tostring(err) end
    end
end

-- Hover on (the button under the mouse) or off. A second button taking the hover redraws the first.
function Vendor.SetHover(button, on, via)
    if on then
        local prev = Vendor.hovered
        Vendor.hovered = button
        if via == "tooltip" then Vendor.diag.tipEnters = Vendor.diag.tipEnters + 1
        else Vendor.diag.enters = Vendor.diag.enters + 1 end
        if prev and prev ~= button then Redraw(prev) end
        Redraw(button)
        Vendor.diag.lastBig = stacked[button] and true or false
    else
        Vendor.diag.leaves = Vendor.diag.leaves + 1
        if Vendor.hovered == button then Vendor.hovered = nil end
        Redraw(button)
    end
end

local function HookHover(button)
    if hooked[button] or type(button.HookScript) ~= "function" then return end
    hooked[button] = true
    Vendor.diag.hooked = Vendor.diag.hooked + 1
    pcall(button.HookScript, button, "OnEnter", function() Vendor.SetHover(button, true, "hook") end)
    pcall(button.HookScript, button, "OnLeave", function() Vendor.SetHover(button, false, "hook") end)
end

-- Remembers where a drawn button is and makes sure its hover hooks are on (idempotent). Both labels'
-- Update call it, so a button is covered whichever label is switched on.
function Vendor.Track(button, bag, slot)
    if bag == nil or slot == nil then return end
    local at = slotOf[button]
    if not at or at[1] ~= bag or at[2] ~= slot then slotOf[button] = { bag, slot } end
    HookHover(button)
end

-- The item tooltip: its owner, when that is one of our buttons, is the hovered button.
local function TooltipOwner(tip)
    if type(tip) ~= "table" or tip ~= _G.GameTooltip or type(tip.GetOwner) ~= "function" then return nil end
    local ok, owner = pcall(tip.GetOwner, tip)
    if ok and type(owner) == "table" and slotOf[owner] then return owner end
    return nil
end

function Vendor.OnTooltipItem(tip)
    local owner = TooltipOwner(tip)
    if owner and Vendor.hovered ~= owner then Vendor.SetHover(owner, true, "tooltip") end
end

function Vendor.OnTooltipHide()
    local b = Vendor.hovered
    if not b then return end
    local okV, visible = true, true
    if type(b.IsVisible) == "function" then okV, visible = pcall(b.IsVisible, b) end
    if okV and visible == true and type(b.IsMouseOver) == "function" then
        local ok, over = pcall(b.IsMouseOver, b)
        if ok and over == true then return end
    end
    Vendor.SetHover(b, false, "tooltip")
end

function Vendor.HookTooltip()
    if Vendor.tooltipHooked then return end
    local tip = _G.GameTooltip
    if type(tip) ~= "table" then return end
    Vendor.tooltipHooked = true
    local function onItem(t) pcall(Vendor.OnTooltipItem, t) end
    if type(_G.hooksecurefunc) == "function" and type(tip.SetBagItem) == "function" then
        pcall(_G.hooksecurefunc, tip, "SetBagItem", onItem)
    end
    local tdp, enum = _G.TooltipDataProcessor, _G.Enum
    local item = type(enum) == "table" and type(enum.TooltipDataType) == "table" and enum.TooltipDataType.Item
    if type(tdp) == "table" and type(tdp.AddTooltipPostCall) == "function" and item ~= nil then
        pcall(tdp.AddTooltipPostCall, item, onItem)
    end
    if type(tip.HookScript) == "function" then
        pcall(tip.HookScript, tip, "OnHide", function() pcall(Vendor.OnTooltipHide) end)
    end
end

-- One line for /gbf hover: what the hover saw and did last.
function Vendor.HoverReport()
    local d = Vendor.diag
    return "hover: " .. d.hooked .. " buttons hooked, " .. d.overlays .. " overlays, entered " .. d.enters
        .. "x via the button and " .. d.tipEnters .. "x via the tooltip, left " .. d.leaves .. "x, "
        .. d.redraws .. " redraws, last stack mode " .. (d.lastBig == nil and "-" or d.lastBig and "on" or "off (count 1)")
        .. ", now " .. (Vendor.hovered and "hovering" or "not hovering")
        .. (Vendor.lastError and (", last error: " .. Vendor.lastError) or ", no error")
end

-- 1 normally; the stack count (more than 1) for the hovered button. The count is read like every
-- other value here: never a secret, always a plain number.
stacked = setmetatable({}, { __mode = "k" })   -- button -> showing a stack value right now
function Vendor.Multiplier(button, info)
    stacked[button] = false
    if Vendor.hovered ~= button then return 1 end
    local n = PlainNumber(info and info.stackCount)
    if n and n > 1 then stacked[button] = true; return n end
    return 1
end

-- Called for every item button on every refresh. bag/slot are nil for a button that is not on screen.
function Vendor.Update(button, bag, slot)
    Vendor.Track(button, bag, slot)
    if not Vendor.IsOn() or bag == nil or slot == nil then return HideText(button) end
    local c = type(_G.C_Container) == "table" and _G.C_Container.GetContainerItemInfo
    local info
    if type(c) == "function" then
        local ok, r = pcall(c, bag, slot)
        if ok and type(r) == "table" then info = r end
    end
    if not info then return HideText(button) end
    local id = PlainNumber(info.itemID)
    if not id or Plain(info.hasNoValue) == true then return HideText(button) end
    local price = SellPrice(id, Plain(info.hyperlink))
    local text, color = Vendor.Compact(price and price * Vendor.Multiplier(button, info))
    if not text then return HideText(button) end
    local fs = GetFontString(button)
    if not fs then return end
    local rgb = Vendor.GetColor()
    fs:SetTextColor(rgb[1], rgb[2], rgb[3])
    fs:SetText(Vendor.Format(text, color))
    fs.raw, fs.key = text, color
    fs.wanted = true
    Vendor.Finish(button)
end

-- An item that was not cached arrives: redraw once (debounced), only if we were waiting for one.
local frame = type(_G.CreateFrame) == "function" and _G.CreateFrame("Frame") or nil
if frame then
    local scheduled = false
    pcall(frame.RegisterEvent, frame, "GET_ITEM_INFO_RECEIVED")
    frame:SetScript("OnEvent", function(_, _, itemID)
        itemID = PlainNumber(itemID)
        if not itemID or not pending[itemID] or scheduled then return end
        scheduled = true
        local after = type(_G.C_Timer) == "table" and _G.C_Timer.After
        local function run()
            scheduled = false
            pcall(Vendor.QueueRefresh)
        end
        if after then after(0.2, run) else run() end
    end)
end

-- GameTooltip exists before any addon loads; hooked once.
pcall(Vendor.HookTooltip)
