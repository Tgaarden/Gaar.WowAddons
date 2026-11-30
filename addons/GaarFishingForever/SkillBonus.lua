--[[
  GaarFishingForever - fishing skill bonus (1.11): the total bonus on top of your base skill (pole,
  lure, food, other buffs), shown as "Skill 144 +35/150 (+13)" on the session panel, with a
  per-source breakdown in its tooltip.

    * Total: the modifier the skill API itself reports. Classic: GetSkillLineInfo's 6th return
      (skillModifier; the 5th is numTempPoints, not used). Retail: GetProfessionInfo's 8th return
      (skillModifier). Read by RouteGuide.lua's ReadSkill (ns.guide.ReadSkill, third value).
    * Pole: "Fishing +N" / "+N Fishing" in the main-hand tooltip (C_TooltipInfo.GetInventoryItem),
      lure and timed lines skipped.
    * Lure: GetWeaponEnchantInfo() (main-hand temporary enchant and its time left). N comes from the
      tooltip line that mentions Fishing and a time, else from a small table of known lure names.
    * Food / buffs: the rest (total - pole - lure) when > 0, named from a player buff whose tooltip
      says Fishing, else "Buffs +N".
  Only reads and events; secret values are never compared (hub Num/Str), a secret part is skipped.
]]

local _, ns = ...
ns = type(ns) == "table" and ns or {}

local BF = _G.GaarForever
local Num, Str = BF and BF.Num, BF and BF.Str

local B = {}
ns.bonus = B

local WHITE, GREEN, GREY, ORANGE = "ffffff", "40ff40", "a0a0a0", "ff8000"
local LURES = { ["shiny bauble"] = 25, ["nightcrawlers"] = 50, ["bright baubles"] = 75,
    ["flesh eating worm"] = 75, ["aquadynamic fish attractor"] = 100 }

local function C(hex, s) return "|cff" .. hex .. s .. "|r" end

-- "Skill 144 +35/150 (+13)": base white, bonus green (only when > 0), cap, session gain.
function B.SkillText(skill, mod, cap, gain)
    local t = "Skill " .. C(WHITE, tostring(skill))
    mod = Num and Num(mod)
    if mod and mod > 0 then t = t .. " " .. C(GREEN, "+" .. mod) end
    if cap and cap > 0 then t = t .. "/" .. cap end
    if gain then t = t .. string.format(" (+%d)", math.max(0, gain)) end
    return t
end

-- "m:ss" from milliseconds (rounded up to whole seconds), "0:00" for nothing left.
function B.Left(ms)
    ms = Num and Num(ms)
    if not ms or ms <= 0 then return "0:00" end
    local sec = math.ceil(ms / 1000)
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

-- "Lure 4:12" grey, orange under 60 s; nil without a lure.
function B.LureText(ms)
    ms = Num and Num(ms)
    if not ms or ms <= 0 then return nil end
    return C(ms < 60000 and ORANGE or GREY, "Lure " .. B.Left(ms))
end

-- Whatever the total holds beyond pole and lure; nil when nothing. Unknown parts count as 0.
function B.Remainder(total, pole, lure)
    total = Num and Num(total)
    if not total then return nil end
    local rest = total - (Num and Num(pole) or 0) - (Num and Num(lure) or 0)
    return rest > 0 and rest or nil
end

-- ---------------------------------------------------------------------------
-- Tooltip reading
-- ---------------------------------------------------------------------------

local function FishingWord()
    local g = _G.PROFESSIONS_FISHING
    if Str and Str(g) then return g end
    local c = _G.C_Spell
    if type(c) == "table" and type(c.GetSpellInfo) == "function" then
        local ok, info = pcall(c.GetSpellInfo, 7620)
        if ok and type(info) == "table" and Str and Str(info.name) then return info.name end
    end
    return "Fishing"
end

