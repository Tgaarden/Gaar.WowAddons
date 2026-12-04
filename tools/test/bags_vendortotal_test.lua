-- LuaJIT test: GaarBagsForever vendor total (the "Sell to vendor" sum in the bag footer).
-- Run: luajit tools/test/bags_vendortotal_test.lua   (from the repo root)
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end

_G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
local ns = {}
assert(loadfile("addons/GaarBagsForever/VendorTotal.lua"))("GaarBagsForever", ns)
local VT = ns.VendorTotal

-- stack x price, junk split
local r = VT.Sum({
    { id = 1, name = "Linen Cloth", count = 20, price = 13, quality = 1 },
    { id = 2, name = "Broken Fang", count = 3, price = 50, quality = 0 },
    { id = 3, name = "Strong Flux", count = 20, price = 500, quality = 1 },
})
eq(r.total, 20 * 13 + 3 * 50 + 20 * 500, "total")
eq(r.junk, 150, "junk value"); eq(r.junkItems, 3, "junk items")
eq(r.other, 260 + 10000, "other value"); eq(r.otherItems, 40, "other items")
eq(r.top[1].name, "Strong Flux", "top 1"); eq(r.top[1].value, 10000, "top 1 value")
eq(r.top[2].name, "Linen Cloth", "top 2"); eq(r.top[3].name, "Broken Fang", "top 3")

