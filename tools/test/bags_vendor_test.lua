-- LuaJIT test: GaarBagsForever vendor price - the compact coin format and the per-button update.
-- Run: luajit tools/test/bags_vendor_test.lua   (from the repo root)
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end

local ns = {}
_G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
-- The layout tests pin the sizes to 9 (normal) and 12 (hover); the defaults (11 / 14) are tested separately.
local function PinnedVendor()
    local chunk = assert(loadfile("addons/GaarBagsForever/VendorPrice.lua"))
    return function(name, nsx) chunk(name, nsx); nsx.Vendor.GetFontSize = function() return 9 end; nsx.Vendor.GetHoverFontSize = function() return 12 end end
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
    function f:SetWidth() end function f:GetStringWidth() if self.wfn then return self.wfn(self.size or 9) end return self.w or 0 end function f:SetFontObject() end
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
V.Update(b1, 0, 1); eq(b1.fs.text, "13|TInterface\\MoneyFrame\\UI-GoldIcon:9:9:1:0|t", "priced item text with coin icon"); eq(b1.fs.rgb[1], 1, "default colour white"); eq(b1.strip.shown, true, "strip shown with a label"); eq(b1.fs.shown, true, "priced item shown")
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
do -- both labels wanted: separate rows on the left, one left-half backdrop, widened for a wide label
    slots[1] = { itemID = 10, hyperlink = "item:10" }
    V.Update(nb, 0, 1); nb.fs.w = 18
    V.auctionFS[nb] = ab
    V.Finish(nb)
    eq(nb.fs.shown, true, "vendor shown"); eq(ab.shown, true, "auction shown"); eq(nb.strip.shown, true, "backdrop on")
    eq(nb.fs.at[1], "BOTTOMLEFT", "vendor bottom-left"); eq(nb.fs.at[2], 2, "vendor inset x"); eq(nb.fs.at[3], 2, "vendor inset y")
    eq(nb.strip.pts.TOPLEFT and nb.strip.pts.BOTTOMLEFT, true, "backdrop from the top-left to the bottom-left")
    eq(nb.strip.w, 23, "label 18 wide: backdrop widened to 18 + 2 inset + 3")
    nb.fs.w = 10; ab.w = 10; V.Finish(nb); eq(nb.strip.w, 18.5, "narrow labels: exactly the left half of a 37px button")
    ab.wanted = false; V.Finish(nb); eq(nb.strip.shown, true, "one label: backdrop stays"); eq(nb.strip.w, 18.5, "one label: same half")
    nb.fs.wanted = true; V.Finish(nb)
    eq(nb.fs.shown, true, "vendor alone shows")
    nb.fs.wanted = false; V.Finish(nb); eq(nb.strip.shown, false, "both empty: backdrop hidden")
end

-- Hover (stack mode): full backdrop, big font stepping down 12/11/10 to fit, restore on leave.
do
    local hooks = {}
    local hb = Button(37)
    function hb:HookScript(ev, fn) hooks[ev] = fn end
    slots[1] = { itemID = 10, hyperlink = "item:10", stackCount = 10 }
    local nsH = {}
    PinnedVendor()("GaarBagsForever", nsH)
    assert(loadfile("addons/GaarBagsForever/AuctionPrice.lua"))("GaarBagsForever", nsH)
    local VH = nsH.Vendor
    _G.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 100 end } } }
    local function W(sz) return sz * 1.5 end            -- label width at a font size
    VH.Update(hb, 0, 1); nsH.Auction.Update(hb, 0, 1)
    local vfs = hb.all[1]; vfs.wfn = W; VH.auctionFS[hb].wfn = W; VH.Finish(hb)
    local afs = VH.auctionFS[hb]
    eq(afs.at[1], "TOPLEFT", "auction top-left"); eq(afs.at[3], -2, "auction y -2"); eq(vfs.at[1], "BOTTOMLEFT", "vendor bottom-left")
    eq(hb.strip.w, 18.5, "normal: left-half backdrop"); eq(vfs.size, 9, "normal: 9px labels"); eq(hb.strip.alpha, 0.6, "backdrop alpha 0.6")
    hooks.OnEnter()
    eq(hb.strip.full, true, "hover: backdrop fills the whole button (SetAllPoints)"); eq(hb.strip.alpha, 0.65, "hover: alpha 0.65")
    eq(vfs.size, 12, "hover: 12px labels"); eq(afs.size, 12, "hover: auction 12px")
    afs.wfn = function(sz) return sz * 4 end; vfs.wfn = function(sz) return sz * 4 end   -- 48 at 12 > 33
    VH.Finish(hb); eq(vfs.size, 9, "too wide: steps down to the normal size (9)")
    vfs.wfn = W; afs.wfn = W
    hooks.OnLeave()
    eq(hb.strip.full, false, "leave: half backdrop again"); eq(hb.strip.w, 18.5, "leave: half width"); eq(vfs.size, 9, "leave: 9px labels again")
    slots[1].stackCount = 1; hooks.OnEnter(); eq(vfs.size, 9, "count 1: hover changes nothing"); hooks.OnLeave()
    _G.Auctionator = nil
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
    eq(ob.all[1].size, 12, "hover via OnEnter: big labels"); eq(ob.all[1].shown, true, "hover via OnEnter: labels still shown")
    eq(nsO.Vendor.lastError, nil, "no error in the hover path")
    obHooks.OnLeave(); eq(nsO.Vendor.hovered, nil, "leave clears hover"); eq(ob.strip.w, 18.5, "leave: half backdrop")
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
    local per = hb.fs.text
    eq(per, "13|TInterface\\MoneyFrame\\UI-GoldIcon:9:9:1:0|t", "per unit before hover")
    hooks.OnEnter(); eq(hb.fs.text, "94|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:1:0|t", "stack value on hover (big font) (13.5g x 7 = 94g)")
    slots[1].stackCount = 2; V4.Update(hb, 0, 1); eq(hb.fs.text, "27|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:1:0|t", "item changed while hovered: new count")
    slots[1].stackCount = 1; V4.Update(hb, 0, 1); eq(hb.fs.text, per, "count 1: unchanged")
    slots[1].stackCount = 7; V4.Update(hb, 0, 1)
    hooks.OnLeave(); eq(hb.fs.text, per, "leave: per unit again")
    local hooks2 = 0; local b2 = Button(60); function b2:HookScript() hooks2 = hooks2 + 1 end
    V4.Update(b2, 0, 1); V4.Update(b2, 0, 1); eq(hooks2, 2, "hooked once (2 scripts, not 4)")
