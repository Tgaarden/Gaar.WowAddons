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
if fails == 0 then print("merchant_ahprofit_test: all passed") else os.exit(1) end
