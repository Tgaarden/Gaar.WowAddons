-- LuaJIT test: GaarMerchantForever MerchantFlip.lua, the pure Flip(ahPrice, buyPerItem, rate).
-- Run: luajit tools/test/merchant_flip_test.lua   (from the repo root)
_G.CreateFrame = nil -- headless: the files stop after the pure part
dofile("addons/GaarMerchantForever/AuctionProfit.lua")
dofile("addons/GaarMerchantForever/MerchantFlip.lua")
local F = _G.GaarMerchantForeverFlip.Flip
local fails = 0
local function eq(a, b, m) if a ~= b then fails = fails + 1; print("FAIL " .. m .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end

eq(F(1899, 2000, 0.05), -196, "loss: 1899 - 95 - 2000")
eq(F(3000, 2000, 0.05), 850, "profit: 3000 - 150 - 2000")
eq(F(3000, 2000, 0.15), 550, "neutral AH 15%")
eq(F(2000, 1900, 0.05), -0, "break-even-ish 2000-100-1900 = 0")
eq(F(nil, 2000, 0.05), nil, "no AH data")
eq(F(0, 2000, 0.05), nil, "AH price 0")
eq(F(3000, nil, 0.05), nil, "no buy price")
eq(F(3000, 0, 0.05), nil, "buy price 0")
eq(F(1000, 3.4, nil), 947, "default 5%, fractional buy (1000-50-3.4=946.6 -> 947)")
local d, cut, rec = F(1397, 20, 0.05)
eq(cut, 70, "cut"); eq(rec, 1327, "receive"); eq(d, 1307, "diff")

if fails == 0 then print("merchant_flip_test: OK") else print(fails .. " failure(s)"); os.exit(1) end
