--[[
  GaarGroupForever - LfgPlayers.lua: a "Players" window next to the group finder (1.8.0).

  Why: Blizzard's group finder (Blizzard_GroupFinder_VanillaStyle, LFGParentFrame tab "Browse" =
  LFGBrowseFrame) lists Groups above Players, so with many groups you scroll down after every refresh.
  This window lists ONLY the solo players of the current search results, filtered and sorted, in a
  frame of our own. It replaces LfgFilter.lua (1.7.x), which edited Blizzard's list.

  Blizzard's window is left 100% original. Nothing here writes a field on, hooks a function of, or
  calls a method that changes a Blizzard frame. What we do with Blizzard frames:
    * LFGParentFrame:HookScript("OnShow" / "OnHide") - to follow the group finder (show / hide).
    * our window is anchored TOPLEFT to LFGParentFrame's TOPRIGHT (a point on OUR frame).
    * reads: LFGParentFrame:GetRight()/GetTop()/GetEffectiveScale() (drag offset), LFGBrowseFrame.searching,
      LFGBrowseFrame.CategoryDropdown:GetValue() and .ActivityDropdown.selectedValues (what Blizzard
      would search for), LFGUtil_GetFilteredActivities(categoryID).
  Data comes from C_LFGList only: GetFilteredSearchResults (Blizzard's own list source; falls back to
  GetSearchResults), GetSearchResultInfo, GetSearchResultPlayerInfo(id, 1), GetActiveEntryInfo,
  GetActivityInfoTable. A secret value is never compared or concatenated: it is treated as unknown.

  Refresh - decision: GLOW, never a search from a timer. Evidence (Gethe/wow-ui-source, live):
    * Blizzard_APIDocumentationGenerated/LFGListInfoDocumentation.lua: C_LFGList.Search has
      "HasRestrictions = true" (like CreateListing / ReportGroupAsAdvertisement); the read calls
      (GetSearchResults, GetSearchResultInfo ...) have no such flag. Search has been a hardware-event
      call on the 9.x+ engine, and we cannot prove otherwise for WoW Forever.
    * Blizzard_LFGVanilla_Browse.lua only reaches C_LFGList.Search through LFGBrowse_DoSearch(), called
      from the Refresh button's OnClick (LFGBrowseSearchButton_OnClick), a dropdown pick, OnLoad /
      LFG_LIST_SHOW_SEARCH (SearchActiveEntry) - always a click or Blizzard's own secure path, never a
      timer. Its only throttle is LFGBrowseFrame.searching (one search at a time).
  So the interval (Off, 15, 30, 60, 120 s) only marks the refresh as due: our Refresh button pulses and
  reads "Refresh (due)" (a countdown before that). Clicking it (a hardware event) runs the same search
  Blizzard's Refresh does: C_LFGList.Search(categoryID, 0, 0, nil, false, nil, activityIDs) with the
  category and activities read from Blizzard's dropdowns (all activities of the category when none is
  picked; your own listing's activities when no category is set). Not in combat, not while a search is
  running (ours or Blizzard's). Blizzard's list updates itself from LFG_LIST_SEARCH_RESULTS_RECEIVED on
  its own secure path; its spinner does not show because we never write LFGBrowseFrame.searching.
  P.SEARCH_RESTRICTED = false would switch to the auto path (search from the timer, only while the
  window is shown, out of combat, at most every P.MIN_AUTO_GAP s); it stays true.

  The list updates live on LFG_LIST_SEARCH_RESULTS_RECEIVED / LFG_LIST_SEARCH_RESULT_UPDATED /
  LFG_LIST_ACTIVE_ENTRY_UPDATE (coalesced to one rebuild per tick, only while the window is shown).

  Settings: GaarGroupForeverDB (account): lfgTank / lfgHealer / lfgDps (the same keys the 1.7 role
  filter used, so they carry over), lfgClassesOff ("WARRIOR,MAGE"), lfgSameActivity, playersFollow,
  playersInterval, playersX / playersY (offset from the dock point past the group finder's side tabs, 1.8.1), playersDock.
  GaarGroupForeverCharDB (per character): lfgLevelAuto, lfgLevelMin, lfgLevelMax.
]]

local _G = _G
local API = _G.GaarGroupForeverAPI
local M = API and API._M
if not M then return end

local BF = _G.GaarForever
local IsSecret = BF.IsSecret
local DOT = " \194\183 "

M.Defaults.lfgTank = true
M.Defaults.lfgHealer = true
M.Defaults.lfgDps = true
M.Defaults.lfgClassesOff = ""
M.Defaults.lfgSameActivity = false
M.Defaults.playersFollow = true
M.Defaults.playersInterval = 30
M.Defaults.playersX = 0
M.Defaults.playersY = 0

local P = {
    BLIZZ_ADDON = "Blizzard_GroupFinder_VanillaStyle",
    SEARCH_RESTRICTED = true,
    SEARCH_WHY = "C_LFGList.Search has HasRestrictions = true (LFGListInfoDocumentation.lua) and Blizzard only "
        .. "calls it from a click; a timer call could be blocked",
    INTERVALS = { 0, 15, 30, 60, 120 },
    MIN_AUTO_GAP = 15,  -- auto path only: seconds between two timer searches
    FLIGHT_TIMEOUT = 10, -- a search with no answer after this long no longer blocks the next one
    TICK = 0.25,
    LEVEL_SPAN = 3,
    ROWS = 9, ROWH = 30, WIDTH = 340,
    ROLES = {
        { key = "tank", db = "lfgTank", label = "Tank", plural = "tanks", atlas = "groupfinder-icon-role-large-tank",
          coords = { 0, 19 / 64, 22 / 64, 41 / 64 } },
        { key = "healer", db = "lfgHealer", label = "Healer", plural = "healers", atlas = "groupfinder-icon-role-large-heal",
          coords = { 20 / 64, 39 / 64, 1 / 64, 20 / 64 } },
        { key = "dps", db = "lfgDps", label = "DPS", plural = "DPS", atlas = "groupfinder-icon-role-large-dps",
          coords = { 20 / 64, 39 / 64, 22 / 64, 41 / 64 } },
    },
    ALIASES = { tank = "tank", tanks = "tank", healer = "healer", healers = "healer", heal = "healer", heals = "healer",
        dps = "dps", damage = "dps", damager = "dps" },
    VANILLA_CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" },
    FILTERS = { "role", "level", "class", "activity" },
    installed = false,
    parent = nil,       -- the frame we follow (LFGParentFrame)
    frame = nil,        -- our window
    shown = {},         -- entries that pass the filters, sorted
    stats = nil,        -- counts of the last build (debug, header)
    selected = nil,     -- resultID of the selected row
    offset = 0,         -- first row shown (mouse wheel)
    dirty = true,
    due = false,
    remaining = nil,    -- seconds until the refresh is due (nil: interval off)
    inFlight = false,
    flightAt = nil,
    lastSearchAt = nil, -- our last C_LFGList.Search call
    lastResultsAt = nil, -- last LFG_LIST_SEARCH_RESULTS_RECEIVED (anyone's search)
    openedAt = nil,
    searches = 0,       -- searches we made this session
    timerSearches = 0,  -- of those, from the timer (auto path only)
    lastSearchMsg = nil,
}
M.LfgPlayers = P

local function Now()
    local t = M.Q(_G.GetTime)
    return type(t) == "number" and t or 0
end

local function plain(v)
    if IsSecret(v) then return nil end
    return v
end

local function plainNum(v)
    v = plain(v)
    return type(v) == "number" and v or nil
end

local function plainStr(v)
    v = plain(v)
    return type(v) == "string" and v ~= "" and v or nil
end

local function plainBool(v)
    if IsSecret(v) then return nil end
    if v == nil then return false end
    return v and true or false
end

local function InCombat() return M.Q(_G.InCombatLockdown) and true or false end

-- ---------------------------------------------------------------------------
-- Settings (pure, tested headless)
-- ---------------------------------------------------------------------------

function P.RoleByKey(key)
    for _, r in ipairs(P.ROLES) do if r.key == key then return r end end
end

function P.IsOn(key)
    local r = P.RoleByKey(key)
    if not r or not M.db then return true end
    return M.db[r.db] ~= false
end

function P.Enabled()
    return { tank = P.IsOn("tank"), healer = P.IsOn("healer"), dps = P.IsOn("dps") }
end

function P.NumOn()
    local n = 0
    for _, r in ipairs(P.ROLES) do if P.IsOn(r.key) then n = n + 1 end end
    return n
end

-- Shown? roles = { tank, healer, dps } (plain booleans). Any listed role on -> shown; no role -> shown.
function P.MatchesRoles(roles, enabled)
    if type(roles) ~= "table" then return true end
    if enabled.tank and enabled.healer and enabled.dps then return true end
    if not (roles.tank or roles.healer or roles.dps) then return true end
    return (roles.tank and enabled.tank) or (roles.healer and enabled.healer) or (roles.dps and enabled.dps) or false
end

-- Sets one role. Returns ok, message. The last role that is on stays on.
function P.SetRole(key, on)
    local r = P.RoleByKey(key)
    if not r or not M.db then return false, "unknown role" end
    on = on and true or false
    if not on and P.IsOn(key) and P.NumOn() <= 1 then
        return false, "at least one role stays on (/ggf players all switches every role and class on)"
    end
    M.db[r.db] = on
    P.Changed()
    return true, r.label .. " " .. (on and "shown" or "hidden")
end

function P.ToggleRole(key) return P.SetRole(key, not P.IsOn(key)) end

-- Every role and class on again.
function P.ShowAll()
    if not M.db then return end
    for _, r in ipairs(P.ROLES) do M.db[r.db] = true end
    M.db.lfgClassesOff = ""
    P.Changed()
end

-- Levels ---------------------------------------------------------------------

function P.MyLevel()
    return plainNum(M.Q(_G.UnitLevel, "player")) or 1
end

function P.MaxLevel()
    for _, name in ipairs({ "GetMaxPlayerLevel", "GetMaxLevelForPlayerExpansion" }) do
        local n = plainNum(M.Q(_G[name]))
        if n and n > 0 then return n end
    end
    local n = plainNum(_G.MAX_PLAYER_LEVEL)
    return (n and n > 0) and n or 60
end

local function clampLevel(n)
    n = math.floor(tonumber(n) or 1)
    local max = P.MaxLevel()
    if n < 1 then n = 1 elseif n > max then n = max end
    return n
end

function P.LevelAuto()
    return not (M.cdb and M.cdb.lfgLevelAuto == false)
end

-- The default level range of your own listing's instance(s): lo, hi, names or nil. Per activity the
-- suggested range (minLevelSuggestion/maxLevelSuggestion) when > 0, else minLevel/maxLevel; several
-- activities give the union. Reads GetActivityInfoTable, or GetActivityInfo when the table API is missing.
local function activityLevels(lfg, id)
    local info = M.Q(lfg.GetActivityInfoTable, id)
    if type(info) == "table" then
        local a, b = plainNum(info.minLevelSuggestion), plainNum(info.maxLevelSuggestion)
        if not (a and a > 0 and b and b > 0) then a, b = plainNum(info.minLevel), plainNum(info.maxLevel) end
        return a, b, plainStr(info.fullName) or plainStr(info.shortName)
    end
    if type(lfg.GetActivityInfo) == "function" then
        local ok, name, _, _, _, minL, maxL = pcall(lfg.GetActivityInfo, id)
        if ok then return plainNum(minL), plainNum(maxL), plainStr(name) end
    end
end

function P.InstanceRange()
    local lfg = _G.C_LFGList
    if type(lfg) ~= "table" or not M.Q(lfg.HasActiveEntryInfo) then return nil end
    local info = M.Q(lfg.GetActiveEntryInfo)
    if type(info) ~= "table" then return nil end
    local ids = plain(info.activityIDs)
    local list = {}
    if type(ids) == "table" then for _, id in ipairs(ids) do list[#list + 1] = plainNum(id) end end
    local single = plainNum(info.activityID)
    if #list == 0 and single then list[1] = single end
    local lo, hi, names = nil, nil, {}
    for _, id in ipairs(list) do
        if id and id ~= 0 then
            local a, b, name = activityLevels(lfg, id)
            if a and b and a > 0 and b > 0 then
                if a > b then a, b = b, a end
                lo = (not lo or a < lo) and a or lo
                hi = (not hi or b > hi) and b or hi
                if name then names[#names + 1] = name end
            end
        end
    end
    if not lo then return nil end
    return clampLevel(lo), clampLevel(hi), table.concat(names, ", ")
end

-- The auto range and where it comes from: lo, hi, source text.
function P.AutoRange()
    local lo, hi, name = P.InstanceRange()
    if lo then return lo, hi, (name ~= "" and name or "your listing") end
    local me = P.MyLevel()
    return me - P.LEVEL_SPAN, me + P.LEVEL_SPAN, nil
end

function P.AutoSource()
    local lo, hi, src = P.AutoRange()
    lo, hi = clampLevel(lo), clampLevel(hi)
    if src then return "Auto: " .. src .. " " .. lo .. "-" .. hi end
    return "Auto: your level \194\177" .. P.LEVEL_SPAN
end

-- min, max (inclusive, clamped to 1..max level, min <= max).
function P.LevelRange()
    local lo, hi
    if P.LevelAuto() or not M.cdb then
        lo, hi = P.AutoRange()
    else
        lo = tonumber(M.cdb.lfgLevelMin) or 1
        hi = tonumber(M.cdb.lfgLevelMax) or P.MaxLevel()
    end
    lo, hi = clampLevel(lo), clampLevel(hi)
    if lo > hi then lo, hi = hi, lo end
    return lo, hi
end

function P.SetLevelAuto(on)
    if not M.cdb then return end
    if not on then -- start the manual range from what auto showed
        local lo, hi = P.LevelRange()
        M.cdb.lfgLevelMin, M.cdb.lfgLevelMax = lo, hi
    end
    M.cdb.lfgLevelAuto = on and true or false
    P.Changed()
end

-- A manual range (auto off). Either may be nil = keep.
function P.SetLevelRange(lo, hi)
    if not M.cdb then return end
    local curLo, curHi = P.LevelRange()
    lo, hi = clampLevel(tonumber(lo) or curLo), clampLevel(tonumber(hi) or curHi)
    if lo > hi then lo, hi = hi, lo end
    M.cdb.lfgLevelAuto = false
    M.cdb.lfgLevelMin, M.cdb.lfgLevelMax = lo, hi
    P.Changed()
    return lo, hi
end

-- Classes --------------------------------------------------------------------

-- The classes of this client, in Blizzard's sort order: CLASS_SORT_ORDER (or the 9 vanilla classes),
-- kept only when the client names them (LOCALIZED_CLASS_NAMES_MALE) and, when it can say, has them
-- (GetNumClasses + GetClassInfo).
function P.Classes()
    if P.classList then return P.classList end
    local order = type(_G.CLASS_SORT_ORDER) == "table" and #_G.CLASS_SORT_ORDER > 0 and _G.CLASS_SORT_ORDER
        or P.VANILLA_CLASSES
    local names = type(_G.LOCALIZED_CLASS_NAMES_MALE) == "table" and _G.LOCALIZED_CLASS_NAMES_MALE or nil
    local have
    local n = plainNum(M.Q(_G.GetNumClasses))
    local getInfo = _G.GetClassInfo
    if type(getInfo) == "function" then
        -- Classic-era clients: GetNumClasses() counts the classes (9) but Druid is classID 11, so a
        -- 1..n loop misses it. Scan past the count and skip the gaps (1.8.2).
        have = {}
        for i = 1, math.max(n or 0, 13) do
            local ok, _, file = pcall(getInfo, i)
            if ok and type(file) == "string" and not IsSecret(file) then have[file] = true end
        end
        if next(have) == nil then have = nil end
    end
    local list = {}
    for _, cf in ipairs(order) do
        if type(cf) == "string" and (not names or names[cf]) and (not have or have[cf]) then list[#list + 1] = cf end
    end
    if #list == 0 then for i, cf in ipairs(P.VANILLA_CLASSES) do list[i] = cf end end
    P.classList = list
    return list
end

function P.ClassName(cf)
    local names = _G.LOCALIZED_CLASS_NAMES_MALE
    local n = type(names) == "table" and plainStr(names[cf])
    return n or (cf:sub(1, 1) .. cf:sub(2):lower())
end

-- { WARRIOR = true, ... } of the classes switched off.
function P.ClassesOff()
    local out = {}
    local s = M.db and M.db.lfgClassesOff
    if type(s) == "string" then for cf in s:gmatch("[%u_]+") do out[cf] = true end end
    return out
end

function P.ClassOn(cf) return not P.ClassesOff()[cf] end

function P.SetClass(cf, on)
    if not M.db or type(cf) ~= "string" then return end
    local off = P.ClassesOff()
    off[cf] = (not on) or nil
    local list = {}
    for _, c in ipairs(P.Classes()) do if off[c] then list[#list + 1] = c end end
    for c in pairs(off) do -- a class not in this client's list stays as it was
        local known = false
        for _, k in ipairs(list) do if k == c then known = true end end
        if not known then list[#list + 1] = c end
    end
    M.db.lfgClassesOff = table.concat(list, ",")
    P.Changed()
end

function P.ToggleClass(cf) P.SetClass(cf, not P.ClassOn(cf)) end

-- Activity -------------------------------------------------------------------

-- Your own listing's activity IDs as a set, or nil (no listing / unreadable).
function P.OwnActivities()
    local lfg = _G.C_LFGList
    if type(lfg) ~= "table" or not M.Q(lfg.HasActiveEntryInfo) then return nil end
    local info = M.Q(lfg.GetActiveEntryInfo)
    local ids = type(info) == "table" and plain(info.activityIDs)
    if type(ids) ~= "table" then return nil end
    local set, any = {}, false
    for _, id in ipairs(ids) do
        id = plainNum(id)
        if id and id ~= 0 then set[id] = true; any = true end
    end
    return any and set or nil
end

function P.SameActivity() return M.db and M.db.lfgSameActivity == true end

function P.SetSameActivity(on)
    if not M.db then return end
    M.db.lfgSameActivity = on and true or false
    P.Changed()
end

-- Refresh interval -----------------------------------------------------------

function P.Interval()
    local v = M.db and tonumber(M.db.playersInterval)
    for _, n in ipairs(P.INTERVALS) do if n == v then return n end end
    return 0
end

function P.SetInterval(n)
    n = tonumber(n)
    for _, v in ipairs(P.INTERVALS) do
        if v == n then
            M.db.playersInterval = v
            P.due = false
            P.Changed()
            return true
        end
    end
    return false
end

-- The next interval (dir = 1) or the previous one (dir = -1).
function P.CycleInterval(dir)
    local cur, list = P.Interval(), P.INTERVALS
    local i = 1
    for k, v in ipairs(list) do if v == cur then i = k end end
    i = ((i - 1 + (dir or 1)) % #list) + 1
    P.SetInterval(list[i])
end

function P.IntervalText(n)
    n = n or P.Interval()
    return n == 0 and "Off" or (n .. "s")
end

-- ---------------------------------------------------------------------------
-- Reading the search results (never compares a secret value)
-- ---------------------------------------------------------------------------

function P.ResultIDs()
    local lfg = _G.C_LFGList
    if type(lfg) ~= "table" then return {} end
    for _, fname in ipairs({ "GetFilteredSearchResults", "GetSearchResults" }) do
        local fn = lfg[fname]
        if type(fn) == "function" then
            local ok, _, list = pcall(fn)
            if ok and type(list) == "table" and not IsSecret(list) then return list end
        end
    end
    return {}
end

function P.ActivityName(id)
    local lfg = _G.C_LFGList
    local info = type(lfg) == "table" and M.Q(lfg.GetActivityInfoTable, id)
    if type(info) ~= "table" then return nil end
    return plainStr(info.fullName) or plainStr(info.shortName)
end

-- One search result as an entry, or nil + why ("self", "group", "delisted", "unknown").
function P.ReadResult(id, own)
    if id == nil or IsSecret(id) then return nil, "unknown" end
    local lfg = _G.C_LFGList
    if type(lfg) ~= "table" then return nil, "unknown" end
    local info = M.Q(lfg.GetSearchResultInfo, id)
    if type(info) ~= "table" then return nil, "unknown" end
    local hasSelf, delisted, num = plainBool(info.hasSelf), plainBool(info.isDelisted), plainNum(info.numMembers)
    if hasSelf == nil or num == nil then return nil, "unknown" end
    if hasSelf then return nil, "self" end
    if delisted then return nil, "delisted" end
    if num > 1 then return nil, "group" end
    local p = M.Q(lfg.GetSearchResultPlayerInfo, id, 1)
    p = type(p) == "table" and p or {}
    local e = {
        id = id,
        name = plainStr(p.name) or plainStr(info.leaderName),
        level = plainNum(p.level),
        classFile = plainStr(p.classFilename),
        className = plainStr(p.className),
        zone = plainStr(p.areaName),
        comment = plainStr(info.comment),
        activityIDs = {},
        activities = {},
    }
    local roles = type(p.lfgRoles) == "table" and p.lfgRoles or nil
    if roles then
        local t, h, d = plainBool(roles.tank), plainBool(roles.healer), plainBool(roles.dps)
        if t ~= nil and h ~= nil and d ~= nil then e.roles = { tank = t, healer = h, dps = d } end
    end
    local ids = plain(info.activityIDs)
    if type(ids) == "table" then
        local matching, other = {}, {}
        for _, aid in ipairs(ids) do
            aid = plainNum(aid)
            if aid then
                e.activityIDs[#e.activityIDs + 1] = aid
                local list = (own and own[aid]) and matching or other
                list[#list + 1] = aid
            end
        end
        for _, aid in ipairs(matching) do e.activities[#e.activities + 1] = P.ActivityName(aid) or ("#" .. aid) end
        for _, aid in ipairs(other) do e.activities[#e.activities + 1] = P.ActivityName(aid) or ("#" .. aid) end
        e.matching = #matching
    end
    local style = plain(info.playstyle)
    if style ~= nil and type(lfg.GetPlaystyleString) == "function" and #e.activityIDs > 0 then
        local ai = M.Q(lfg.GetActivityInfoTable, e.activityIDs[1])
        e.playstyle = plainStr(M.Q(lfg.GetPlaystyleString, style, ai))
    end
    return e
end

-- The filter context (read once per build).
function P.Context()
    local lo, hi = P.LevelRange()
    local own = P.OwnActivities()
    return {
        enabled = P.Enabled(), lo = lo, hi = hi, me = P.MyLevel(), classesOff = P.ClassesOff(),
        own = own, sameActivity = P.SameActivity() and own ~= nil,
    }
end

-- The filters a player fails: { role = true, level = true, ... } or nil when shown. Unknown = shown.
function P.Check(e, ctx)
    local fail
    if e.roles and not P.MatchesRoles(e.roles, ctx.enabled) then fail = fail or {}; fail.role = true end
    if e.level and (e.level < ctx.lo or e.level > ctx.hi) then fail = fail or {}; fail.level = true end
    if e.classFile and ctx.classesOff[e.classFile] then fail = fail or {}; fail.class = true end
    if ctx.sameActivity then
        local hit = false
        for _, aid in ipairs(e.activityIDs or {}) do if ctx.own[aid] then hit = true end end
        if not hit and #(e.activityIDs or {}) > 0 then fail = fail or {}; fail.activity = true end
    end
    return fail
end

-- Closest level to yours first (unknown level last), then name, then resultID.
function P.Sort(list, me)
    table.sort(list, function(a, b)
        local da = a.level and math.abs(a.level - me) or math.huge
        local db = b.level and math.abs(b.level - me) or math.huge
        if da ~= db then return da < db end
        local na, nb = (a.name or "~"):lower(), (b.name or "~"):lower()
        if na ~= nb then return na < nb end
        return (tonumber(a.id) or 0) < (tonumber(b.id) or 0)
    end)
    return list
end

-- Reads every result, filters and sorts. Sets P.shown and P.stats.
function P.Build()
    local ctx = P.Context()
    local stats = { results = 0, solo = 0, self = 0, group = 0, delisted = 0, unknown = 0, shown = 0, hidden = 0,
        by = { role = 0, level = 0, class = 0, activity = 0 }, ctx = ctx }
    local shown = {}
    for _, id in ipairs(P.ResultIDs()) do
        stats.results = stats.results + 1
        local e, why = P.ReadResult(id, ctx.own)
        if e then
            stats.solo = stats.solo + 1
            local fail = P.Check(e, ctx)
            if fail then
                stats.hidden = stats.hidden + 1
                for k in pairs(fail) do stats.by[k] = stats.by[k] + 1 end
            else
                shown[#shown + 1] = e
            end
        else
            stats[why] = (stats[why] or 0) + 1
        end
    end
    P.Sort(shown, ctx.me)
    stats.shown = #shown
    P.shown, P.stats = shown, stats
    local still = false
    for _, e in ipairs(shown) do if e.id == P.selected then still = true end end
    if not still then P.selected = nil end
    local maxOff = math.max(0, #shown - P.ROWS)
    if P.offset > maxOff then P.offset = maxOff end
    P.dirty = false
    return shown, stats
end

function P.Selected()
    for _, e in ipairs(P.shown) do if e.id == P.selected then return e end end
end

-- ---------------------------------------------------------------------------
-- Searching (hardware event only; see the header)
-- ---------------------------------------------------------------------------

-- What Blizzard's Refresh would search for: categoryID, activityIDs (or nil + why).
function P.SearchParams()
    local lfg = _G.C_LFGList
    if type(lfg) ~= "table" or type(lfg.Search) ~= "function" then return nil, nil, "this client has no C_LFGList.Search" end
    local browse = _G.LFGBrowseFrame
    local categoryID, activities = 0, nil
    if type(browse) == "table" then
        local dd = browse.CategoryDropdown
        if type(dd) == "table" and type(dd.GetValue) == "function" then
            local ok, v = pcall(dd.GetValue, dd)
            if ok then categoryID = plainNum(v) or 0 end
        end
        local add = browse.ActivityDropdown
        local sel = type(add) == "table" and add.selectedValues
        if type(sel) == "table" and not IsSecret(sel) then
            activities = {}
            for _, id in ipairs(sel) do id = plainNum(id); if id then activities[#activities + 1] = id end end
        end
    end
    if categoryID <= 0 then -- no category in Blizzard's dropdown: your own listing's activities
        activities = nil
        local own = P.OwnActivities()
        if own then
            for aid in pairs(own) do
                local ai = M.Q(lfg.GetActivityInfoTable, aid)
                local cat = type(ai) == "table" and plainNum(ai.categoryID)
                if cat and cat > 0 then
                    if categoryID <= 0 then categoryID = cat; activities = {} end
                    if cat == categoryID then activities[#activities + 1] = aid end
                end
            end
            if activities then table.sort(activities) end
        end
        if categoryID <= 0 then return nil, nil, "pick a category in the group finder first" end
    end
    if not activities or #activities == 0 then
        local list = M.Q(_G.LFGUtil_GetFilteredActivities, categoryID)
        activities = type(list) == "table" and list or nil
    end
    return categoryID, activities
end

function P.Searching()
    if P.inFlight and P.flightAt and Now() - P.flightAt < P.FLIGHT_TIMEOUT then return true end
    local browse = _G.LFGBrowseFrame
    return type(browse) == "table" and browse.searching == true -- Blizzard's own search (read only)
end

-- Runs the search. source = "click" (our Refresh button) or "timer" (auto path only). Returns ok, msg.
function P.DoSearch(source)
    if InCombat() then return false, "not in combat" end
    if P.Searching() then return false, "a search is already running" end
    local cat, acts, why = P.SearchParams()
    if not cat then return false, why end
    local ok, err = pcall(_G.C_LFGList.Search, cat, 0, 0, nil, false, nil, acts)
    if not ok then return false, "search failed: " .. tostring(err) end
    P.inFlight, P.flightAt, P.lastSearchAt = true, Now(), Now()
    P.searches = P.searches + 1
    if source == "timer" then P.timerSearches = P.timerSearches + 1 end
    P.due = false
    return true, "searching"
end

-- Our Refresh button (OnClick = hardware event).
function P.OnRefreshClick()
    local ok, msg = P.DoSearch("click")
    P.lastSearchMsg = msg
    if not ok then M.Print("Players: " .. msg .. ".") end
    P.Paint()
end

-- The interval clock, every tick while the window is shown. Never searches in glow mode.
function P.Tick(now)
    now = now or Now()
    local n = P.Interval()
    if n == 0 then P.due, P.remaining = false, nil; return end
    local since = now - (P.lastResultsAt or P.openedAt or now)
    if since >= n then
        P.remaining = 0
        if not P.SEARCH_RESTRICTED and P.IsShown() and not InCombat()
            and (not P.lastSearchAt or now - P.lastSearchAt >= P.MIN_AUTO_GAP) and not P.Searching() then
            P.DoSearch("timer")
        else
            P.due = true
        end
    else
        P.due = false
        P.remaining = math.ceil(n - since)
    end
end

function P.RefreshText()
    if P.Searching() then return "Searching..." end
    if P.due then return "Refresh (due)" end
    if P.remaining then return "Refresh (" .. P.remaining .. "s)" end
    return "Refresh"
end

function P.ModeText()
    if P.SEARCH_RESTRICTED then return "glow (the Refresh button pulses when due; a click searches)" end
    return "auto (searches on the interval while shown, out of combat)"
end

-- ---------------------------------------------------------------------------
-- Actions on a player
-- ---------------------------------------------------------------------------

function P.Whisper(name)
    if not name then return false end
    local u = _G.ChatFrameUtil
    if type(u) == "table" and type(u.SendTell) == "function" then return (pcall(u.SendTell, name)) end
    if type(_G.ChatFrame_SendTell) == "function" then return (pcall(_G.ChatFrame_SendTell, name)) end
    return false
end

function P.Invite(name)
    if not name then return false end
    local c = _G.C_PartyInfo
    if type(c) == "table" and type(c.InviteUnit) == "function" then return (pcall(c.InviteUnit, name)) end
    if type(_G.InviteUnit) == "function" then return (pcall(_G.InviteUnit, name)) end
    return false
end

function P.WhisperSelected()
    local e = P.Selected()
    if e and not P.Whisper(e.name) then M.Print("Players: cannot whisper " .. (e.name or "this player") .. ".") end
end

function P.InviteSelected()
    local e = P.Selected()
    if e and not P.Invite(e.name) then M.Print("Players: cannot invite " .. (e.name or "this player") .. ".") end
end

-- ---------------------------------------------------------------------------
-- Look helpers
-- ---------------------------------------------------------------------------

function P.ClassColor(cf)
    local c = cf and type(_G.RAID_CLASS_COLORS) == "table" and _G.RAID_CLASS_COLORS[cf]
    if type(c) == "table" and type(c.r) == "number" then return c.r, c.g, c.b end
    return 1, 1, 1
end

local function hex(r, g, b)
    return string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

function P.SetClassIcon(tex, cf)
    local coords = cf and type(_G.CLASS_ICON_TCOORDS) == "table" and _G.CLASS_ICON_TCOORDS[cf]
    if type(coords) == "table" and #coords >= 4 then
        tex:SetTexture("Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes")
        tex:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
        tex:Show()
        return true
    end
    if cf and type(tex.SetAtlas) == "function" and pcall(tex.SetAtlas, tex, "classicon-" .. cf:lower(), false) then
        tex:Show()
        return true
    end
    tex:Hide()
    return false
end

function P.SetRoleIcon(tex, r)
    local ok = type(tex.SetAtlas) == "function" and pcall(tex.SetAtlas, tex, r.atlas, false)
    if not ok then
        tex:SetTexture(M.ROLE_ICONS)
        tex:SetTexCoord(r.coords[1], r.coords[2], r.coords[3], r.coords[4])
    end
end

-- Tooltip lines for an entry: { text, r, g, b } ...
function P.TipLines(e)
    local lines = {}
    local r, g, b = P.ClassColor(e.classFile)
    lines[1] = { e.name or "?", r, g, b }
    lines[#lines + 1] = { "Level " .. (e.level or "?") .. " " .. (e.className or (e.classFile and P.ClassName(e.classFile)) or ""),
        1, 1, 1 }
    if e.zone then lines[#lines + 1] = { "Zone: " .. e.zone, 0.8, 0.8, 0.8 } end
    if e.roles then
        local rl = {}
        for _, ro in ipairs(P.ROLES) do if e.roles[ro.key] then rl[#rl + 1] = ro.label end end
        lines[#lines + 1] = { "Roles: " .. (#rl > 0 and table.concat(rl, ", ") or "none listed"), 0.8, 0.8, 0.8 }
    end
    if e.playstyle then lines[#lines + 1] = { "Playstyle: " .. e.playstyle, 0.8, 0.8, 0.8 } end
    if e.comment then lines[#lines + 1] = { e.comment, 0.6, 0.85, 1 } end
    if #e.activities > 0 then
        lines[#lines + 1] = { "Activities" .. ((e.matching or 0) > 0 and (" (" .. e.matching .. " like yours)") or "") .. ":",
            1, 0.82, 0 }
        for _, a in ipairs(e.activities) do lines[#lines + 1] = { "  " .. a, 0.8, 0.8, 0.8 } end
    end
    lines[#lines + 1] = { "Click: select" .. DOT .. "Right-click: whisper", 0.5, 0.5, 0.5 }
    return lines
end

function P.RowTexts(e)
    local r, g, b = P.ClassColor(e.classFile)
    local lr, lg, lb = 1, 0.82, 0
    if e.level and type(BF.LevelDifficultyColor) == "function" then
        local ok, a, c, d = pcall(BF.LevelDifficultyColor, e.level, P.MyLevel())
        if ok and type(a) == "number" then lr, lg, lb = a, c, d end
    end
    local top = hex(r, g, b) .. (e.name or "?") .. "|r " .. hex(lr, lg, lb) .. (e.level or "?") .. "|r"
    local parts = {}
    if e.zone then parts[#parts + 1] = e.zone end
    if #e.activities > 0 then
        parts[#parts + 1] = e.activities[1] .. (#e.activities > 1 and (" +" .. (#e.activities - 1)) or "")
    end
    if e.playstyle then parts[#parts + 1] = e.playstyle end
    if e.comment then parts[#parts + 1] = "\"" .. e.comment .. "\"" end
    return top, table.concat(parts, DOT)
end

function P.HeaderText()
    local s = P.stats
    if not s then return "" end
    return s.shown .. " shown / " .. s.hidden .. " hidden"
end

function P.ActivityNote()
    if not P.SameActivity() then return "" end
    if not P.OwnActivities() then return "|cff999999(no listing of your own: inactive)|r" end
    return ""
end

-- ---------------------------------------------------------------------------
-- The window
-- ---------------------------------------------------------------------------

function P.IsShown()
    local f = P.frame
    return f ~= nil and f:IsShown() and true or false
end

-- The frame we follow: LFGParentFrame, or the parent of LFGBrowseFrame.
function P.ParentFrame()
    if type(_G.LFGParentFrame) == "table" then return _G.LFGParentFrame end
    local b = _G.LFGBrowseFrame
    if type(b) == "table" and type(b.GetParent) == "function" then
        local ok, p = pcall(b.GetParent, b)
        if ok and type(p) == "table" then return p end
    end
end

-- The group finder's side tabs (ListingTab / BrowsingTab / WhoListingTab, parentKeys in
-- Blizzard_LFGVanilla_ParentFrame.xml) stick out of LFGParentFrame's right edge. Dock past them (1.8.1).
P.DOCK_GAP = 4
P.DOCK_FALLBACK = 48 -- extra x beyond the right edge when the tabs cannot be measured
P.TAB_KEYS = { "ListingTab", "BrowsingTab", "WhoListingTab" }
P.DOCK_VERSION = 2   -- bump: saved offsets from an older dock are reset once

-- x offset (in the group finder's scale) from its right edge to just past the side tabs. Read-only.
function P.DockExtra(anchor)
    local okR, pr = pcall(function() return anchor:GetRight() end)
    pr = okR and plainNum(pr) or nil
    local right
    if pr then
        for _, key in ipairs(P.TAB_KEYS) do
            local tab = anchor[key]
            if type(tab) == "table" and type(tab.GetRight) == "function" then
                local ok, r = pcall(tab.GetRight, tab)
                r = ok and plainNum(r) or nil
                if r and (not right or r > right) then right = r end
            end
        end
    end
    local extra = right and right - pr or 0
    if extra < 1 then extra = P.DOCK_FALLBACK end
    return extra + P.DOCK_GAP
end

local function scaleRatio(anchor, f)
    local ok, as, s = pcall(function() return anchor:GetEffectiveScale(), f:GetEffectiveScale() end)
    as, s = ok and plainNum(as), ok and plainNum(s)
    if not as or not s or s == 0 then return 1 end
    return as / s
end

function P.Place()
    local f = P.frame
    if not f then return end
    f:ClearAllPoints()
    local anchor = P.parent or P.ParentFrame()
    if anchor then
        if M.db and M.db.playersDock ~= P.DOCK_VERSION then
            M.db.playersDock = P.DOCK_VERSION
            M.db.playersX, M.db.playersY = 0, 0
        end
        P.dockX = P.DockExtra(anchor) * scaleRatio(anchor, f)
        f:SetPoint("TOPLEFT", anchor, "TOPRIGHT", P.dockX + (tonumber(M.db and M.db.playersX) or 0), tonumber(M.db and M.db.playersY) or 0)
    else
        f:SetPoint("CENTER", _G.UIParent, "CENTER", 0, 0)
    end
end

-- After a drag: the offset from the group finder's top-right corner (in our scale).
function P.SaveOffset()
    local f, anchor = P.frame, P.parent or P.ParentFrame()
    if not f or not anchor or not M.db then return end
    local ok, ar, at, as = pcall(function() return anchor:GetRight(), anchor:GetTop(), anchor:GetEffectiveScale() end)
    local ok2, l, t, s = pcall(function() return f:GetLeft(), f:GetTop(), f:GetEffectiveScale() end)
    ar, at, as, l, t, s = plainNum(ar), plainNum(at), plainNum(as), plainNum(l), plainNum(t), plainNum(s)
    if not ok or not ok2 or not (ar and at and as and l and t and s) or s == 0 then return end
    M.db.playersX = math.floor(l - ar * as / s - P.DockExtra(anchor) * as / s + 0.5)
    M.db.playersY = math.floor(t - at * as / s + 0.5)
    P.Place()
end

function P.ResetPos()
    if not M.db then return end
    M.db.playersX, M.db.playersY = 0, 0
    M.db.playersDock = P.DOCK_VERSION
    P.Place()
end

local function smallText(parent, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    pcall(fs.SetWordWrap, fs, false)
    return fs
end

local function iconToggle(parent, size)
    local b = _G.CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(b)
    b.icon = icon
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(b)
    hl:SetColorTexture(1, 1, 1, 0.15)
    return b
end

local function paintToggle(b, on)
    if not b or not b.icon then return end
    pcall(b.icon.SetDesaturated, b.icon, not on)
    pcall(b.icon.SetAlpha, b.icon, on and 1 or 0.3)
end

local function checkButton(parent, label, onClick)
    local ok, c = pcall(_G.CreateFrame, "CheckButton", nil, parent, "UICheckButtonTemplate")
    if not ok or not c then c = _G.CreateFrame("CheckButton", nil, parent) end
    c:SetSize(20, 20)
    local fs = smallText(parent, "GameFontNormalSmall")
    fs:SetPoint("LEFT", c, "RIGHT", 1, 0)
    fs:SetText(label)
    c.label = fs
    c:SetScript("OnClick", function(self) M.Safe("players check", onClick, self:GetChecked() and true or false) end)
    return c
end

local function levelBox(parent, onSet)
    local ok, e = pcall(_G.CreateFrame, "EditBox", nil, parent, "InputBoxTemplate")
    if not ok or not e then e = _G.CreateFrame("EditBox", nil, parent) end
    e:SetSize(26, 16)
    pcall(e.SetAutoFocus, e, false)
    pcall(e.SetNumeric, e, true)
    pcall(e.SetMaxLetters, e, 3)
    pcall(e.SetJustifyH, e, "CENTER")
    pcall(e.SetFontObject, e, "GameFontHighlightSmall")
    local function apply(self)
        local n = tonumber(self:GetText())
        if n and n ~= self.shownValue then M.Safe("players level", onSet, n) end -- unchanged: auto stays on
        pcall(self.ClearFocus, self)
    end
    e:SetScript("OnEnterPressed", apply)
    e:SetScript("OnEscapePressed", function(self) pcall(self.ClearFocus, self); P.Paint() end)
    e:SetScript("OnEditFocusLost", function(self) if self.applying then return end self.applying = true; apply(self); self.applying = nil end)
    return e
end

function P.CreateRow(i)
    local f = P.frame
    local r = _G.CreateFrame("Button", nil, f.list)
    r:SetHeight(P.ROWH)
    r:SetPoint("TOPLEFT", f.list, "TOPLEFT", 2, -(2 + (i - 1) * P.ROWH))
    r:SetPoint("TOPRIGHT", f.list, "TOPRIGHT", -2, -(2 + (i - 1) * P.ROWH))
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local hot = r:CreateTexture(nil, "HIGHLIGHT")
    hot:SetAllPoints()
    hot:SetColorTexture(1, 1, 1, 0.08)
    local sel = r:CreateTexture(nil, "BACKGROUND")
    sel:SetAllPoints()
    sel:SetColorTexture(1, 0.82, 0, 0.18)
    sel:Hide()
    r.sel = sel
    r.class = r:CreateTexture(nil, "ARTWORK")
    r.class:SetSize(18, 18)
    r.class:SetPoint("LEFT", r, "LEFT", 3, 0)
    r.roles = {}
    local prev
    for k = #P.ROLES, 1, -1 do
        local t = r:CreateTexture(nil, "ARTWORK")
        t:SetSize(14, 14)
        if prev then t:SetPoint("RIGHT", prev, "LEFT", -1, 0) else t:SetPoint("TOPRIGHT", r, "TOPRIGHT", -3, -2) end
        P.SetRoleIcon(t, P.ROLES[k])
        r.roles[P.ROLES[k].key] = t
        prev = t
    end
    r.top = smallText(r, "GameFontNormalSmall")
    r.top:SetPoint("TOPLEFT", r, "TOPLEFT", 25, -3)
    r.top:SetPoint("RIGHT", prev, "LEFT", -4, 0)
    r.sub = smallText(r, "GameFontDisableSmall")
    r.sub:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 25, 3)
    r.sub:SetPoint("RIGHT", r, "RIGHT", -3, 0)
    r:SetScript("OnClick", function(self, button)
        M.Safe("players row", function()
            local e = self.entry
            if not e then return end
            if button == "RightButton" then
                P.selected = e.id
                P.Whisper(e.name)
            else
                P.selected = (P.selected == e.id) and nil or e.id
            end
            P.Paint()
        end)
    end)
    r:SetScript("OnEnter", function(self)
        M.Safe("players tip", function()
            local tip, e = _G.GameTooltip, self.entry
            if not tip or not e then return end
            tip:SetOwner(self, "ANCHOR_RIGHT")
            local lines = P.TipLines(e)
            tip:SetText(lines[1][1], lines[1][2], lines[1][3], lines[1][4])
            for k = 2, #lines do tip:AddLine(lines[k][1], lines[k][2], lines[k][3], lines[k][4], true) end
            tip:Show()
        end)
    end)
    r:SetScript("OnLeave", function() if _G.GameTooltip then _G.GameTooltip:Hide() end end)
    return r
end

function P.Create()
    if P.frame then return P.frame end
    local W = P.WIDTH
    local f = M.NewDialog("GaarGroupForeverPlayers", _G.UIParent)
    P.frame = f
    f:Hide()
    local listTop = 112
    f:SetSize(W, listTop + P.ROWS * P.ROWH + 4 + 44)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) M.Safe("players drag", self.StartMoving, self) end)
    f:SetScript("OnDragStop", function(self)
        M.Safe("players drag", function() self:StopMovingOrSizing(); P.SaveOffset() end)
    end)
    f.title = M.DialogTitle(f, "Players")
    local okC, close = pcall(_G.CreateFrame, "Button", nil, f, "UIPanelCloseButton")
    if okC and close then
        close:SetPoint("TOPRIGHT", -4, -4)
        close:SetScript("OnClick", function() P.Hide() end)
    end
    if type(BF.AttachMenu) == "function" then
        BF.AttachMenu(f, { title = "GaarGroupForever", api = "GaarGroupForeverAPI", hook = true })
    end

    -- Row A: roles, level range, auto
    local x, y = 16, -28
    f.roleButtons = {}
    for _, r in ipairs(P.ROLES) do
        local b = iconToggle(f, 18)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
        P.SetRoleIcon(b.icon, r)
        b:SetScript("OnClick", function()
            M.Safe("players role", function()
                local ok, msg = P.ToggleRole(r.key)
                if not ok then M.Print("Players: " .. msg .. ".") end
            end)
        end)
        M.Tip(b, function()
            local on = P.IsOn(r.key)
            local l = { r.label .. " players: " .. (on and "shown" or "hidden"),
                on and ("Click to hide " .. r.plural .. ". A player stays while any of their roles is on.")
                    or ("Click to show " .. r.plural .. " again."),
                "Players listing no role are always shown." }
            if on and P.NumOn() <= 1 then l[#l + 1] = "The last role that is on cannot be switched off." end
            return l
        end)
        f.roleButtons[r.key] = b
        x = x + 21
    end
    local lv = smallText(f, "GameFontNormalSmall")
    lv:SetPoint("TOPLEFT", f, "TOPLEFT", x + 8, y - 3)
    lv:SetText("Level")
    f.minBox = levelBox(f, function(n) P.SetLevelRange(n, nil) end)
    f.minBox:SetPoint("TOPLEFT", f, "TOPLEFT", x + 46, y - 1)
    local dash = smallText(f, "GameFontNormalSmall")
    dash:SetPoint("LEFT", f.minBox, "RIGHT", 3, 0)
    dash:SetText("-")
    f.maxBox = levelBox(f, function(n) P.SetLevelRange(nil, n) end)
    f.maxBox:SetPoint("LEFT", dash, "RIGHT", 6, 0)
    f.autoCheck = checkButton(f, P.AutoSource(), function(on) P.SetLevelAuto(on) end)
    f.autoCheck:SetPoint("LEFT", f.maxBox, "RIGHT", 4, 0)

    -- Row B: classes
    f.classButtons = {}
    x, y = 16, -52
    for _, cf in ipairs(P.Classes()) do
        local b = iconToggle(f, 18)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
        P.SetClassIcon(b.icon, cf)
        b:SetScript("OnClick", function() M.Safe("players class", P.ToggleClass, cf) end)
        M.Tip(b, function()
            local on = P.ClassOn(cf)
            return { P.ClassName(cf) .. ": " .. (on and "shown" or "hidden"), "Click to " .. (on and "hide" or "show") .. " this class." }
        end)
        f.classButtons[cf] = b
        x = x + 21
    end

    -- Row C: same activity
    f.activityCheck = checkButton(f, "Same activity as my listing", function(on) P.SetSameActivity(on) end)
    f.activityCheck:SetPoint("TOPLEFT", f, "TOPLEFT", 13, -73)
    f.activityNote = smallText(f)
    f.activityNote:SetPoint("LEFT", f.activityCheck.label, "RIGHT", 4, 0)

    -- Row D: count
    f.count = smallText(f, "GameFontNormal")
    f.count:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -96)

    -- The list
    f.list = M.NewInset(nil, f)
    f.list:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -listTop)
    f.list:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -listTop)
    f.list:SetHeight(P.ROWS * P.ROWH + 4)
    pcall(f.list.EnableMouseWheel, f.list, true)
    f.list:SetScript("OnMouseWheel", function(_, delta)
        M.Safe("players wheel", function()
            local maxOff = math.max(0, #P.shown - P.ROWS)
            P.offset = math.min(maxOff, math.max(0, P.offset - (tonumber(delta) or 0)))
            P.Paint()
        end)
    end)
    f.empty = smallText(f.list, "GameFontDisable")
    f.empty:SetPoint("CENTER", f.list, "CENTER", 0, 0)
    f.rows = {}
    for i = 1, P.ROWS do f.rows[i] = P.CreateRow(i) end

    -- Bottom buttons
    local function btn(text, width, onClick)
        local b = M.PanelButton(f, nil, text, width, 22)
        b:SetScript("OnClick", function(self, button) M.Safe("players button", onClick, self, button) end)
        return b
    end
    f.whisper = btn("Whisper", 64, P.WhisperSelected)
    f.whisper:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 14)
    f.invite = btn("Invite", 60, P.InviteSelected)
    f.invite:SetPoint("LEFT", f.whisper, "RIGHT", 4, 0)
    f.refresh = btn("Refresh", 104, P.OnRefreshClick)
    f.refresh:SetPoint("LEFT", f.invite, "RIGHT", 4, 0)
    local glow = f.refresh:CreateTexture(nil, "OVERLAY")
    glow:SetPoint("TOPLEFT", f.refresh, "TOPLEFT", -4, 4)
    glow:SetPoint("BOTTOMRIGHT", f.refresh, "BOTTOMRIGHT", 4, -4)
    glow:SetTexture("Interface\\Buttons\\UI-Panel-Button-Glow")
    pcall(glow.SetTexCoord, glow, 0, 0.75, 0, 0.609375)
    pcall(glow.SetBlendMode, glow, "ADD")
    glow:Hide()
    f.refreshGlow = glow
    M.Tip(f.refresh, function()
        local l = { "Search again", "Runs the same search as the group finder's Refresh (its category and activities)." }
        if P.Interval() > 0 then
            l[#l + 1] = "Every " .. P.Interval() .. " s this button lights up; the game only lets a click start a search."
        end
        l[#l + 1] = "Not in combat."
        if P.lastSearchMsg then l[#l + 1] = "|cff999999Last: " .. P.lastSearchMsg .. "|r" end
        return l
    end)
    f.interval = btn("Auto: 30s", 70, function(_, button) P.CycleInterval(button == "RightButton" and -1 or 1) end)
    f.interval:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f.interval:SetPoint("LEFT", f.refresh, "RIGHT", 4, 0)
    M.Tip(f.interval, function()
        return { "Refresh reminder: " .. P.IntervalText(), "Click: next (Off, 15, 30, 60, 120 s). Right-click: previous.",
            "When it runs out the Refresh button pulses." }
    end)

    -- The tick: interval clock, live rebuilds, the pulse. Runs only while the window is shown.
    local tick = _G.CreateFrame("Frame", nil, f)
    local acc, t = 0, 0
    tick:SetScript("OnUpdate", function(_, dt)
        dt = tonumber(dt) or 0
        acc, t = acc + dt, t + dt
        if P.due and f.refreshGlow then pcall(f.refreshGlow.SetAlpha, f.refreshGlow, 0.35 + 0.3 * math.sin(t * 4)) end
        if acc < P.TICK then return end
        acc = 0
        M.Safe("players tick", function()
            P.Tick(Now())
            if P.dirty then P.Build() end
            P.Paint()
        end)
    end)
    P.tick = tick
    P.Place()
    return f
end

-- Paints the window from P.shown / settings (no reading of results).
function P.Paint()
    local f = P.frame
    if not f or not f:IsShown() then return end
    for key, b in pairs(f.roleButtons) do paintToggle(b, P.IsOn(key)) end
    for cf, b in pairs(f.classButtons) do paintToggle(b, P.ClassOn(cf)) end
    local lo, hi = P.LevelRange()
    local auto = P.LevelAuto()
    for _, pair in ipairs({ { f.minBox, lo }, { f.maxBox, hi } }) do
        local box, v = pair[1], pair[2]
        local focused = type(box.HasFocus) == "function" and box:HasFocus()
        if not focused then box:SetText(tostring(v)); box.shownValue = v end
        pcall(box.SetTextColor, box, auto and 0.6 or 1, auto and 0.6 or 1, auto and 0.6 or 1)
    end
    f.autoCheck:SetChecked(auto)
    f.autoCheck.label:SetText(P.AutoSource())
    f.activityCheck:SetChecked(P.SameActivity())
    f.activityNote:SetText(P.ActivityNote())
    f.count:SetText(P.HeaderText())
    local list = P.shown
    for i, r in ipairs(f.rows) do
        local e = list[i + P.offset]
        r.entry = e
        if e then
            P.SetClassIcon(r.class, e.classFile)
            local top, sub = P.RowTexts(e)
            r.top:SetText(top)
            r.sub:SetText(sub)
            for key, tex in pairs(r.roles) do
                if e.roles and e.roles[key] then tex:Show() else tex:Hide() end
            end
            if e.id == P.selected then r.sel:Show() else r.sel:Hide() end
            r:Show()
        else
            r:Hide()
        end
    end
    local s = P.stats
    if #list > 0 then f.empty:SetText("")
    elseif s and s.solo > 0 then f.empty:SetText("Every player is filtered out.")
    else f.empty:SetText("No solo players in the search results.") end
    local sel = P.Selected() ~= nil
    f.whisper:SetEnabled(sel)
    f.invite:SetEnabled(sel)
    f.refresh:SetText(P.RefreshText())
    f.refresh:SetEnabled(not P.Searching() and not InCombat())
    if P.due then f.refreshGlow:Show() else f.refreshGlow:Hide() end
    f.interval:SetText("Auto: " .. P.IntervalText())
end

-- Rebuild + paint (only while shown; else marked dirty).
function P.Update()
    if not P.IsShown() then P.dirty = true; return end
    P.Build()
    P.Paint()
end

function P.Changed()
    P.dirty = true
    M.Safe("players update", P.Update)
end

function P.Show()
    if not M.db then return end
    P.Create()
    P.parent = P.parent or P.ParentFrame()
    P.Place()
    P.openedAt = Now()
    P.frame:Show()
    P.Update()
end

function P.Hide()
    if P.frame then P.frame:Hide() end
end

function P.Toggle()
    if P.IsShown() then P.Hide() else P.Show() end
end

function P.Follow() return not (M.db and M.db.playersFollow == false) end

function P.SetFollow(on)
    if not M.db then return end
    M.db.playersFollow = on and true or false
    if on and P.ParentVisible() then P.Show() end
end

function P.ParentVisible()
    local p = P.parent or P.ParentFrame()
    if type(p) ~= "table" or type(p.IsVisible) ~= "function" then return false end
    local ok, v = pcall(p.IsVisible, p)
    return ok and v == true
end

-- LFGParentFrame:HookScript("OnShow" / "OnHide")
function P.OnParentShow() if P.Follow() then M.Safe("players follow", P.Show) end end
function P.OnParentHide() if P.Follow() then M.Safe("players follow", P.Hide) end end

-- ---------------------------------------------------------------------------
-- Install (Blizzard_GroupFinder_VanillaStyle is load-on-demand)
-- ---------------------------------------------------------------------------

function P.Install()
    if P.installed then return true end
    local p = P.ParentFrame()
    if type(p) ~= "table" or type(p.HookScript) ~= "function" then return false end
    P.installed, P.parent = true, p
    local okN, name = pcall(p.GetName, p)
    P.parentName = okN and plainStr(name) or "the group finder"
    pcall(p.HookScript, p, "OnShow", P.OnParentShow)
    pcall(p.HookScript, p, "OnHide", P.OnParentHide)
    if P.ParentVisible() then P.OnParentShow() end
    return true
end

function P.OnEvent(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == P.BLIZZ_ADDON then M.Safe("players install", P.Install) end
    elseif event == "PLAYER_LOGIN" then
        M.Safe("players install", P.Install)
    elseif event == "LFG_LIST_SEARCH_RESULTS_RECEIVED" then
        P.inFlight, P.lastResultsAt, P.due = false, Now(), false
        P.dirty = true
    elseif event == "LFG_LIST_SEARCH_FAILED" then
        P.inFlight = false
        P.lastSearchMsg = "the search failed"
        P.dirty = true
    else -- LFG_LIST_SEARCH_RESULT_UPDATED, LFG_LIST_ACTIVE_ENTRY_UPDATE, PLAYER_LEVEL_UP
        P.dirty = true
    end
end

P.events = _G.CreateFrame("Frame")
P.events:SetScript("OnEvent", function(...) local ok, err = pcall(P.OnEvent, ...); if not ok then M.Fail("players", err) end end)
for _, ev in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "LFG_LIST_SEARCH_RESULTS_RECEIVED", "LFG_LIST_SEARCH_FAILED",
    "LFG_LIST_SEARCH_RESULT_UPDATED", "LFG_LIST_ACTIVE_ENTRY_UPDATE", "PLAYER_LEVEL_UP" }) do
    M.RegisterEvent(P.events, ev)
end
M.Safe("players install", P.Install) -- the Blizzard addon may already be loaded

-- ---------------------------------------------------------------------------
-- Slash, menu, help, status, debug
-- ---------------------------------------------------------------------------

function P.StatusText()
    local where
    if P.installed then where = "following " .. P.parentName
    else where = "group finder not opened yet (" .. P.BLIZZ_ADDON .. " not loaded)" end
    return "Players window: " .. (P.IsShown() and "shown" or "hidden") .. DOT .. "opens with the group finder: "
        .. BF.OnOff(P.Follow()) .. DOT .. where .. DOT .. "refresh reminder " .. P.IntervalText()
end

function P.DebugLines()
    if P.dirty or not P.stats then P.Build() end
    local s = P.stats
    local ctx = s.ctx
    local off = {}
    for _, cf in ipairs(P.Classes()) do if ctx.classesOff[cf] then off[#off + 1] = cf end end
    local roles = {}
    for _, r in ipairs(P.ROLES) do roles[#roles + 1] = r.label .. " " .. BF.OnOff(P.IsOn(r.key)) end
    local now = Now()
    return {
        P.StatusText(),
        "results " .. s.results .. ": solo " .. s.solo .. ", groups " .. s.group .. ", your listing " .. s.self
            .. ", delisted " .. s.delisted .. ", unreadable " .. s.unknown,
        "shown " .. s.shown .. ", hidden " .. s.hidden .. " - hidden by (a player can fail several): role " .. s.by.role
            .. ", level " .. s.by.level .. ", class " .. s.by.class .. ", activity " .. s.by.activity,
        "roles: " .. table.concat(roles, ", ") .. DOT .. "level " .. ctx.lo .. "-" .. ctx.hi
            .. (P.LevelAuto() and (" (" .. P.AutoSource() .. "; you are " .. ctx.me .. ")") or " (manual)")
            .. DOT .. "classes off: " .. (#off > 0 and table.concat(off, ", ") or "none"),
        "same activity: " .. (not P.SameActivity() and "off" or (ctx.own and "on" or "on but inactive (no listing of your own)")),
        "refresh mode: " .. P.ModeText() .. " - why: " .. (P.SEARCH_RESTRICTED and P.SEARCH_WHY or "SEARCH_RESTRICTED = false"),
        "interval " .. P.IntervalText() .. DOT .. "due: " .. BF.OnOff(P.due)
            .. DOT .. "last results " .. (P.lastResultsAt and (math.floor(now - P.lastResultsAt) .. " s ago") or "none yet")
            .. DOT .. "searches by us " .. P.searches .. " (timer " .. P.timerSearches .. ")"
            .. DOT .. "searching: " .. BF.OnOff(P.Searching()),
    }
end

function P.Usage()
    return {
        "/ggf players - show or hide the Players window",
        "/ggf players on | off - open it with the group finder (now " .. BF.OnOff(P.Follow()) .. ")",
        "/ggf players tank | healer | dps [on | off] - role filter; /ggf players all - every role and class on",
        "/ggf players level auto | <min> <max> - level range",
        "/ggf players activity on | off - only players for your listing's activities",
        "/ggf players interval off | 15 | 30 | 60 | 120 - refresh reminder",
        "/ggf players reset - put the window back next to the group finder",
        "/ggf players debug - counts per filter and the refresh mode",
    }
end

function P.Slash(arg)
    arg = (arg or ""):lower()
    local what, rest = arg:match("^(%S*)%s*(.-)%s*$")
    what, rest = what or "", rest or ""
    if what == "" or what == "toggle" or what == "show" or what == "hide" then
        if what == "show" then P.Show() elseif what == "hide" then P.Hide() else P.Toggle() end
        M.Print("Players window " .. (P.IsShown() and "shown." or "hidden."))
    elseif what == "on" or what == "off" then
        P.SetFollow(what == "on")
        M.Print("Players window " .. (what == "on" and "opens and closes with the group finder." or "no longer follows the group finder (/ggf players opens it)."))
    elseif what == "debug" then
        for _, l in ipairs(P.DebugLines()) do M.Print(l) end
    elseif what == "reset" then
        P.ResetPos(); M.Print("Players window position reset.")
    elseif what == "all" then
        P.ShowAll(); M.Print("Players: every role and class shown.")
    elseif P.ALIASES[what] then
        local ok, msg
        if rest == "on" then ok, msg = P.SetRole(P.ALIASES[what], true)
        elseif rest == "off" then ok, msg = P.SetRole(P.ALIASES[what], false)
        else ok, msg = P.ToggleRole(P.ALIASES[what]) end
        M.Print("Players: " .. msg .. ".")
    elseif what == "level" then
        local a, b = rest:match("^(%d+)%s+(%d+)$")
        if rest == "auto" then P.SetLevelAuto(true)
        elseif a then P.SetLevelRange(tonumber(a), tonumber(b))
        else M.Print("/ggf players level auto | <min> <max>"); return end
        local lo, hi = P.LevelRange()
        M.Print("Players: level " .. lo .. "-" .. hi .. (P.LevelAuto() and " (auto)." or "."))
    elseif what == "activity" then
        P.SetSameActivity(rest ~= "off")
        M.Print("Players: same activity as my listing " .. BF.OnOff(P.SameActivity()) .. ".")
    elseif what == "interval" then
        local n = rest == "off" and 0 or tonumber(rest)
        if P.SetInterval(n) then M.Print("Players: refresh reminder " .. P.IntervalText() .. ".")
        else M.Print("/ggf players interval off | 15 | 30 | 60 | 120") end
    else
        for _, l in ipairs(P.Usage()) do M.Print(l) end
    end
end

M.Slash.players = function(arg) P.Slash(arg) end
M.Slash.lfg = function(arg) P.Slash(arg) end -- the 1.7 command, now for the window

M.HelpParts[#M.HelpParts + 1] = function()
    return { "/ggf players [on | off | debug | reset | ...] - the Players window next to the group finder (/ggf players help)" }
end
M.StatusParts[#M.StatusParts + 1] = function() return { P.StatusText() } end

M.MenuParts[#M.MenuParts + 1] = function()
    if not M.db then return {} end
    local radios = {}
    for _, n in ipairs(P.INTERVALS) do
        radios[#radios + 1] = { text = n == 0 and "Off" or (n .. " seconds"), radio = true,
            checked = function() return P.Interval() == n end, func = function() P.SetInterval(n) end }
    end
    return {
        { text = "Players window with the group finder", checkbox = true,
          checked = function() return P.Follow() end, func = function() P.SetFollow(not P.Follow()) end },
        { text = "Players window: refresh reminder", submenu = radios },
        { text = "Show / hide the Players window", func = P.Toggle },
        { text = "Reset the Players window position", func = P.ResetPos },
    }
end
