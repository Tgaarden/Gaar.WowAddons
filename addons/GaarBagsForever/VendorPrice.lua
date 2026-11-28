-- GaarBagsForever: vendor sell price on every bag item button (since 1.14.0).
--
-- A small coin amount in the top-left corner of each item button that has a sell value: the
-- price of ONE item (not the stack), the largest coin only, floored - "1g", "35s", "8c" - in the
-- coin's colour (top-right is the auction price). Items without a sell price (or not cached yet) show nothing.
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
local FONT_SIZE, FONT_FLAGS = 9, "THICKOUTLINE"
local HOVER_SIZES = { 12, 11, 10 }   -- stack mode on hover: the biggest that fits, in this order
Vendor.HOVER_SIZES = HOVER_SIZES
local STRIP_ALPHA, BACKDROP_ALPHA, STRIP_HEIGHT, GAP = 0.6, 0.65, 13, 2
Vendor.FONT_SIZE = FONT_SIZE

-- "13g" + "g" -> "13" followed by the gold coin icon (inline texture, font height).
-- size: the font height in px (the icon follows it), default the normal label size.
function Vendor.Format(text, key, size)
    size = size or FONT_SIZE
    return text:sub(1, -2) .. "|TInterface\\MoneyFrame\\" .. COIN_ICON[key] .. ":" .. size .. ":" .. size .. ":1:0|t"
end

-- Do both labels fit side by side on a button bw wide? (2px margin each side and a 2px gap.)
function Vendor.Fits(vw, aw, bw)
    return (vw or 0) + (aw or 0) + GAP <= (bw or 0) - 4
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
    size = size or FONT_SIZE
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
-- The labels and the dark strip live on one overlay child frame per button (since 1.18.4): it covers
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

function Vendor.NewLabel(button, point, x, justify)
    local parent = Vendor.Overlay(button)
    if not parent or type(parent.CreateFontString) ~= "function" then return nil end
    local ok, fs = pcall(parent.CreateFontString, parent, nil, "OVERLAY", "NumberFontNormalSmall")
    if not ok or not fs then return nil end
    local font = Vendor.PriceFont()
    if font and type(fs.SetFontObject) == "function" then pcall(fs.SetFontObject, fs, font) end
    if type(fs.SetDrawLayer) == "function" then fs:SetDrawLayer("OVERLAY", 7) end
    fs:SetPoint(point, button, point, x, -2)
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

-- Decides what is drawn on a button once both labels have said what they want (fs.wanted): the
-- two labels share the top row when they fit side by side; when they do not, the auction label stays
-- top-right on row 1 and the vendor label moves to row 2 (top-left, right under it) and the strip
-- grows to cover both rows, so nothing is hidden for lack of room. The strip shows only when
-- something is drawn. Called from both Update functions; harmless to call twice.
function Vendor.Finish(button)
    local v, a = fontStrings[button], Vendor.auctionFS[button]
    local vOn, aOn = v and v.wanted and true or false, a and a.wanted and true or false
    local bw = Width(button)
    local big = stacked[button] and true or false     -- hovering a stack: big labels on a full backdrop
    -- The biggest font size at which each label fits the button's width (two rows when they do not
    -- fit side by side); the normal 9px labels have one size only.
    local sizes = big and HOVER_SIZES or { FONT_SIZE }
    local rows, size = 1, sizes[1]
    for _, sz in ipairs(sizes) do
        size = sz
        for _, fs in ipairs({ v or false, a or false }) do
            if fs and fs.wanted and fs.raw then
                local font = Vendor.PriceFont(sz)
                if font and type(fs.SetFontObject) == "function" then pcall(fs.SetFontObject, fs, font) end
                fs:SetText(Vendor.Format(fs.raw, fs.key, sz))
            end
        end
        local vw, aw = vOn and TextWidth(v) or 0, aOn and TextWidth(a) or 0
        rows = (vOn and aOn and bw > 0 and not Vendor.Fits(vw, aw, bw)) and 2 or 1
        if bw <= 0 or math.max(vw, aw) <= bw - 4 then break end
    end
    local rowH = size + 3
    if v then
        local key = rows .. ":" .. size
        if v.rowKey ~= key and type(v.SetPoint) == "function" then
            if type(v.ClearAllPoints) == "function" then v:ClearAllPoints() end
            v:SetPoint("TOPLEFT", button, "TOPLEFT", 2, -2 - (rows - 1) * rowH)
            v.rowKey = key
        end
    end
    if bw > 0 then
        if v and type(v.SetWidth) == "function" then v:SetWidth(bw - 4) end
        if a and type(a.SetWidth) == "function" then a:SetWidth(bw - 4) end
    end
    if v then if vOn then v:Show() else v:Hide() end end
    if a then if aOn then a:Show() else a:Hide() end end
    local overlay = overlays[button] or (v or a) and Vendor.Overlay(button) or nil
    local strip = strips[button]
    if (vOn or aOn) and not strip and overlay and type(overlay.CreateTexture) == "function" then
        local ok, t = pcall(overlay.CreateTexture, overlay, nil, "BACKGROUND")
        if ok and t then
            strip = t
            strips[button] = t
        end
    end
    if strip then
        if vOn or aOn then
            -- Stack mode: a backdrop over the whole button, the count and padlock dimmed beneath it;
            -- otherwise the strip of one or two rows across the top. Anchors change only on a switch.
            local mode = big and "full" or "top"
            if strip.mode ~= mode then
                strip.mode = mode
                if type(strip.ClearAllPoints) == "function" then strip:ClearAllPoints() end
                if big and type(strip.SetAllPoints) == "function" then
                    strip:SetAllPoints(overlay)
                else
                    strip:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
                    strip:SetPoint("TOPRIGHT", button, "TOPRIGHT", 0, 0)
                end
            end
            if type(strip.SetColorTexture) == "function" then
                strip:SetColorTexture(0, 0, 0, big and BACKDROP_ALPHA or STRIP_ALPHA)
            end
            if not big and type(strip.SetHeight) == "function" then strip:SetHeight(STRIP_HEIGHT * rows) end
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
    fs = Vendor.NewLabel(button, "TOPLEFT", 2, "LEFT")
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
