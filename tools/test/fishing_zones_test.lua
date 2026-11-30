-- LuaJIT stub test: hub FishingZones.lua (static table, learning, resolution), GaarFishingForever's
-- ZoneSkill.lua (message matcher, pairing, throttle) and GaarMapsForever's FishingLevels.lua (suffix).
-- Run: luajit tools/test/fishing_zones_test.lua   (from the repo root)
local fails = 0
local function eq(n, got, want) if got ~= want then fails = fails + 1; print("FAIL " .. n .. ": got " .. tostring(got) .. " want " .. tostring(want)) end end
local function load(path, ...)
    local fh = assert(io.open(path)); local src = fh:read("*a"); fh:close()
    return assert(loadstring(src, path))(...)
end

local secret = {}
local G = _G
G.GaarForever = {
    Num = function(v) return type(v) == "number" and v == v and v or nil end,
    Str = function(v) return type(v) == "string" and v ~= "" and v or nil end,
    Bool = function(v) return type(v) == "boolean" and v or nil end,
    IsSecret = function(v) return v == secret end,
    Call = function(f, ...) if type(f) ~= "function" then return end local ok, a, b, c, d, e, f2, g = pcall(f, ...) if ok then return a, b, c, d, e, f2, g end end,
}
load("addons/GaarForever/FishingZones.lua")
local BF = G.GaarForever

