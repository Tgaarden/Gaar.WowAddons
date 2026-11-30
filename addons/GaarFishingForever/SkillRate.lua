--[[
  GaarFishingForever - skill-up rate per zone (1.9): catches per Fishing skill-up, per zone and
  25-point skill bracket, so you can see with your own numbers whether the zone changes the rate.

  Stored account-wide in GaarFishingForeverDB.rate[mapID][bracketLow] = { c = catches, u = ups }.
  Bracket 0 is skill 0-24, 25 is 25-49 and so on.

  Detection:
    * A catch (Stats.lua calls ns.OnCatch from its fishing-loot window, ZoneSkill.lua forwards it)
      adds 1 catch to the current zone (C_Map.GetBestMapForUnit) and the bracket of the skill the
      catch was made at (the last known skill, so a skill-up that arrives just before the loot
      window still counts for the bracket it left).
    * SKILL_LINES_CHANGED / CHAT_MSG_SKILL re-read the skill (hub GaarForever.FishingSkill). If it
      is higher than the last known skill, the points gained go to the zone and bracket of the last
      catch (at most 60 s old). The last known skill moves up at once, so one skill-up is counted
      once however many events report it. A lower skill only moves the baseline.
  Only events; secret values are never compared (hub Num).
]]

local _, ns = ...
ns = type(ns) == "table" and ns or {}

local BF = _G.GaarForever
local Num = BF and BF.Num

local R = {}
ns.skillrate = R

local BRACKET = 25
local ATTRIBUTE_WINDOW = 60   -- seconds after a catch in which a skill-up still belongs to it
local FEW = 10                -- fewer catches than this is flagged "(few)"

local db                      -- GaarFishingForeverDB, bound at ADDON_LOADED
local lastSkill               -- last known Fishing skill (not saved)
local lastCatch               -- { map, low, at }: where and when the last catch happened

function R.Bracket(skill)
    local low = math.floor(skill / BRACKET) * BRACKET
    return low, low + BRACKET - 1
end

local function Now() return type(_G.GetTime) == "function" and _G.GetTime() or 0 end

local function Cell(map, low, create)
    if not db then return nil end
    local z = db.rate and db.rate[map]
    if not z then
        if not create then return nil end
        db.rate = db.rate or {}
        z = {}
        db.rate[map] = z
    end
    local c = z[low]
    if not c and create then
        c = { c = 0, u = 0 }
        z[low] = c
    end
    return c
end

local function ReadSkill()
    local f = BF and BF.FishingSkill
    local v = f and f()
    return Num and Num(v) or nil
end

-- A catch at mapID with the skill read now. Returns true when counted.
function R.Catch(mapID, skill, now)
    if not db then return false end
    mapID = Num and Num(mapID) or nil
    skill = Num and Num(skill) or nil
    if not mapID or not skill then return false end
    now = now or Now()
    local before = lastSkill or skill
    if skill < before then before = skill end
    local low = R.Bracket(before)
    Cell(mapID, low, true).c = Cell(mapID, low, true).c + 1
    lastCatch = { map = mapID, low = low, at = now }
    if skill > before then
        -- the skill-up arrived before the loot window: it belongs to this catch
        Cell(mapID, low, true).u = Cell(mapID, low, true).u + (skill - before)
    end
    lastSkill = skill
    return true
end

-- The skill read after an event. Returns the points counted (0 when none).
function R.SkillChanged(skill, now)
    skill = Num and Num(skill) or nil
    if not skill then return 0 end
    now = now or Now()
    local before = lastSkill
    lastSkill = skill
    if not before or skill <= before then return 0 end
    if not db or not lastCatch or now - lastCatch.at > ATTRIBUTE_WINDOW then return 0 end
    local gained = skill - before
    local c = Cell(lastCatch.map, lastCatch.low, true)
    c.u = c.u + gained
    return gained
end

local function Per(c, u)
    if u > 0 then return string.format("%.1f per up", c / u) end
    return "no skill-up yet"
end

local function Line(name, cell, withRange)
    local c, u = cell.c, cell.u
    local s = string.format("%s: %d catches / %d ups = %s", name, c, u, Per(c, u))
    if u == 0 then s = string.format("%s: %d catches / 0 ups (no skill-up yet)", name, c) end
    if c < FEW then s = s .. " (few)" end
    return s
end

