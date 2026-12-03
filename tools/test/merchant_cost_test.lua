-- LuaJIT test: GaarMerchantForever cost basis (CostBasis.lua) + AH sell panel cost rows.
-- Run: luajit tools/test/merchant_cost_test.lua   (from the repo root)
local fails = 0
local function check(c, m) if not c then fails = fails + 1; print("FAIL: " .. m) end end

-- pure part first (no CreateFrame yet)
dofile("addons/GaarMerchantForever/CostBasis.lua")
local Cost = _G.GaarMerchantForeverCost
local e = Cost.Merge(nil, 100, 5, 1, "A-R")
check(e.paid == 100 and e.n == 5, "first purchase")
e = Cost.Merge(e, 200, 5, 2, "B-R")
check(e.paid == 150 and e.n == 10 and e.by == "B-R", "average of two: " .. e.paid)
e = Cost.Merge({ paid = 100, n = 200 }, 300, 100, 3, "x")
check(e.n == 200 and e.paid == 200, "cap 200 fades old: " .. e.paid .. " n=" .. e.n)
check(Cost.Merge(nil, 0, 1, 1, "x") == nil, "price 0 not recorded")
check(Cost.Text(2000) == "20s" and Cost.Text(10203) == "1g 2s 3c" and Cost.Text(0) == "0c", "text")
local total, diff = Cost.Compare({ paid = 500 }, 4, 1645)
check(total == 2000 and diff == -355, "compare " .. tostring(total) .. "/" .. tostring(diff))

-- frames / engine stubs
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
    function f:SetSize() end function f:SetHeight(h) self.h = h end function f:SetWidth(w) self.w = w end
    function f:ClearAllPoints() end function f:SetPoint(...) self.point = { ... } end
    function f:SetAlpha(a) self.alpha = a end function f:GetAlpha() return self.alpha end
    function f:GetWidth() return self.fw or 1 end function f:GetHeight() return 1 end
    function f:GetTop() return 1 end function f:GetBottom() return self.bottom or 1 end function f:GetLeft() return 1 end
    function f:SetScript(k, fn) self.scripts[k] = fn end
    function f:RegisterEvent() end
    function f:CreateFontString()
        local t = { text = "" }
        function t:SetWidth(w) self.w = w end function t:ClearAllPoints() end function t:SetJustifyH() end
        function t:SetWordWrap() end function t:SetNonSpaceWrap() end function t:SetMaxLines() end
        function t:GetUnboundedStringWidth() return #(self.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) * 5 end
        function t:SetPoint(...) self.point = { ... } end
        function t:SetText(x) self.text = x end function t:GetText() return self.text end
        function t:Show() self.shown = true end function t:Hide() self.shown = false end
        return t
    end
    return f
end
local hooks = {}
_G.hooksecurefunc = function(obj, name, fn)
    if type(obj) == "string" then hooks[obj] = name; return end
    local o = obj[name]; obj[name] = function(...) if o then o(...) end fn(...) end
