-- LuaJIT stub test: GaarBuffsForever 1.15 blocking buffs (Blockers.lua): Camp Benefits satisfies Mark
-- of the Wild by its tooltip (Enchanted Lute / all attributes; unreadable counts), learning from
-- "A more powerful spell is already active", the buff-change reset, saved blockers and commands.
-- Run: luajit tools/test/buffs_blockers_test.lua   (from the repo root)
local fails, checks = 0, 0
local function ok(n, cond) checks = checks + 1; if not cond then fails = fails + 1; print("FAIL " .. n) end end
local function eq(n, got, want)
    checks = checks + 1
    if got ~= want then fails = fails + 1; print("FAIL " .. n .. ": got " .. tostring(got) .. " want " .. tostring(want)) end
end

local SECRET = setmetatable({}, { __index = function() error("indexed a secret") end,
    __lt = function() error("compared a secret") end, __concat = function() error("joined a secret") end })
local S = { now = 1000, buffs = {}, tip = {}, printed = {}, refreshed = 0, combat = false }
local db = {}
local ns = { extras = {} }
ns.Secret = function(v) return rawequal(v, SECRET) end
ns.Num = function(v) return type(v) == "number" and v or nil end
ns.Str = function(v) return type(v) == "string" and v or nil end
ns.DB = function() return db end
ns.UnitGUIDPlain = function(u) return "G-" .. u end
ns.UnitLabel = function(u) return u, u end
ns.ReadBuffs = function(u) return S.buffs[u] or {}, false end
ns.Print = function(m) S.printed[#S.printed + 1] = m end
ns.InCombat = function() return S.combat end
ns.Refresh = function() S.refreshed = S.refreshed + 1 end
ns.GroupUnits = function() return { "player", "party1" } end
_G.GetTime = function() return S.now end
_G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
_G.SPELL_FAILED_AURA_BOUNCED = "A more powerful spell is already active."
_G.C_TooltipInfo = { GetUnitBuffByAuraInstanceID = function(u, aid)
    local t = S.tip[aid]
    if t == "error" then error("nope") end
    return t
end }

assert(loadfile("addons/GaarBuffsForever/Blockers.lua"))("GaarBuffsForever", ns)
local B = ns.Blockers
local X = ns.extras[1]

local function tip(...) local lines = {} for _, t in ipairs({ ... }) do lines[#lines + 1] = { leftText = t } end return { lines = lines } end
local function camp(aid) return { id = 4242, name = "Camp Benefits", aid = aid, mine = false } end
local function entry(unit, section) return { unit = unit, section = section or "motw", key = "motw:" .. unit } end

-- Camp Benefits with the Lute part satisfies Mark of the Wild
S.tip[7] = tip("Camp Benefits", "Gained the following camp benefits: Sharpening Wheel: Strength increased by 20. Enchanted Lute: Armor increased by 211, all attributes increased by 9.")
S.buffs.player = { camp(7) }
ok("lute satisfies motw", B.Skip(entry("player")))
ok("only motw", not B.Skip(entry("player", "thorns")))
ok("id recorded in db", db.campIds and db.campIds[4242] == true)
-- found by ID alone (name different, e.g. another locale), once recorded
S.buffs.player = { { id = 4242, name = "Lagerfordeler", aid = 7 } }
ok("matched by recorded id", B.Skip(entry("player")))

-- the wheel alone does not
S.tip[8] = tip("Camp Benefits", "Gained the following camp benefits: Sharpening Wheel: Strength increased by 20. 45 minutes remaining")
S.buffs.party1 = { camp(8) }
ok("wheel only: still missing", not B.Skip(entry("party1")))
-- cached verdict: the tooltip is not asked again
S.tip[8] = tip("Enchanted Lute")
ok("verdict cached per aura instance", not B.Skip(entry("party1")))

-- unreadable tooltips count as satisfied
for name, v in pairs({ none = nil, secret = SECRET, err = "error", empty = { lines = {} }, secretLine = { lines = { { leftText = SECRET } } } }) do
    S.tip[20] = v
    S.buffs.party1 = { camp(20) }
    ok("unreadable (" .. name .. ") satisfies", B.Skip(entry("party1")))
end
S.tip[20] = nil
S.buffs.party1 = { { id = 4242, name = "Camp Benefits", mine = false } }
ok("no aura instance id satisfies", B.Skip(entry("party1")))
ok("no unit / section: never skipped", not B.Skip({}) and not B.Skip(nil))

-- learning
S.buffs.party1 = { { id = 1, name = "Blessing of Foo", aid = 31, mine = false }, { id = 2, name = "My Buff", aid = 32, mine = true } }
ok("before: not skipped", not B.Skip(entry("party1")))
B.NoteClick(entry("party1"))
B.OnError("something else")
ok("other message: nothing learned", not B.Skip(entry("party1")))
B.NoteClick(entry("party1"))
eq("bounced message learns", B.OnError(0, "A more powerful spell is already active."), true)
ok("learned: skipped", B.Skip(entry("party1")))
eq("refreshed after learning", S.refreshed, 1)
ok("other member not skipped", not B.Skip(entry("player", "thorns")))
ok("saved blocker (one candidate)", db.blockers and db.blockers.motw and db.blockers.motw["Blessing of Foo"] == true)
ok("own buff not blamed", db.blockers.motw["My Buff"] == nil)
-- an own buff coming and going does not end it
S.buffs.party1 = { { id = 1, name = "Blessing of Foo", aid = 31, mine = false } }
ok("own buff gone: still skipped", B.Skip(entry("party1")))
-- the blocker is removed: row is back, and learning is over
S.buffs.party1 = {}
ok("blocker gone: shown again", not B.Skip(entry("party1")))
S.buffs.party1 = { { id = 1, name = "Blessing of Foo", aid = 33, mine = false } }
ok("saved name hides it at once (next session / new instance)", B.Skip(entry("party1")))

-- a click without a failure, or a late error, learns nothing
B.Reset()
S.buffs.party1 = { { id = 1, name = "A", aid = 1 }, { id = 2, name = "B", aid = 2 } }
eq("no click: no learning", B.OnError("A more powerful spell is already active."), false)
B.NoteClick(entry("party1")); S.now = S.now + 6
eq("late error: no learning", B.OnError("A more powerful spell is already active."), false)
S.now = S.now + 1

-- two candidates: nothing saved until a second failure narrows it down
B.NoteClick(entry("party1")); S.now = S.now + 1
eq("learns with two candidates", B.OnError("A more powerful spell is already active."), true)
ok("session block", B.Skip(entry("party1")))
ok("two candidates: nothing saved", db.blockers == nil)
S.buffs.player = { { id = 2, name = "B", aid = 9 }, { id = 3, name = "C", aid = 10 } }
B.NoteClick(entry("player")); S.now = S.now + 1
B.OnError("A more powerful spell is already active.")
ok("narrowed to B and saved", db.blockers and db.blockers.motw and db.blockers.motw.B == true and db.blockers.motw.A == nil
    and db.blockers.motw.C == nil)

-- 30 minutes
B.Reset()
S.buffs.party1 = { { id = 5, name = "X", aid = 50 }, { id = 6, name = "Y", aid = 51 } }
B.NoteClick(entry("party1")); B.OnError("A more powerful spell is already active.")
ok("learned", B.Skip(entry("party1")))
S.now = S.now + 1801
ok("expires after 30 minutes", not B.Skip(entry("party1")))

-- secret messages are never compared
B.NoteClick(entry("party1"))
eq("secret message ignored", B.OnError(SECRET), false)

-- commands and status
db.blockers = { motw = { Foo = true } }
S.printed = {}
ok("blockers command handled", X.Slash("blockers", ""))
ok("lists the learned name", table.concat(S.printed, "\n"):find("Foo", 1, true) ~= nil)
ok("not our command", not X.Slash("motw", ""))
S.buffs.party1 = { { id = 1, name = "Foo", aid = 1 } }
local st = table.concat(X.Status(), "\n")
ok("status lists the active blocker", st:find("motw on party1", 1, true) ~= nil)
ok("savedKeys declared", X.savedKeys.blockers and X.savedKeys.campIds)
X.Slash("blockers", "reset")
eq("reset clears saved", db.blockers, nil)
eq("reset clears camp ids", db.campIds, nil)
ok("reset: not skipped", not B.Skip(entry("party1")))

print(string.format("%d checks, %d failures", checks, fails))
os.exit(fails == 0 and 0 or 1)
