-- LuaJIT stub test: GaarBuffsForever 1.17 paladin "last used" blessing on yourself (Paladin.lua):
-- your own blessing on you is remembered per character, your row then asks for it with
-- "(last used)", the class assignment counts before that, other members keep their class's, a
-- tank never gets Salvation, Bind drops a bad saved value, and /gbuff status names it.
-- Run: luajit tools/test/buffs_paladin_lastbless_test.lua   (from the repo root)
local fails, checks = 0, 0
local function ok(n, cond) checks = checks + 1; if not cond then fails = fails + 1; print("FAIL " .. n) end end
local function eq(n, got, want)
    checks = checks + 1
    if got ~= want then fails = fails + 1; print("FAIL " .. n .. ": got " .. tostring(got) .. " want " .. tostring(want)) end
end

local S = { opts = { best = false, group = true, bless = true, aura = false, fury = false },
    group = true, raid = false, bags = {}, known = {}, buffs = {}, db = {}, char = {},
    classes = { player = "PALADIN", party1 = "WARRIOR" } }

local ns = { modules = {} }
ns.On = function(k) return S.opts[k] == true end
ns.Set = function(k, v) S.opts[k] = v end
ns.Toggle = function(arg) if arg == "on" then return true elseif arg == "off" then return false end end
ns.OnOff = function(v) return v and "on" or "off" end
ns.Print = function() end
ns.Refresh = function() end
ns.DB = function() return S.db end
ns.CharDB = function() return S.char end
ns.Num = function(v) return tonumber(v) end
ns.Bool = function(v) if v == nil then return nil end return v and true or false end
ns.Call = function() return nil end
ns.InGroup = function() return S.group end
ns.InRaid = function() return S.raid end
ns.BagCount = function(item) return S.bags[item] end
ns.Eligible = function() return true end
ns.UnitGUIDPlain = function(u) return "G-" .. u end
ns.UnitClassFile = function(u) return S.classes[u] end
ns.Threshold = function(_, d) return d end
ns.CheckReagent = function() end
ns.Matches = function(b, spell) return spell and spell.ids and b.id and spell.ids[b.id] or false end
ns.Expiring = function() return false end
ns.ReadBuffs = function(u) return S.buffs[u] or {}, false end
ns.ResolveSpell = function(ids, label)
    local s = { ids = {}, label = label, known = {} }
    for _, id in ipairs(ids) do s.ids[id] = true end
    for _, id in ipairs(ids) do
        if S.known[id] then s.value = label; s.known[id] = true; break end
    end
    return s
end
ns.MakeEntry = function(section, unit, spell, extra)
    return { section = section, unit = unit, spell = spell.value, extra = extra }
end
ns.ExpiringEntry = function(section, unit, spell) return ns.MakeEntry(section, unit, spell) end
ns.FakeEntry = function(section, text) return { section = section, text = text, fake = true } end
ns.AddMissing = function(entries, missing, e, key) e.key = key; entries[#entries + 1] = e; missing[key] = true end

local function load(f) assert(loadfile("addons/GaarBuffsForever/" .. f))("GaarBuffsForever", ns) end
load("Best.lua"); load("Paladin.lua")
local P = ns.modules.PALADIN

-- Knows Might (rank 1), Wisdom (rank 1), Kings and Salvation
S.known = { [19740] = true, [19742] = true, [20217] = true, [1038] = true }
P.ResolveSpells()

local function run(units, tanks)
    local entries, missing, stats = {}, {}, { units = 0, unknown = 0 }
    P.Check(units, tanks or {}, entries, missing, stats)
    local rows = {}
    for _, e in ipairs(entries) do rows[e.unit] = e end
    return rows, entries
end

-- Nothing remembered: you get the paladin class's Wisdom, no note
local rows = run({ "player", "party1" })
eq("no last: you get Wisdom", rows.player and rows.player.section, "bless_wisdom")
eq("no last: no note", rows.player and rows.player.extra, nil)
eq("warrior gets Might", rows.party1 and rows.party1.section, "bless_might")
eq("nothing remembered yet", S.char.lastBlessing, nil)

-- Your own Might on you: remembered, you are covered, the warrior still needs Might
S.buffs = { player = { { id = 19740, mine = true } } }
rows = run({ "player", "party1" })
eq("own Might remembered", S.char.lastBlessing, "might")
eq("own Might on: no row for you", rows.player, nil)
eq("warrior unchanged", rows.party1 and rows.party1.section, "bless_might")

-- Might runs out: your row asks for Might, marked last used, with a tooltip note
S.buffs = {}
rows = run({ "player" })
eq("expired: row asks for Might", rows.player and rows.player.section, "bless_might")
eq("expired: marked last used", rows.player and rows.player.extra, "last used")
ok("expired: note names the class's", rows.player and rows.player.note and rows.player.note:find("Wisdom", 1, true) ~= nil)

-- Another paladin's Might is not yours: not remembered
S.char.lastBlessing = nil
S.buffs = { player = { { id = 19740, mine = false } } }
run({ "player" })
eq("someone else's Might is not remembered", S.char.lastBlessing, nil)

-- Kings from you replaces the memory
S.buffs = { player = { { id = 20217, mine = true } } }
run({ "player" })
eq("own Kings remembered", S.char.lastBlessing, "kings")
S.buffs = {}
rows = run({ "player" })
eq("Kings asked for", rows.player and rows.player.section, "bless_kings")

-- A remembered blessing you no longer know falls back to the class's
S.char.lastBlessing = "light"
rows = run({ "player" })
eq("unknown last -> class's Wisdom", rows.player and rows.player.section, "bless_wisdom")
eq("unknown last: no note", rows.player and rows.player.extra, nil)

-- The tank never gets Salvation, even as your last used
S.char.lastBlessing = "salvation"
rows = run({ "player" }, { player = true })
ok("tank: no Salvation", rows.player and rows.player.section ~= "bless_salvation")
eq("tank: fallback Kings", rows.player and rows.player.section, "bless_kings")
eq("tank: not marked last used", rows.player and rows.player.extra, "tank")
rows = run({ "player" })
eq("not tank: Salvation", rows.player and rows.player.section, "bless_salvation")

-- Bind keeps a valid type and drops anything else
local charDb = { lastBlessing = "might" }
P.Bind({}, charDb)
eq("bind keeps might", charDb.lastBlessing, "might")
charDb = { lastBlessing = "devotion" }
P.Bind({}, charDb)
eq("bind drops an aura key", charDb.lastBlessing, nil)
charDb = { lastBlessing = 5 }
P.Bind({}, charDb)
eq("bind drops a number", charDb.lastBlessing, nil)
ok("lastBlessing is a per-character key", P.charKeys.lastBlessing == true)

-- Status names it
S.char.lastBlessing = "might"
local found = false
for _, l in ipairs(P.StatusSpells(false)) do
    if l:find("last used", 1, true) and l:find("Blessing of Might", 1, true) then found = true end
end
ok("status names the last used blessing", found)
S.char.lastBlessing = nil
found = false
for _, l in ipairs(P.StatusSpells(false)) do
    if l:find("none yet (Wisdom, by class)", 1, true) then found = true end
end
ok("status: none yet", found)

-- The sample box shows the row
local fake = P.Fake()
found = false
for _, e in ipairs(fake) do if e.text and e.text:find("(last used)", 1, true) and e.section == "bless_might" then found = true end end
ok("fake box shows a last used blessing row", found)

print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
