--[[
  GaarFishingForever - zone fishing skill (1.8): learns what Fishing skill each zone needs and says
  so when a cast fails because the skill is too low. The static table, the learned store and the
  resolution live in the hub (GaarForever/FishingZones.lua, GaarForever.FishingRequirement);
  GaarMapsForever shows the result next to the zone level range.

  Learning:
    * A catch (Stats.lua calls ns.OnCatch from its fishing-loot window) records the skill as the
      zone's okMin if it is lower than before.
    * A failed player Fishing cast (UNIT_SPELLCAST_FAILED / _QUIET) together with a UI error
      "Skill not high enough" (or the game's own string, see TOO_LOW_GLOBALS) within 0.5 s is
      "too low": ns.RecordTooLow(mapID, skill, exact) stores failMax (and the exact number when the
      message names one, "Requires Fishing 225"). One chat line and one UIErrorsFrame line (a
      normal public call; Blizzard's frame is not touched otherwise), at most once per 5 s.
  Only events; secret values are never compared. /gfish zone prints the zone, your skill and need.
]]

local _, ns = ...
ns = type(ns) == "table" and ns or {}

local BF = _G.GaarForever
local Num, Str, Secret = BF and BF.Num, BF and BF.Str, BF and BF.IsSecret

local Z = {}
ns.zoneskill = Z

local FISHING_IDS = { [18248] = true, [7732] = true, [7731] = true, [7620] = true, [131474] = true }
local PAIR_WINDOW = 0.5     -- seconds between the failed cast and its error text
local THROTTLE = 5          -- seconds between two "too low" reports
local LITERAL = "skill not high enough"
-- Globals that may hold the text on some client; each is used only if it is a string.
local TOO_LOW_GLOBALS = { "SPELL_FAILED_LOW_CASTLEVEL", "SPELL_FAILED_MIN_SKILL",
    "SPELL_FAILED_FISHING_TOO_LOW", "ERR_SKILL_NOT_HIGH_ENOUGH" }

local function Norm(s)
    s = s:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%.$", "")
    return s:lower()
end

-- A format string ("Requires %s %d") as a Lua pattern, anchored; plain strings match as equals.
local function ToPattern(fmt)
    local p = Norm(fmt)
    p = p:gsub("[%^%$%(%)%.%[%]%*%+%-%?%%]", "%%%0")
    p = p:gsub("%%%%%d%%%$[ds]", ".-"):gsub("%%%%d", "%%d+"):gsub("%%%%s", ".-")
    return "^" .. p .. "$"
end

-- true when message is the "skill too low" text, and the number it names (or nil).
function Z.Match(message)
    if type(message) ~= "string" or (Secret and Secret(message)) then return false, nil end
    local m = Norm(message)
    if m == "" then return false, nil end
    local hit = m == LITERAL
    if not hit then
        for _, name in ipairs(TOO_LOW_GLOBALS) do
            local g = _G[name]
            if type(g) == "string" and g ~= "" then
                if g:find("%%") then
                    if m:find(ToPattern(g)) then hit = true break end
                elseif Norm(g) == m then
                    hit = true
                    break
                end
            end
        end
    end
    if not hit then return false, nil end
    local n = tonumber(m:match("(%d+)"))
    return true, n
end

-- Failed cast + error text within PAIR_WINDOW, then throttled. State is per Z.NewPairing().
function Z.NewPairing()
    local p = { failAt = nil, errAt = nil, errExact = nil, shownAt = nil }
    -- Returns exact (number or false) when a report is due, else nil.
    local function Check(now)
        if p.failAt and p.errAt and math.abs(p.failAt - p.errAt) <= PAIR_WINDOW then
            local exact = p.errExact or false
            p.failAt, p.errAt, p.errExact = nil, nil, nil
            if p.shownAt and now - p.shownAt < THROTTLE then return nil end
            p.shownAt = now
            return exact
        end
    end
    function p.OnFail(now) p.failAt = now return Check(now) end
    function p.OnError(message, now)
        local hit, exact = Z.Match(message)
        if not hit then return nil end
        p.errAt, p.errExact = now, exact
        return Check(now)
    end
    return p
end

local pairing = Z.NewPairing()

function Z.CurrentMap()
    local c = _G.C_Map
    if type(c) ~= "table" or type(c.GetBestMapForUnit) ~= "function" then return nil end
    local ok, id = pcall(c.GetBestMapForUnit, "player")
    return ok and Num and Num(id) or nil
end

local function MapName(id)
    local c = _G.C_Map
    if id and type(c) == "table" and type(c.GetMapInfo) == "function" then
        local ok, info = pcall(c.GetMapInfo, id)
        if ok and type(info) == "table" and Str and Str(info.name) then return info.name end
    end
    return id and ("map " .. id) or "this zone"
end
Z.MapName = MapName

function ns.RecordTooLow(mapID, skill, exact)
    return BF and BF.FishingRecordTooLow and BF.FishingRecordTooLow(mapID, skill, exact) or false
end

function ns.OnCatch()
    local mapID = Z.CurrentMap()
    local skill = BF and BF.FishingSkill and BF.FishingSkill()
    if mapID and skill then BF.FishingRecordOk(mapID, skill) end
    if ns.skillrate then ns.skillrate.OnCatch() end
end

-- The report text, "|cffff4040<req>|r" coloured; learned data is already recorded.
function Z.Message(zone, mapID, skill)
    local r = BF.FishingRequirement(mapID)
    if r and r.need then
        local diff = r.need - skill
        local req = "|cffff4040" .. r.text .. "|r"
        if diff > 0 then
            return string.format("Fishing %s: needs %s, you have %d (+%d)", zone, req, skill, diff)
        end
        return string.format("Fishing %s: needs %s, you have %d", zone, req, skill)
    end
    return string.format("Fishing %s: needs more than %d", zone, skill)
end

local function Report(exact)
    local mapID = Z.CurrentMap()
    local skill = BF and BF.FishingSkill and BF.FishingSkill()
    if not (mapID and skill) then return end
    ns.RecordTooLow(mapID, skill, exact or nil)
    local msg = Z.Message(MapName(mapID), mapID, skill)
    local A = ns.addon
    if A and A.Print then A:Print(msg) else print(msg) end
    local f = _G.UIErrorsFrame
    if type(f) == "table" and type(f.AddMessage) == "function" then pcall(f.AddMessage, f, msg, 1, 0.82, 0) end
end

function Z.Slash()
    local A = ns.addon
    local function P(s) if A and A.Print then A:Print(s) else print(s) end end
    local mapID = Z.CurrentMap()
    local skill = BF.FishingSkill()
    if not mapID then P("zone: unknown") return end
    local zone = MapName(mapID)
    local r = BF.FishingRequirement(mapID)
    local okMin, failMax, exact = BF.FishingLearned(mapID)
    P(string.format("zone: %s (map %d), your Fishing: %s", zone, mapID, skill and tostring(skill) or "not learned"))
    local rl = ns.skillrate and ns.skillrate.HereLine(mapID, skill)
    if rl then P(rl) end
    if not r then
        P("requirement: unknown here (no table value, nothing learned yet; casting teaches it)")
        return
    end
    P(string.format("requirement: %s (%s)%s", r.text, r.learned and "learned" or "table",
        (okMin or failMax or exact) and string.format(" okMin %s, failMax %s, exact %s", tostring(okMin), tostring(failMax), tostring(exact)) or ""))
    if not skill then return end
    if skill < r.need then
        P(string.format("you need %d more skill (%d) to fish here", r.need - skill, r.need))
    else
        P("ok: your skill is enough here")
    end
end

function Z.HelpLine()
    return "/gfish zone - this zone's Fishing skill requirement (table or learned) and whether you have enough"
end

local frame = CreateFrame("Frame")
pcall(frame.RegisterEvent, frame, "UI_ERROR_MESSAGE")
for _, e in ipairs({ "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_FAILED_QUIET" }) do
    if type(frame.RegisterUnitEvent) == "function" then
        pcall(frame.RegisterUnitEvent, frame, e, "player")
    else
        pcall(frame.RegisterEvent, frame, e)
    end
end
frame:SetScript("OnEvent", function(_, event, a1, a2, a3)
    local ok, err = pcall(function()
        local now = _G.GetTime()
        local exact
        if event == "UI_ERROR_MESSAGE" then
            exact = pairing.OnError(a2, now)           -- messageType, message
        else
            local spell = Num and Num(a3)              -- unit, castGUID, spellID
            if a1 ~= "player" and type(a1) == "string" then return end
            if spell and FISHING_IDS[spell] then exact = pairing.OnFail(now) end
        end
        if exact ~= nil then Report(exact) end
    end)
    if not ok then Z.lastError = event .. ": " .. tostring(err) end
end)
