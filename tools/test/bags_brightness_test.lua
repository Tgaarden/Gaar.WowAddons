-- LuaJIT test: GaarBagsForever 1.26.0 - price brightness maths, overlay ignoring the parent's alpha, outline flags, stale path.
-- Run: luajit tools/test/bags_brightness_test.lua   (from the repo root)
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end
local function near(a, b, msg) if math.abs(a - b) > 1e-9 then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end

local flags = {}
_G.NumberFontNormalSmall = { GetFont = function() return "p" end }
_G.CreateFont = function() return { SetFont = function(self, _, size, fl) self.size = size; flags[size] = fl end } end
local withIgnore = true
local frames = {}
_G.CreateFrame = function(kind, _, parent)
    local f = { shown = true }
    function f:RegisterEvent() end function f:SetScript() end function f:EnableMouse() end function f:SetAllPoints() end
    function f:SetFrameLevel() end function f:GetFrameLevel() return 1 end function f:Show() self.shown = true end function f:Hide() self.shown = false end
    function f:CreateTexture() local t = {}; function t:SetColorTexture() end function t:SetAllPoints() end function t:Show() end function t:Hide() end return t end
    function f:CreateFontString()
        local s = {}
        function s:SetDrawLayer() end function s:SetPoint() end function s:ClearAllPoints() end function s:SetJustifyH() end function s:SetWordWrap() end
        function s:Hide() end function s:Show() end function s:SetText() end function s:SetWidth() end function s:SetFontObject() end
        function s:GetStringWidth() return 0 end
        function s:SetTextColor(r, g, b) self.rgb = { r, g, b } end
        frames.fs = frames.fs or {}; frames.fs[#frames.fs + 1] = s
        return s end
    if withIgnore then function f:SetIgnoreParentAlpha(v) self.ignoreAlpha = v end end
    frames[#frames + 1] = f
    return f
end

local ns = {}
assert(loadfile("addons/GaarBagsForever/VendorPrice.lua"))("GaarBagsForever", ns)
assert(loadfile("addons/GaarBagsForever/AuctionPrice.lua"))("GaarBagsForever", ns)
local V, A = ns.Vendor, ns.Auction

-- Brightness maths
local r, g, b = V.Tint(0.4, 0.8, 1, 1); near(r, 0.4, "100%: unchanged r"); near(g, 0.8, "100%: unchanged g"); near(b, 1, "100%: unchanged b")
r, g, b = V.Tint(0.4, 0.8, 1, 0.5); near(r, 0.2, "50%: r halved"); near(g, 0.4, "50%: g halved"); near(b, 0.5, "50%: b halved")
r, g, b = V.Tint(0.4, 0.8, 1, 1.5); near(r, 0.7, "150%: halfway to white (r)"); near(g, 0.9, "150%: g"); near(b, 1, "150%: white stays 1")
r, g, b = V.Tint(0, 0, 0, 1.5); near(r, 0.5, "150%: black -> 0.5")
r = V.Tint(2, 0, 0, 1.5); near(r, 1, "clamped to 1")
r = V.Tint(0.5, 0, 0, 0 / 0); near(r, 0.5, "NaN factor -> 100%")
eq(V.Brightness(), 1, "module default brightness 1")
V.Brightness = function() return 0.5 end
r = V.Tint(1, 1, 1); near(r, 0.5, "Tint uses the bound brightness")
V.Brightness = function() return 1 end

-- outline flags
V.PriceFont(11); V.PriceFont(12)
eq(flags[11], "OUTLINE", "size 11: OUTLINE"); eq(flags[12], "THICKOUTLINE", "size 12: THICKOUTLINE")

-- overlay ignores the parent's alpha (when the API exists)
local function Btn() local btn = { GetFrameLevel = function() return 1 end, GetWidth = function() return 37 end, GetHeight = function() return 37 end }; return btn end
local ov = V.Overlay(Btn()); eq(ov.ignoreAlpha, true, "overlay ignores parent alpha")
withIgnore = false
local ok = pcall(V.Overlay, Btn()); eq(ok, true, "no SetIgnoreParentAlpha: fine")
withIgnore = true

-- stale path: age nil / <= 3 days fresh, > 3 stale; colours go through the brightness too
_G.C_Container = { GetContainerItemInfo = function(_, slot) return { itemID = slot, hyperlink = "item:" .. slot } end }
local ages = { [1] = nil, [2] = 3, [3] = 4 }
_G.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 500 end,
    GetAuctionAgeByItemLink = function(_, link) return ages[tonumber(link:match("(%d+)$"))] end } } }
local function Rgb(slot) local btn = Btn(); A.Update(btn, 0, slot); return V.auctionFS[btn].rgb end
local fresh = Rgb(1); near(fresh[1], 1, "age nil: fresh (orange r)"); near(fresh[2], 0.6, "age nil: fresh g")
fresh = Rgb(2); near(fresh[2], 0.6, "age 3: still fresh")
local stale = Rgb(3); eq(stale[2] < 0.5 and stale[1] < 0.7, true, "age 4: stale (dimmed)")
local st = A.Stale(A.DEFAULT_COLOR); near(stale[2], st[2], "stale = Auction.Stale of the colour")
V.Brightness = function() return 1.5 end
local bright = Rgb(1); near(bright[1], 1, "150%: orange r stays 1"); near(bright[2], 0.8, "150%: g toward white"); near(bright[3], 0.6, "150%: b toward white")
V.Brightness = function() return 1 end

if fails == 0 then print("bags_brightness_test: ok") else os.exit(1) end
