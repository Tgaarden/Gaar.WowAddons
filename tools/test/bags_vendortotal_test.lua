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

if fails == 0 then print("bags_vendortotal_test: all ok") else os.exit(1) end
