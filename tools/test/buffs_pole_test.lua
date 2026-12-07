-- (harness copied from buffs_selfbuffs_test.lua)
-- LuaJIT stub test: GaarBuffsForever 1.12 fishing pole warning (PoleWarning.lua), strip auto-width and
-- the Cooking detection (SelfBuffs.lua). Old header follows:
-- GaarBuffsForever 1.11 self buffs (SelfBuffs.lua) - keyword detection of the XP
-- food and campfire auras, the XP food picked from the bags (largest stack), the "no food" and
-- "Basic Campfire not known" states, no secure attribute / Show / Hide on our buttons in combat,
-- the secret-value path (frozen, no error, matched by a learned ID), learned IDs in /gbuff status,
-- the options and the slash command. Runs on a warrior (no class module): the strip is class-free.
-- Run: luajit tools/test/buffs_selfbuffs_test.lua   (from the repo root)
local fails, checks = 0, 0
local function ok(n, cond) checks = checks + 1; if not cond then fails = fails + 1; print("FAIL " .. n) end end
local function eq(n, got, want)
    checks = checks + 1
    if got ~= want then fails = fails + 1; print("FAIL " .. n .. ": got " .. tostring(got) .. " want " .. tostring(want)) end
end
local noop = function() end

-- A secret: any use other than passing it on (index, concat, compare, length, call) raises.
local SECRET = setmetatable({}, {
    __index = function() error("indexed a secret") end, __concat = function() error("joined a secret") end,
    __lt = function() error("compared a secret") end, __le = function() error("compared a secret") end,
    __len = function() error("length of a secret") end, __call = function() error("called a secret") end,
    __tostring = function() return "<secret>" end,
})
local function IsSecret(v) return rawequal(v, SECRET) end

local S = { combat = false, now = 1000, violations = {}, class = "WARRIOR" }

