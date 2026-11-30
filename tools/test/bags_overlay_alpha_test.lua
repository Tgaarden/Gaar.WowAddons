-- LuaJIT test: GaarBagsForever overlay ignores the parent's alpha, OUTLINE at small sizes (kept from 1.26.0).
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end
local flags = {}
_G.NumberFontNormalSmall = { GetFont = function() return "p" end }
_G.CreateFont = function() return { SetFont = function(self, _, size, fl) flags[size] = fl end } end
local withIgnore = true
_G.CreateFrame = function()
    local f = {}
    function f:RegisterEvent() end function f:SetScript() end function f:EnableMouse() end function f:SetAllPoints() end
    function f:SetFrameLevel() end function f:GetFrameLevel() return 1 end
    function f:CreateTexture() return {} end function f:CreateFontString() return {} end
    if withIgnore then function f:SetIgnoreParentAlpha(v) self.ignoreAlpha = v end end
    return f
end
local ns = {}
assert(loadfile("addons/GaarBagsForever/VendorPrice.lua"))("GaarBagsForever", ns)
local V = ns.Vendor
V.PriceFont(11); V.PriceFont(12)
eq(flags[11], "OUTLINE", "size 11: OUTLINE"); eq(flags[12], "THICKOUTLINE", "size 12: THICKOUTLINE")
local function Btn() return { GetFrameLevel = function() return 1 end } end
eq(V.Overlay(Btn()).ignoreAlpha, true, "overlay ignores parent alpha")
withIgnore = false
eq((pcall(V.Overlay, Btn())), true, "no SetIgnoreParentAlpha: fine")
if fails == 0 then print("bags_overlay_alpha_test: ok") else os.exit(1) end