end

-- Defaults, clamping, step-down, background toggle, hover full cover (unpinned module = real defaults).
do
    local nsD = {}
    assert(loadfile("addons/GaarBagsForever/VendorPrice.lua"))("GaarBagsForever", nsD)
    local VD = nsD.Vendor
    eq(VD.GetFontSize(), 11, "default font size 11"); eq(VD.GetHoverFontSize(), 14, "default hover font size 14")
    eq(VD.BackgroundOn(), true, "background on by default")
    eq(VD.ClampSize(3, 8, 16, 11), 8, "clamped up to 8"); eq(VD.ClampSize(99, 8, 16, 11), 16, "clamped down to 16"); eq(VD.ClampSize("x", 8, 16, 11), 11, "junk -> default")
    eq(VD.ClampSize(12.4, 8, 16, 11), 12, "rounded")
    local steps = VD.SizeSteps(false); eq(steps[1], 11, "normal steps start at the font size"); eq(steps[#steps], 8, "normal steps end at 8")
    local hs = VD.SizeSteps(true); eq(hs[1], 14, "hover steps start at the hover size"); eq(hs[#hs], 11, "hover steps end at the normal size")
    VD.GetFontSize = function() return 16 end; VD.GetHoverFontSize = function() return 10 end
    local h2 = VD.SizeSteps(true); eq(#h2, 1, "hover size not bigger than normal: just that size"); eq(h2[1], 10, "hover only 10")
    VD.GetFontSize = function() return 11 end; VD.GetHoverFontSize = function() return 14 end
    -- format: the coin icon follows the font size
    eq(VD.Format("5s", "s", 14), "5|TInterface\\MoneyFrame\\UI-SilverIcon:14:14:1:0|t", "icon size follows the font")
    -- a label too wide at the chosen size steps down until it fits (min 8)
    local bb = Button(37); local fsx = nil
    _G.C_Container = { GetContainerItemInfo = function() return { itemID = 10, hyperlink = "item:10" } end }
    VD.Update(bb, 0, 1)
    bb.fs.wfn = function(sz) return sz * 4 end        -- 44 at 11, 32 at 8; fits (<= 33) from 8 only
    VD.Finish(bb); eq(bb.fs.size, 8, "too wide: stepped down to 8 (min)")
    bb.fs.wfn = function(sz) return sz * 3 end        -- 33 at 11 fits
    VD.Finish(bb); eq(bb.fs.size, 11, "fits at the chosen size: no step down")
    -- background off: no backdrop in either mode, labels stay
    VD.BackgroundOn = function() return false end
    VD.Finish(bb); eq(bb.strip.shown, false, "background off: no backdrop"); eq(bb.fs.shown, true, "background off: label still shown")
    VD.BackgroundOn = function() return true end
    VD.Finish(bb); eq(bb.strip.shown, true, "background on again: backdrop back")
end

if fails == 0 then print("bags_vendor_test: ok") else os.exit(1) end
