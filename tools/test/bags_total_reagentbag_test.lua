-- LuaJIT test: the bag footer totals cover every carried bag (GaarBagsForever 1.36.2).
-- Forever's retail-style bags show the fifth bag slot (Enum.BagIndex.ReagentBag = 5) in its own
-- window, so the Combined Backpack holds no item buttons of it. Up to 1.36.1 VT.Bags only scanned
-- bags 0-4 (+5 when the combined window had buttons of it): an unlocked Thick Leather x18 in that
-- separate bag never reached "Sell on auction" - with everything else padlocked the footer read 0.
-- Loads the real VendorPrice, VendorTotal, AuctionPrice, GearSets and main file; the footer is drawn
-- by the real VT.Attach -> VT.Render. Also covers /gbf totaldebug.
-- Run: luajit tools/test/bags_total_reagentbag_test.lua   (from the repo root)
local path = "addons/GaarBagsForever/GaarBagsForever.lua"
local fh = assert(io.open(path)); local src = fh:read("*a"); fh:close()
src = src .. "\n_G.__T = { Bind = function() BindSavedVariables(); BindCharacterVariables() end, Slash = OnSlash }\n"

local noop = function() end
-- A frame/fontstring stand-in: every unknown method returns the object; text and shown state are real.
local function widget()
    local w = { shown = false }
    w.SetText = function(self, t) self.text = t end
    w.GetText = function(self) return self.text end
    w.Show = function(self) self.shown = true end
    w.Hide = function(self) self.shown = false end
    w.IsShown = function(self) return self.shown end
    w.GetStringWidth = function() return 100 end
    w.GetFrameLevel = function() return 1 end
    w.CreateFontString = function() return widget() end
    return setmetatable(w, { __index = function(t, k)
        local f = function() return t end; rawset(t, k, f); return f end })
end

