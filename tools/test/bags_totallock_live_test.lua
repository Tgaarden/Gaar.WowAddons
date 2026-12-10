-- LuaJIT test: a lock change redraws the bag footer totals (GaarBagsForever 1.34.1). Toggling the padlock
-- (Alt-click) or a gear-set change must queue a VendorTotal redraw, and the redraw must then include/exclude the item.
-- Run: luajit tools/test/bags_totallock_live_test.lua   (from the repo root)
-- the auction house sell slot (classic AuctionFrame and the retail-engine AuctionHouseFrame)
-- and the trade window, with one shared popup.
-- Run: luajit tools/test/bags_lock_everywhere_test.lua   (from the repo root)
local path = "addons/GaarBagsForever/GaarBagsForever.lua"
local fh = assert(io.open(path)); local src = fh:read("*a"); fh:close()
src = src .. "\n_G.__T = { Block = Block, Lock = Lock, Bind = function() BindSavedVariables(); BindCharacterVariables() end }\n"

local noop = function() end
local function widget()
    return setmetatable({}, { __index = function(t, k)
        local f = function() return t end; rawset(t, k, f); return f end })
end
local G = setmetatable({}, { __index = function(t, k)
    if _G[k] ~= nil then return _G[k] end
    return nil end })
G._G = G
local combat = false
G.GaarForever = {
    NewAddon = function() return { Print = function(_, msg) G.__printed[#G.__printed + 1] = msg end } end,
    OnOff = function(v) return v and "on" or "off" end,
    InCombat = function() return combat end,
    Plain = function(v) return v end,
    Str = function(v) return type(v) == "string" and v or nil end,
    API = function() return nil end,   -- no C_Timer: the queued checks run at once
    Migrate = noop, Call = noop, RenderMenu = noop,
}
G.__printed = {}
G.CreateFrame = widget
G.SlashCmdList = {}
G.UIParent = widget()
G.GameTooltip = widget()
local clock = 100
G.GetTime = function() return clock end

-- A real post-hook, so the StaticPopup_Show and SetItem hooks run.
G.hooksecurefunc = function(a, b, c)
    if type(a) == "string" then
        local orig = G[a]
        rawset(G, a, function(...) local r = { orig(...) }; b(...); return unpack(r) end)
    else
        local orig = a[b]
        a[b] = function(...) local r = { orig(...) }; c(...); return unpack(r) end
    end
end

local function link(id, name) return "|cffffffff|Hitem:" .. id .. "::::::::|h[" .. (name or ("Item " .. id)) .. "]|h|r" end

-- The cursor: an item id or nil. ClearCursor puts the item back in the bags.
local cursor
local returned = {}
G.GetCursorInfo = function() if cursor then return "item", cursor, link(cursor) end end
G.ClearCursor = function()
    if cursor then returned[#returned + 1] = cursor end
    cursor = nil
end
local deleted = {}
G.DeleteCursorItem = function()
    if cursor then deleted[#deleted + 1] = cursor end
    cursor = nil
end

-- StaticPopups: which -> shown.
local shown, popups, hidden = {}, {}, {}
G.StaticPopupDialogs = {}
G.StaticPopup_Show = function(which, text)
    shown[which] = true
    if which == "GAARBAGSFOREVER_LOCKED" then popups[#popups + 1] = text end
end
G.StaticPopup_Hide = function(which)
    hidden[#hidden + 1] = which
    shown[which] = nil
end

-- Trade: slot -> item id.
local trade = {}
local tradeClicks = 0
local tradeClickWorks = true
G.MAX_TRADE_ITEMS = 7
G.TRADE_ENCHANT_SLOT = 7
G.GetTradePlayerItemLink = function(i) return trade[i] and link(trade[i]) or nil end
G.ClickTradeButton = function(i)
    tradeClicks = tradeClicks + 1
    if not tradeClickWorks then return end
    if cursor == nil and trade[i] then cursor, trade[i] = trade[i], nil end
end

-- Classic auction sell slot: { id, name } or nil.
local sell
local sellClicks = 0
G.GetAuctionSellItemInfo = function()
    if not sell then return nil end
    return sell.name, 134400, 1, 1, true, 100, 100, 1, 1, sell.id
end
G.ClickAuctionSellItemButton = function()
    sellClicks = sellClicks + 1
    if cursor == nil and sell then
        cursor = sell.id or sell.realID
        sell = nil
    end
end

-- Retail-engine auction house: item locations are { id = n }.
G.C_Item = {
    DoesItemExist = function(loc) return loc ~= nil and loc.id ~= nil end,
    GetItemID = function(loc) return loc.id end,
    GetItemLink = function(loc) return link(loc.id) end,
}

-- Real GearSets.lua with a stubbed Equipment Manager: set "Tank" = items 500 (bag 0 slot 1) and 501 (by ID only).
_G.CreateFrame = widget
local slots = { ["0:1"] = 500, ["0:2"] = 600 }
_G.C_Container = { GetContainerItemInfo = function(b, s) local id = slots[b .. ":" .. s]; return id and { itemID = id, hyperlink = link(id) } or nil end }
G.C_Container = _G.C_Container
_G.EquipmentManager_UnpackLocation = function(loc) return false, false, true, false, loc - 1000, 0 end
local setItems = { [1] = { 500, 501 } }
_G.C_EquipmentSet = { GetEquipmentSetIDs = function() return { 1 } end, GetEquipmentSetInfo = function() return "Tank" end,
    GetItemLocations = function() return { [1] = 1001 } end, GetItemIDs = function(id) return setItems[id] end }
local ns = {}
_G.C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end
assert(loadfile("addons/GaarBagsForever/VendorTotal.lua"))("GaarBagsForever", ns)
assert(loadfile("addons/GaarBagsForever/RoundBorder.lua"))("GaarBagsForever", ns)
assert(loadfile("addons/GaarBagsForever/GearSets.lua"))("GaarBagsForever", ns)
local GS = ns.GearSets
local f = loadstring(src, "@GBF"); setfenv(f, G)
local ok, err = pcall(f, "GaarBagsForever", ns)
assert(ok, "load: " .. tostring(err))
local VT = ns.VendorTotal
-- Footer stand-in: VT.Queue is what RefreshLocks calls; the redraw it schedules is Scan -> Sum/AuctionSum.
local queued, last = 0, nil
VT.Queue = function()
    queued = queued + 1
    local rows = VT.Scan({ 0 }, true)
    last = { v = VT.Sum(rows).total, a = VT.AuctionSum(rows).total }
end
local T = G.__T
local Block, Lock = T.Block, T.Lock

local fails = 0
local function check(name, cond)
    print(string.format("%-62s %s", name, cond and "ok" or "FAIL"))
    if not cond then fails = fails + 1 end
end
local function printed(text)
    local n = 0
    for _, m in ipairs(G.__printed) do if m:find(text, 1, true) then n = n + 1 end end
    return n
end
local function reset() clock = clock + 10; popups, hidden, returned, deleted, G.__printed = {}, {}, {}, {}, {} end

G.GaarBagsForeverCharDB = { lockedItems = { [100] = link(100, "Hearthstone") } }
G.GaarBagsForeverDB = {}
T.Bind()
Block.OnEvent("PLAYER_LOGIN")
local db = G.GaarBagsForeverDB
-- price stubs go in after the main file is bound (it would otherwise expect the real Vendor API)
ns.Vendor = { SellPrice = function(id) return id end }
ns.Auction = { Lookup = function(id) return id * 100 end }

-- 500 (bag 0 slot 1) is in set "Tank" = gear-locked; 600 (slot 2) is a plain item.
local function totals() return last.v, last.a end
VT.Queue()
local v, a = totals()
check("start: gear-set item 500 excluded, 600 counts", v == 600 and a == 60000)

queued = 0
Lock.ToggleAt(0, 2)    -- lock 600
check("padlock ON: footer redraw queued", queued >= 1)
v, a = totals()
check("padlock ON: 600 leaves vendor + auction totals", v == 0 and a == 0)

queued = 0
Lock.ToggleAt(0, 2)    -- unlock 600
check("padlock OFF: footer redraw queued", queued >= 1)
v, a = totals()
check("padlock OFF: 600 counts again (vendor + auction)", v == 600 and a == 60000)

-- gear-set membership change: 600 joins a set
queued = 0
setItems[1] = { 500, 501, 600 }; GS.Invalidate()
check("gear-set change: footer redraw queued", queued >= 1)
v = totals()
check("gear-set change: 600 now excluded", v == 0)
setItems[1] = { 500, 501 }; GS.Invalidate()
v = totals()
check("gear-set change back: 600 counts again", v == 600)

-- gear-lock option off/on (also a locked 500 appears once the lock is off)
queued = 0
ns.SetGearLock(false)
check("gearlock off: footer redraw queued", queued >= 1)
v = totals()
check("gearlock off: gear-set item 500 counts", v == 1100)
queued = 0
ns.SetGearLock(true)
check("gearlock on: footer redraw queued", queued >= 1)
v = totals()
check("gearlock on: 500 excluded again", v == 600)

if fails == 0 then print("bags_totallock_live_test: ok") else print(fails .. " FAILED"); os.exit(1) end