end
local evframes = {}
_G.CreateFrame = function(_, name, parent)
    local f = Frame(name, parent, parent and parent:GetFrameLevel() + 1 or 1)
    evframes[#evframes + 1] = f
    return f
end
local clock, money = 100, 100000
_G.GetTime = function() return clock end
local counts = {}
_G.GetItemCount = function(id) return counts[id] or 0 end
_G.GetMoney = function() return money end
_G.UnitName = function() return "Thomas" end
_G.GetRealmName = function() return "Realm" end
_G.BuyMerchantItem = function() end
_G.C_Timer = { After = function() end }
local OFFER = { price = 500, stack = 1, ext = false, link = "|cffffffff|Hitem:1234::::::::|h[X]|h|r" }
_G.GetMerchantItemInfo = function() return "X", "t", OFFER.price, OFFER.stack, -1, true, OFFER.ext end
_G.GetMerchantItemLink = function() return OFFER.link end
_G.GaarMerchantForeverDB = { enabled = true, ahProfit = true, ahCost = true }
_G.GaarMerchantForeverCostDB = nil

dofile("addons/GaarMerchantForever/CostBasis.lua") -- reloaded with the engine stubs
Cost = _G.GaarMerchantForeverCost
Cost.OnEvent("ADDON_LOADED", "GaarMerchantForever")
check(type(hooks.BuyMerchantItem) == "function", "BuyMerchantItem hooked")
check(type(_G.GaarMerchantForeverCostDB.costs) == "table", "account-wide table bound")

-- purchase: not recorded until the bags show it
hooks.BuyMerchantItem(1, 4)
check(Cost.Get(1234) == nil and #Cost.Pending() == 1, "pending, not recorded yet")
counts[1234] = 4; clock = 101
Cost.OnEvent("BAG_UPDATE_DELAYED")
local c = Cost.Get(1234)
check(c and c.paid == 500 and c.n == 4 and c.by == "Thomas-Realm", "recorded 500 x4 by Thomas-Realm")
check(#Cost.Pending() == 0, "pending cleared")

-- stack of 20 at 1000: per item 50
OFFER.price, OFFER.stack, OFFER.link = 1000, 20, "|Hitem:77::|h[Y]|h"
hooks.BuyMerchantItem(2, 20)
counts[77] = 20; Cost.OnEvent("BAG_UPDATE_DELAYED")
check(Cost.Get(77) and Cost.Get(77).paid == 50, "per item = price / stack")
-- extended cost skipped
OFFER.ext = true; OFFER.price = 900
hooks.BuyMerchantItem(3, 1)
check(#Cost.Pending() == 0, "extended cost skipped")
OFFER.ext = false; OFFER.price = 0
hooks.BuyMerchantItem(3, 1)
check(#Cost.Pending() == 0, "price 0 skipped")
-- failed purchase (bag full): expires, never recorded
OFFER.price, OFFER.stack, OFFER.link = 300, 1, "|Hitem:88::|h[Z]|h"
clock = 200
hooks.BuyMerchantItem(4, 1)
clock = 210; Cost.OnEvent("BAG_UPDATE_DELAYED")
check(Cost.Get(88) == nil and #Cost.Pending() == 0, "unconfirmed purchase dropped")
-- running average across a second purchase of 1234
OFFER.price, OFFER.stack, OFFER.link = 1000, 1, "|Hitem:1234::|h[X]|h"
clock = 300
hooks.BuyMerchantItem(1, 4)
counts[1234] = 8; Cost.OnEvent("BAG_UPDATE_DELAYED")
check(Cost.Get(1234).paid == 750 and Cost.Get(1234).n == 8, "running average 750: " .. tostring(Cost.Get(1234).paid))
-- list / forget / reset
check(#Cost.List(20) == 2, "list has 2")
check(Cost.Forget(77) and not Cost.Get(77), "forget")
Cost.Slash("reset", function() end)
check(#Cost.List(20) == 0, "reset")

-- AH panel
local ah = Frame("AuctionHouseFrame", nil, 5)
local sf = Frame("CommoditiesSellFrame", ah, 10)
sf.fw = 320
sf.PostButton = Frame("PostButton", sf, 12)
sf.PostButton.bottom = 200; sf.bottom = 100
local QTY, TOTAL = 4, 1732
sf.GetTotalPrice = function() return TOTAL end
sf.GetDepositAmount = function() return 240 end
sf.GetQuantity = function() return QTY end
sf.SetItem = function() end
sf.ItemDisplay = Frame("ItemDisplay", sf, 11)
_G.C_Item = { GetItemInfo = function() return "x", "l", 1, 1, 1, "t", "s", 1, "", 0, 30 end,
    GetItemID = function() return 1234 end, GetItemLink = function() return "|Hitem:1234::|h[X]|h" end,
    DoesItemExist = function() return true end }
ah.CommoditiesSellFrame = sf
_G.AuctionHouseFrame = ah
evframes = {}
dofile("addons/GaarMerchantForever/AuctionProfit.lua")
local drv
for _, f in ipairs(evframes) do if f.scripts.OnUpdate then drv = f end end
local A = _G.GaarMerchantForeverAuction
sf.SetItem(sf, { loc = true })
local function refresh() drv.scripts.OnUpdate(drv, 0.5); return A.PanelRows() end

-- no cost recorded: no cost rows, grey deposit note
local R, NOTE = refresh()
local function labels() local t = {} for i = 1, 10 do if R[i].l.shown ~= false and R[i].l.text ~= "" then t[#t + 1] = R[i].l.text end end return table.concat(t, "|") end
check(not labels():find("Bought for", 1, true) and not labels():find("vs cost", 1, true), "no cost rows without a cost: " .. labels())
check(NOTE.text:find("Deposit is lost", 1, true), "deposit note without cost")

-- cheap: paid 100 each x4 = 400, profit 1645 -> +1245, no warning
Cost.Record(1234, 100, 4)
R, NOTE = refresh()
check(labels():find("Bought for:", 1, true) and labels():find("vs cost:", 1, true), "cost rows appear: " .. labels())
local vs
for i = 1, 10 do if R[i].l.text == "vs cost:" then vs = R[i].v.text end end
check(vs and vs:find("+", 1, true) and not vs:find("ff6060", 1, true), "vs cost positive green: " .. tostring(vs))
check(NOTE.text:find("Deposit is lost", 1, true), "no warning when profitable")
check(R[5].l.text:find("ff6060", 1, true) == nil, "real profit not red when profitable")

-- expensive: paid 500 each x4 = 2000 > 1645 -> negative, warning
Cost.Forget(1234); Cost.Record(1234, 500, 4)
R, NOTE = refresh()
for i = 1, 10 do if R[i].l.text == "vs cost:" then vs = R[i].v.text end end
check(vs and vs:find("ff6060", 1, true) and vs:find("-", 1, true), "vs cost negative red: " .. tostring(vs))
check(NOTE.text:find("Selling below what you paid!", 1, true), "warning note: " .. NOTE.text)
check(R[5].l.text:find("ff6060", 1, true) and R[5].v.text:find("ff6060", 1, true), "real profit tinted red")
check(NOTE.shown ~= false, "note shown")
-- option off hides the rows again
_G.GaarMerchantForeverDB.ahCost = false
R, NOTE = refresh()
check(not labels():find("vs cost", 1, true) and NOTE.text:find("Deposit is lost", 1, true), "ahCost off: no cost rows, no warning")

-- Break-even (since 1.9.0): pure solver vs brute force with the panel's own rounding
local function brute(paid, qty, rate)
    local need = math.floor(paid * qty + 0.5)
    for p = 1, 10000000 do
        local _, receive = A.NetProfit(p * qty, 0, rate)
        if receive >= need then return p end
    end
end
check(A.BreakEven(38, 1, 0.05) == 40, "paid 38c @5% -> 40c: " .. tostring(A.BreakEven(38, 1, 0.05)))
local _, r40 = A.NetProfit(40, 0, 0.05); local _, r39 = A.NetProfit(39, 0, 0.05)
check(r40 == 38 and r39 == 37, "40c nets 38, 39c nets 37")
check(A.BreakEven(2000, 1, 0.05) == brute(2000, 1, 0.05), "paid 20s @5% matches brute force: " .. tostring(A.BreakEven(2000, 1, 0.05)))
check(A.BreakEven(2000, 1, 0.05) == 2105, "paid 20s @5% = 2105c (2106 would be one too high)")
check(A.BreakEven(100, 1, 0.15) == brute(100, 1, 0.15) and A.BreakEven(100, 1, 0.15) == 118, "15% rate: " .. tostring(A.BreakEven(100, 1, 0.15)))
for _, rate in ipairs({ 0.05, 0.15 }) do
    for _, qty in ipairs({ 1, 2, 3, 5, 10, 20, 200 }) do
        for _, paid in ipairs({ 1, 7, 38, 50, 123, 2000, 33.5 }) do
            local got, want = A.BreakEven(paid, qty, rate), brute(paid, qty, rate)
            check(got == want, "break-even paid " .. paid .. " qty " .. qty .. " rate " .. rate .. ": " .. tostring(got) .. " vs " .. tostring(want))
            local _, rc = A.NetProfit(got * qty, 0, rate)
            check(rc >= math.floor(paid * qty + 0.5), "total check at p=" .. got .. " qty " .. qty)
        end
    end
end
check(A.BreakEven(0, 1, 0.05) == nil and A.BreakEven(nil, 1, 0.05) == nil, "no paid price -> nil")

-- panel row: only with a cost; red below break-even, green at/above
_G.GaarMerchantForeverDB.ahCost = true
Cost.Forget(1234)
QTY, TOTAL = 1, 38
R, NOTE = refresh()
check(not labels():find("Break-even", 1, true), "no break-even row without a cost: " .. labels())
Cost.Record(1234, 38, 1)
local function be() local row; for i = 1, 12 do if R[i] and R[i].l.text == "Break-even:" then row = i end end return row end
R, NOTE = refresh()
local bi = be()
check(bi and R[bi].v.text:find("40c", 1, true), "break-even row shows 40c: " .. tostring(bi and R[bi].v.text))
check(bi and R[bi].v.text:find("ff6060", 1, true), "red at 38c < 40c")
local vi; for i = 1, 12 do if R[i] and R[i].l.text == "vs cost:" then vi = i end end
check(vi and bi and bi == vi + 1, "break-even directly after vs cost")
TOTAL = 42
R, NOTE = refresh(); bi = be()
check(bi and R[bi].v.text:find("60ff60", 1, true) and not R[bi].v.text:find("ff6060", 1, true), "green at 42c")
TOTAL = 40
R, NOTE = refresh(); bi = be()
check(bi and R[bi].v.text:find("60ff60", 1, true), "green exactly at break-even")
_G.GaarMerchantForeverDB.ahCost = false
R, NOTE = refresh()
check(not labels():find("Break-even", 1, true), "ahCost off: no break-even row")

-- all options on, qty 4, deposit 240, recorded cost and vendor price: 11 rows, Deposit risk is the last one shown
_G.GaarMerchantForeverDB.ahCost, _G.GaarMerchantForeverDB.ahVendor = true, true
_G.GaarMerchantForeverDB.ahPerItem, _G.GaarMerchantForeverDB.ahRisk = true, true
Cost.Forget(1234); Cost.Record(1234, 100, 4)
QTY, TOTAL = 4, 1732
R, NOTE = refresh()
local shown = 0
for i = 1, 12 do if R[i] and R[i].l.shown ~= false and R[i].l.text ~= "" then shown = shown + 1 end end
check(shown == 11 and R[11].l.text == "Deposit risk:" and R[11].l.shown ~= false, "all options on shows 11 rows ending in Deposit risk: " .. tostring(shown))
check(R[12].l.text == "" or R[12].l.shown == false, "no 12th row shown")

if fails == 0 then print("merchant_cost_test: all passed") else os.exit(1) end
