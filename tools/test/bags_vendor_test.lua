-- LuaJIT test: GaarBagsForever vendor price - the compact coin format and the per-button update.
-- Run: luajit tools/test/bags_vendor_test.lua   (from the repo root)
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end

local ns = {}
_G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
_G.NumberFontNormalSmall = { GetFont = function() return "p" end }
_G.CreateFont = function() return { SetFont = function(self, _, size) self.size = size end } end
-- Most tests use the coin ICON format (the default is letters; both are tested in the format block).
local function PinnedVendor()
    local chunk = assert(loadfile("addons/GaarBagsForever/VendorPrice.lua"))
    return function(name, nsx) chunk(name, nsx); nsx.Vendor.CoinText = function() return false end; nsx.Vendor.StackPrice = function() return false end end
end
local chunk = PinnedVendor()
chunk("GaarBagsForever", ns)
local V = ns.Vendor

local function c(n) local t = V.Compact(n); return t end
eq(c(0), nil, "0 -> nothing")
eq(c(nil), nil, "nil -> nothing")
eq(c(-5), nil, "negative -> nothing")
eq(c(1), "1c", "1c")
eq(c(8), "8c", "8c")
eq(c(99), "99c", "99c")
eq(c(100), "1s", "1s")
eq(c(3599), "35s", "35s floors")
eq(c(9999), "99s", "99s")
eq(c(10000), "1g", "1g")
eq(c(135040), "13g", "13g floors")
eq(select(2, V.Compact(5)), "c", "copper colour key")
eq(select(2, V.Compact(500)), "s", "silver colour key")
eq(select(2, V.Compact(50000)), "g", "gold colour key")

-- Update: a button with a sell price shows text, an unpriced one hides it, off hides everything.
local function FS() local f = { shown = false }
    function f:SetDrawLayer() end function f:SetPoint(p, _, _, x, y) self.at = { p, x, y } end function f:ClearAllPoints() end function f:SetJustifyH() end
    function f:Hide() self.shown = false end function f:Show() self.shown = true end
    function f:SetTextColor(r, g, b) self.rgb = { r, g, b } end function f:SetText(t) self.text = t; self.size = tonumber(tostring(t):match(":(%d+):%d+:1:0")) end
    function f:SetWidth() end function f:GetStringWidth() if self.wfn then return self.wfn(self.fsize or 9, self.text) end return self.w or 0 end function f:SetFontObject(font) self.fsize = font and font.size; self.rgb = { 1, 1, 1 } end   -- as in the client: the font object's colour (white) replaces the label's own
    return f end