local G = setmetatable({}, { __index = function(_, k) return _G[k] end })
G._G = G
G.GaarForever = {
    NewAddon = function() return { Print = function(_, msg) G.__printed[#G.__printed + 1] = msg end } end,
    OnOff = function(v) return v and "on" or "off" end,
    InCombat = function() return false end,
    Plain = function(v) return v end,
    Str = function(v) return type(v) == "string" and v or nil end,
    API = function() return nil end,
    Migrate = noop, Call = noop, RenderMenu = noop,
}
G.__printed = {}
G.SlashCmdList = {}
G.UIParent = widget()
G.GameTooltip = widget()
G.GetTime = function() return 100 end
G.hooksecurefunc = noop
_G.CreateFrame = function() return widget() end
_G.C_Timer = nil   -- VT.Queue then draws at once

local function link(id, name) return "|cffffffff|Hitem:" .. id .. "::::::::|h[" .. (name or ("Item " .. id)) .. "]|h|r" end

-- Forever's bag indices: backpack 0, bags 1-4, the fifth bag slot 5 (own window), bank -1 and 6+.
_G.NUM_BAG_SLOTS = 4
_G.Enum = { BagIndex = { Backpack = 0, Bag_1 = 1, Bag_2 = 2, Bag_3 = 3, Bag_4 = 4, ReagentBag = 5, Bank = -1,
    BankBag_1 = 6, BankBag_2 = 7, BankBag_3 = 8, BankBag_4 = 9, BankBag_5 = 10, BankBag_6 = 11, BankBag_7 = 12 } }

-- Thomas's bags: padlocked items in the backpack and bag 1, Thick Leather x18 (4304) unlocked in the
-- 8-slot Spidersilk Sack in bag 5, and a bank bag (6) that is open but must never count.
local items = {
    ["0:1"] = { id = 6948, n = 1 },  ["0:2"] = { id = 4291, n = 3 },  ["0:3"] = { id = 783, n = 7 },
    ["1:1"] = { id = 8170, n = 4 },  ["1:2"] = { id = 2799, n = 2 },
    ["5:3"] = { id = 4304, n = 18 },
    ["6:1"] = { id = 4304, n = 20 },
}
local size = { [0] = 16, [1] = 10, [2] = 0, [3] = 0, [4] = 0, [5] = 8, [6] = 14 }
_G.C_Container = {
    GetContainerNumSlots = function(bag) return size[bag] or 0 end,
    GetContainerItemInfo = function(bag, slot)
        local it = items[bag .. ":" .. slot]
        if not it then return nil end
        return { itemID = it.id, hyperlink = link(it.id), stackCount = it.n, quality = 1, isBound = false }
    end,
}
_G.C_Item = { GetItemInfo = function(id) return "n", "l", 1, 1, 1, "t", "s", 20, "", 0, 300 end }
-- Auctionator: 1g 10s 70c for 18 Thick Leather = 615c each; the locked items have prices too.
_G.Auctionator = { API = { v1 = {
    GetAuctionPriceByItemLink = function(_, l)
        local id = tonumber(l:match("item:(%d+)"))
        return id == 4304 and 615 or 1000
    end,
    GetAuctionAgeByItemLink = function() return 0 end,
} } }

local ns = {}
for _, file in ipairs({ "VendorPrice", "VendorTotal", "AuctionPrice", "GearSets" }) do
    assert(loadfile("addons/GaarBagsForever/" .. file .. ".lua"))("GaarBagsForever", ns)
end
local f = loadstring(src, "@GBF"); setfenv(f, G)
local ok, err = pcall(f, "GaarBagsForever", ns)
assert(ok, "load: " .. tostring(err))

local locked = {}
for _, id in ipairs({ 6948, 4291, 783, 8170, 2799 }) do locked[id] = link(id) end
G.GaarBagsForeverCharDB = { lockedItems = locked }
G.GaarBagsForeverDB = { vendorTotal = false, auctionTotal = true, gearSets = true, gearLock = true }
G.__T.Bind()

local fails = 0
local function check(name, cond)
    print(string.format("%-66s %s", name, cond and "ok" or "FAIL"))
    if not cond then fails = fails + 1 end
end

-- The Combined Backpack: item buttons of bags 0-4 only (bag 5 is a window of its own).
local window = widget()
window.shown = true
window.EnumerateValidItems = function()
    local buttons = {}
    for bag = 0, 4 do buttons[#buttons + 1] = { GetBagID = function() return bag end } end
    local i = 0
    return function() i = i + 1; if buttons[i] then return i, buttons[i] end end
end
local VT = ns.VendorTotal
VT.Attach(window)

local function plain(t) return (tostring(t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local text = plain(VT.fs and VT.fs.text)
print("footer: " .. text)
check("footer shown", VT.frame.shown == true)
check("Sell on auction counts Thick Leather x18 in bag 5 (11070c)", text == "Sell on auction: 1g 10s 70c")

local bags = {}
for _, b in ipairs(VT.Bags(window)) do bags[b] = true end
check("scanned: backpack, bags 1-4 and the fifth bag (5)", bags[0] and bags[1] and bags[4] and bags[5])
check("never scanned: an open bank bag (6) or the bank (-1)", not bags[6] and not bags[-1])

-- /gbf totaldebug
G.__printed = {}
G.__T.Slash("totaldebug")
local out = table.concat(G.__printed, "\n")
print(plain(out))
local function has(s) return plain(out):find(s, 1, true) ~= nil end
check("totaldebug: Thick Leather row included", has("bag 5 slot 3: item 4304 x18") and has("AH total: yes"))
check("totaldebug: a padlocked row says why it is left out", has("bag 0 slot 1: item 6948 x1") and has("[Item 6948]|h · locked (manual) · AH total: no (locked)"))
check("totaldebug: totals line", has("auction total 1g 10s 70c"))
check("totaldebug: the open bank bag is listed as not counted", has("bag 6") and has("not counted"))

if fails == 0 then print("bags_total_reagentbag_test: ok") else print(fails .. " FAILED"); os.exit(1) end
