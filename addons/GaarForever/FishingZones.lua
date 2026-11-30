--[[
  GaarForever fishing zones (3.2.111): what Fishing skill a zone needs, shared by GaarFishingForever
  (learns it, /gfish zone, the "skill not high enough" line) and GaarMapsForever (shows it next to
  the zone's level range). Loaded after Lib.lua; defines helpers on the library only.

  Static table: the classic (vanilla) zone minimums, by uiMapID, the same ids as
  GaarMapsForever/Data/ZoneLevels.lua. The values are the standard classic zone tiers, grouped by
  zone level: 1 (starter and low zones), 55, 130, 205 and 275 (the highest classic tier; the
  skill cap in classic is 300). Learned data overrides them. WoW Forever's own zones (Riverglades,
  Shen'dralas, Mount Hyjal) are left out on purpose: they are learned.

  Learned data: GaarForeverFishingDB (account-wide, bound lazily, so nothing here needs the other
  addons loaded), [uiMapID] = { okMin, failMax, exact }:
    okMin    the lowest skill a catch succeeded at
    failMax  the highest skill a cast failed at because the skill was too low
    exact    a requirement the game itself named ("Requires Fishing 225")

  API (all on GaarForever):
    FishingZone(mapID)                 the static minimum, or nil
    FishingLearned(mapID)              okMin, failMax, exact (each or nil)
    FishingRecordOk(mapID, skill)      a catch worked at this skill
    FishingRecordTooLow(mapID, skill, exact)  a cast failed, skill too low
    FishingRequirement(mapID)          { need, text, kind, learned, lo, hi } or nil
    FishingColorCode(need, skill)      "ff4040" red (below), "ffd100" yellow (within 25 above),
                                       "40ff40" green (well above)
    FishingSkill()                     skill, cap of the Fishing skill, nil when not learned

  Resolution (FishingRequirement), learned data wins where it says something the table cannot:
    exact                      -> that number
    failMax and okMin          -> "failMax+1-okMin", collapsed to okMin when equal
    only okMin                 -> "<=okMin" (the static number when it already fits, i.e. <= okMin)
    only failMax               -> ">failMax" (the static number when it already fits, i.e. > failMax)
    nothing learned            -> the static number
  need is the number to compare your skill with (the low end of a range).
]]

local _G = _G
local Lib = _G.GaarForever
if type(Lib) ~= "table" then return end
local Num = Lib.Num

local EN_DASH = "\226\128\147"

local STATIC = {
    -- 1: starter and low zones
    [1411] = 1, [1412] = 1, [1420] = 1, [1426] = 1, [1429] = 1, [1438] = 1, [1421] = 1,
    [1436] = 1, [1432] = 1, [1439] = 1,
    -- 55
    [1413] = 55, [1433] = 55, [1431] = 55, [1442] = 55, [1424] = 55, [1437] = 55, [1440] = 55,
    [1441] = 55,
    -- 130
    [1416] = 130, [1417] = 130, [1418] = 130, [1434] = 130, [1435] = 130, [1443] = 130,
    [1445] = 130,
    -- 205
    [1419] = 205, [1425] = 205, [1427] = 205, [1444] = 205, [1446] = 205, [1447] = 205,
    [1448] = 205, [1449] = 205,
    -- 275
    [1422] = 275, [1423] = 275, [1428] = 275, [1430] = 275, [1450] = 275, [1451] = 275,
    [1452] = 275,
}
Lib.fishingStatic = STATIC

function Lib.FishingZone(mapID)
    mapID = Num(mapID)
    return mapID and STATIC[mapID] or nil
end

local function Store()
    if type(_G.GaarForeverFishingDB) ~= "table" then _G.GaarForeverFishingDB = {} end
    return _G.GaarForeverFishingDB
end

local function Valid(mapID, skill)
    mapID, skill = Num(mapID), Num(skill)
    if not mapID or mapID <= 0 or not skill or skill < 1 or skill > 999 then return nil end
    return mapID, math.floor(skill)
end

local function Entry(mapID, create)
    local s = Store()
    local e = s[mapID]
    if type(e) ~= "table" then
        if not create then return nil end
        e = {}
        s[mapID] = e
    end
    return e
end

function Lib.FishingLearned(mapID)
    mapID = Num(mapID)
    local e = mapID and Entry(mapID)
    if not e then return nil, nil, nil end
    return Num(e.okMin), Num(e.failMax), Num(e.exact)
end

function Lib.FishingRecordOk(mapID, skill)
    mapID, skill = Valid(mapID, skill)
    if not mapID then return false end
    local e = Entry(mapID, true)
    local ok = Num(e.okMin)
    if not ok or skill < ok then e.okMin = skill end
    -- A catch at or above what we thought failed: that failure was stale (or a lure helped).
    if Num(e.failMax) and e.failMax >= skill then e.failMax = nil end
    if Num(e.exact) and skill < e.exact then e.exact = nil end
    return true
end

function Lib.FishingRecordTooLow(mapID, skill, exact)
    mapID, skill = Valid(mapID, skill)
    if not mapID then return false end
    local e = Entry(mapID, true)
    local f = Num(e.failMax)
    if not f or skill > f then e.failMax = skill end
    if Num(e.okMin) and e.okMin <= e.failMax then e.okMin = nil end
    exact = Num(exact)
    if exact and exact > 0 and exact <= 999 then e.exact = math.floor(exact) end
    return true
end

function Lib.FishingRequirement(mapID)
    mapID = Num(mapID)
    if not mapID then return nil end
    local static = STATIC[mapID]
    local okMin, failMax, exact = Lib.FishingLearned(mapID)
    local lo = failMax and failMax + 1 or nil
    if exact then
        return { need = exact, text = tostring(exact), kind = "exact", learned = true, lo = exact, hi = exact }
    end
    if lo and okMin then
        if lo >= okMin then
            return { need = okMin, text = tostring(okMin), kind = "range", learned = true, lo = okMin, hi = okMin }
        end
        return { need = lo, text = lo .. EN_DASH .. okMin, kind = "range", learned = true, lo = lo, hi = okMin }
    end
    if okMin then
        if static and static <= okMin then
            return { need = static, text = tostring(static), kind = "static", learned = false, lo = static, hi = static }
        end
        return { need = okMin, text = "<=" .. okMin, kind = "max", learned = true, hi = okMin }
    end
    if lo then
        if static and static >= lo then
            return { need = static, text = tostring(static), kind = "static", learned = false, lo = static, hi = static }
        end
        return { need = lo, text = ">" .. failMax, kind = "min", learned = true, lo = lo }
    end
    if static then
        return { need = static, text = tostring(static), kind = "static", learned = false, lo = static, hi = static }
    end
    return nil
end

function Lib.FishingColorCode(need, skill)
    need, skill = Num(need), Num(skill)
    if not need or not skill then return "ffffff" end
    if skill < need then return "ff4040" end
    if skill < need + 25 then return "ffd100" end
    return "40ff40"
end

-- skill, cap of Fishing; nil when the character does not have it (or it cannot be read).
function Lib.FishingSkill()
    local call, str = Lib.Call, Lib.Str
    local name = "Fishing"
    local cs = _G.C_Spell
    if type(cs) == "table" and type(cs.GetSpellInfo) == "function" then
        local ok, info = pcall(cs.GetSpellInfo, 7620)
        if ok and type(info) == "table" and str(info.name) then name = info.name end
    end
    local numLines, lineInfo = _G.GetNumSkillLines, _G.GetSkillLineInfo
    if type(numLines) == "function" and type(lineInfo) == "function" then
        local n = Num(call(numLines)) or 0
        for i = 1, n do
            local sName, isHeader, _, rank, _, _, maxRank = call(lineInfo, i)
            sName = str(sName)
            if sName and (sName == name or sName == "Fishing") and Lib.Bool(isHeader) ~= true then
                rank, maxRank = Num(rank), Num(maxRank)
                if rank and rank > 0 then return rank, maxRank or rank end
            end
        end
    end
    if type(_G.GetProfessions) == "function" and type(_G.GetProfessionInfo) == "function" then
        local _, _, _, fishing = call(_G.GetProfessions)
        fishing = Num(fishing)
        if fishing then
            local _, _, level, maxLevel = call(_G.GetProfessionInfo, fishing)
            level, maxLevel = Num(level), Num(maxLevel)
            if level and level > 0 then return level, maxLevel or level end
        end
    end
    return nil, nil
end
