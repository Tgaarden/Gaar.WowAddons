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
-- Font size: the player's chosen size (8-16, default 12) is the MAXIMUM; every button uses ONE size for all
-- its labels, the same in normal and hover mode: the largest up to that at which the rows fit (see Vendor.Finish). The outline is always
-- THICKOUTLINE. The main file binds Vendor.BackgroundOn / CountRowOn / CoinText to the saved settings.
local FONT_FLAGS = "THICKOUTLINE"
local SMALL_FLAGS = "OUTLINE"          -- at 11 and below THICKOUTLINE eats the glyph fill (1.26.0)
Vendor.SMALL_SIZE = 11
Vendor.FONT_MIN, Vendor.FONT_MAX, Vendor.FONT_DEFAULT = 8, 16, 12
Vendor.GetFontSize = function() return Vendor.FONT_DEFAULT end   -- the chosen MAXIMUM; the main file binds the setting

-- A whole-number size clamped to FONT_MIN..FONT_MAX; the default when it is not a number.
function Vendor.ClampSize(v)
    if type(v) ~= "number" or v ~= v then return Vendor.FONT_DEFAULT end
    return math.max(Vendor.FONT_MIN, math.min(Vendor.FONT_MAX, math.floor(v + 0.5)))
end
Vendor.BackgroundOn = function() return true end
Vendor.CoinText = function() return true end      -- coins as letters (g/s/c) rather than the coin icons
local BACKDROP_ALPHA, HOVER_ALPHA, LEFT_INSET = 0.5, 0.65, 2
local ROW_GAP = 1                     -- px between the three rows when checking they fit the button's height
-- The stack count row between the two prices (since 1.21): plain number; "x%d" would give "x20".
Vendor.COUNT_FORMAT = "%d"
Vendor.CountRowOn = function() return false end  -- replaced by the main file (setting countRow, default off)

-- Tunable insets (px). The anchor x of a right-side label depends on the coin mode: the outline pads the string
-- by about 1px, so text sits at 0 for its last glyph to end about 1px from the edge; the icon ends at -1.
-- The inline coin icon's own x-offset (the 4th value of |T...|t): 1 on the left as always; on the right -2 closes the
-- gap the icon's transparent left margin leaves after the digits (1.26.1).
Vendor.RIGHT_X_TEXT, Vendor.RIGHT_X_ICON = 3, -1
Vendor.ICON_OFFSET_LEFT, Vendor.ICON_OFFSET_RIGHT = 1, -2

local COIN_HEX = { g = "ffd700", s = "c7c7cf", c = "eda55f" }

-- "13g" + "g": with letters (the default) the number keeps the label colour and only the letter takes the coin's colour; with icons the number is followed by the coin's inline texture, as
-- high as the font. size: the font height in px.
function Vendor.Format(text, key, size)
    size = size or Vendor.ClampSize(Vendor.GetFontSize())
    if Vendor.CoinText() then
        -- Only the letter takes the coin's colour (inline escape, survives SetFontObject); the number keeps the label colour.
        return text:sub(1, -2) .. "|cff" .. COIN_HEX[key] .. text:sub(-1) .. "|r"
    end
    return text:sub(1, -2) .. "|TInterface\\MoneyFrame\\" .. COIN_ICON[key] .. ":" .. size .. ":" .. size .. ":" .. (Vendor.Side() == "right" and Vendor.ICON_OFFSET_RIGHT or Vendor.ICON_OFFSET_LEFT) .. ":0|t"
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
local counts = setmetatable({}, { __mode = "k" })       -- button -> our own stack count label (the middle row)
local countOf = setmetatable({}, { __mode = "k" })      -- button -> its stack count, last seen by an Update
local sizeCache = setmetatable({}, { __mode = "k" })   -- button -> { sig, size }: the automatic font size
local function ClearSizes() for k in pairs(sizeCache) do sizeCache[k] = nil end end
Vendor.ClearSizeCache = ClearSizes
local blizzHidden = setmetatable({}, { __mode = "k" })  -- button -> Blizzard's own count is at alpha 0 now
local stacked
local hoverBig = setmetatable({}, { __mode = "k" })   -- button -> hovered stack (the darker backdrop)
local totalCache = {}                                    -- itemID -> count in the bags (false: unknown)
local totalOf = setmetatable({}, { __mode = "k" })       -- button -> all in the bags, when more than this stack
local hoverTotal = setmetatable({}, { __mode = "k" })    -- button -> hovered and totalOf set: show the total now

