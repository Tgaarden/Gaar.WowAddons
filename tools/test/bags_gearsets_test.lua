-- LuaJIT test: GaarBagsForever gear-set rings (GearSets.lua) with C_EquipmentSet stubbed.
-- Run: luajit tools/test/bags_gearsets_test.lua   (from the repo root)
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end

local timers = {}
_G.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function drain() while #timers > 0 do table.remove(timers, 1)() end end

local function Region(parent, name)
    local r = { shown = true, parent = parent, name = name, alpha = 1, level = 0, w = 37, texs = {} }
    function r:RegisterEvent(e) self.events = self.events or {}; self.events[e] = true end
    function r:SetScript(_, fn) self.onEvent = fn end function r:HookScript() end
    function r:SetSize(w) self.w = w end function r:GetWidth() return self.w end
    function r:SetPoint() end function r:GetName() return self.name end
    function r:SetFrameLevel(l) self.level = l end function r:GetFrameLevel() return self.level end
    function r:SetAlpha(a) self.alpha = a end
    function r:Show() self.shown = true end function r:Hide() self.shown = false end
    function r:IsShown() return self.shown end
    function r:IsProtected() return false end
    function r:CreateTexture(_, layer, _, sub)
        local t = { layer = layer, sub = sub }
        function t:SetPoint() end function t:SetSize() end
        t.shown = true
        function t:SetTexture(f) self.file = f end function t:SetBlendMode(m) self.blend = m end
        function t:SetColorTexture(a, b, c, d) self.col = { a, b, c, d } end
        function t:SetWidth(w) self.w = w end function t:SetHeight(h) self.h = h end
        function t:Show() self.shown = true end function t:Hide() self.shown = false end
        function t:IsShown() return self.shown end
        function t:SetVertexColor(a, b, c) self.rgb = { a, b, c } end function t:SetAlpha(a) self.alpha = a end
        r.texs[#r.texs + 1] = t
        return t
    end
    return r
end
_G.CreateFrame = function(_, name, parent) return Region(parent, name) end

-- bags: bag 0 slot 1 = item 100 (Tank), slot 2 = item 101 (Tank + PvP), slot 3 = item 102 (not in a set)
local slots = { ["0:1"] = 100, ["0:2"] = 101, ["0:3"] = 102, ["0:4"] = 200 }
_G.C_Container = {
    GetContainerItemInfo = function(b, s) local id = slots[b .. ":" .. s]; return id and { itemID = id } or nil end,
    GetContainerNumSlots = function() return 4 end,
}
local sets = { [1] = "Tank", [2] = "PvP" }
local locs = { [1] = { [1] = 1001, [2] = 1002, [3] = 0, [4] = 1 }, [2] = { [1] = 1002, [2] = 2 } }
local itemIDs = { [1] = { [1] = 100, [2] = 101, [3] = 0 }, [2] = { [1] = 101 } }
-- location code: 1000 + slot -> bag 0 slot; encoded as bags with 7-value retail unpack
_G.EquipmentManager_UnpackLocation = function(loc)
    if loc <= 1 then return false, false, false, false, 0, 0 end
    if loc == 2 then return true, false, false, false, 5, 0 end   -- equipped
    return false, false, true, false, loc - 1000, 0               -- player, bank, bags, void, slot, bag
end
local api = {
    GetEquipmentSetIDs = function() return { 1, 2 } end,
    GetEquipmentSetInfo = function(id) return sets[id] end,
    GetItemLocations = function(id) return locs[id] end,
    GetItemIDs = function(id) return itemIDs[id] end,
}
_G.C_EquipmentSet = api

local ns = {}
assert(loadfile("addons/GaarBagsForever/GearSets.lua"))("GaarBagsForever", ns)
local G = ns.GearSets
local on = true
G.IsOn = function() return on end
local refreshes = 0
G.QueueRefresh = function() refreshes = refreshes + 1 end

-- location path
local b1, b2, b3 = Region(nil, "b1"), Region(nil, "b2"), Region(nil, "b3")
G.Update(b1, 0, 1); G.Update(b2, 0, 2); G.Update(b3, 0, 3)
eq(G.RingOn(b1), true, "loc: set item gets a ring")
eq(G.RingOn(b2), true, "loc: second set item gets a ring")
eq(G.RingOn(b3), false, "loc: non-set item has none")
eq(table.concat(G.SetsFor(0, 2), ", "), "Tank, PvP", "loc: both set names")
local rf = G.RingFrame(b1)
eq(#rf.layers, G.LAYERS, "ring: one texture per layer"); eq(#rf.layers, 2, "ring: 2 stacked layers")
eq(rf.owner, b1, "ring frame parented to the button"); eq(rf.parent, b1, "ring frame is a child of the button")
eq(rf.w, 37 * 1.8, "ring frame 1.8x the button"); eq(rf.level, 3, "frame level button + 3 (like the quest ring)")
for i, e in ipairs(rf.layers) do
    eq(e.file, "Interface\\Buttons\\UI-ActionButton-Border", "layer " .. i .. ": quest-ring texture")
    eq(e.blend, "ADD", "layer " .. i .. ": ADD blend (BLEND would give black squares)")
    eq(e.alpha, 0.7, "layer " .. i .. " alpha (softer glow)")
    eq(e.rgb[1], 0.95, "layer " .. i .. " r"); eq(e.rgb[2], 0.35, "layer " .. i .. " g"); eq(e.rgb[3], 0, "layer " .. i .. " b")
    eq(e.layer, "OVERLAY", "layer " .. i .. " layer"); eq(e.sub, i, "layer " .. i .. " sublevel")
end
eq(rf.shown, true, "ring frame shown when on"); eq(#b1.texs, 0, "no textures on the button itself")
-- UI-ActionButton-Border (if ever used again) must never use BLEND: opaque black background, only ADD hides it.
eq(select(1, G.TooltipLine(101)), "Gear set: Tank, PvP (locked)", "tooltip line")
eq(G.TooltipLine(102), nil, "no tooltip line for non-set item")
local lines = {}
local tip = { AddLine = function(_, t, r, g, b) lines[#lines + 1] = { t, r, g, b } end }
G.AddTooltip(tip, 100)
eq(#lines, 1, "tooltip: line added"); eq(lines[1][1], "Gear set: Tank (locked)", "tooltip: text")
eq(lines[1][2], 0.95, "tooltip: orange (aligned with border)"); eq(lines[1][3], 0.35, "tooltip: g")

-- a slot where the same item ID is in a non-set slot: exact slot wins on the location path
slots["0:4"] = 100
eq(table.concat(G.SetsFor(0, 4) or {}, ","), "Tank", "union: same item ID in another slot is marked via itemID")
slots["0:4"] = 200
-- itemID-only: item 300 is in set PvP by ID only (no location), equipped set irrelevant
itemIDs[2][2] = 300; slots["0:4"] = 300; G.Invalidate()
local b4 = Region(nil, "b4"); G.Update(b4, 0, 4)
eq(G.RingOn(b4), true, "union: itemID-only item gets a ring even when locations API works")
eq(table.concat(G.SetsFor(0, 4), ","), "PvP", "union: itemID-only set name")
-- slot match + itemID match from the other set: deduped union
itemIDs[2][3] = 100; G.Invalidate()
eq(table.concat(G.SetsFor(0, 1), ","), "Tank,PvP", "union: names from both methods, deduped")
itemIDs[2][3] = nil; itemIDs[2][2] = nil; slots["0:4"] = 200; G.Invalidate()

-- quest ring wins
ns.QuestItems = { RingColor = function(b) return b == b2 and "red" or nil end }
G.Update(b2, 0, 2)
eq(G.RingOn(b2), false, "quest ring wins: gear ring hidden"); eq(G.RingFrame(b2).shown, false, "quest ring wins: ring frame hidden")
ns.QuestItems = nil
G.Update(b2, 0, 2)
eq(G.RingOn(b2), true, "no quest ring: gear ring back")

-- item changes
slots["0:1"] = 102
G.Update(b1, 0, 1)
eq(G.RingOn(b1), true, "stale map until the next event (cached)")
G.Invalidate()
G.Update(b1, 0, 1)
eq(G.RingOn(b1), true, "location set still marks slot 0:1 (set remembers the slot)")
eq(refreshes >= 1, true, "invalidate queues a refresh")
slots["0:1"] = 100

-- off toggle
on = false
G.Update(b1, 0, 1)
eq(G.RingOn(b1), false, "off: ring removed"); eq(G.RingFrame(b1).shown, false, "off: ring frame hidden")
eq(G.AddTooltip(tip, 100), nil, "off: no tooltip") eq(#lines, 1, "off: no extra tooltip line")
on = true
G.Update(b1, 0, 1)
eq(G.RingOn(b1), true, "on again")
G.Update(b1, nil, nil)
eq(G.RingOn(b1), false, "button not on screen: ring removed")

-- itemID fallback (no GetItemLocations)
api.GetItemLocations = nil
G.Invalidate()
G.Update(b1, 0, 1); G.Update(b2, 0, 2); G.Update(b3, 0, 3)
eq(G.RingOn(b1), true, "ids: item 100 marked")
eq(G.RingOn(b2), true, "ids: item 101 marked")
eq(G.RingOn(b3), false, "ids: item 102 not marked")
eq(table.concat(G.SetsFor(0, 2), ", "), "Tank, PvP", "ids: both names")
local dbg = table.concat(G.DebugLines(), "\n")
eq(dbg:find("method: locations + itemIDs (union)", 1, true) ~= nil, true, "debug: method union")
eq(dbg:find("bag items matched: 2", 1, true) ~= nil, true, "debug: matched count")
eq(dbg:find("sets: 2 (Tank, PvP)", 1, true) ~= nil, true, "debug: set names")

-- no decoder -> itemIDs too
api.GetItemLocations = function(id) return locs[id] end
_G.EquipmentManager_UnpackLocation = nil
G.Invalidate()
G.Update(b1, 0, 1)
eq(G.RingOn(b1), true, "no decoder: falls back to item IDs")

-- API missing: nothing happens, debug says why
_G.C_EquipmentSet = nil
G.Invalidate()
G.Update(b1, 0, 1)
eq(G.RingOn(b1), false, "no API: no ring")
eq(G.TooltipLine(100), nil, "no API: no tooltip")
local d2 = table.concat(G.DebugLines(), "\n")
eq(d2:find("MISSING", 1, true) ~= nil, true, "no API: debug says missing")

-- erroring API does not raise
_G.C_EquipmentSet = { GetEquipmentSetIDs = function() error("boom") end }
G.Invalidate()
eq(pcall(G.Update, b1, 0, 1), true, "erroring API: no raise")

if fails == 0 then print("bags_gearsets_test: ok") else os.exit(1) end
