-- LuaJIT test: AuctionProfit frame is shown, parented to the sell frame, above it, after an update with total > 0.
-- Run: luajit tools/test/merchant_ahframe_test.lua   (from the repo root)
local function Frame(name, parent, level)
    local f = { name = name, parent = parent, level = level or 1, shown = true, scripts = {}, alpha = 1, strata = "HIGH" }
    function f:IsShown() return self.shown end
    function f:IsVisible() return self.shown end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    function f:GetParent() return self.parent end
    function f:SetParent(p) self.parent = p end
    function f:GetName() return self.name end
    function f:GetFrameLevel() return self.level end
    function f:SetFrameLevel(l) self.level = l end
    function f:GetFrameStrata() return self.strata end
    function f:SetFrameStrata(s) self.strata = s end
    function f:SetSize() end function f:SetWidth() end function f:ClearAllPoints() end function f:SetPoint() end
    function f:SetAlpha(a) self.alpha = a end function f:GetAlpha() return self.alpha end
    function f:GetWidth() return 1 end function f:GetHeight() return 1 end
    function f:GetTop() return 1 end function f:GetBottom() return 1 end function f:GetLeft() return 1 end
    function f:SetScript(k, fn) self.scripts[k] = fn end
    function f:RegisterEvent() end
    function f:CreateFontString()
        local t = { text = "" }
        function t:SetWidth() end function t:SetJustifyH() end function t:SetPoint() end
        function t:SetText(x) self.text = x end function t:GetText() return self.text end
        function t:Show() end function t:Hide() end
        return t
    end
    return f
end
local ah = Frame("AuctionHouseFrame", nil, 5)
local sf = Frame("CommoditiesSellFrame", ah, 10)
sf.PostButton = Frame("PostButton", sf, 12)
sf.GetTotalPrice = function() return 1732 end
sf.GetDepositAmount = function() return 240 end
sf.GetQuantity = function() return 4 end
ah.CommoditiesSellFrame = sf
_G.AuctionHouseFrame = ah
_G.GaarMerchantForeverDB = { enabled = true, ahProfit = true }
_G.CreateFrame = function(_, name, parent) return Frame(name, parent, parent and parent:GetFrameLevel() + 1 or 1) end
local evf
local orig = _G.CreateFrame
_G.CreateFrame = function(...) local f = orig(...); evf = evf or f; return f end

dofile("addons/GaarMerchantForever/AuctionProfit.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1; print("FAIL: " .. m) end end
-- the always-shown driver (not the panel) must run the refresh
check(evf and evf.scripts.OnUpdate, "driver frame has OnUpdate")
evf.scripts.OnUpdate(evf, 0.5)
local out = {}
_G.GaarMerchantForeverAuction.Debug(function(s) out[#out + 1] = s end)
local text = table.concat(out, "\n")
check(text:find("our frame: parent=CommoditiesSellFrame shown=true visible=true", 1, true), "frame shown, parented to sell frame:\n" .. text)
local panel
for _, line in ipairs(out) do local lv = line:match("level=(%d+) %(sell frame (%d+), PostButton (%d+)%)")
    if lv then local a, b, c = line:match("level=(%d+) %(sell frame (%d+), PostButton (%d+)%)"); panel = { tonumber(a), tonumber(b), tonumber(c) } end end
check(panel and panel[1] > panel[2] and panel[1] > panel[3], "level above sell frame and PostButton")
check(text:find("profit line=", 1, true) and not text:find("profit line=nil", 1, true), "profit text set")
if fails == 0 then print("merchant_ahframe_test: all passed") else os.exit(1) end
