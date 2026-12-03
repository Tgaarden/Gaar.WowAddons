-- LuaJIT test: GaarMerchantForever AuctionProfit.lua, the pure NetProfit(total, deposit, rate).
-- Run: luajit tools/test/merchant_ahprofit_test.lua   (from the repo root)
_G.CreateFrame = nil -- headless: the file stops after the pure part
dofile("addons/GaarMerchantForever/AuctionProfit.lua")
local N = _G.GaarMerchantForeverAuction.NetProfit
local fails = 0
local function eq(a, b, m) if a ~= b then fails = fails + 1; print("FAIL " .. m .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end

local cut, rec, prof, dep = N(1397, 120, 0.05)
eq(cut, 70, "5% cut"); eq(rec, 1327, "5% receive"); eq(prof, 1327, "profit = receive"); eq(dep, 120, "deposit")
cut, rec = N(1397, 120, 0.15)
eq(cut, 210, "15% cut"); eq(rec, 1187, "15% receive")
eq(N(0, 100, 0.05), nil, "total 0 hidden")
eq(N(nil, 100, 0.05), nil, "nil total hidden")
eq(N(-5, 0, 0.05), nil, "negative hidden")
cut, rec, prof, dep = N(100, nil, nil)
eq(cut, 5, "default rate 5%"); eq(dep, 0, "no deposit")
cut = N(10, 0, 0.05); eq(cut, 1, "0.5c rounds half up")
cut = N(9, 0, 0.05); eq(cut, 0, "0.45c rounds down")
-- vendor diff
local V = _G.GaarMerchantForeverAuction.VendorDiff
local vt, d = V(1645, 30, 4); eq(vt, 120, "vendor total 30x4"); eq(d, 1525, "profit 1645 vs 120 = +1525")
vt, d = V(100, 200, 1); eq(vt, 200, "vendor total"); eq(d, -100, "profit 100 vs 200 = -100")
eq(V(100, 0, 1), nil, "vendor 0 -> no comparison"); eq(V(100, nil, 1), nil, "vendor nil -> no comparison")
vt, d = V(120, 30, 4); eq(d, 0, "same")
vt = V(50, 7, nil); eq(vt, 7, "qty defaults to 1")
-- per item
local A = _G.GaarMerchantForeverAuction
eq(A.PerItem(1645, 4), 411, "per item 1645/4 -> 411"); eq(A.PerItem(1645, 1), nil, "qty 1 -> nil")
eq(A.PerItem(1645, nil), nil, "qty nil -> nil"); eq(A.PerItem(nil, 4), nil, "receive nil -> nil")
-- deposit risk
local pct, lvl = A.DepositRisk(240, 1645)
eq(string.format("%.1f", pct), "14.6", "risk 240/1645 = 14.6%"); eq(lvl, "mid", "14.6% orange")
eq(select(2, A.DepositRisk(50, 1000)), "low", "5% low"); eq(select(2, A.DepositRisk(100, 1000)), "mid", "10% orange")
eq(select(2, A.DepositRisk(250, 1000)), "mid", "25% still orange"); eq(select(2, A.DepositRisk(251, 1000)), "high", ">25% red")
eq(A.DepositRisk(0, 1645), nil, "deposit 0 -> nil"); eq(A.DepositRisk(240, 0), nil, "profit 0 -> nil"); eq(A.DepositRisk(nil, 100), nil, "nil -> nil")
if fails == 0 then print("merchant_ahprofit_test: all passed") else os.exit(1) end