-- Outlined copies of the number font, one per size (9 for the normal labels, 12/11/10 on hover).
local fonts = {}
function Vendor.PriceFont(size)
    size = size or Vendor.ClampSize(Vendor.GetFontSize())
    if fonts[size] ~= nil then return fonts[size] or nil end
    fonts[size] = false
    if type(_G.CreateFont) == "function" then
        local ok, font = pcall(_G.CreateFont, "GaarBagsForeverPriceFont" .. size)
        local base = _G.NumberFontNormalSmall
        if ok and type(font) == "table" and type(base) == "table" and type(base.GetFont) == "function" then
            local ok2, path = pcall(base.GetFont, base)
            if ok2 and path and pcall(font.SetFont, font, path, size, size <= Vendor.SMALL_SIZE and SMALL_FLAGS or FONT_FLAGS) then fonts[size] = font end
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
        -- The prices stay at full opacity when the button fades (search filter, locked/greyed items); the
        -- icon below may still fade. Visibility still follows the button (1.26.0).
        if type(f.SetIgnoreParentAlpha) == "function" then pcall(f.SetIgnoreParentAlpha, f, true) end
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
    fs.justifyWant = justify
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

local function Height(region)
    local ok, h = false, nil
    if region and type(region.GetHeight) == "function" then ok, h = pcall(region.GetHeight, region) end
    return ok and PlainNumber(h) or 0
end

-- The real line height of a label's text when the client says, else the font size.
local function TextHeight(fs, size)
    if type(fs.GetStringHeight) == "function" then
        local ok, h = pcall(fs.GetStringHeight, fs)
        h = ok and PlainNumber(h) or nil
        if h and h > 0 then return h end
    end
    return size
end

local function TextWidth(fs)
    if not fs or type(fs.GetStringWidth) ~= "function" then return 0 end
    local ok, w = pcall(fs.GetStringWidth, fs)
    return ok and PlainNumber(w) or 0
end

-- Blizzard's own stack count (bottom-right) goes to alpha 0 while our labels (and the count row) are
-- on a button, and back to 1 when they are not. Alpha only: never Hide/Show, never moved, so Blizzard's
-- own count updates (SetItemButtonCount) keep working. In combat on a protected button it waits.
function Vendor.SetBlizzardCount(button, hide)
    hide = hide and true or false
    if (blizzHidden[button] or false) == hide then return end
    if Locked(button) then return end
    local count = button.Count
    if type(count) ~= "table" and type(button.GetName) == "function" then
        local ok, name = pcall(button.GetName, button)
        if ok and type(name) == "string" then count = _G[name .. "Count"] end
    end
    if type(count) == "table" and type(count.SetAlpha) == "function" then
        if not pcall(count.SetAlpha, count, hide and 0 or 1) then return end
    end
    blizzHidden[button] = hide
end

-- Height and width of Blizzard's own stack count on a button (measured when the client says, else a
-- 12px-high count of 7px per digit).
function Vendor.BlizzCountSize(button, n)
    local count = button.Count
    local h, w
    if type(count) == "table" then
        if type(count.GetStringHeight) == "function" then
            local ok, v = pcall(count.GetStringHeight, count); v = ok and PlainNumber(v) or nil
            if v and v > 0 then h = v end
        end
        if type(count.GetStringWidth) == "function" then
            local ok, v = pcall(count.GetStringWidth, count); v = ok and PlainNumber(v) or nil
            if v and v > 0 then w = v end
        end
    end
    return h or 12, w or 7 * #tostring(n or 0)
