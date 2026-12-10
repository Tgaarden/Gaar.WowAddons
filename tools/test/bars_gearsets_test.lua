-- GaarBarsForever GearSets.lua (1.9.0) in a stub client: an action button holding an Equipment
-- Manager set shows the orange gear-set border only while that set is equipped.
-- Run from the repo root: luajit tools/test/bars_gearsets_test.lua
local passes, fails = 0, 0
local function check(cond, msg)
    if cond then passes = passes + 1 else fails = fails + 1; print("FAIL " .. msg) end
end

local combat, on = false, true
local actions = {}            -- slot -> { kind, id }
local sets = { Feral = { id = 1, equipped = true }, Resto = { id = 2, equipped = false } }
local timers = {}

local function Tex(parent)
    local t = { shown = true, parent = parent }
    function t:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
    function t:SetPoint() end
    function t:SetWidth() end
    function t:SetSize() end
    function t:SetHeight() end
    function t:Show() self.shown = true end
    function t:Hide() self.shown = false end
    return t
end
local function Button(slot)
    local b = { action = slot, textures = {} }
    function b:GetWidth() return 36 end
    function b:GetFrameLevel() return 5 end
    function b:CreateTexture(_, layer, _, sub)
        local t = Tex(self); t.layer, t.sub = layer, sub
        self.textures[#self.textures + 1] = t
        return t
    end
    return b
end

local frameHandlers, registered = nil, {}
local G = setmetatable({}, { __index = _G })
G._G = G
G.InCombatLockdown = function() return combat end
G.GetActionInfo = function(s) local a = actions[s]; if a then return a[1], a[2] end end
G.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
G.CreateFrame = function(_, _, parent)
    local f = { parent = parent, shown = true, w = 0, level = 0, textures = {} }
    function f:RegisterEvent(e) registered[e] = true end
    function f:SetScript(_, fn) frameHandlers = fn end
    function f:SetSize(w) self.w = w end
    function f:SetPoint() end
    function f:SetFrameLevel(l) self.level = l end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    function f:CreateTexture(_, layer, _, sub)
        local t = Tex(self); t.layer, t.sub = layer, sub
        function t:SetTexture(p) self.file = p end
        function t:SetBlendMode(m) self.blend = m end
        function t:SetVertexColor(r, g, b) self.rgb = { r, g, b } end
        function t:SetAlpha(a) self.alpha = a end
        self.textures[#self.textures + 1] = t
        return t
    end
    if parent then parent.frames = parent.frames or {}; parent.frames[#parent.frames + 1] = f end
    return f
end
local function byName(n) for id, s in pairs(sets) do if id == n then return s end end end
G.C_EquipmentSet = {
    GetEquipmentSetID = function(name) local s = byName(name); return s and s.id end,
    GetEquipmentSetIDs = function() return { 1, 2 } end,
    GetEquipmentSetInfo = function(id)
        for name, s in pairs(sets) do
            if s.id == id then return name, 1, id, s.equipped, 3, 3, 0, 0, 0 end
        end
    end,
}
local btns = {}
for i = 1, 12 do btns[i] = Button(i); G["ActionButton" .. i] = btns[i] end
for i = 1, 12 do G["MultiBarBottomLeftButton" .. i] = Button(60 + i) end
local failed
local NS = { Bars = { On = function(k) return on end, InCombat = function() return combat end,
    Fail = function(w, e) failed = w .. ": " .. tostring(e) end, Print = function() end } }

local fh = assert(io.open("addons/GaarBarsForever/GearSets.lua")); local src = fh:read("*a"); fh:close()
local chunk = assert(loadstring(src, "@GearSets.lua")); setfenv(chunk, G)
chunk("GaarBarsForever", NS)
local GS = NS.GearSets

local function flush() local t = timers; timers = {}; for _, f in ipairs(t) do f() end end
local function ring(b) return GS.RingOn(b) end

actions[1] = { "equipmentset", "Feral" }   -- equipped
actions[2] = { "equipmentset", "Resto" }   -- not equipped
actions[3] = { "spell", 5487 }             -- not a set
actions[61] = { "equipmentset", "Feral" }  -- another bar
actions[4] = { "equipmentset", "Gone" }    -- deleted set
GS.Refresh()
check(ring(btns[1]), "equipped set -> border shown")
check(not ring(btns[2]), "unequipped set -> no border")
check(not ring(btns[3]), "spell -> no border")
check(not ring(btns[4]), "unknown set -> no border")
check(ring(G.MultiBarBottomLeftButton1), "other bar covered")
check(not ring(btns[5]), "empty slot -> no border")

-- look: the quest ring: child frame at level+3, 1.8x, 2 stacked ADD layers of UI-ActionButton-Border
check(#btns[1].textures == 0, "no textures on the button itself")
local rf = btns[1].frames[1]
check(#btns[1].frames == 1 and rf.parent == btns[1], "one ring frame, child of the button")
check(rf.w == 36 * 1.8 and rf.level == 8, "1.8x the button, frame level +3")
check(#rf.textures == GS.LAYERS and GS.LAYERS == 2, "two stacked layers")
for i, tx in ipairs(rf.textures) do
    check(tx.file == "Interface\\Buttons\\UI-ActionButton-Border", "layer " .. i .. " texture")
    check(tx.blend == "ADD", "layer " .. i .. " ADD blend")
    check(tx.alpha == 0.7, "layer " .. i .. " alpha 0.7 (softer glow)")
    check(tx.layer == "OVERLAY" and tx.sub == i, "layer " .. i .. " OVERLAY sublevel " .. i)
    check(tx.rgb[1] == 0.95 and tx.rgb[2] == 0.35 and tx.rgb[3] == 0, "layer " .. i .. " colour")
end
check(rf.shown, "ring frame shown")

-- events: swap sets
check(registered.EQUIPMENT_SWAP_FINISHED and registered.ACTIONBAR_PAGE_CHANGED
    and registered.UPDATE_SHAPESHIFT_FORM and registered.EQUIPMENT_SETS_CHANGED, "events registered")
sets.Feral.equipped, sets.Resto.equipped = false, true
frameHandlers(nil, "EQUIPMENT_SWAP_FINISHED"); flush()
check(not ring(btns[1]) and ring(btns[2]), "swap moves the border")
check(not btns[1].frames[1].shown, "ring frame hidden again")

-- druid form paging: slot 1 now holds another action
actions[1] = { "spell", 1 }
frameHandlers(nil, "UPDATE_SHAPESHIFT_FORM"); flush()
check(not ring(btns[1]), "paged away -> no border")
actions[1] = { "equipmentset", "Feral" }; sets.Feral.equipped = true
frameHandlers(nil, "ACTIONBAR_SLOT_CHANGED"); flush()
check(ring(btns[1]), "slot changed back -> border")

-- combat: existing rings update, new rings wait
combat = true
sets.Feral.equipped = false
frameHandlers(nil, "PLAYER_EQUIPMENT_CHANGED"); flush()
check(not ring(btns[1]), "hidden in combat")
btns[7].textures = {}; actions[7] = { "equipmentset", "Resto" }
frameHandlers(nil, "ACTIONBAR_SLOT_CHANGED"); flush()
check(not ring(btns[7]) and not btns[7].frames, "no texture created in combat")
combat = false
frameHandlers(nil, "PLAYER_REGEN_ENABLED"); flush()
check(ring(btns[7]), "built after combat")

-- toggle off
on = false
GS.Apply()
local any = false
for _, b in ipairs(btns) do if ring(b) then any = true end end
check(not any and not ring(G.MultiBarBottomLeftButton1), "toggle off -> all hidden")
on = true
GS.Apply()
check(ring(btns[2]), "toggle on -> back")

-- defensive: no API / numeric set id
G.C_EquipmentSet = nil
GS.Refresh()
check(not ring(btns[2]) and not failed, "no API -> no border, no error")
G.C_EquipmentSet = { GetEquipmentSetInfo = function(id) return "X", 1, id, id == 2, 0 end }
actions[8] = { "equipmentset", 2 }
GS.Refresh()
check(ring(btns[8]), "numeric set id accepted")
check(not failed, "no errors caught: " .. tostring(failed))

print(string.format("%d passed, %d failed", passes, fails))
os.exit(fails == 0 and 0 or 1)
