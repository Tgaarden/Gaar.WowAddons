-- LuaJIT stub test: GaarFishingForever 1.10 SessionValue.lua - coin format, vendor/auction sums,
-- missing prices, Auctionator absent, toggle.
-- Run: luajit tools/test/fishing_value_test.lua   (from the repo root)
local fails = 0
local function eq(n, got, want) if got ~= want then fails = fails + 1; print("FAIL " .. n .. ": got " .. tostring(got) .. " want " .. tostring(want)) end end
local G = setmetatable({}, { __index = function(_, k) return _G[k] end })
G._G = G
G.GaarForever = { Num = function(v) return type(v) == "number" and v == v and v or nil end }
G.CreateFrame = function() return setmetatable({}, { __index = function() return function() end end }) end
local sell = { [1] = 50, [2] = 12345, [3] = 0 }   -- id 4 unknown to the client
G.C_Item = { GetItemInfo = function(id) if sell[id] then return "n", "l", 1, 1, 1, "t", "s", 1, "", 1, sell[id] end end }
local fh = assert(io.open("addons/GaarFishingForever/SessionValue.lua")); local src = fh:read("*a"); fh:close()
local ns = { addon = { Print = function() end } }
local chunk = assert(loadstring(src, "value")); setfenv(chunk, G); chunk("GaarFishingForever", ns)
local V = ns.value
local function W(n, l) local c = ({ g = "ffd700", s = "c7c7cf", c = "eda55f" })[l]; return "|cffffffff" .. n .. "|r|cff" .. c .. l .. "|r" end
eq("0c", V.Coins(0), W(0, "c"))
eq("3c", V.Coins(3), W(3, "c"))
eq("1s", V.Coins(100), W(1, "s"))
eq("1g 2s 3c", V.Coins(10203), W(1, "g") .. " " .. W(2, "s") .. " " .. W(3, "c"))
eq("1g 3c", V.Coins(10003), W(1, "g") .. " " .. W(3, "c"))
eq("secret/bad", V.Coins("x"), "?")

local items = { [1] = { n = 4 }, [2] = { n = 2 } }
-- no Auctionator
eq("no auctionator", V.HasAuctionator(), false)
local t = V.Totals(items)
eq("vendor sum", t.vendor, 4 * 50 + 2 * 12345)
eq("no auction part", t.hasAuction, false)
eq("line without auction", V.Line(items), "Value  Vendor " .. V.Coins(24890))
eq("empty -> no line", V.Line({}), nil)
-- vendor missing (not loaded) and zero-price items
t = V.Totals({ [3] = { n = 5 }, [4] = { n = 1 } })
eq("zero price counted", t.vendor, 0)
eq("unloaded missing", t.vendorMissing, 1)
eq("partial vendor marked", V.Line({ [4] = { n = 1 } }), "Value  Vendor ~" .. V.Coins(0))
sell[4] = 7
eq("loaded later", V.Totals({ [4] = { n = 2 } }).vendor, 14)
-- Auctionator with a missing price and a throwing call
local prices = { [1] = 100, [2] = 5000 }
G.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(caller, id)
    eq("caller", caller, "GaarFishingForever")
    if id == 9 then error("boom") end
    return prices[id]
end } } }
eq("has auctionator", V.HasAuctionator(), true)
t = V.Totals(items)
eq("auction sum", t.auction, 4 * 100 + 2 * 5000)
eq("none missing", t.auctionMissing, 0)
eq("full line", V.Line(items), "Value  Vendor " .. V.Coins(24890) .. " \194\183 Auction " .. V.Coins(10400))
local items2 = { [1] = { n = 4 }, [3] = { n = 1 }, [9] = { n = 1 } }
t = V.Totals(items2)
eq("missing counted", t.auctionMissing, 2)
eq("partial auction sum", t.auction, 400)
eq("partial marked", V.Line(items2):find("Auction ~", 1, true) ~= nil, true)
eq("item text", V.ItemText(2, 2), "Vendor " .. V.Coins(24690) .. " \194\183 Auction " .. V.Coins(10000))
eq("item text no price", V.ItemText(3, 1), "Vendor " .. V.Coins(0))
-- malformed API
G.Auctionator.API.v1.GetAuctionPriceByItemID = nil
eq("api without function", V.HasAuctionator(), false)
-- toggle
local db = {}
V.Bind(db)
eq("default on", V.IsOn(), true)
V.SetOn(false, true); eq("off", db.sessionValue, false)
V.Slash("on"); eq("on", V.IsOn(), true)
V.Slash(""); eq("toggle", V.IsOn(), false)
print(fails == 0 and "ok" or (fails .. " failures"))
os.exit(fails == 0 and 0 or 1)