end

function Vendor.IsStacked(button) return stacked[button] and true or false end

function Vendor.NoteCount(button, info)
    countOf[button] = info and PlainNumber(info.stackCount) or nil
end

-- Decides what is drawn on a button once the price labels have said what they want (fs.wanted).
-- Three left-aligned rows: the auction price at the top, our own stack count in the middle (only for a
-- stack, when the count row is on) and the vendor price at the bottom. One black backdrop covers the
-- WHOLE button (alpha 0.5; 0.65 while hovering a stack), and Blizzard's count (bottom-right) is set
-- to alpha 0 meanwhile. Every row uses ONE automatic font size (14 down to 8), the same in normal and
-- hover mode: the largest at which the widest string (per unit or stack total, whichever is longer)
-- fits the width minus 4 and three rows fit the height minus 4. The backdrop shows only when a label
-- does and the setting is on. Called from both Update functions; harmless to call twice.
function Vendor.Finish(button)
    local v, a = fontStrings[button], Vendor.auctionFS[button]
    local vOn, aOn = v and v.wanted and true or false, a and a.wanted and true or false
    -- Only the highest price (1.24.0; since 1.28.0 auction must beat vendor by the threshold %): the lower label is suppressed (tie: vendor). Compared on the plain per-unit
    -- numbers staged with the labels (a stack multiplies both alike); a missing number (secret/unknown) = no comparison.
    local highest = Vendor.HighestOnly() and true or false
    if v then v.suppressed = false end
    if a then a.suppressed = false end
    if highest and vOn and aOn and type(v.price) == "number" and type(a.price) == "number" then
        if Vendor.AuctionBeats(v.price, a.price, Vendor.Threshold()) then v.suppressed, vOn = true, false else a.suppressed, aOn = true, false end
    end
    local bw, bh = Width(button), Height(button)
    local big = hoverBig[button] and true or false
    local n = countOf[button]
    local total = totalOf[button]
    local shownN = hoverTotal[button] and total or n       -- the count row shows the total while hovered
    local rowOn = (vOn or aOn) and Vendor.CountRowOn() and shownN and shownN > 1 and true or false
    local cfs = counts[button]
    if rowOn and not cfs then
        cfs = Vendor.NewLabel(button, "LEFT", 0, "LEFT")
        counts[button] = cfs
    end
    if cfs then cfs.wanted = rowOn end
    -- The vendor price: bottom-left with the count row on (three rows), the middle row without it (Blizzard's
    -- own count is then shown bottom-right and nothing is at the bottom-left).
    -- Every label sits on the chosen side (priceSide, since 1.25.0): left, or mirrored on the right.
    local right = Vendor.Side() == "right"
    local function Place(fs, base)   -- base: "TOP", "" (middle) or "BOTTOM"
        if not fs or type(fs.SetPoint) ~= "function" then return end
        local point = base .. (right and "RIGHT" or "LEFT")
        local rx = Vendor.CoinText() and Vendor.RIGHT_X_TEXT or Vendor.RIGHT_X_ICON
        local key = point .. ":" .. (right and "right" or "left") .. ":" .. rx
        if fs.anchor == key then return end
        if type(fs.ClearAllPoints) == "function" then fs:ClearAllPoints() end
        fs:SetPoint(point, button, point, right and rx or LEFT_INSET, base == "" and 0 or base == "TOP" and -2 or 2)
        fs.justifyWant = right and "RIGHT" or "LEFT"
        if type(fs.SetJustifyH) == "function" then fs:SetJustifyH(fs.justifyWant) end
        fs.anchor = key
    end
    if v then
        local base = Vendor.CountRowOn() and "BOTTOM" or ""
        -- Only the highest price on: the vendor label alone sits in the top row, where the auction label would be.
        if highest and not aOn then base = "TOP" end
        Place(v, base)
    end
    Place(a, "TOP"); Place(cfs, "")
    -- One size for all rows and both modes: measured on the longer of each label's per-unit and stack
    -- strings, so hovering only switches values and never needs a smaller font. Cached per button until
    -- the strings, the button's size or the coin format change.
    local live = {}
    for _, fs in ipairs({ v or false, a or false }) do
        if fs and fs.wanted and not fs.suppressed and fs.unitT then live[#live + 1] = fs end
    end
    local countText = rowOn and string.format(Vendor.COUNT_FORMAT, shownN) or ""
    -- measured: the longer of the normal and the hover count, so the size is the same in both modes
    local countMeasure = rowOn and string.format(Vendor.COUNT_FORMAT, math.max(n or 0, total or 0)) or ""
    local layout3 = Vendor.CountRowOn() and true or false
    local maxSize = Vendor.ClampSize(Vendor.GetFontSize())
    local stackOn = Vendor.StackPrice() and true or false
    local sigParts = { bw, bh, Vendor.CoinText() and "t" or "i", stackOn and "s" or "u", countText, layout3 and "3" or "2", maxSize,
        layout3 and "" or tostring(n or 0), highest and "h" or "b", right and "r" or "l", countMeasure }
    for _, fs in ipairs(live) do
        sigParts[#sigParts + 1] = fs.unitT .. (fs.unitK or "") .. (fs.stackT or "-") .. (fs.stackK or "") .. "/" .. (fs.totalT or "-") .. (fs.totalK or "")
    end
    local sig = table.concat(sigParts, "|")
    local cached = sizeCache[button]
    local size = cached and cached.sig == sig and cached.size or nil
    if not size then
        size = Vendor.FONT_MIN
        for sz = Vendor.ClampSize(Vendor.GetFontSize()), Vendor.FONT_MIN, -1 do
            local widest, tallest = 0, 0
            local font = Vendor.PriceFont(sz)
            for _, fs in ipairs(live) do
                if font and type(fs.SetFontObject) == "function" then pcall(fs.SetFontObject, fs, font) end
                -- Stack price on: only the stack strings are ever shown (a count-1 item has just its unit string).
                local variants = stackOn and { { fs.stackT or fs.unitT, fs.stackT and fs.stackK or fs.unitK } }
                    or { { fs.unitT, fs.unitK }, { fs.stackT, fs.stackK } }
                if fs.totalT then variants[#variants + 1] = { fs.totalT, fs.totalK } end   -- the hover total
                for _, variant in ipairs(variants) do
                    if variant[1] then
                        fs:SetText(Vendor.Format(variant[1], variant[2], sz))
                        widest = math.max(widest, TextWidth(fs)); tallest = math.max(tallest, TextHeight(fs, sz))
                    end
                end
            end
            if rowOn then
                if font and type(cfs.SetFontObject) == "function" then pcall(cfs.SetFontObject, cfs, font) end
                cfs:SetText(countMeasure)
                widest = math.max(widest, TextWidth(cfs)); tallest = math.max(tallest, TextHeight(cfs, sz))
            end
            local fitsW = bw <= 0 or widest <= bw - 4
            -- Three rows (count row on): they fill the height minus 4. Two rows (Blizzard's count): the rows
            -- fill the height minus 4, unless Blizzard's count (bottom-right, shown for a stack) would collide
            -- with the middle row; then they must fit between the top and the top of that count.
            local fitsH
            -- Only the highest price on: only the rows actually shown count (labels shown, plus the count row).
            local rows = highest and (#live + (rowOn and 1 or 0)) or (layout3 and 3 or 2)
            if rows < 1 then rows = 1 end
            if layout3 then fitsH = bh <= 0 or tallest * rows + ROW_GAP * (rows - 1) <= bh - 4
            else
                local band = bh - 4
                local n2 = countOf[button]
                if n2 and n2 > 1 and not blizzHidden[button] then
                    local ch, cw = Vendor.BlizzCountSize(button, n2)
                    -- On the left the labels only meet the count when they are wide; on the right they share its side.
                    if right or widest + cw + 4 > bw then band = bh - ch - 4 end
                end
                fitsH = bh <= 0 or tallest * rows + ROW_GAP * (rows - 1) <= band
            end
            if fitsW and fitsH then size = sz; break end
        end
        sizeCache[button] = { sig = sig, size = size }
    end
    Vendor.diag.lastSize = size
    do
        local font = Vendor.PriceFont(size)
        for _, fs in ipairs({ v or false, a or false, cfs or false }) do
            if fs and fs.wanted and not fs.suppressed then
                if font and type(fs.SetFontObject) == "function" then pcall(fs.SetFontObject, fs, font) end
                -- SetFontObject takes the font object's colour (white) over the label's own, so the chosen
                -- colour goes on AFTER it (1.22.1: the saved colours never showed).
                local col = fs ~= cfs and fs.color
                if col then fs:SetTextColor(col[1], col[2], col[3]) end
                -- SetFontObject also takes the font object's justification: the side's own goes on again
                -- (1.25.1: right alignment was lost on every refresh).
                if fs.justifyWant and type(fs.SetJustifyH) == "function" then fs:SetJustifyH(fs.justifyWant) end
                if fs == cfs then
                    fs:SetTextColor(1, 1, 1)
                    fs:SetText(countText)
                elseif fs.raw then
                    fs:SetText(Vendor.Format(fs.raw, fs.key, size))
                end
            end
        end
    end
    if bw > 0 then
        for _, fs in ipairs({ v or false, a or false, cfs or false }) do
            if fs and type(fs.SetWidth) == "function" then fs:SetWidth(fs.justifyWant == "RIGHT" and 0 or bw - 4) end
        end
    end
    if v then if vOn then v:Show() else v:Hide() end end
    if a then if aOn then a:Show() else a:Hide() end end
    if cfs then if rowOn then cfs:Show() else cfs:Hide() end end
    local overlay = overlays[button] or (v or a) and Vendor.Overlay(button) or nil
    local strip = strips[button]
    local bgOn = (vOn or aOn) and Vendor.BackgroundOn()
    if bgOn and not strip and overlay and type(overlay.CreateTexture) == "function" then
        local ok, t = pcall(overlay.CreateTexture, overlay, nil, "BACKGROUND")
        if ok and t then
            strip = t
            strips[button] = t
            if type(t.SetAllPoints) == "function" then t:SetAllPoints(overlay) end
        end
    end
    if strip then
        if bgOn then
            if type(strip.SetColorTexture) == "function" then
                strip:SetColorTexture(0, 0, 0, big and HOVER_ALPHA or BACKDROP_ALPHA)
            end
            strip:Show()
        else strip:Hide() end
    end
    Vendor.SetBlizzardCount(button, (vOn or aOn) and Vendor.CountRowOn())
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

-- Shared with VendorTotal.lua (the bag footer total).
Vendor.SellPrice = SellPrice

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
        Vendor.diag.lastBig = hoverBig[button] and true or false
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
-- Since 1.23.0 (setting stackPrice, default on) a stack shows its stack total always; off = per item, the
-- stack total only while hovered. hoverBig: the darker backdrop, only for a hovered stack either way.
-- Auction counts as the better price only when it beats vendor by more than pct percent (AH cut, deposit, effort).
-- Vendor 0/unknown: auction always wins when present. Pure function (since 1.28.0).
function Vendor.AuctionBeats(vendor, auction, pct)
    if type(auction) ~= "number" or auction <= 0 then return false end
    if type(vendor) ~= "number" or vendor <= 0 then return true end
    return auction > vendor * (1 + (tonumber(pct) or 0) / 100)
end
Vendor.Threshold = function() return 20 end  -- replaced by the main file (setting ahThreshold)
Vendor.HighestOnly = function() return false end  -- replaced by the main file (setting highestOnly)
Vendor.Side = function() return "left" end   -- replaced by the main file (setting priceSide)
Vendor.StackPrice = function() return true end   -- replaced by the main file (setting stackPrice)
-- Hover total (since 1.27.0): hovering a BAG button shows the value of ALL the item's count in the bags
-- (C_Item.GetItemCount(id, false): no bank, the reagent bag counts as bags). Bank buttons keep the stack
-- multiplier (the simpler choice). Counts are plain numbers, cached per itemID until BAG_UPDATE_DELAYED.
function Vendor.ClearTotals() for k in pairs(totalCache) do totalCache[k] = nil end end

local function BagTotal(id)
    local cached = totalCache[id]
    if cached ~= nil then return cached or nil end
    local f = (type(_G.C_Item) == "table" and _G.C_Item.GetItemCount) or _G.GetItemCount
    local n
    if type(f) == "function" then
        local ok, r = pcall(f, id, false)
        if ok then n = PlainNumber(r) end
    end
    totalCache[id] = n or false
    return n
end

function Vendor.Multiplier(button, info)
    stacked[button], hoverBig[button], totalOf[button], hoverTotal[button] = false, false, nil, false
    local n = PlainNumber(info and info.stackCount)
    local hov = Vendor.hovered == button
    local id = PlainNumber(info and info.itemID)
    local at = slotOf[button]
    local bag = at and at[1]
    if id and n and type(bag) == "number" and bag >= 0 and bag <= 5 then
        local total = BagTotal(id)
        if total and total > n then totalOf[button] = total end
    end
    hoverBig[button] = hov and ((n and n > 1) or totalOf[button] ~= nil) and true or false
    if hov and totalOf[button] then hoverTotal[button] = true; return totalOf[button] end
    if not n or n <= 1 then return 1 end
    if hov or Vendor.StackPrice() then stacked[button] = true; return n end
    return 1
end

-- Gives a label its two strings (per unit, and for the whole stack when there is one) and says which one
-- it shows now (stackMode). False when there is no price to show.
function Vendor.Stage(fs, price, info, stackMode, button)
    if not fs then return false end
    local ut, uk = Vendor.Compact(price)
    if not ut then return false end
    local n = PlainNumber(info and info.stackCount)
    local st, sk
    if n and n > 1 then st, sk = Vendor.Compact(price * n) end
    fs.unitT, fs.unitK, fs.stackT, fs.stackK = ut, uk, st, sk
    local total = button and totalOf[button]
    fs.totalT, fs.totalK = nil, nil
    if total then fs.totalT, fs.totalK = Vendor.Compact(price * total) end
    if button and hoverTotal[button] and fs.totalT then fs.raw, fs.key = fs.totalT, fs.totalK
    elseif stackMode and st then fs.raw, fs.key = st, sk else fs.raw, fs.key = ut, uk end
    fs.price = PlainNumber(price)
    fs.wanted = true
    return true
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
    Vendor.NoteCount(button, info)
    if not info then return HideText(button) end
    local id = PlainNumber(info.itemID)
    if not id or Plain(info.hasNoValue) == true then return HideText(button) end
    local price = SellPrice(id, Plain(info.hyperlink))
    Vendor.Multiplier(button, info)
    if not Vendor.Compact(price) then return HideText(button) end
    local fs = GetFontString(button)
    if not Vendor.Stage(fs, price, info, stacked[button], button) then
        if fs then fs.wanted = false end
        return HideText(button)
    end
    local rgb = Vendor.GetColor()
    fs.color = { rgb[1], rgb[2], rgb[3] }
    fs:SetTextColor(fs.color[1], fs.color[2], fs.color[3])
    Vendor.Finish(button)
end

-- An item that was not cached arrives: redraw once (debounced), only if we were waiting for one.
local frame = type(_G.CreateFrame) == "function" and _G.CreateFrame("Frame") or nil
if frame then
    local scheduled = false
    pcall(frame.RegisterEvent, frame, "GET_ITEM_INFO_RECEIVED")
    pcall(frame.RegisterEvent, frame, "BAG_UPDATE_DELAYED")
    frame:SetScript("OnEvent", function(_, event, itemID)
        if event == "BAG_UPDATE_DELAYED" then Vendor.ClearTotals(); return end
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
