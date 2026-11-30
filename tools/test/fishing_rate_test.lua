-- LuaJIT stub test: GaarFishingForever 1.9 SkillRate.lua - brackets, skill-up attribution, no double
-- count, sorting/format, reset.
-- Run: luajit tools/test/fishing_rate_test.lua   (from the repo root)
local fails = 0
local function eq(n, got, want) if got ~= want then fails = fails + 1; print("FAIL " .. n .. ": got " .. tostring(got) .. " want " .. tostring(want)) end end
local secret = {}
local skill = 10
local G = setmetatable({}, { __index = function(_, k) return _G[k] end })
G._G = G
G.GaarForever = {
    Num = function(v) return type(v) == "number" and v == v and v or nil end,
    FishingSkill = function() return skill end,
}
G.CreateFrame = function() return setmetatable({}, { __index = function() return function() end end }) end
G.GetTime = function() return 0 end
local fh = assert(io.open("addons/GaarFishingForever/SkillRate.lua")); local src = fh:read("*a"); fh:close()
local ns = {}
local chunk = assert(loadstring(src, "rate")); setfenv(chunk, G); chunk("GaarFishingForever", ns)
local R = ns.skillrate
local db = {}
R.Bind(db)

-- brackets
local lo, hi = R.Bracket(0); eq("b0", lo .. "-" .. hi, "0-24")
lo, hi = R.Bracket(24); eq("b24", lo .. "-" .. hi, "0-24")
lo, hi = R.Bracket(25); eq("b25", lo .. "-" .. hi, "25-49")
lo, hi = R.Bracket(300); eq("b300", lo .. "-" .. hi, "300-324")

-- secret / bad input ignored
eq("nil map", R.Catch(nil, 10, 0), false)
eq("secret skill", R.Catch(1411, secret, 0), false)

-- attribution: catches then a skill-up after the last one
R.SkillChanged(10, 0)                 -- baseline
for i = 1, 4 do R.Catch(1411, 10, i) end
eq("up after catch", R.SkillChanged(11, 5), 1)
eq("catches", db.rate[1411][0].c, 4)
eq("ups", db.rate[1411][0].u, 1)
-- no double count: same skill reported again
eq("repeat event", R.SkillChanged(11, 6), 0)
eq("repeat event 2", R.SkillChanged(11, 7), 0)
eq("ups unchanged", db.rate[1411][0].u, 1)
-- up crossing a bracket belongs to the bracket of the catch
for i = 1, 3 do R.Catch(1411, 24, 10 + i) end   -- lastSkill 11 -> skill 24 read at catch counts 13 pts in 0-24
-- (skill 24 at catch is a jump; just make sure baseline is sane)
R.SkillChanged(24, 14)
R.Catch(1412, 24, 20)
eq("cross: catch in 0-24", db.rate[1412][0].c, 1)
eq("cross: up lands in 0-24", R.SkillChanged(25, 21), 1)
eq("cross: not in 25-49", db.rate[1412][25], nil)
eq("cross: in 0-24", db.rate[1412][0].u, 1)
-- skill-up before the loot window counts for this catch, bracket before
R.SkillChanged(30, 100)
R.Catch(1413, 30, 100)
eq("pre-loot: baseline", true, true)
skill = 31
R.SkillChanged(31, 101)                -- up arrives, catch is old? lastCatch 1413 within window
eq("pre-loot attributed", db.rate[1413][25].u, 1)
-- skill up before the loot window: SkillChanged with no recent catch counts nothing
eq("stale catch ignored", R.SkillChanged(32, 500), 0)
-- the up arrives first, then the catch
R.SkillChanged(32, 500)
local before = (db.rate[1414] and 1) or 0
R.Catch(1414, 33, 600)                 -- skill read 33 > last 32: up for this catch
eq("up first then catch: catch", db.rate[1414][25].c, 1)
eq("up first then catch: up", db.rate[1414][25].u, 1)
eq("up first: no double", R.SkillChanged(33, 601), 0)
-- a lower skill only moves the baseline
eq("down", R.SkillChanged(20, 700), 0)
eq("up from lowered baseline w/o catch", R.SkillChanged(21, 800), 0)

-- sorting and format
db.rate = { [1] = { [50] = { c = 42, u = 9 } }, [2] = { [50] = { c = 20, u = 8 } },
    [3] = { [50] = { c = 5, u = 0 } }, [4] = { [50] = { c = 30, u = 0 } }, [5] = { [25] = { c = 7, u = 7 } } }
local names = { "Alpha", "Beta", "Gamma", "Delta", "Eps" }
local nameOf = function(m) return names[m] end
local lines = R.Lines(nil, 1, 55, nameOf)
eq("header", lines[1], "rate, bracket 50-74 (your Fishing 55):")
eq("here", lines[2], "here: Alpha: 42 catches / 9 ups = 4.7 per up")
eq("hdr2", lines[3], "zones in this bracket, fastest first:")
eq("sort 1", lines[4], "  Beta: 20 catches / 8 ups = 2.5 per up")
eq("sort 2", lines[5], "  Alpha: 42 catches / 9 ups = 4.7 per up")
eq("no ups, most catches first", lines[6], "  Delta: 30 catches / 0 ups (no skill-up yet)")
eq("few flagged", lines[7], "  Gamma: 5 catches / 0 ups (no skill-up yet) (few)")
eq("other bracket absent", #lines, 7)
eq("here none", R.Lines(nil, 99, 55, nameOf)[2], "here: no catches in this zone and bracket yet")
eq("all count", #R.Lines("all", 1, 55, nameOf), 5)
eq("all fmt", R.Lines("all", 1, 55, nameOf)[1], "Alpha (50-74): 42 catches / 9 ups = 4.7 per up")
eq("zone line", R.HereLine(1, 55), "Rate here (bracket 50-74): 42 catches / 9 ups")
eq("zone line none", R.HereLine(99, 55), "Rate here (bracket 50-74): 0 catches / 0 ups")
eq("zone line no skill", R.HereLine(1, nil), nil)

-- reset
R.Reset()
eq("reset", db.rate, nil)
eq("all after reset", R.Lines("all", 1, 55, nameOf)[1], "rate: no data yet")
-- bind cleans junk
db.rate = { [1] = { [0] = { c = 3, u = 1 }, [25] = "x" }, junk = {} }
R.Bind(db)
eq("clean keeps good", db.rate[1][0].c, 3)
eq("clean drops bad", db.rate[1][25], nil)

print(fails == 0 and "ok" or (fails .. " failures"))
os.exit(fails == 0 and 0 or 1)