local function Button(w) local b = { w = w }
    function b:CreateFontString() b.fs = FS(); b.all = b.all or {}; b.all[#b.all + 1] = b.fs; return b.fs end
    function b:GetWidth() return self.w or 0 end
    function b:GetHeight() return self.hgt or self.w or 0 end
    function b:CreateTexture() local t = { shown = false }
        function t:SetColorTexture(_, _, _, a) self.alpha = a end function t:SetPoint(p) self.pts = self.pts or {}; self.pts[p] = true; self.full = false end function t:SetWidth(w) self.w = w end
        function t:ClearAllPoints() end function t:SetAllPoints(o) self.full = true end
        function t:Show() self.shown = true end function t:Hide() self.shown = false end
        b.strip = t; return t end
    return b end
local slots = { [1] = { itemID = 10, hyperlink = "item:10" }, [2] = { itemID = 11, hasNoValue = true }, [3] = { itemID = 12 } }
_G.C_Container = { GetContainerItemInfo = function(bag, slot) return slots[slot] end }
_G.C_Item = { GetItemInfo = function(id)
    if id == 12 then return nil end
    local nameFor = { [10] = 135040 }
    return "x", "l", 1, 1, 1, "t", "s", 1, nil, 0, nameFor[10] or 5 end }
_G.C_Item.GetItemInfo = function(id)
    if id == "item:10" then return "n", "l", 1, 1, 1, "t", "s", 20, "", 0, 135040 end
    return nil
end
local b1, b2, b3 = Button(), Button(), Button()
V.Update(b1, 0, 1); eq(b1.fs.text, "13|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:1:0|t", "priced item text with coin icon (no size limits known: the chosen maximum, 12)"); eq(b1.fs.rgb[1], 1, "default colour white"); eq(b1.strip.shown, true, "strip shown with a label"); eq(b1.fs.shown, true, "priced item shown")
V.Update(b2, 0, 2); eq(b2.fs, nil, "no-value item: nothing created")
V.Update(b3, 0, 3); eq(b3.fs, nil, "uncached item: nothing yet")
V.IsOn = function() return false end
V.Update(b1, 0, 1); eq(b1.fs.shown, false, "off hides"); eq(b1.strip.shown, false, "off hides the strip")
V.IsOn = function() return true end
V.Update(b1, nil, nil); eq(b1.fs.shown, false, "off-screen button hides")

-- Colours: sanitize and defaults.
local d = { 1, 1, 1 }
eq(V.SanitizeColor(nil, d)[1], 1, "nil -> default"); eq(V.SanitizeColor({ 2, 0, 0 }, { 0.4, 0.8, 1 })[1], 0.4, "out of range -> default")
eq(V.SanitizeColor({ 0.1, 0.2, 0.3 }, d)[3], 0.3, "valid kept"); eq(V.SanitizeColor("x", d)[2], 1, "junk -> default")
eq(V.Fits, nil, "no fit rule any more: the labels sit on separate rows")
local nb = Button(37); local vfs = FS(); vfs.w, vfs.wanted = 18, true
local ab = FS(); ab.w, ab.wanted = 18, true
nb.fs = nil
V.auctionFS[nb] = ab
do -- both labels wanted: separate rows on the left, one whole-button backdrop
    slots[1] = { itemID = 10, hyperlink = "item:10" }
    V.Update(nb, 0, 1); nb.fs.w = 18
    V.auctionFS[nb] = ab
    V.Finish(nb)
    eq(nb.fs.shown, true, "vendor shown"); eq(ab.shown, true, "auction shown"); eq(nb.strip.shown, true, "backdrop on")
    eq(nb.fs.at[1], "LEFT", "vendor in the middle row (count row off by default)"); eq(nb.fs.at[2], 2, "vendor inset x"); eq(nb.fs.at[3], 0, "vendor y 0")
    eq(nb.strip.full, true, "backdrop covers the WHOLE button (SetAllPoints), no half/widening"); eq(nb.strip.alpha, 0.5, "normal backdrop alpha 0.5")
    nb.fs.w = 10; ab.w = 10; V.Finish(nb); eq(nb.strip.full, true, "narrow labels: still the whole button")
    ab.wanted = false; V.Finish(nb); eq(nb.strip.shown, true, "one label: backdrop stays")
    nb.fs.wanted = true; V.Finish(nb)
    eq(nb.fs.shown, true, "vendor alone shows")
    nb.fs.wanted = false; V.Finish(nb); eq(nb.strip.shown, false, "both empty: backdrop hidden")
end

-- Hover (stack mode) with three rows: whole backdrop (0.65), hover font stepping down to fit width and height,
-- the count row in the middle, Blizzard's count at alpha 0 and restored, restore on leave.
do
    local hooks = {}
    local hb = Button(37)
    function hb:HookScript(ev, fn) hooks[ev] = fn end
    local blizz = { alpha = 1 }; function blizz:SetAlpha(a) self.alpha = a end
    hb.Count = blizz
    slots[1] = { itemID = 10, hyperlink = "item:10", stackCount = 10 }
    local nsH = {}
    PinnedVendor()("GaarBagsForever", nsH)
    assert(loadfile("addons/GaarBagsForever/AuctionPrice.lua"))("GaarBagsForever", nsH)
    local VH = nsH.Vendor
    VH.CountRowOn = function() return true end       -- the three-row layout
    _G.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 100 end } } }
    local function W(sz) return sz * 1.5 end            -- label width at a font size
    VH.Update(hb, 0, 1); nsH.Auction.Update(hb, 0, 1)
    local vfs, cfs = hb.all[1], hb.all[2]   -- created in this order: vendor, count row (in its Finish), then the auction label
    local afs = VH.auctionFS[hb]
    local function Widths() vfs.wfn = W; afs.wfn = W; cfs.wfn = W; VH.ClearSizeCache() end
    Widths(); VH.Finish(hb)
    eq(afs.at[1], "TOPLEFT", "auction top-left"); eq(afs.at[3], -2, "auction y -2"); eq(vfs.at[1], "BOTTOMLEFT", "count row on: vendor bottom-left")
    eq(cfs.at[1], "LEFT", "count row vertically centred, left"); eq(cfs.at[2], 2, "count row x 2"); eq(cfs.at[3], 0, "count row y 0")
    eq(cfs.text, "10", "count row: the plain number"); eq(cfs.shown, true, "count row shown for a stack"); eq(cfs.rgb[1], 1, "count row white")
    eq(blizz.alpha, 0, "Blizzard's count at alpha 0 while our labels are on")
    eq(hb.strip.full, true, "normal: whole-button backdrop"); eq(vfs.fsize, 10, "normal: automatic size 10 (3 rows of 10 fit 37px, of 11 do not)"); eq(hb.strip.alpha, 0.5, "normal alpha 0.5")
    hooks.OnEnter()
    eq(hb.strip.full, true, "hover: whole-button backdrop"); eq(hb.strip.alpha, 0.65, "hover: alpha 0.65")
    eq(vfs.fsize, 10, "hover: the SAME size as normal"); eq(afs.fsize, 10, "hover: auction the same size"); eq(cfs.text, "10", "hover: count row still the plain count")
    afs.wfn = function(sz) return sz * 4 end; vfs.wfn = afs.wfn; cfs.wfn = afs.wfn   -- 40 at 10 > 33: width steps down to 8
    VH.ClearSizeCache(); VH.Finish(hb); eq(vfs.fsize, 8, "too wide: steps down (min 8)")
    Widths()
    hooks.OnLeave()
    eq(hb.strip.alpha, 0.5, "leave: normal alpha"); eq(vfs.fsize, 10, "leave: same size")
    slots[1].stackCount = 1; hooks.OnEnter(); eq(cfs.shown, false, "count 1: no count row"); eq(vfs.fsize, 10, "count 1: hover changes nothing"); hooks.OnLeave()
    slots[1].stackCount = 10; VH.Update(hb, 0, 1); nsH.Auction.Update(hb, 0, 1)
    VH.CountRowOn = function() return false end
    VH.Update(hb, 0, 1); nsH.Auction.Update(hb, 0, 1)
    eq(cfs.shown, false, "count row off: no middle row"); eq(blizz.alpha, 1, "count row off: Blizzard's count restored"); eq(afs.at[3], -2, "count row off: auction still on top"); eq(vfs.at[1], "LEFT", "count row off: vendor moves to the middle row"); eq(vfs.at[3], 0, "count row off: vendor y 0")
    VH.CountRowOn = function() return true end
    VH.Update(hb, 0, 1); nsH.Auction.Update(hb, 0, 1)
    eq(cfs.shown, true, "count row on again"); eq(blizz.alpha, 0, "count row on again: Blizzard's count hidden")
    VH.IsOn = function() return false end; nsH.Auction.IsOn = function() return false end
    VH.Update(hb, 0, 1); nsH.Auction.Update(hb, 0, 1)
    eq(blizz.alpha, 1, "both price toggles off: Blizzard's count restored"); eq(cfs.shown, false, "both off: no count row")
    VH.IsOn = function() return true end; nsH.Auction.IsOn = function() return true end
    VH.BackgroundOn = function() return false end
    VH.Update(hb, 0, 1); nsH.Auction.Update(hb, 0, 1); eq(hb.strip.shown, false, "background off: no backdrop")
    -- combat on a protected button: Blizzard's count waits
    VH.BackgroundOn = function() return true end
    VH.Update(hb, 0, 1); nsH.Auction.Update(hb, 0, 1); eq(blizz.alpha, 0, "hidden again")
    _G.InCombatLockdown = function() return true end; hb.IsProtected = function() return true end
    VH.IsOn = function() return false end; nsH.Auction.IsOn = function() return false end
    VH.Update(hb, 0, 1); nsH.Auction.Update(hb, 0, 1); eq(blizz.alpha, 0, "in combat on a protected button: left alone")
    _G.InCombatLockdown = nil
    VH.Update(hb, 0, 1); nsH.Auction.Update(hb, 0, 1); eq(blizz.alpha, 1, "after combat: restored")
    _G.Auctionator = nil