-- Static table lines up with Maps' ZoneLevels (Forever zones left out).
local ns = {}
load("addons/GaarMapsForever/Data/ZoneLevels.lua", "GaarMapsForever", ns)
local missing, extra = {}, {}
for id in pairs(ns.zoneLevels.byId) do
    if id ~= 2548 and id ~= 2482 and not BF.FishingZone(id) then missing[#missing + 1] = id end
end
for id in pairs(BF.fishingStatic) do if not ns.zoneLevels.byId[id] then extra[#extra + 1] = id end end
eq("every classic zone has a value", #missing, 0)
eq("no static id outside the level table", #extra, 0)
eq("riverglades learned only", BF.FishingZone(2548), nil)
eq("hyjal learned only", BF.FishingZone(2482), nil)
eq("durotar", BF.FishingZone(1411), 1)
eq("tanaris", BF.FishingZone(1446), 205)

local function R(id) local r = BF.FishingRequirement(id) return r and r.text, r and r.kind end
-- Resolution
G.GaarForeverFishingDB = nil
eq("static", (R(1446)), "205")
eq("none at all", (R(2548)), nil)
BF.FishingRecordOk(2548, 150); eq("only okMin", (R(2548)), "<=150")
BF.FishingRecordTooLow(2548, 100); eq("range", (R(2548)), "101\226\128\147150")
BF.FishingRecordTooLow(2548, 149); eq("range collapses", (R(2548)), "150")
BF.FishingRecordTooLow(2548, 150); eq("stale okMin dropped, only failMax", (R(2548)), ">150")
eq("failMax only kind", select(2, R(2548)), "min")
BF.FishingRecordTooLow(2548, 150, 225); eq("exact wins", (R(2548)), "225")
-- static kept when learned data already fits it
BF.FishingRecordOk(1446, 300); eq("okMin above static keeps static", (R(1446)), "205")
G.GaarForeverFishingDB = nil
BF.FishingRecordTooLow(1446, 100); eq("failMax below static keeps static", (R(1446)), "205")
BF.FishingRecordOk(1446, 300)
eq("range wins over static", (R(1446)), "101\226\128\147300")
BF.FishingRecordTooLow(1446, 205); eq("static contradicted by failure: learned", (R(1446)), "206\226\128\147300")
-- okMin keeps the minimum, bad input ignored
BF.FishingRecordOk(1411, 40); BF.FishingRecordOk(1411, 20); eq("okMin min", (select(1, BF.FishingLearned(1411))), 20)
eq("bad skill", BF.FishingRecordOk(1411, 0), false)
eq("bad map", BF.FishingRecordOk(nil, 5), false)
eq("secret map ignored", BF.FishingRecordOk(secret, 5), false)
-- colours
eq("red", BF.FishingColorCode(205, 204), "ff4040")
eq("yellow", BF.FishingColorCode(205, 229), "ffd100")
eq("green", BF.FishingColorCode(205, 230), "40ff40")
-- skill read
G.GetNumSkillLines = function() return 3 end
G.GetSkillLineInfo = function(i)
    if i == 1 then return "Professions", true end
    if i == 2 then return "Cooking", false, true, 50, 0, 0, 300 end
    return "Fishing", false, true, 123, 0, 0, 300
end
local sk, cap = BF.FishingSkill(); eq("skill", sk, 123); eq("cap", cap, 300)
G.GetSkillLineInfo = function(i) return "Cooking", false, true, 50, 0, 0, 300 end
eq("no fishing", BF.FishingSkill(), nil)

-- ZoneSkill: matcher
G.CreateFrame = function() return { RegisterEvent = function() end, RegisterUnitEvent = function() end, SetScript = function() end } end
G.GetTime = function() return 0 end
local zns = {}
load("addons/GaarFishingForever/ZoneSkill.lua", "GaarFishingForever", zns)
local Z = zns.zoneskill
local hit, n = Z.Match("Skill not high enough"); eq("literal", hit, true); eq("literal no number", n, nil)
eq("literal period + case", (Z.Match("  skill not high enough. ")), true)
G.SPELL_FAILED_MIN_SKILL = "Requires %s %d"
hit, n = Z.Match("Requires Fishing 225"); eq("pattern", hit, true); eq("pattern number", n, 225)
G.ERR_SKILL_NOT_HIGH_ENOUGH = "Your skill is too low."
eq("plain global", (Z.Match("Your skill is too low")), true)
G.SPELL_FAILED_LOW_CASTLEVEL = 5
eq("non-string global skipped", (Z.Match("Requires Mining")), false)
eq("non-matching", (Z.Match("Out of range")), false)
eq("not a string", (Z.Match(42)), false)
eq("secret skipped", (Z.Match(secret)), false)
-- pairing and throttle
local p = Z.NewPairing()
eq("error alone", p.OnError("Skill not high enough", 10), nil)
eq("fail within window", p.OnFail(10.3), false)
eq("fail alone", p.OnFail(20), nil)
eq("error after fail", p.OnError("Skill not high enough", 20.2), false)
p = Z.NewPairing()
p.OnFail(30); eq("too late", p.OnError("Skill not high enough", 30.6), nil)
p = Z.NewPairing()
p.OnFail(100); eq("first report", p.OnError("Requires Fishing 225", 100.1), 225)
p.OnFail(102); eq("throttled", p.OnError("Skill not high enough", 102.1), nil)
p.OnFail(105.2); eq("after 5s again", p.OnError("Skill not high enough", 105.3), false)
p.OnFail(106); eq("wrong text ignored", p.OnError("Out of range", 106.1), nil)
-- Message
G.GaarForeverFishingDB = nil
eq("message with table value", Z.Message("Tanaris", 1446, 150), "Fishing Tanaris: needs |cffff4040205|r, you have 150 (+55)")
eq("message without value", Z.Message("Riverglades", 2548, 150), "Fishing Riverglades: needs more than 150")

-- Maps suffix
G.GetTime = function() return 0 end
G.GetSkillLineInfo = function() return "Fishing", false, true, 150, 0, 0, 300 end
G.C_Spell = { GetSpellTexture = function() return 136245 end }
G.GaarForeverFishingDB = nil
local mns = {}
load("addons/GaarMapsForever/FishingLevels.lua", "GaarMapsForever", mns)
local F = mns.fishingLevels
eq("suffix", F.Suffix(1446, true, 0), " |T136245:0|t |cffff4040205|r")
eq("off", F.Suffix(1446, false, 0), "")
eq("no data", F.Suffix(2548, true, 0), "")
G.GetSkillLineInfo = function() return "Cooking", false, true, 1, 0, 0, 300 end
eq("cached skill within ttl", F.Suffix(1446, true, 1) ~= "", true)
eq("no fishing, after ttl", F.Suffix(1446, true, 10), "")
G.C_Spell = nil
G.GetSkillLineInfo = function() return "Fishing", false, true, 300, 0, 0, 300 end
eq("fallback icon, green", F.Suffix(1446, true, 20), " |TInterface\\Icons\\Trade_Fishing:0|t |cff40ff40205|r")

if fails == 0 then print("fishing_zones_test: ok") else os.exit(1) end