-- same item in several slots is one top entry
r = VT.Sum({ { id = 1, name = "A", count = 5, price = 10, quality = 1 }, { id = 1, name = "A", count = 7, price = 10, quality = 1 } })
eq(#r.top, 1, "merged by id"); eq(r.top[1].count, 12, "merged count"); eq(r.top[1].value, 120, "merged value")

-- top 5 only, ordered by value, ties by name
local rows = {}
for i = 1, 8 do rows[#rows + 1] = { id = i, name = "Item" .. i, count = 1, price = i * 10, quality = 1 } end
rows[#rows + 1] = { id = 9, name = "AAA", count = 1, price = 80, quality = 1 }
r = VT.Sum(rows)
eq(#r.top, 5, "top 5 cap")
eq(r.top[1].name, "AAA", "tie by name first"); eq(r.top[2].name, "Item8", "tie by name second")
eq(r.top[5].name, "Item5", "fifth")

-- nil / 0 / bad prices and counts count nothing
r = VT.Sum({
    { id = 1, name = "x", count = 5, price = nil, quality = 1 },
    { id = 2, name = "y", count = 5, price = 0, quality = 0 },
    { id = 3, name = "z", count = nil, price = 10, quality = 1 },
    { id = 4, name = "w", count = 0, price = 10, quality = 1 },
    { id = 5, name = "v", count = 1, price = "12", quality = 1 },
})
eq(r.total, 0, "bad rows total 0"); eq(#r.top, 0, "bad rows no top")
eq(VT.Sum(nil).total, 0, "nil rows")
eq(VT.Sum({}).total, 0, "empty rows")

-- secret values are skipped
_G.issecretvalue = function(v) return v == "SECRET" end
r = VT.Sum({ { id = 1, name = "s", count = "SECRET", price = 10, quality = 1 }, { id = 2, name = "t", count = 1, price = 7, quality = 1 } })
eq(r.total, 7, "secret skipped")
_G.issecretvalue = nil

-- ---- auction total (1.30.0) ----
local a = VT.AuctionSum({
    { id = 1, name = "Linen", count = 20, ah = 30 },             -- stack x price
    { id = 2, name = "Bound Sword", count = 1, ah = 99999, bound = true }, -- skipped, counted as bound
    { id = 3, name = "Quest Thing", count = 2, ah = nil },        -- no AH data
    { id = 4, name = "Zero", count = 1, ah = 0 },                 -- no AH data
    { id = 1, name = "Linen", count = 5, ah = 30 },               -- same item merges in top
    { id = 5, name = "Gem", count = 1, ah = 5000 },
})
eq(a.total, 25 * 30 + 5000, "ah total"); eq(a.priced, 26, "ah priced")
eq(a.noData, 3, "ah no data"); eq(a.bound, 1, "ah bound")
eq(a.top[1].name, "Gem", "ah top 1"); eq(a.top[2].count, 25, "ah top merged count")
eq(VT.AuctionSum(nil).total, 0, "ah nil rows")

local function coins(c) return "<" .. c .. ">" end
local function compact(c) return "[" .. c .. "]" end
local function B(o) o.coins, o.compact, o.color = coins, compact, "ff9933"; return VT.BuildText(o) end
eq(B({ vendor = true, auction = true, vTotal = 10, aTotal = 20 }),
    "|cffffd100Sell to vendor:|r |cffffffff<10>|r |cffff9933(AH <20>)|r", "both on")
eq(B({ vendor = true, auction = true, vTotal = 10, aTotal = 20, level = 1 }),
    "|cffffd100Vendor:|r |cffffffff<10>|r |cffff9933(AH <20>)|r", "both short")
eq(B({ vendor = true, auction = true, vTotal = 10, aTotal = 20, level = 2 }),
    "|cffffd100Vendor:|r |cffffffff<10>|r |cffff9933(AH [20])|r", "both compact")
eq(B({ vendor = false, auction = true, aTotal = 20 }), "|cffffd100Sell on auction:|r |cffff9933<20>|r", "only auction")
eq(B({ vendor = false, auction = true, aTotal = 20, level = 2 }), "|cffff9933AH:|r |cffff9933[20]|r", "only auction compact")
eq(B({ vendor = true, auction = false, vTotal = 10 }), "|cffffd100Sell to vendor:|r |cffffffff<10>|r", "only vendor / no Auctionator")
eq(B({ vendor = false, auction = false }), nil, "neither / auction only without Auctionator hidden")

-- Scan: isBound, C_Item.IsBound fallback, hasNoValue, Auctionator lookup
ns.Vendor = { SellPrice = function(id) return id * 10 end }
ns.Auction = { Lookup = function(id) if id == 3 then return nil end return id * 100 end }
local items = {
    [0] = {
        { itemID = 1, stackCount = 2, isBound = true },
        { itemID = 2, stackCount = 3, isBound = false },
        { itemID = 3, stackCount = 1 },                   -- isBound missing -> C_Item.IsBound false -> sellable, no data
        { itemID = 4, stackCount = 1, hasNoValue = true, isBound = "SECRET" }, -- secret -> C_Item.IsBound true
    },
}
_G.C_Container = { GetContainerNumSlots = function(b) return items[b] and #items[b] or 0 end,
    GetContainerItemInfo = function(b, s) return items[b][s] end }
_G.ItemLocation = { CreateFromBagAndSlot = function(_, b, s) return { b, s } end }
_G.C_Item = { IsBound = function(loc) return loc[2] == 4 end }
_G.issecretvalue = function(v) return v == "SECRET" end
local rows = VT.Scan({ 0 }, true)
eq(#rows, 4, "scan rows")
eq(rows[1].bound, true, "bound by field"); eq(rows[2].bound, false, "unbound"); eq(rows[2].ah, 200, "ah price")
eq(rows[3].bound, false, "bound fallback false"); eq(rows[3].ah, nil, "no ah data")
eq(rows[4].bound, true, "secret isBound uses C_Item"); eq(rows[4].price, nil, "hasNoValue no vendor price")
a = VT.AuctionSum(rows)
eq(a.total, 600, "scan ah total"); eq(a.bound, 3, "scan bound count (2 + 1)"); eq(a.noData, 1, "scan no data")
eq(VT.Sum(rows).total, 20 + 60 + 30, "vendor still counts bound items")
rows = VT.Scan({ 0 }, false)
eq(rows[2].ah, nil, "no AH lookup when auction off")
_G.issecretvalue = nil

if fails == 0 then print("bags_vendortotal_test: all ok") else os.exit(1) end
