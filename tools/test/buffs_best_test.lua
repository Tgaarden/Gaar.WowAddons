-- LuaJIT stub test: GaarBuffsForever 1.14 best-spell choice (Best.lua) and the new priest families
-- (Divine Spirit, Shadow Protection) in PriestMage.lua, plus the druid's Gift of the Wild and the
-- paladin's Greater Blessing. Run: luajit tools/test/buffs_best_test.lua   (from the repo root)
local fails, checks = 0, 0
local function ok(n, cond) checks = checks + 1; if not cond then fails = fails + 1; print("FAIL " .. n) end end
local function eq(n, got, want)
    checks = checks + 1
    if got ~= want then fails = fails + 1; print("FAIL " .. n .. ": got " .. tostring(got) .. " want " .. tostring(want)) end
end

local S = { opts = { best = true, group = true, fort = true, spirit = true, shadowprot = true, ai = true, motw = true,
        thorns = false, thornsTank = false, bless = true, aura = false, fury = false },
    group = true, raid = false, bags = {}, known = {}, buffs = {}, usable = nil }

local ns = { modules = {} }
ns.Secret = function() return false end
ns.On = function(k) return S.opts[k] == true end
ns.Set = function(k, v) S.opts[k] = v end
ns.Toggle = function(arg, cur) if arg == "on" then return true elseif arg == "off" then return false end end
ns.Print = function() end
ns.InGroup = function() return S.group end
ns.InRaid = function() return S.raid end
ns.BagCount = function(item) return S.bags[item] end
ns.Eligible = function() return true end
ns.UnitGUIDPlain = function(u) return "G-" .. u end
ns.UnitClassFile = function(u) return S.classes and S.classes[u] or "PRIEST" end
ns.Threshold = function(_, d) return d end
ns.CheckReagent = function(low, checked, item, name) checked[#checked + 1] = { item = item, name = name } end
ns.Matches = function(b, spell) return spell and spell.ids and b.id and spell.ids[b.id] or false end
ns.LeftOf = function() return nil end
ns.Expiring = function() return false end
ns.ReadBuffs = function(u) return S.buffs[u] or {}, false end
ns.ResolveSpell = function(ids, label)
    local s = { ids = {}, label = label, order = ids, known = {} }
    for _, id in ipairs(ids) do s.ids[id] = true end
    for _, id in ipairs(ids) do
        if S.known[id] then s.knownID = id; s.value = label; s.known[id] = true; break end
    end
    return s
end
ns.MakeEntry = function(section, unit, spell, extra)
    return { section = section, unit = unit, spell = spell.value, spellLabel = spell.label, plainName = unit }
end
ns.ExpiringEntry = function(section, unit, spell, left, extra) local e = ns.MakeEntry(section, unit, spell); e.left = left; return e end
ns.FakeEntry = function(section, text, spell) return { section = section, fake = true } end
ns.AddMissing = function(entries, missing, e, key) e.key = key; entries[#entries + 1] = e; missing[key] = true end

local function load(f) assert(loadfile("addons/GaarBuffsForever/" .. f))("GaarBuffsForever", ns) end
load("Best.lua"); load("PriestMage.lua"); load("Druid.lua")
local B = ns.Best

-- C_Spell.IsSpellUsable fallback
_G.C_Spell = { IsSpellUsable = function() return S.usable end }

local function sol(spell) return { value = spell, label = spell, ids = {} } end
local single, group = sol("Arcane Intellect"), sol("Arcane Brilliance")

-- Prefer: needs option, known spells, a group and a reagent
S.bags = { [17020] = 3 }
ok("prefer: all met", B.Prefer(single, group, { 17020 }))
S.opts.best = false
ok("prefer off by option", not B.Prefer(single, group, { 17020 }))
S.opts.best = true
S.group = false
ok("prefer needs a group", not B.Prefer(single, group, { 17020 }))
S.group = true
ok("prefer needs the group spell", not B.Prefer(single, { }, { 17020 }))
ok("prefer needs the single spell", not B.Prefer({}, group, { 17020 }))
S.bags = { [17020] = 0 }
ok("no reagent -> single", not B.Prefer(single, group, { 17020 }))
S.bags = { [17028] = 0, [17029] = 2 }
ok("either candle counts", B.Prefer(single, group, { 17029, 17028 }))
S.bags = { [17028] = 4 }
ok("holy candle counts", B.Prefer(single, group, { 17029, 17028 }))
S.bags = {}
S.usable = true
ok("no bag count: usable spell -> group", B.Prefer(single, group, { 17020 }))
S.usable = false
ok("no bag count: not usable (reagent missing) -> single", not B.Prefer(single, group, { 17020 }))
S.usable = nil
ok("no answer at all -> single", not B.Prefer(single, group, nil))

-- Apply
local e = { spell = "Arcane Intellect", spellLabel = "Arcane Intellect (rank 3)", rank = 3, rankNote = "x" }
B.Apply(e, group, true)
eq("prefer: left = group", e.spell, "Arcane Brilliance")
eq("prefer: left text", e.leftText, "Left-click: Arcane Brilliance (party)")
eq("prefer: right = single", e.spell2, "Arcane Intellect")
ok("prefer: right label names the member", e.spell2Label:find("this member", 1, true) ~= nil)
eq("prefer: rank note dropped", e.rankNote, nil)
S.raid = true
e = { spell = "Arcane Intellect", spellLabel = "Arcane Intellect" }
B.Apply(e, group, true)
eq("raid wording", e.leftText, "Left-click: Arcane Brilliance (raid)")
S.raid = false
e = { spell = "Arcane Intellect", spellLabel = "Arcane Intellect" }
B.Apply(e, group, false)
eq("not preferred: left stays single", e.spell, "Arcane Intellect")
eq("not preferred: right = group", e.spell2, "Arcane Brilliance")
eq("not preferred: no left text", e.leftText, nil)
S.group = false
e = { spell = "Arcane Intellect", spellLabel = "Arcane Intellect" }
B.Apply(e, group, false)
eq("solo: no right-click group", e.spell2, nil)
S.group = true
eq("label: group while preferred", B.Label(single, group, true, "x"), "Arcane Brilliance")
eq("label: single otherwise", B.Label(single, group, false, "x"), "Arcane Intellect")

-- Priest: three families
local P = ns.modules.PRIEST
eq("priest options", #P.options, 3)
eq("priest option keys", P.options[1].key .. P.options[2].key .. P.options[3].key, "fortspiritshadowprot")
ok("priest slash spirit", P.Slash("spirit", "off") and S.opts.spirit == false)
S.opts.spirit = true
ok("priest slash shadowprot", P.Slash("shadowprot", "off") and S.opts.shadowprot == false)
S.opts.shadowprot = true
eq("priest slash unknown", P.Slash("ai", "off"), false)
-- knows PW:F and Divine Spirit (rank 1 + Prayer of Spirit), no Shadow Protection
S.known = { [1243] = true, [14752] = true, [27681] = true }
S.bags = { [17029] = 2 }
S.classes = { player = "PRIEST", party1 = "WARRIOR", party2 = "MAGE" }
P.ResolveSpells()
local function run(units)
    local entries, missing, stats = {}, {}, { units = 0, unknown = 0 }
    P.Check(units, {}, entries, missing, stats)
    return entries, missing, stats
end
local entries, missing, stats = run({ "player", "party1", "party2" })
local by = {}
for _, en in ipairs(entries) do by[en.section] = (by[en.section] or 0) + 1 end
eq("fort rows: all three", by.fort, 3)
eq("spirit rows: warrior skipped", by.spirit, 2)
eq("shadow not known: no rows", by.shadowprot, nil)
eq("fort left = single (no Prayer of Fortitude known)", entries[1].spell, "Power Word: Fortitude")
eq("fort no right-click", entries[1].spell2, nil)
ok("spirit prefers the prayer", P.Prefers("spirit"))
ok("fort does not", not P.Prefers("fort"))
local sec = P.Sections()
local titles = {}
for _, s2 in ipairs(sec) do titles[s2.key] = s2.title end
eq("header names the prayer", titles.spirit, "Missing Prayer of Spirit:")
eq("header single", titles.fort, "Missing Power Word: Fortitude:")
local spiritRow
for _, en in ipairs(entries) do if en.section == "spirit" then spiritRow = en break end end
eq("spirit left = Prayer of Spirit", spiritRow.spell, "Prayer of Spirit")
eq("spirit left text", spiritRow.leftText, "Left-click: Prayer of Spirit (party)")
eq("spirit right = Divine Spirit", spiritRow.spell2, "Divine Spirit")
-- group version also satisfies: Prayer of Spirit buff on the player
S.buffs = { player = { { id = 27681 } } }
entries = run({ "player" })
by = {}
for _, en in ipairs(entries) do by[en.section] = (by[en.section] or 0) + 1 end
eq("Prayer of Spirit satisfies Divine Spirit", by.spirit, nil)
S.buffs = {}
-- out of reagents: single-target, header single, right-click = prayer
S.bags = { [17029] = 0, [17028] = 0 }
entries = run({ "player" })
ok("no candle: not preferred", not P.Prefers("spirit"))
eq("no candle: header", (function() for _, s2 in ipairs(P.Sections()) do if s2.key == "spirit" then return s2.title end end end)(), "Missing Divine Spirit:")
for _, en in ipairs(entries) do if en.section == "spirit" then spiritRow = en end end
eq("no candle: left = single", spiritRow.spell, "Divine Spirit")
eq("no candle: right = prayer", spiritRow.spell2, "Prayer of Spirit")
-- option off
S.bags = { [17029] = 5 }
S.opts.best = false
entries = run({ "player" })
ok("best off: not preferred", not P.Prefers("spirit"))
S.opts.best = true
-- solo: not preferred
S.group = false
run({ "player" })
ok("solo: not preferred", not P.Prefers("spirit"))
S.group = true
-- one reagent line for the prayers
local low, checked = P.LowReagents()
eq("one reagent check for all prayers", #checked, 1)
eq("status lines", #P.StatusSpells(false), 6)
ok("status last mentions spirit", P.StatusLast({ units = 1, spirit = 2 }):find("Divine Spirit", 1, true) ~= nil)

-- Mage
local Mg = ns.modules.MAGE
S.known = { [1459] = true, [23028] = true }
S.bags = { [17020] = 1 }
S.buffs = {}
Mg.ResolveSpells()
local me, mm, ms = {}, {}, { units = 0, unknown = 0 }
Mg.Check({ "player" }, {}, me, mm, ms)
eq("mage: left = Arcane Brilliance", me[1].spell, "Arcane Brilliance")
eq("mage: header", Mg.Sections()[1].title, "Missing Arcane Brilliance:")

-- Druid: Gift of the Wild, reagent by the rank known
local D = ns.modules.DRUID
S.known = { [1126] = true, [21849] = true }
S.bags = { [17021] = 2 }
D.ResolveSpells()
local de, dm, ds = {}, {}, { units = 0, unknown = 0 }
D.Check({ "player" }, {}, de, dm, ds)
eq("druid: left = Gift of the Wild", de[1].spell, "Gift of the Wild")
eq("druid: right = Mark of the Wild", de[1].spell2, "Mark of the Wild")
eq("druid: header", D.Sections()[1].title, "Missing Gift of the Wild:")
S.bags = { [17021] = 0 }
de, dm, ds = {}, {}, { units = 0, unknown = 0 }
D.Check({ "player" }, {}, de, dm, ds)
eq("druid: no Wild Berries -> Mark of the Wild", de[1].spell, "Mark of the Wild")
eq("druid: right = Gift", de[1].spell2, "Gift of the Wild")
eq("druid: header single", D.Sections()[1].title, "Missing Mark of the Wild:")
S.known = { [1126] = true, [21849] = true, [21850] = true }
S.bags = { [17021] = 5, [17026] = 0 }
D.ResolveSpells()
de, dm, ds = {}, {}, { units = 0, unknown = 0 }
D.Check({ "player" }, {}, de, dm, ds)
eq("druid: rank 2 needs Thornroot", de[1].spell, "Mark of the Wild")
S.bags = { [17021] = 0, [17026] = 1 }
de, dm, ds = {}, {}, { units = 0, unknown = 0 }
D.Check({ "player" }, {}, de, dm, ds)
eq("druid: Thornroot -> Gift", de[1].spell, "Gift of the Wild")

print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
