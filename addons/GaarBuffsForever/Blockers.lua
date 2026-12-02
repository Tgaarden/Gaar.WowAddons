--[[
  GaarBuffsForever - blocking buffs (since 1.15). WoW Forever has buffs that make the game refuse a
  class buff ("A more powerful spell is already active"), so a row says "Missing Mark of the Wild"
  that can never be cast. This file keeps such rows out of the box.

    * Camp Benefits (Forever's own campfire buff). A unit with the aura "Camp Benefits" counts as
      having Mark of the Wild when the aura's tooltip (C_TooltipInfo.GetUnitBuffByAuraInstanceID)
      mentions the Enchanted Lute part ("Enchanted Lute" or "all attributes"). When the tooltip
      cannot be read (secret, no API) it counts anyway: hiding a row is safer than nagging. A
      Camp Benefits with only the other parts (a Sharpening Wheel alone) does not count. The
      verdict is cached per aura instance. The aura's spell ID is recorded the first time it is
      seen (GaarBuffsForeverDB.campIds), so it is also found by ID.
    * Learning. Clicking one of our rows remembers family and target for a few seconds (PreClick on
      our own button). When the game then answers "A more powerful spell is already active"
      (UI_ERROR_MESSAGE, compared against SPELL_FAILED_AURA_BOUNCED when it is not secret), that
      family counts as satisfied for that unit until any aura that was on it (not yours) is gone,
      or 30 minutes. The names of the unit's auras (not yours) are candidates for a saved blocker:
      GaarBuffsForeverDB.blockers[family][auraName] = true is written when one candidate is left,
      which a second failure on another unit narrows down (the names both failures share), so a
      common buff is not blamed. A unit with a saved blocker aura counts at once next session.
    * /gbuff blockers lists what has been learned, /gbuff blockers reset clears it; /gbuff status
      lists the blockers that match someone in your group now.

  Nothing here touches a Blizzard frame or a secure attribute; it only filters the rows (AddMissing)
  and reads auras and tooltips in pcall, never comparing a secret value.
]]

local _, ns = ...

local B = {}
ns.Blockers = B

local LEARN_SECONDS = 1800   -- how long a learned block lasts at most
local CLICK_WINDOW = 5       -- seconds between the click and the error
local CAMP_NAME = "camp benefits"
local CAMP_FAMILY = "motw"
local LUTE_WORDS = { "enchanted lute", "all attributes" }
local BOUNCED_FALLBACK = "A more powerful spell is already active."

local session = {}   -- "<guid>|<family>" -> { t, keys = { [key] = true }, names = {...}, unit }
local tipCache = {}  -- "<guid>:<aura instance>" -> true / false
local campIds = {}   -- spell IDs of Camp Benefits seen this session
local pending = {}   -- family -> { [auraName] = true }: the candidates still standing
local last           -- { family, unit, t }: the row clicked last

local function Now()
    local v = type(_G.GetTime) == "function" and ns.Num(_G.GetTime()) or nil
    return v or 0
end

local function DB() return ns.DB and ns.DB() or nil end

local function Count(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
end

local function Sorted(set)
    local list = {}
    for k in pairs(set or {}) do list[#list + 1] = tostring(k) end
    table.sort(list)
    return list
end

local function GuidOf(unit) return ns.UnitGUIDPlain(unit) or unit end

local function Buffs(unit)
    local ok, list = pcall(ns.ReadBuffs, unit)
    if ok and type(list) == "table" then return list end
    return {}
end

-- ---------------------------------------------------------------------------
-- Camp Benefits
-- ---------------------------------------------------------------------------

local function IsCamp(b)
    local name = b.name and ns.Str(b.name)
    local byName = name ~= nil and name:lower() == CAMP_NAME
    local id = b.id
    local db = DB()
    local byId = id ~= nil and (campIds[id] or (db and type(db.campIds) == "table" and db.campIds[id] == true)) or false
    if byName and id and not campIds[id] then
        campIds[id] = true
        if db then
            if type(db.campIds) ~= "table" then db.campIds = {} end
            db.campIds[id] = true
        end
    end
    return byName or byId
end

-- true: the tooltip names the Enchanted Lute part; false: it was read and does not; nil: not readable.
local function LuteState(unit, aid)
    local ok, state = pcall(function()
        local T = _G.C_TooltipInfo
        if type(T) ~= "table" or type(T.GetUnitBuffByAuraInstanceID) ~= "function" then return nil end
        local data = T.GetUnitBuffByAuraInstanceID(unit, aid)
        if type(data) ~= "table" or ns.Secret(data) then return nil end
        local U = _G.TooltipUtil
        if type(U) == "table" and type(U.SurfaceArgs) == "function" then pcall(U.SurfaceArgs, data) end
        local lines = data.lines
        if type(lines) ~= "table" or ns.Secret(lines) then return nil end
        local read, secretSeen = 0, false
        for i = 1, #lines do
            local l = lines[i]
            local text = type(l) == "table" and l.leftText or nil
            if ns.Secret(text) then
                secretSeen = true
            elseif type(text) == "string" then
                read = read + 1
                local low = text:lower()
                for _, w in ipairs(LUTE_WORDS) do
                    if low:find(w, 1, true) then return true end
                end
            end
        end
        if read > 0 and not secretSeen then return false end
        return nil
    end)
    if ok then return state end
    return nil
end

local function CampSatisfies(unit, b)
    local aid = b.aid
    if not aid then return true end
    local key = GuidOf(unit) .. ":" .. tostring(aid)
    local cached = tipCache[key]
    if cached ~= nil then return cached end
    local state = LuteState(unit, aid)
    if state == nil then return true end        -- unreadable: hide rather than nag, and read again later
    if Count(tipCache) > 400 then tipCache = {} end
    tipCache[key] = state
    return state
end

-- ---------------------------------------------------------------------------
-- Matching
-- ---------------------------------------------------------------------------

local function AuraKey(b)
    if b.aid then return "i" .. tostring(b.aid) end
    if b.name then return "n" .. b.name end
    return nil
end

-- Whether `family` is satisfied on `unit` by a blocking buff: true plus what blocks, or false.
function B.Matches(unit, family)
    if not unit or not family then return false end
    local buffs = Buffs(unit)
    if family == CAMP_FAMILY then
        for _, b in ipairs(buffs) do
            if IsCamp(b) and CampSatisfies(unit, b) then return true, "Camp Benefits" end
        end
    end
    local db = DB()
    local saved = db and type(db.blockers) == "table" and db.blockers[family]
    if type(saved) == "table" then
        for _, b in ipairs(buffs) do
            if b.name and saved[b.name] == true then return true, b.name end
        end
    end
    local sk = GuidOf(unit) .. "|" .. family
    local s = session[sk]
    if s then
        if Now() - s.t > LEARN_SECONDS then
            session[sk] = nil
        else
            local present = {}
            for _, b in ipairs(buffs) do
                local k = AuraKey(b)
                if k then present[k] = true end
            end
            for k in pairs(s.keys) do
                if not present[k] then session[sk] = nil return false end
            end
            return true, "learned (" .. table.concat(Sorted(s.names), ", ") .. ")"
        end
    end
    return false
end

-- AddMissing asks this before it adds a "missing" row.
function B.Skip(e)
    if not (e and e.unit and e.section) then return false end
    local ok, hit = pcall(B.Matches, e.unit, e.section)
    return ok and hit == true
end

-- ---------------------------------------------------------------------------
-- Learning
-- ---------------------------------------------------------------------------

-- Called from a row's PreClick hook.
function B.NoteClick(entry)
    if type(entry) ~= "table" or entry.fake or not entry.unit or not entry.section then return end
    last = { family = entry.section, unit = entry.unit, t = Now() }
end

local function Persist(family, names)
    local db = DB()
    if not db then return end
    if type(db.blockers) ~= "table" then db.blockers = {} end
    if type(db.blockers[family]) ~= "table" then db.blockers[family] = {} end
    for n in pairs(names) do db.blockers[family][n] = true end
end

-- The game said "A more powerful spell is already active" for the last row clicked.
function B.OnBounced()
    local l = last
    last = nil
    if not l or Now() - l.t > CLICK_WINDOW then return false end
    local keys, names = {}, {}
    local camp = false
    for _, b in ipairs(Buffs(l.unit)) do
        if IsCamp(b) then camp = true end
        if b.mine ~= true then
            local k = AuraKey(b)
            if k then keys[k] = true end
            if b.name then names[b.name] = true end
        end
    end
    session[GuidOf(l.unit) .. "|" .. l.family] = { t = Now(), keys = keys, names = names, unit = l.unit }
    if not camp then
        local cand = names
        local prev = pending[l.family]
        if prev then
            local both = {}
            for n in pairs(cand) do
                if prev[n] then both[n] = true end
            end
            if next(both) then cand = both end
        end
        pending[l.family] = cand
        if Count(cand) == 1 then Persist(l.family, cand) end
    end
    ns.Print("a more powerful spell blocks " .. l.family .. " on that member; the row stays hidden until the buffs change"
        .. " (/gbuff blockers lists what is learned).")
    if not ns.InCombat() and ns.Refresh then pcall(ns.Refresh) end
    return true
end

-- UI_ERROR_MESSAGE arguments, whatever their order.
function B.OnError(...)
    local want = type(_G.SPELL_FAILED_AURA_BOUNCED) == "string" and _G.SPELL_FAILED_AURA_BOUNCED or BOUNCED_FALLBACK
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if type(v) == "string" and not ns.Secret(v) and v == want then
            return B.OnBounced()
        end
    end
    return false
end

-- ---------------------------------------------------------------------------
-- Commands and status
-- ---------------------------------------------------------------------------

function B.Reset()
    local db = DB()
    if db then db.blockers, db.campIds = nil, nil end
    session, tipCache, campIds, pending, last = {}, {}, {}, {}, nil
end

local function Slash(cmd, arg)
    if cmd ~= "blockers" then return false end
    if arg == "reset" or arg == "clear" then
        B.Reset()
        ns.Print("blockers: everything learned is cleared.")
        if ns.Refresh then pcall(ns.Refresh) end
        return true
    end
    local db = DB()
    local any = false
    for fam, names in pairs(db and type(db.blockers) == "table" and db.blockers or {}) do
        ns.Print("blockers: " .. fam .. ": " .. table.concat(Sorted(names), ", "))
        any = true
    end
    ns.Print("blockers: Camp Benefits (with the Enchanted Lute part) counts as Mark of the Wild"
        .. (Count(db and db.campIds) > 0 and (", spell IDs seen: " .. table.concat(Sorted(db.campIds), ", ")) or ""))
    if not any then ns.Print("blockers: none learned yet; one is learned when a cast fails with \"A more powerful spell is already active\".") end
    local n = Count(session)
    if n > 0 then ns.Print("blockers: " .. n .. " learned this session (until their auras change, 30 min at most).") end
    ns.Print("/gbuff blockers reset - forget everything learned")
    return true
end

local function Help()
    return { "/gbuff blockers - buffs that block a class buff (Camp Benefits, learned ones); /gbuff blockers reset clears them" }
end

local function Status()
    local lines = {}
    local db = DB()
    local saved = {}
    for fam, names in pairs(db and type(db.blockers) == "table" and db.blockers or {}) do
        saved[#saved + 1] = fam .. " (" .. table.concat(Sorted(names), ", ") .. ")"
    end
    table.sort(saved)
    lines[#lines + 1] = "blockers: " .. (#saved > 0 and table.concat(saved, "; ") or "none saved") .. " + Camp Benefits (Mark of the Wild)"
    local families = { [CAMP_FAMILY] = true }
    for fam in pairs(db and type(db.blockers) == "table" and db.blockers or {}) do families[fam] = true end
    for k in pairs(session) do families[k:match("|(.*)$") or k] = true end
    local active = {}
    local okU, units = pcall(ns.GroupUnits)
    for _, u in ipairs(okU and units or {}) do
        for _, fam in ipairs(Sorted(families)) do
            local ok, hit, why = pcall(B.Matches, u, fam)
            if ok and hit then
                local _, plain = ns.UnitLabel(u)
                active[#active + 1] = fam .. " on " .. tostring(plain or u) .. ": " .. tostring(why)
            end
        end
    end
    lines[#lines + 1] = "active blockers now: " .. (#active > 0 and table.concat(active, "; ") or "none")
    return lines
end

ns.extras = ns.extras or {}
ns.extras[#ns.extras + 1] = {
    savedKeys = { blockers = true, campIds = true },
    Slash = Slash, Help = Help, Status = Status,
}

local ok, f = pcall(function() return _G.CreateFrame and _G.CreateFrame("Frame") end)
if ok and f then
    pcall(f.RegisterEvent, f, "UI_ERROR_MESSAGE")
    f:SetScript("OnEvent", function(_, _, ...)
        pcall(B.OnError, ...)
    end)
    B.Events = f
end
