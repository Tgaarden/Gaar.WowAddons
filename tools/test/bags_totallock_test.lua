-- LuaJIT test: locked items (manual or gear-set; the central IsItemLocked) are left out of the bag
-- footer's vendor total and auction total (GaarBagsForever 1.34.0).
-- Run: luajit tools/test/bags_totallock_test.lua   (from the repo root)
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end

_G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
local items = {
    [1] = { itemID = 10, stackCount = 2, quality = 1, hyperlink = "|Hitem:10|h[Plain]|h" },
    [2] = { itemID = 20, stackCount = 1, quality = 1, hyperlink = "|Hitem:20|h[Manual]|h" },
    [3] = { itemID = 30, stackCount = 3, quality = 1, hyperlink = "|Hitem:30|h[GearSet]|h" },
}
_G.C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and 3 or 0 end,
    GetContainerItemInfo = function(bag, slot) return bag == 0 and items[slot] or nil end,
}
local ns = { Vendor = { SellPrice = function(id) return id end }, Auction = { Lookup = function(id) return id * 100 end } }
assert(loadfile("addons/GaarBagsForever/VendorTotal.lua"))("GaarBagsForever", ns)
local VT = ns.VendorTotal

-- default: nothing locked, everything counts
local rows = VT.Scan({ 0 }, true)
eq(#rows, 3, "unlocked: all rows")
eq(VT.Sum(rows).total, 10 * 2 + 20 + 30 * 3, "unlocked vendor total")
eq(VT.AuctionSum(rows).total, 1000 * 2 + 2000 + 3000 * 3, "unlocked auction total")

-- item 20 manual lock, item 30 gear-set lock: the central predicate says locked for both
local manual, gear = { [20] = true }, { [30] = true }
VT.IsLocked = function(id) return manual[id] == true or gear[id] == true end
rows = VT.Scan({ 0 }, true)
eq(#rows, 1, "locked rows skipped")
eq(VT.Sum(rows).total, 20, "vendor total excludes manual + gear-set locked")
eq(VT.AuctionSum(rows).total, 2000, "auction total excludes manual + gear-set locked")

-- a throwing predicate must not break the scan (item counts)
VT.IsLocked = function() error("boom") end
eq(#VT.Scan({ 0 }, true), 3, "predicate error: items still counted")

if fails == 0 then print("bags_totallock_test: ok") else os.exit(1) end
