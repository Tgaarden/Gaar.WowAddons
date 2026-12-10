-- LuaJIT stub test: GaarBagsForever 1.33 gear-set auto-lock (virtual lock).
-- Run: luajit tools/test/bags_gearlock_test.lua   (from the repo root)
-- (harness copied from bags_lock_everywhere_test.lua; the following header lines are inherited)
-- locked items kept from destroy (the delete popup),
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
assert(loadfile("addons/GaarBagsForever/RoundBorder.lua"))("GaarBagsForever", ns)
assert(loadfile("addons/GaarBagsForever/GearSets.lua"))("GaarBagsForever", ns)
local GS = ns.GearSets
local f = loadstring(src, "@GBF"); setfenv(f, G)
local ok, err = pcall(f, "GaarBagsForever", ns)
assert(ok, "load: " .. tostring(err))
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
check("gearLock default on", ns.GearLockOn() == true)
check("GearSets.LockOn bound to the option", GS.LockOn() == true)

-- predicate
check("in set (slot): locked", Lock.IsLocked(500))
check("in set (ID only): locked", Lock.IsLocked(501))
check("not in set, not manual: unlocked", not Lock.IsLocked(600))
check("manual lock still works", Lock.IsLocked(100) and Lock.IsManualLocked(100))
check("gear lock is not manual", not Lock.IsManualLocked(500))
check("NOT saved in the lock DB", G.GaarBagsForeverCharDB.lockedItems[500] == nil and G.GaarBagsForeverCharDB.lockedItems[501] == nil)
check("tooltip says locked", GS.TooltipLine(500) == "Gear set: Tank (locked)")

-- destroy path
reset(); cursor = 500
G.StaticPopup_Show("DELETE_ITEM", "x")
check("destroy: gear-set item put back", cursor == nil and returned[1] == 500)
check("destroy: popup 'cannot be destroyed'", #popups == 1 and popups[1]:find("cannot be destroyed", 1, true) ~= nil)
check("cursor helper sees gear item", (function() cursor = 500; local id = Lock.CursorLocked(); cursor = nil; return id == 500 end)())

-- trade path
reset(); trade = { [1] = 501 }
Block.OnEvent("TRADE_SHOW")
check("trade: gear-set item taken back", trade[1] == nil and returned[1] == 501)

-- manual unlock refused
reset()
Lock.ToggleAt(0, 1)
check("unlock refused: still locked, message names the set", Lock.IsLocked(500) and printed("in gear set Tank") == 1)
check("unlock refused: nothing written to the DB", G.GaarBagsForeverCharDB.lockedItems[500] == nil)
-- manual lock + gear lock: manual can be removed, gear lock stays
G.GaarBagsForeverCharDB.lockedItems[500] = true
reset(); Lock.ToggleAt(0, 1)
check("manual+gear: manual removed, still locked via set", G.GaarBagsForeverCharDB.lockedItems[500] == nil and Lock.IsLocked(500)
    and printed("still locked: in gear set Tank") == 1)
-- plain manual lock toggles as before
reset(); slots["0:2"] = 600; Lock.ToggleAt(0, 2)
check("normal item: Alt-click locks", Lock.IsManualLocked(600))
Lock.ToggleAt(0, 2)
check("normal item: Alt-click unlocks", not Lock.IsLocked(600))

-- leaving the set unlocks by itself
setItems[1] = { 501 }; slots["0:1"] = 999
_G.C_EquipmentSet.GetItemLocations = function() return {} end
GS.Invalidate()
check("left all sets: unlocked", not Lock.IsLocked(500))
check("still in set by ID: 501 locked", Lock.IsLocked(501))
setItems[1] = { 500, 501 }; _G.C_EquipmentSet.GetItemLocations = function() return { [1] = 1001 } end; slots["0:1"] = 500; GS.Invalidate()
check("back in set: locked again", Lock.IsLocked(500))

-- option off
ns.SetGearLock(false)
check("autolock off: db flag false", db.gearLock == false)
check("autolock off: no virtual lock", not Lock.IsLocked(500) and not Lock.IsLocked(501))
check("autolock off: manual lock unaffected", Lock.IsLocked(100))
check("autolock off: tooltip without (locked)", GS.TooltipLine(500) == "Gear set: Tank")
reset(); cursor = 500; G.StaticPopup_Show("DELETE_ITEM", "x")
check("autolock off: destroy not blocked", shown.DELETE_ITEM == true and #popups == 0); cursor = nil; G.StaticPopup_Hide("DELETE_ITEM")
ns.SetGearLock(true)
check("autolock on again", Lock.IsLocked(500))
-- feature toggle off disables the virtual lock too
ns.SetGearSets(false)
check("gear-set feature off: no virtual lock", not Lock.IsLocked(500))
ns.SetGearSets(true)
-- slash
G.SlashCmdList.GAARBAGSFOREVER("gearlock off")
check("/gbf gearlock off", db.gearLock == false)
G.SlashCmdList.GAARBAGSFOREVER("gearlock on")
check("/gbf gearlock on", db.gearLock == true)
-- API missing: nothing
_G.C_EquipmentSet = nil; GS.Invalidate()
check("no C_EquipmentSet: nothing locked", not Lock.IsLocked(500) and Lock.IsLocked(100))

if fails == 0 then print("bags_gearlock_test: ok") else print(fails .. " FAILED"); os.exit(1) end