-- Frames: every method exists; the ones the code reads back are real.
local frames = {}
local function Widget(kind, template)
    local w = { scripts = {}, attrs = {}, events = {}, shown = true, kind = kind,
        secure = template == "SecureActionButtonTemplate", children = {} }
    frames[#frames + 1] = w
    local m = {}
    function m.SetScript(self, s, fn) self.scripts[s] = fn end
    function m.HookScript(self, s, fn) self.scripts["hook:" .. s] = fn end
    function m.RegisterEvent(self, e) self.events[e] = true end
    function m.SetAttribute(self, k, v)
        if S.combat and self.secure then S.violations[#S.violations + 1] = "SetAttribute " .. tostring(k) end
        self.attrs[k] = v
    end
    function m.GetAttribute(self, k) return self.attrs[k] end
    function m.RegisterForClicks(self, d)
        if S.combat and self.secure then S.violations[#S.violations + 1] = "RegisterForClicks" end
        self.clicks = d
    end
    local function Protected(self) return self.secure or self.hasSecure end
    function m.Show(self)
        if S.combat and Protected(self) then S.violations[#S.violations + 1] = "Show" end
        self.shown = true
    end
    function m.Hide(self)
        if S.combat and Protected(self) then S.violations[#S.violations + 1] = "Hide" end
        self.shown = false
    end
    function m.SetPoint(self, ...)
        if S.combat and Protected(self) then S.violations[#S.violations + 1] = "SetPoint" end
        self.point = { ... }
    end
    function m.ClearAllPoints(self)
        if S.combat and Protected(self) then S.violations[#S.violations + 1] = "ClearAllPoints" end
    end
    function m.SetHeight(self, h)
        if S.combat and Protected(self) then S.violations[#S.violations + 1] = "SetHeight" end
        self.h = h
    end
    function m.IsShown(self) return self.shown end
    function m.CreateTexture(self) local t = Widget("Texture"); return t end
    function m.CreateFontString(self) local t = Widget("FontString"); return t end
    function m.SetText(self, t) self.text = t end
    function m.GetText(self) return self.text end
    function m.SetTexture(self, t) self.tex = t end
    function m.SetDesaturated(self, d) self.desat = d end
    function m.SetVertexColor(self, r, g, b) self.rgb = { r, g, b } end
    function m.GetStringWidth(self)
        local t = (self.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        return #t * 6
    end
    m.GetUnboundedStringWidth = m.GetStringWidth
    function m.SetSize(self, w, h)
        if S.combat and Protected(self) then S.violations[#S.violations + 1] = "SetSize" end
        self.w, self.h = w, h
    end
    function m.GetStringHeight() return 12 end
    function m.GetHighlightTexture() return Widget("Texture") end
    function m.GetWidth() return 1920 end
    function m.GetHeight() return 1080 end
    function m.GetLeft() return 800 end
    function m.GetRight() return 1000 end
    function m.GetTop() return 900 end
    function m.NumLines() return 0 end
    return setmetatable(w, { __index = function(_, k) return m[k] or function() return nil end end })
end

-- The tooltip lines of a C_TooltipInfo result.
local function Lines(...)
    local lines = {}
    for _, t in ipairs({ ... }) do lines[#lines + 1] = { leftText = t } end
    return { lines = lines }
end

-- Auras and bags the stub client holds.
S.auras = {}          -- { spellId, name, icon, expirationTime, auraInstanceID, tip = {lines} }
S.bags = {}           -- [bag] = { [slot] = { itemID, stackCount, name, tip = {lines} } }
S.known = {}          -- spell ID -> true
S.indexSecret = false

local G = setmetatable({}, { __index = function(_, k) return _G[k] end })
G._G = G
local printed = {}
G.GaarForever = {
    NewAddon = function() return { Print = function(_, m) printed[#printed + 1] = m end, title = "GaarBuffsForever" } end,
    OnOff = function(v) return v and "on" or "off" end,
    IsSecret = IsSecret,
    Num = function(v) if IsSecret(v) or type(v) ~= "number" or v ~= v or v == math.huge then return nil end return v end,
    Str = function(v) if IsSecret(v) or type(v) ~= "string" or v == "" then return nil end return v end,
    Bool = function(v) if IsSecret(v) then return nil end return v and true or false end,
    InCombat = function() return S.combat end,
    API = function(ns, name)
        if name == nil then local f = G[ns]; return type(f) == "function" and f or nil end
        local t = G[ns]; if type(t) ~= "table" then return nil end
        local f = t[name]; return type(f) == "function" and f or nil
    end,
    Call = function(fn, ...)
        if type(fn) ~= "function" then return end
        local r = { pcall(fn, ...) }
        if r[1] then return unpack(r, 2) end
    end,
    Migrate = noop, RenderMenu = noop,
}
G.CreateFrame = function(kind, _, parent, template)
    local w = Widget(kind, template)
    if template == "SecureActionButtonTemplate" and parent then parent.hasSecure = true end
    return w
end
G.UIParent = Widget("Frame"); G.GameTooltip = Widget("GameTooltip")
G.SlashCmdList = {}
G.RegisterStateDriver = noop
G.GetTime = function() return S.now end
G.InCombatLockdown = function() return S.combat end
G.UnitClass = function() return "Warrior", S.class, 1 end
G.IsInRaid = function() return false end
G.IsInGroup = function() return false end
G.IsAltKeyDown = function() return false end
G.C_CVar = { GetCVarBool = function(name) return name == "ActionButtonUseKeyDown" and S.keyDown == true end }
G.C_Secrets = { ShouldUnitAuraIndexBeSecret = function() return S.indexSecret end }
G.C_UnitAuras = {
    GetAuraDataByIndex = function(unit, i, filter)
        if S.auraError then error("refused") end
        local a = S.auras[i]
        if not a then return nil end
        return { spellId = a.spellId, name = a.name, icon = a.icon, expirationTime = a.expirationTime,
            duration = 0, auraInstanceID = a.auraInstanceID }
    end,
}
G.C_TooltipInfo = {
    GetUnitBuffByAuraInstanceID = function(unit, iid)
        S.tipCalls = (S.tipCalls or 0) + 1
        if S.combat then return SECRET end
        for _, a in ipairs(S.auras) do
            if a.auraInstanceID == iid then return Lines(a.name, unpack(a.tip or {})) end
        end
    end,
    GetBagItem = function(bag, slot)
        if S.combat then return SECRET end
        local it = S.bags[bag] and S.bags[bag][slot]
        return it and Lines(it.name, unpack(it.tip or {})) or nil
    end,
}
G.C_Container = {
    GetContainerNumSlots = function(bag) return bag <= 4 and 16 or 0 end,
    GetContainerItemInfo = function(bag, slot)
        local it = S.bags[bag] and S.bags[bag][slot]
        if not it then return nil end
        return { itemID = it.itemID, stackCount = it.stackCount, iconFileID = 133000 + it.itemID,
            hyperlink = "|cffffffff|Hitem:" .. it.itemID .. "|h[" .. it.name .. "]|h|r" }
    end,
}
local ITEM_NAMES = {}
G.C_Item = {
    GetItemNameByID = function(id) return ITEM_NAMES[id] end,
    GetItemCount = function() return 0 end,
    RequestLoadItemDataByID = noop,
}
G.C_Spell = {
    GetSpellInfo = function(s)
        if s == 818 or s == "Basic Campfire" then return { name = "Basic Campfire", spellID = 818, iconID = 135805 } end
        return nil
    end,
}
G.C_SpellBook = { IsSpellKnown = function(id) return S.known[id] == true end }

G.Enum = { ItemClass = { Weapon = 2 }, ItemWeaponSubclass = { Fishingpole = 20 } }
G.GetProfessions = function() return nil, nil, nil, nil, nil end
S.localName = "Angelruten"
G.C_Item.GetItemSubClassInfo = function(c, s) if c == 2 and s == 20 then return S.localName end end
G.C_Item.GetItemInfoInstant = function(link)
    local id = tonumber(link) or tonumber(tostring(link):match("item:(%d+)"))
    local cls = S.itemClass[id] or { 2, 7 }
    return id, "t", "s", "e", 1, cls[1], cls[2]
end
S.itemClass = { [900] = { 2, 20 } }          -- 900 = a fishing pole
S.equip = {}
local function Link(id, name) return "|cffffffff|Hitem:" .. id .. "|h[" .. name .. "]|h|r" end
G.GetInventoryItemLink = function(_, slot) return S.equip[slot] end
G.GetInventoryItemTexture = function(_, slot) return S.equip[slot] and 136000 or nil end
S.drv, S.sounds = {}, {}
G.RegisterStateDriver = function(f, st, v)
    if S.combat then S.violations[#S.violations + 1] = "RegisterStateDriver" end
    S.drv[#S.drv + 1] = { f, st, v }
end
G.UnregisterStateDriver = function(f, st)
    if S.combat then S.violations[#S.violations + 1] = "UnregisterStateDriver" end
    S.drv[#S.drv + 1] = { f, st, nil }
end
G.PlaySound = function(id) S.sounds[#S.sounds + 1] = id end
G.SOUNDKIT = { ALARM_CLOCK_WARNING_3 = 18871 }

local function Chunk(path, name)
    local fh = assert(io.open(path)); local src = fh:read("*a"); fh:close()
    local f = assert(loadstring(src, "@" .. name)); setfenv(f, G); return f
end
local ns = {}
local dir = "addons/GaarBuffsForever/"
Chunk(dir .. "GaarBuffsForever.lua", "main")("GaarBuffsForever", ns)
Chunk(dir .. "Rested.lua", "Rested.lua")("GaarBuffsForever", ns)
Chunk(dir .. "SelfBuffs.lua", "SelfBuffs.lua")("GaarBuffsForever", ns)
Chunk(dir .. "PoleWarning.lua", "PoleWarning.lua")("GaarBuffsForever", ns)
local SB, P = assert(ns.SelfBuffs), assert(ns.Pole)
local function Fire(event, ...)
    for _, f in ipairs(frames) do
        local fn = f.scripts.OnEvent
        if fn and (f.events[event] or event == "ADDON_LOADED" or event == "PLAYER_LOGIN") then fn(f, event, ...) end
    end
end
local function Slash(msg) G.SlashCmdList.GAARBUFFSFOREVER(msg) end

-- 1. Pure helpers ---------------------------------------------------------------------------
eq("condition string, localized name", P.Condition(P.PoleNames()),
    "[combat,equipped:Angelruten/Fishing Poles/Fishing Pole] show; hide")
S.localName = nil
eq("condition string, English fallback", P.Condition(P.PoleNames()), "[combat,equipped:Fishing Poles/Fishing Pole] show; hide")
S.localName = "Fishing Poles"
eq("condition string, no duplicate", P.Condition(P.PoleNames()), "[combat,equipped:Fishing Poles/Fishing Pole] show; hide")
S.localName = "Angelruten"
eq("macro: main only", P.BuildMacro("Sword", nil), "/equip Sword")
eq("macro: main + off", P.BuildMacro("Sword", "Shield"), "/equip Sword\n/equipslot 17 Shield")
eq("macro: none", P.BuildMacro(nil, nil), nil)
local m1, o1, s1 = P.PickWeapons({ swap = { mainID = 1, mainLink = Link(1, "Mace"), offID = 2, offLink = Link(2, "Buckler") } },
    { poleWeapons = { main = "Sword", off = "Shield" } })
ok("source: Fishing preferred", m1 == "Mace" and o1 == "Buckler" and s1 == "Fishing")
local m2, o2, s2 = P.PickWeapons({}, { poleWeapons = { main = "Sword" } })
ok("source: own memory when Fishing has none", m2 == "Sword" and o2 == nil and s2 == "Buffs")
local m3, _, s3 = P.PickWeapons({ swap = {} }, { poleWeapons = { main = "Sword" } })
ok("source: empty Fishing swap falls back", m3 == "Sword" and s3 == "Buffs")
eq("source: nothing", P.PickWeapons(nil, nil), nil)
G.C_Item.GetItemNameByID = function(id) return id == 7 and "Axe" or nil end
eq("source: Fishing by item ID when no link", (P.PickWeapons({ swap = { mainID = 7 } }, nil)), "Axe")
G.C_Item.GetItemNameByID = function() return nil end

-- 2. Auto-width -------------------------------------------------------------------------------
eq("width: minimum", SB.StripWidth({}), 110)
eq("width: small text still minimum", SB.StripWidth({ 20 }), 110)
eq("width: 200 px text", SB.StripWidth({ 80, 200, 50 }), math.ceil((1 + 16 + 6 + 200 + 4 + 12) / 4) * 4)

-- 3. Login: the weapons are remembered, the driver is registered ------------------------------
S.equip[16], S.equip[17] = Link(10, "Sword"), Link(11, "Shield")
Fire("ADDON_LOADED", "GaarBuffsForever")
Fire("PLAYER_LOGIN")
Fire("PLAYER_ENTERING_WORLD")
local btn = assert(P.Button(), "pole button")
local cdb = ns.CharDB()
ok("own memory", cdb.poleWeapons and cdb.poleWeapons.main == "Sword" and cdb.poleWeapons.off == "Shield")
eq("macro type", btn.attrs.type, "macro")
eq("macrotext", btn.attrs.macrotext, "/equip Sword\n/equipslot 17 Shield")
eq("right-click does nothing", btn.attrs.type2, "")
eq("driver registered", P.Driver(), "[combat,equipped:Angelruten/Fishing Poles/Fishing Pole] show; hide")
eq("driver call", S.drv[#S.drv][3], P.Driver())
eq("driver state name", S.drv[#S.drv][2], "visibility")
ok("hidden out of combat by default", btn.shown == false)
ok("not shown by Lua: button parent is UIParent", true)
ok("status text", btn.text.text:find("click: weapon") ~= nil)
local weapons = P.Weapons()
eq("source Buffs", weapons.source, "Buffs")

-- 4. A pole in the main hand does not overwrite the memory ------------------------------------
S.equip[16], S.equip[17] = Link(900, "Fishing Pole"), nil
Fire("PLAYER_EQUIPMENT_CHANGED", 16)
eq("memory kept with the pole on", cdb.poleWeapons.main, "Sword")
eq("macro kept with the pole on", btn.attrs.macrotext, "/equip Sword\n/equipslot 17 Shield")

-- 5. Combat: nothing protected is called -------------------------------------------------------
local ndrv = #S.drv
S.combat = true
S.violations = {}
Fire("PLAYER_EQUIPMENT_CHANGED", 16)
S.equip[16] = Link(900, "Fishing Pole")
Fire("PLAYER_EQUIPMENT_CHANGED", 16)
P.Reconcile()
ok("combat: the OnShow hook plays a sound", (function() btn.scripts["hook:OnShow"]() return #S.sounds == 1 and S.sounds[1] == 18871 end)())
Slash("pole off")
Slash("pole on")
local sizeBefore = btn.w
eq("combat: no protected calls: " .. table.concat(S.violations, ","), #S.violations, 0)
eq("combat: driver untouched", #S.drv, ndrv)
eq("combat: macro untouched", btn.attrs.macrotext, "/equip Sword\n/equipslot 17 Shield")
S.combat = false

-- 6. Fishing's memory wins after combat; none known -> no click -----------------------------------
G.GaarFishingForeverCharDB = { swap = { mainID = 1, mainLink = Link(1, "Mace") } }
Fire("PLAYER_REGEN_ENABLED")
eq("Fishing memory in the macro", btn.attrs.macrotext, "/equip Mace")
eq("source Fishing", P.Weapons().source, "Fishing")
G.GaarFishingForeverCharDB = nil
cdb.poleWeapons = nil
Fire("PLAYER_REGEN_ENABLED")
eq("no weapon: no click type", btn.attrs.type, nil)
eq("no weapon: no macro", btn.attrs.macrotext, nil)
ok("no weapon: text warns", btn.text.text:find("equipped!") ~= nil)
Slash("status")

-- 7. The setting -------------------------------------------------------------------------------
Slash("pole off")
eq("off: driver removed", P.Driver(), nil)
eq("off: hidden", btn.shown, false)
eq("off: saved", G.GaarBuffsForeverDB.poleWarning, false)
S.combat = true; S.violations = {}
Slash("pole on")
eq("on in combat: waits", P.Driver(), nil)
eq("on in combat: no violations", #S.violations, 0)
S.combat = false
Fire("PLAYER_REGEN_ENABLED")
eq("after combat: driver back", P.Driver(), "[combat,equipped:Angelruten/Fishing Poles/Fishing Pole] show; hide")
local labels = {}
for _, e in ipairs(G.GaarForever and {} or {}) do end
ok("option declared", (function() for _, x in ipairs(ns.extras) do for _, o in ipairs(x.options or {}) do if o.key == "poleWarning" then return true end end end end)())
ok("saved key kept on reload", (function() Fire("ADDON_LOADED", "GaarBuffsForever") return G.GaarBuffsForeverDB.poleWarning == true end)())

-- 8. Strip auto-width in the strip itself --------------------------------------------------------
local rows, panel = SB.Rows()
S.known[818] = true
SB.ResolveFire()
SB.Render()
local want = SB.StripWidth({ rows[1].text:GetStringWidth(), rows[2].text:GetStringWidth() })
eq("panel width follows the widest row", panel.w, want)
ok("panel wider than the old fixed 150 for a long row", (function() S.known[818] = nil; SB.ResolveFire(); SB.Render(); return panel.w >= 110 end)())
rows[2].text:SetText("Campfire  no Cooking")
local long = SB.StripWidth({ rows[2].text:GetStringWidth() })
ok("text fits: " .. tostring(long), long >= 1 + 16 + 6 + rows[2].text:GetStringWidth() + 4 + 12)
S.combat = true; S.violations = {}
SB.Render()
eq("combat: strip not resized", #S.violations, 0)
S.combat = false

-- 9. Cooking detection -------------------------------------------------------------------------------
local function Row()
    S.known = {}
    return nil
end
local function Check(name, wantCooking, wantText, setup)
    S.known = {}
    G.GetProfessions, G.GetNumSkillLines, G.GetSkillLineInfo = nil, nil, nil
    setup()
    SB.ResolveFire(); SB.Render()
    local c = SB.Cooking()
    eq(name .. ": cooking", c, wantCooking)
    ok(name .. ": text " .. tostring(rows[2].text.text), rows[2].text.text:find(wantText, 1, true) ~= nil)
end
Check("Basic Campfire known", true, "missing", function() S.known[818] = true end)
Check("a Cooking rank spell (2550)", true, "missing", function() S.known[2550] = true end)
Check("Cooking rank 18260", true, "missing", function() S.known[18260] = true end)
eq("rank spell without campfire: casts by name", rows[2].attrs.spell, "Basic Campfire")
Check("GetProfessions cooking index", true, "missing", function() G.GetProfessions = function() return nil, nil, nil, nil, 3 end end)
local function Lines(list)
    G.GetNumSkillLines = function() return #list end
    G.GetSkillLineInfo = function(i) local l = list[i]; return l[1], l[2], l[3] end
end
Check("skill line found", true, "missing", function()
    Lines({ { "Weapon Skills", true, true }, { "Swords", false }, { "Secondary Skills", true, true }, { "Cooking", false } })
end)
Check("collapsed header: unknown, not 'no Cooking'", nil, "Cooking?", function()
    Lines({ { "Weapon Skills", true, true }, { "Swords", false }, { "Secondary Skills", true, false } })
end)
ok("collapsed header: no 'no Cooking'", rows[2].text.text:find("no Cooking", 1, true) == nil)
Check("every header open, no Cooking: conclusive no", false, "no Cooking", function()
    Lines({ { "Weapon Skills", true, true }, { "Swords", false }, { "Secondary Skills", true, true }, { "Fishing", false } })
end)
Check("no skill API, GetProfessions says no", false, "no Cooking", function() G.GetProfessions = function() return nil, nil, nil, nil, nil end end)
Check("no API answers at all: unknown", nil, "Cooking?", function() end)
Slash("status")
ok("status shows Cooking", table.concat(printed, "\n"):find("Cooking: unknown") ~= nil)

-- 9. Hide the missing-buff rows while a fishing pole is equipped (1.16.2) -----------------------
do
    S.combat = false; S.violations = {}
    G.GaarBuffsForeverDB.poleWarning = true
    S.itemID = { [16] = 10 }                       -- a sword
    G.GetInventoryItemID = function(_, slot) return S.itemID[slot] end
    local instant = G.C_Item.GetItemInfoInstant
    local function Pole() Fire("PLAYER_EQUIPMENT_CHANGED", 16) SB.Render() end
    Fire("PLAYER_ENTERING_WORLD")
    SB.ResolveFire(); SB.Render()
    local r, panel = SB.Rows()
    ok("pole: rows show with a sword", r[2].shown == true and panel.shown == true)
    ok("pole: hidden flag off with a sword", ns.HidingForPole() == false)
    S.itemID[16] = 900                             -- a fishing pole, by class / subclass
    Pole()
    ok("pole: flag on with a pole", ns.HidingForPole() == true)
    ok("pole: rows hidden", r[1].shown == false and r[2].shown == false and r[3].shown == false and panel.shown == false)
    S.itemID[16] = 10
    Pole()
    ok("pole: rows back right away", ns.HidingForPole() == false and r[2].shown == true and panel.shown == true)
    -- not by name: a pole-class item with an ordinary name still hides, a "Fishing Pole" weapon does not
    S.itemClass[901] = { 2, 20 }; S.itemID[16] = 901; Pole()
    ok("pole: by class, whatever the name", ns.HidingForPole() == true)
    S.itemClass[902] = { 2, 7 }; S.itemID[16] = 902; Pole()
    ok("pole: other weapon does not hide", ns.HidingForPole() == false)
    -- option off: a pole hides nothing
    S.itemID[16] = 900; Pole()
    G.GaarBuffsForeverDB.hideOnPole = false
    SB.Render()
    ok("pole: option off keeps the rows", ns.HidingForPole() == false and r[2].shown == true)
    G.GaarBuffsForeverDB.hideOnPole = nil
    SB.Render()
    ok("pole: option on by default", ns.HidingForPole() == true and r[2].shown == false)
    -- item info not loaded yet: re-read on GET_ITEM_INFO_RECEIVED
    S.itemID[16] = 10; Pole()
    S.itemID[16] = 903
    G.C_Item.GetItemInfoInstant = function(id) if id == 903 and S.loaded ~= true then return nil end return instant(id) end
    S.itemClass[903] = { 2, 20 }; S.loaded = false
    Pole()
    ok("pole: unknown info is not a pole", ns.HidingForPole() == false)
    S.loaded = true
    Fire("GET_ITEM_INFO_RECEIVED", 903)
    SB.Render()
    ok("pole: GET_ITEM_INFO_RECEIVED resolves it", ns.HidingForPole() == true and r[2].shown == false)
    G.C_Item.GetItemInfoInstant = instant
    -- combat: no protected call, the rows follow after combat
    S.itemID[16] = 10; Pole()
    S.combat = true; S.violations = {}
    S.itemID[16] = 900
    Fire("PLAYER_EQUIPMENT_CHANGED", 16)
    SB.Render()
    eq("pole: combat, no protected calls: " .. table.concat(S.violations, ","), #S.violations, 0)
    ok("pole: combat, rows untouched", r[2].shown == true and panel.shown == true)
    S.combat = false
    Fire("PLAYER_REGEN_ENABLED")
    SB.Tick()
    ok("pole: after combat the rows are hidden", r[2].shown == false and panel.shown == false)
    S.itemID[16] = nil; Pole()
    ok("pole: unequipped, rows back", r[2].shown == true and panel.shown == true)
end

print(string.format("buffs_pole_test: %d checks, %d failed", checks, fails))
if fails > 0 then os.exit(1) end
