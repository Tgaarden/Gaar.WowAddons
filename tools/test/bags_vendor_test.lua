-- LuaJIT test: GaarBagsForever vendor price - the compact coin format and the per-button update.
-- Run: luajit tools/test/bags_vendor_test.lua   (from the repo root)
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end

local ns = {}
_G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
local chunk = assert(loadfile("addons/GaarBagsForever/VendorPrice.lua"))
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
        function t:SetColorTexture(_, _, _, a) self.alpha = a end function t:SetPoint() self.full = false end function t:SetHeight(h) self.h = h end
        function t:ClearAllPoints() end function t:SetAllPoints(o) self.full = true; self.allOf = o end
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

-- Colours: sanitize and defaults; the fit rule (two rows when side by side does not fit).
local d = { 1, 1, 1 }
eq(V.SanitizeColor(nil, d)[1], 1, "nil -> default"); eq(V.SanitizeColor({ 2, 0, 0 }, { 0.4, 0.8, 1 })[1], 0.4, "out of range -> default")
eq(V.SanitizeColor({ 0.1, 0.2, 0.3 }, d)[3], 0.3, "valid kept"); eq(V.SanitizeColor("x", d)[2], 1, "junk -> default")
eq(V.Fits(15, 15, 37), true, "3+3 chars fit 37px"); eq(V.Fits(18, 18, 37), false, "wider labels do not fit")
local nb = Button(37); local vfs = FS(); vfs.w, vfs.wanted = 18, true
local ab = FS(); ab.w, ab.wanted = 18, true
nb.fs = nil
V.auctionFS[nb] = ab
do -- both wanted, too wide: two rows, nothing hidden
    slots[1] = { itemID = 10, hyperlink = "item:10" }
    V.Update(nb, 0, 1); nb.fs.w = 18
    V.auctionFS[nb] = ab
    V.Finish(nb)
    eq(nb.fs.shown, true, "vendor still shown when both do not fit"); eq(ab.shown, true, "auction shown"); eq(nb.strip.shown, true, "strip on")
    eq(nb.fs.at[1], "TOPLEFT", "vendor top-left"); eq(nb.fs.at[3], -14, "vendor on row 2"); eq(nb.strip.h, 26, "strip covers two rows")
    nb.fs.w = 15; ab.w = 15; V.Finish(nb)
    eq(nb.fs.at[3], -2, "fits again: back on row 1"); eq(nb.strip.h, 13, "single-height strip again"); eq(nb.fs.shown and ab.shown, true, "both shown on one row")
    nb.fs.w = 18; ab.w = 18; V.Finish(nb); eq(nb.fs.at[3], -14, "too wide again: row 2")
    ab.wanted = false; V.Finish(nb); eq(nb.fs.at[3], -2, "auction gone: vendor on row 1"); eq(nb.strip.h, 13, "single strip with one label")
    nb.fs.wanted = true; V.Finish(nb)
    eq(nb.fs.shown, true, "vendor alone shows")
    nb.fs.wanted = false; V.Finish(nb); eq(nb.strip.shown, false, "both empty: strip hidden")
end

-- Hover (stack mode): full backdrop, big font stepping down 12/11/10 to fit, restore on leave.
do
    local hooks = {}
    local hb = Button(37)
    function hb:HookScript(ev, fn) hooks[ev] = fn end
    slots[1] = { itemID = 10, hyperlink = "item:10", stackCount = 10 }
    local nsH = {}
    assert(loadfile("addons/GaarBagsForever/VendorPrice.lua"))("GaarBagsForever", nsH)
    assert(loadfile("addons/GaarBagsForever/AuctionPrice.lua"))("GaarBagsForever", nsH)
    local VH = nsH.Vendor
    _G.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 100 end } } }
    local function W(sz) return sz * 1.5 end            -- label width at a font size
    VH.Update(hb, 0, 1); nsH.Auction.Update(hb, 0, 1)
    local vfs = hb.all[1]; vfs.wfn = W; VH.auctionFS[hb].wfn = W; VH.Finish(hb)
    eq(hb.strip.h, 13, "normal: top strip 13px"); eq(vfs.size, 9, "normal: 9px labels"); eq(hb.strip.alpha, 0.6, "normal strip alpha")
    hooks.OnEnter()
    eq(hb.strip.full, true, "hover: backdrop covers the whole button (SetAllPoints)"); eq(hb.strip.alpha, 0.65, "hover backdrop alpha")
    eq(vfs.size, 12, "hover: 12px labels"); eq(VH.auctionFS[hb].size, 12, "hover: auction 12px")
    eq(vfs.at[3], -2 - 15, "hover: two rows at 12px (stack widths do not fit side by side), row height 15")
    VH.auctionFS[hb].wfn = function(sz) return sz * 4 end; vfs.wfn = function(sz) return sz * 4 end   -- 48 at 12 > 33
    VH.Finish(hb); eq(vfs.size, 10, "too wide even on two rows: steps down to 10")
    vfs.wfn = W; VH.auctionFS[hb].wfn = W
    hooks.OnLeave()
    eq(hb.strip.full, false, "leave: top strip again"); eq(hb.strip.h, 13, "leave: 13px strip again"); eq(vfs.size, 9, "leave: 9px labels again"); eq(hb.strip.alpha, 0.6, "leave: strip alpha restored")
    eq(vfs.at[3], -2, "leave: back on one row")
    slots[1].stackCount = 1; hooks.OnEnter(); eq(hb.strip.h, 13, "count 1: hover changes nothing"); hooks.OnLeave()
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
    assert(loadfile("addons/GaarBagsForever/VendorPrice.lua"))("GaarBagsForever", nsO)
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
    obHooks.OnLeave(); eq(nsO.Vendor.hovered, nil, "leave clears hover"); eq(ob.strip.full, false, "leave: top strip")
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
    assert(loadfile("addons/GaarBagsForever/VendorPrice.lua"))("GaarBagsForever", ns4)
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

if fails == 0 then print("bags_vendor_test: ok") else os.exit(1) end