local function Esc(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end

-- The lines of a C_TooltipInfo result as plain strings (secret ones skipped).
local function Lines(data)
    local out = {}
    if type(data) ~= "table" or (BF and BF.IsSecret and BF.IsSecret(data)) then return out end
    for _, l in ipairs(type(data.lines) == "table" and data.lines or {}) do
        local t = type(l) == "table" and Str and Str(l.leftText)
        if t then out[#out + 1] = t end
    end
    return out
end

-- N of "Fishing +N" / "+N Fishing" in a line, or nil.
function B.ParseBonus(line, word, loose)
    if type(line) ~= "string" then return nil end
    local w = Esc((word or "Fishing"):lower())
    local l = line:lower()
    local n = l:match(w .. "%s*%+(%d+)") or l:match("%+(%d+)%s*" .. w)
    -- buffs: "Increases Fishing by 5" / "Fishing skill increased by +5"
    if not n and loose then n = l:match(w .. "[^%d\n]-(%d+)") end
    return n and tonumber(n) or nil
end

local function IsTimed(line)
    local l = line:lower()
    return l:find("%(%d+%s*min") or l:find("%(%d+%s*sec") or l:find("%(%d+%s*hour") or l:find("lure") or l:find("attractor")
end

-- Pole bonus from its tooltip lines (lure/timed lines skipped); lure N from the timed line.
function B.ParseWeapon(lines, word)
    local pole, lure, lureName = nil, nil, nil
    for _, line in ipairs(lines) do
        local n = B.ParseBonus(line, word)
        if IsTimed(line) then
            lure = lure or n
            lureName = lureName or line
        elseif n then
            pole = pole or n
        end
    end
    if not lure and lureName then
        local l = lureName:lower()
        for name, amount in pairs(LURES) do
            if l:find(name, 1, true) then lure = amount break end
        end
    end
    return pole, lure
end

local function Tip(fn, ...)
    local c = _G.C_TooltipInfo
    if type(c) ~= "table" or type(c[fn]) ~= "function" then return nil end
    local ok, data = pcall(c[fn], ...)
    return ok and data or nil
end

-- ms left on the main-hand temporary enchant, or nil.
function B.LureMs()
    local f = _G.GetWeaponEnchantInfo
    if type(f) ~= "function" then return nil end
    local ok, has, ms = pcall(f)
    if not ok or not Num then return nil end
    ms = Num(ms)
    if has == true and ms and ms > 0 then return ms end
    return nil
end

-- A player buff whose tooltip mentions Fishing and a number: name, amount (or nil).
local function FoodBuff(word)
    local u = _G.C_UnitAuras
    if type(u) ~= "table" or type(u.GetAuraDataByIndex) ~= "function" then return nil end
    for i = 1, 40 do
        local ok, a = pcall(u.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok or type(a) ~= "table" then break end
        local id, name = Num and Num(a.auraInstanceID), Str and Str(a.name)
        if id and name then
            for _, line in ipairs(Lines(Tip("GetUnitBuffByAuraInstanceID", "player", id))) do
                local n = B.ParseBonus(line, word, true)
                if n then return name, n end
            end
        end
    end
end

-- Breakdown lines for the tooltip: total (the API modifier), lure time left in ms (or nil).
function B.Breakdown(total, ms)
    total = Num and Num(total)
    if not total or total <= 0 then return {} end
    local word = FishingWord()
    local pole, lure = B.ParseWeapon(Lines(Tip("GetInventoryItem", "player", 16)), word)
    local out = {}
    if not (ms and ms > 0) then lure = nil end
    if pole then out[#out + 1] = "Pole +" .. pole end
    if lure then out[#out + 1] = "Lure +" .. lure .. " (" .. B.Left(ms) .. " left)"
    elseif ms and ms > 0 then out[#out + 1] = "Lure (" .. B.Left(ms) .. " left)" end
    local rest = B.Remainder(total, pole, lure)
    if rest then
        local name, n = FoodBuff(word)
        out[#out + 1] = (name or "Buffs") .. " +" .. rest
    end
    return out
end