end

-- Count row off (default): Blizzard's own count is never touched.
do
    local nsB = {}
    PinnedVendor()("GaarBagsForever", nsB)
    local VB = nsB.Vendor
    local calls = 0
    local bb2 = Button(37); bb2.Count = { SetAlpha = function() calls = calls + 1 end }
    _G.C_Container = { GetContainerItemInfo = function() return { itemID = 10, hyperlink = "item:10", stackCount = 5 } end }
    VB.Update(bb2, 0, 1); VB.IsOn = function() return false end; VB.Update(bb2, 0, 1)
    eq(calls, 0, "count row off: Blizzard's count alpha never touched")
    _G.C_Container = { GetContainerItemInfo = function(_, slot) return slots[slot] end }
end

-- Overlay child frame: labels and strip are parented to it, it covers the button, sits above it and takes no mouse.
do
    local made
    _G.CreateFrame = function(kind, _, parent)
        if kind == "Frame" and parent then
            local o = { shown = true }
            function o:SetAllPoints(t) self.all = t end function o:SetFrameLevel(l) self.level = l end
            function o:EnableMouse(m) self.mouse = m end function o:SetMouseClickEnabled(m) self.click = m end function o:SetMouseMotionEnabled(m) self.motion = m end
            function o:HookScript(...) self.hooked = true end function o:SetScript(...) self.scripted = true end function o:Show() self.shown = true end function o:Hide() self.shown = false end
            function o:CreateFontString(...) return parent:CreateFontString(...) end
            function o:CreateTexture(...) return parent:CreateTexture(...) end
            made = o; return o
        end
        return { RegisterEvent = function() end, SetScript = function() end }
    end
    local ob = Button(37); function ob:GetFrameLevel() return 5 end
    local obHooks = {}; function ob:HookScript(ev, fn) obHooks[ev] = fn end
    local nsO = {}
    PinnedVendor()("GaarBagsForever", nsO)
    slots[1] = { itemID = 10, hyperlink = "item:10", stackCount = 10 }
    nsO.Vendor.Update(ob, 0, 1)
    eq(made ~= nil, true, "overlay frame created")
    -- Regression (#273): hover goes through the BUTTON's own OnEnter, never the overlay; stack mode and the full backdrop follow.
    eq(type(obHooks.OnEnter), "function", "OnEnter hooked on the button"); eq(made.hooked, nil, "nothing hooked on the overlay"); eq(made.scripted, nil, "no scripts set on the overlay")
    eq(made.click, false, "overlay: clicks off"); eq(made.motion, false, "overlay: mouse motion off")
    obHooks.OnEnter()
    eq(nsO.Vendor.hovered, ob, "hover state is keyed by the button"); eq(ob.strip.full, true, "hover via OnEnter: full backdrop")
    eq(ob.all[1].fsize, 12, "hover via OnEnter: same automatic size"); eq(ob.all[1].shown, true, "hover via OnEnter: labels still shown")
    eq(nsO.Vendor.lastError, nil, "no error in the hover path")
    obHooks.OnLeave(); eq(nsO.Vendor.hovered, nil, "leave clears hover"); eq(ob.strip.full, true, "leave: whole-button backdrop")
    slots[1].stackCount = 1; eq(made.all, ob, "overlay covers the button"); eq(made.level, 7, "overlay 2 levels above the button")
    eq(made.mouse, false, "overlay takes no mouse"); eq(made.shown, true, "overlay shown with a label")
    nsO.Vendor.IsOn = function() return false end
    nsO.Vendor.Update(ob, 0, 1)
    eq(made.shown, false, "toggles off: overlay (labels and strip) hidden"); eq(ob.strip.shown, false, "toggles off: strip hidden")
    _G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
end

-- Hover: both labels show the stack value, leave restores per unit; count 1 changes nothing.
do
    local hooks = {}
    local hb = Button(60)
    function hb:HookScript(ev, fn) hooks[ev] = fn end
    slots[1] = { itemID = 10, hyperlink = "item:10", stackCount = 7 }
    local ns4 = {}
    PinnedVendor()("GaarBagsForever", ns4)
    local V4 = ns4.Vendor
    V4.Update(hb, 0, 1)
    eq(type(hooks.OnEnter), "function", "OnEnter hooked"); eq(type(hooks.OnLeave), "function", "OnLeave hooked")
    local per = hb.all[1].text
    eq(per, "13|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:1:0|t", "per unit before hover")
    hooks.OnEnter(); eq(hb.all[1].text, "94|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:1:0|t", "stack value on hover (big font) (13.5g x 7 = 94g)")
    slots[1].stackCount = 2; V4.Update(hb, 0, 1); eq(hb.all[1].text, "27|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:1:0|t", "item changed while hovered: new count")
    slots[1].stackCount = 1; V4.Update(hb, 0, 1); eq(hb.all[1].text, per, "count 1: unchanged")
    slots[1].stackCount = 7; V4.Update(hb, 0, 1)
    hooks.OnLeave(); eq(hb.all[1].text, per, "leave: per unit again")
    local hooks2 = 0; local b2 = Button(60); function b2:HookScript() hooks2 = hooks2 + 1 end
    V4.Update(b2, 0, 1); V4.Update(b2, 0, 1); eq(hooks2, 2, "hooked once (2 scripts, not 4)")
end

-- Defaults, coin format (letters / icons), the chosen maximum font size and the automatic fit, background toggle, layouts.
do
    local nsD = {}
    assert(loadfile("addons/GaarBagsForever/VendorPrice.lua"))("GaarBagsForever", nsD)
    nsD.Vendor.StackPrice = function() return false end   -- the pre-1.23 behaviour; the stack-price default is tested below
    local VD = nsD.Vendor
    eq(VD.BackgroundOn(), true, "background on by default"); eq(VD.CoinText(), true, "coin letters by default"); eq(VD.CountRowOn(), false, "count row off by default (Blizzard's count)")
    eq(VD.FONT_MIN, 8, "font min 8"); eq(VD.FONT_MAX, 16, "font max 16"); eq(VD.FONT_DEFAULT, 12, "font default 12"); eq(VD.GetFontSize(), 12, "default size 12")
    eq(VD.GetHoverFontSize, nil, "no separate hover font size")
    eq(VD.ClampSize(3), 8, "clamped up to 8"); eq(VD.ClampSize(99), 16, "clamped down to 16"); eq(VD.ClampSize("x"), 12, "junk -> default 12"); eq(VD.ClampSize(11.6), 12, "rounded")
    eq(VD.Format("5s", "s", 14), "5|cffc7c7cfs|r", "letters: number plain, the letter in the silver colour")
    eq(VD.Format("1g", "g", 14), "1|cffffd700g|r", "gold letter"); eq(VD.Format("69c", "c", 14), "69|cffeda55fc|r", "copper letter")
    VD.CoinText = function() return false end
    eq(VD.Format("5s", "s", 14), "5|TInterface\\MoneyFrame\\UI-SilverIcon:14:14:1:0|t", "icons: the icon follows the font size")
    eq(VD.Format("5s", "s", 9), "5|TInterface\\MoneyFrame\\UI-SilverIcon:9:9:1:0|t", "icon size 9")
    VD.CoinText = function() return true end
    -- the size: min(chosen, what fits), the stack string (longer than per unit) decides, in both modes
    _G.C_Container = { GetContainerItemInfo = function() return { itemID = 10, hyperlink = "item:10", stackCount = 10 } end }
    VD.CountRowOn = function() return true end
    local bb = Button(37)
    local hooks = {}; function bb:HookScript(ev, fn) hooks[ev] = fn end
    VD.Update(bb, 0, 1)
    local vl = bb.all[1]; local cl = bb.all[2]
    local function TW(sz, text) return #(tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) * sz * 0.9 end
    vl.wfn = TW; cl.wfn = TW; VD.ClearSizeCache(); VD.Finish(bb)
    eq(vl.fsize, 9, "size 9: the stack string '135g' (4 chars) needs it, '13g' alone would allow 10"); eq(vl.text, "13|cffffd700g|r", "per-unit string shown")
    hooks.OnEnter()
    eq(vl.fsize, 9, "hover: the SAME size, nothing jumps"); eq(vl.text, "135|cffffd700g|r", "hover: stack total (135040 x 10 = 135g)")
    hooks.OnLeave(); eq(vl.fsize, 9, "leave: same size"); eq(vl.text, "13|cffffd700g|r", "leave: per unit again")
    VD.GetFontSize = function() return 8 end; VD.ClearSizeCache(); VD.Finish(bb); eq(vl.fsize, 8, "the chosen size is the cap: 8 even though 9 fits")
    VD.GetFontSize = function() return 16 end; vl.wfn = nil; cl.wfn = nil; VD.ClearSizeCache(); VD.Finish(bb); eq(vl.fsize, 10, "chosen 16: capped by what fits (3 rows of 10 in 37px)")
    VD.GetFontSize = function() return 12 end
    -- a short button: three rows only fit at 8
    local sb = Button(30); sb.hgt = 30; VD.Update(sb, 0, 1); VD.Finish(sb); eq(sb.all[1].fsize, 8, "a 30px button: three rows only fit at 8")
    -- two-row layout (Blizzard's count): the vendor price in the MIDDLE row, nothing at the bottom-left, a bigger size fits
    VD.CountRowOn = function() return false end
    local tb = Button(37); VD.Update(tb, 0, 1); VD.Finish(tb)
    eq(tb.all[1].at[1], "LEFT", "count row off: vendor in the middle row"); eq(tb.all[1].at[3], 0, "count row off: vendor y 0")
    eq(tb.all[2], nil, "count row off: no count label made"); eq(tb.all[1].fsize, 12, "count row off: a short label next to Blizzard's count does not collide: the chosen 12 shows on 37px")
    -- a label as wide as the button collides with Blizzard's count: rows must fit between the top and the count's top (37 - 12 - 4 = 21 -> 2 rows of 10)
    tb.all[1].wfn = function(sz) return sz * 2.5 end; VD.ClearSizeCache(); VD.GetFontSize = function() return 16 end; VD.Finish(tb)
    eq(tb.all[1].fsize, 10, "count row off, label wide enough to meet the count: band above the count (10)")
    tb.all[1].wfn = nil; VD.ClearSizeCache(); VD.Finish(tb)
    eq(tb.all[1].fsize, 16, "count row off, no collision: 16 is reachable on 37px (2 rows of 16 + gap = 33)")
    VD.GetFontSize = function() return 14 end; VD.Finish(tb); eq(tb.all[1].fsize, 14, "changing the chosen size changes the drawn size (14)")
    VD.GetFontSize = function() return 12 end; VD.Finish(tb)
    -- the chosen colour survives Finish (SetFontObject resets it to white in the client)
    do
        local cb = Button(37); local col = { 0.2, 0.4, 0.6 }
        VD.GetColor = function() return col end
        VD.Update(cb, 0, 1); eq(cb.all[1].rgb[1], 0.2, "chosen colour kept after Finish (r)"); eq(cb.all[1].rgb[3], 0.6, "chosen colour kept after Finish (b)")
        col = { 0.9, 0.1, 0.1 }; VD.Update(cb, 0, 1); eq(cb.all[1].rgb[1], 0.9, "colour change shows on the next refresh")
        VD.GetColor = function() return VD.DEFAULT_COLOR end
    end
    VD.CountRowOn = function() return true end
    VD.Finish(tb); eq(tb.all[1].at[1], "BOTTOMLEFT", "count row on: vendor back at the bottom-left"); eq(tb.all[1].at[3], 2, "count row on: vendor y 2")
    -- the coin format change re-measures
    VD.CoinText = function() return false end; vl.wfn = nil; VD.Finish(bb); eq(vl.text, "13|TInterface\\MoneyFrame\\UI-GoldIcon:" .. vl.fsize .. ":" .. vl.fsize .. ":1:0|t", "icon mode: icons at the chosen size")
    VD.CoinText = function() return true end
    -- background off: no backdrop in either mode, labels stay
    VD.BackgroundOn = function() return false end
    VD.Finish(bb); eq(bb.strip.shown, false, "background off: no backdrop"); eq(vl.shown, true, "background off: label still shown")
    VD.BackgroundOn = function() return true end
    VD.Finish(bb); eq(bb.strip.shown, true, "background on again: backdrop back")
end

-- Stack price (1.23.0, default ON): the labels always show the stack total; hover only darkens the backdrop.
do
    local nsS = {}
    PinnedVendor()("GaarBagsForever", nsS)
    local VS = nsS.Vendor
    VS.CountRowOn = function() return false end
    eq(VS.StackPrice(), false, "pinned off for the old tests")
    local fresh = {}
    assert(loadfile("addons/GaarBagsForever/VendorPrice.lua"))("GaarBagsForever", fresh)
    eq(fresh.Vendor.StackPrice(), true, "stack price on by default")
    _G.C_Container = { GetContainerItemInfo = function(_, slot) return { itemID = 10, hyperlink = "item:10", stackCount = slot == 2 and 1 or 10 } end }
    local sb = Button(37); local hooks = {}; function sb:HookScript(ev, fn) hooks[ev] = fn end
    local one = Button(37)
    VS.StackPrice = function() return true end
    VS.Update(sb, 0, 1); VS.Update(one, 0, 2)
    local l = sb.all[1]
    eq(l.text, "135|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:1:0|t", "ON: stack total without hover (135040 x 10)")
    eq(sb.strip.alpha, 0.5, "ON: normal backdrop alpha")
    eq(one.all[1].text, "13|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:1:0|t", "ON: count 1 shows the per-unit value")
    hooks.OnEnter(); eq(l.text, "135|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:1:0|t", "ON: hover keeps the same value"); eq(sb.strip.alpha, 0.65, "ON: hover darkens the backdrop")
    hooks.OnLeave(); eq(sb.strip.alpha, 0.5, "ON: leave: normal alpha")
    -- size: ON measures only the stack string; per-unit '13g' (width 3 chars) must not be what decides
    VS.CoinText = function() return true end
    local TW = function(sz, text) return #(tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) * sz * 0.9 end
    l.wfn = TW; VS.ClearSizeCache(); VS.Update(sb, 0, 1)
    eq(l.fsize, 9, "ON: '135g' (4 chars) decides the size: 9 (33 px wide)")
    VS.StackPrice = function() return false end; VS.ClearSizeCache(); VS.Update(sb, 0, 1)
    eq(l.text, "13|cffffd700g|r", "OFF: per item again"); eq(l.fsize, 9, "OFF: the larger of per-unit/stack decides: same 9")
    hooks.OnEnter(); eq(l.text, "135|cffffd700g|r", "OFF: stack total on hover"); eq(l.fsize, 9, "OFF: same size on hover"); hooks.OnLeave()
    -- a count-1 item and ON: a wide per-unit '1234g' does not matter for a stack, but is measured for the count-1 item itself
    VS.StackPrice = function() return true end; VS.CoinText = function() return false end
end

if fails == 0 then print("bags_vendor_test: ok") else os.exit(1) end