-- Zones with data in bracket low, sorted by catches per up (lower first; no ups last, most catches first).
function R.Sorted(low, nameOf)
    local out = {}
    for map, z in pairs(db and db.rate or {}) do
        local c = z[low]
        if type(c) == "table" and c.c > 0 then
            out[#out + 1] = { map = map, name = nameOf(map), c = c.c, u = c.u }
        end
    end
    table.sort(out, function(a, b)
        local ra, rb = a.u > 0 and a.c / a.u or math.huge, b.u > 0 and b.c / b.u or math.huge
        if ra ~= rb then return ra < rb end
        if a.c ~= b.c then return a.c > b.c end
        return a.name < b.name
    end)
    return out
end

-- The lines for /gfish rate [all]. mode nil = current bracket, "all" = everything.
function R.Lines(mode, mapID, skill, nameOf)
    local lines = {}
    nameOf = nameOf or function(m) return "map " .. tostring(m) end
    if mode == "all" then
        local maps = {}
        for map in pairs(db and db.rate or {}) do maps[#maps + 1] = map end
        table.sort(maps, function(a, b) return nameOf(a) < nameOf(b) end)
        for _, map in ipairs(maps) do
            local lows = {}
            for low in pairs(db.rate[map]) do lows[#lows + 1] = low end
            table.sort(lows)
            for _, low in ipairs(lows) do
                local cell = db.rate[map][low]
                if cell.c > 0 then
                    lines[#lines + 1] = Line(string.format("%s (%d-%d)", nameOf(map), low, low + BRACKET - 1), cell)
                end
            end
        end
        if #lines == 0 then lines[1] = "rate: no data yet" end
        return lines
    end
    if not skill then return { "rate: your Fishing skill is not learned" } end
    local low, high = R.Bracket(skill)
    lines[1] = string.format("rate, bracket %d-%d (your Fishing %d):", low, high, skill)
    local here = mapID and Cell(mapID, low)
    lines[2] = "here: " .. (here and here.c > 0 and Line(nameOf(mapID), here) or "no catches in this zone and bracket yet")
    local list = R.Sorted(low, nameOf)
    if #list > 0 then
        lines[#lines + 1] = "zones in this bracket, fastest first:"
        for _, e in ipairs(list) do lines[#lines + 1] = "  " .. Line(e.name, e) end
    end
    return lines
end

-- "Rate here (bracket X-Y): N catches / M ups" for /gfish zone, or nil without a skill.
function R.HereLine(mapID, skill)
    if not skill then return nil end
    local low, high = R.Bracket(skill)
    local cell = mapID and Cell(mapID, low)
    return string.format("Rate here (bracket %d-%d): %d catches / %d ups", low, high,
        cell and cell.c or 0, cell and cell.u or 0)
end

function R.Reset()
    if db then db.rate = nil end
    lastCatch = nil
end

function R.Bind(accountDb)
    db = accountDb
    local clean = {}
    if type(db.rate) == "table" then
        for map, z in pairs(db.rate) do
            map = Num and Num(map)
            if map and type(z) == "table" then
                local cz = {}
                for low, c in pairs(z) do
                    low = Num and Num(low)
                    if low and type(c) == "table" and Num(c.c) and Num(c.u) and c.c >= 0 and c.u >= 0 then
                        cz[low] = { c = math.floor(c.c), u = math.floor(c.u) }
                    end
                end
                if next(cz) then clean[map] = cz end
            end
        end
    end
    db.rate = next(clean) and clean or nil
end

function R.Slash(arg)
    local A = ns.addon
    local function P(s) if A and A.Print then A:Print(s) else print(s) end end
    local a = (arg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if a == "reset" then
        R.Reset()
        P("skill-up rate data cleared.")
        return
    end
    local Z = ns.zoneskill
    local nameOf = Z and Z.MapName or nil
    for _, l in ipairs(R.Lines(a == "all" and "all" or nil, Z and Z.CurrentMap(), ReadSkill(), nameOf)) do P(l) end
end

function R.HelpLine()
    return "/gfish rate [all | reset] - catches per Fishing skill-up for this zone and your bracket, and every zone in it ('all': every bracket)"
end

function R.StatusLine()
    local zones, catches, ups = 0, 0, 0
    for _, z in pairs(db and db.rate or {}) do
        zones = zones + 1
        for _, c in pairs(z) do catches = catches + c.c; ups = ups + c.u end
    end
    return string.format("skill-up rate: %d zones, %d catches, %d ups (/gfish rate)", zones, catches, ups)
end

-- ZoneSkill.lua's ns.OnCatch calls this too.
function R.OnCatch()
    local Z = ns.zoneskill
    local map = Z and Z.CurrentMap()
    local skill = ReadSkill()
    if map and skill then R.Catch(map, skill) end
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL" }) do
    pcall(events.RegisterEvent, events, e)
end
events:SetScript("OnEvent", function(_, event)
    local ok, err = pcall(function()
        local skill = ReadSkill()
        if event == "PLAYER_LOGIN" then lastSkill = skill
        elseif skill then R.SkillChanged(skill) end
    end)
    if not ok then R.lastError = event .. ": " .. tostring(err) end
end)
