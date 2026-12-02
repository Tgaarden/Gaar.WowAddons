-- LuaJIT test: GaarBagsForever auction-vs-vendor threshold (1.28.0). Run: luajit tools/test/bags_threshold_test.lua
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end
_G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
_G.NumberFontNormalSmall = { GetFont = function() return "p" end }
_G.CreateFont = function() return { SetFont = function() end } end
local ns = {}
assert(loadfile("addons/GaarBagsForever/VendorPrice.lua"))("GaarBagsForever", ns)
local B = ns.Vendor.AuctionBeats
eq(B(1608, 1624, 20), false, "marginal: vendor")
eq(B(1608, 2000, 20), true, "2000 beats 1608 by 20%")
eq(B(1000, 1200, 20), false, "exactly 20% is not more")
eq(B(1000, 1201, 20), true, "just over 20%")
eq(B(1608, 1624, 0), true, "threshold 0: higher wins")
eq(B(1000, 1000, 0), false, "threshold 0 tie: vendor")
eq(B(0, 5, 20), true, "vendor 0: auction")
eq(B(nil, 5, 20), true, "vendor unknown: auction")
eq(B(100, nil, 20), false, "auction unknown: vendor")
eq(B(100, 0, 20), false, "auction 0: vendor")
print(fails == 0 and "ok" or (fails .. " failures")); os.exit(fails == 0 and 0 or 1)
