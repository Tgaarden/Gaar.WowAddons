--[[
  GaarMapsForever - the Fishing skill a zone needs, appended to the zone level range (1.9).
  "Level 30-40 [fishing icon] 205": the same line as the level range, on the zone hover and in the
  zone view's title spot (Update in GaarMapsForever.lua). The number comes from the hub
  (GaarForever.FishingRequirement: the classic table, replaced by what GaarFishingForever learned)
  and is coloured by your skill: red below it, yellow within 25 above it, green well above.
  Only shown for a character that has Fishing. Setting fishingZone (/gmf fishing on|off).
]]

local _, ns = ...
ns = type(ns) == "table" and ns or {}

local BF = _G.GaarForever
local F = {}
ns.fishingLevels = F

local SKILL_TTL = 2         -- seconds the skill read is reused (the map redraws ten times a second)
local FALLBACK_ICON = "Interface\\Icons\\Trade_Fishing"
local skillAt, skill

function F.Skill(now)
    now = now or (_G.GetTime and _G.GetTime()) or 0
    if skillAt == nil or now - skillAt >= SKILL_TTL or now < skillAt then
        skillAt = now
        skill = BF and BF.FishingSkill and BF.FishingSkill() or nil
    end
    return skill
end

function F.Icon()
    local c = _G.C_Spell
    local tex
    if type(c) == "table" and type(c.GetSpellTexture) == "function" then
        local ok, t = pcall(c.GetSpellTexture, 7620)
        if ok then tex = t end
    end
    if type(tex) == "number" or (type(tex) == "string" and tex ~= "") then
        if not (BF and BF.IsSecret and BF.IsSecret(tex)) then return tex end
    end
    return FALLBACK_ICON
end

-- The text to append after the level range, " |T...|t 205" with the number coloured, or "".
function F.Suffix(mapID, enabled, now)
    if not enabled or not BF or not BF.FishingRequirement then return "" end
    local mySkill = F.Skill(now)
    if not mySkill then return "" end
    local r = BF.FishingRequirement(mapID)
    if not r then return "" end
    return string.format(" |T%s:0|t |cff%s%s|r", tostring(F.Icon()), BF.FishingColorCode(r.need, mySkill), r.text)
end

function F.StatusLine(enabled)
    local s = F.Skill()
    return "zone fishing skill next to the level range: " .. (enabled and "on" or "off")
        .. (s and (" (your Fishing " .. s .. ")") or " (no Fishing on this character: nothing shown)")
end
