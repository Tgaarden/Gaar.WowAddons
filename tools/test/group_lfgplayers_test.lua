-- LuaJIT stub test: GaarGroupForever Players window (LfgPlayers.lua, 1.8.0). Replaces the 1.7.x
-- group_lfgfilter_test.lua: Blizzard's group finder list is no longer touched.
-- Run: luajit tools/test/group_lfgplayers_test.lua   (from the repo root)
--
-- Covers: no errors before the Blizzard group finder loads; the 1.7 role keys carry over; only solo
-- players are listed (no groups, not your own listing, no delisted results); the role, level (auto and
-- manual, clamped), class and same-activity filters, with the activity filter inactive without a listing
-- of your own; the sort (closest level first, then name); "N shown / M hidden"; Whisper / Invite with
-- their fallbacks; the refresh interval (glow path: the timer never calls C_LFGList.Search, a click does
-- with Blizzard's category and activities; auto path: searches from the timer only while shown, out of
-- combat, at most every MIN_AUTO_GAP s); following LFGParentFrame's OnShow / OnHide and the manual
-- toggle; and that nothing is written on a Blizzard frame, its list (ScrollBox) is never read and no
-- Blizzard function is hooked or replaced.
local noop = function() end
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end
local function ok(v, msg) eq(v and true or false, true, msg) end

local function read(path) local fh = assert(io.open(path)); local s = fh:read("*a"); fh:close(); return s end

-- ---- our own widgets ----
local function widget(kind)
    local w = { kind = kind, shown = true, scripts = {}, points = {}, enabled = true, checked = false }
    function w:Show() self.shown = true end
    function w:Hide() self.shown = false end
    function w:IsShown() return self.shown end
    function w:IsVisible() return self.shown end
    function w:SetShown(v) self.shown = v and true or false end
    function w:SetScript(k, f) self.scripts[k] = f end
    function w:GetScript(k) return self.scripts[k] end
    function w:HookScript(k, f) local old = self.scripts[k]; self.scripts[k] = function(...) if old then old(...) end f(...) end end
    function w:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function w:ClearAllPoints() self.points = {} end
    function w:SetText(t) self.text = t end
    function w:GetText() return self.text end
    function w:SetChecked(v) self.checked = v and true or false end
    function w:GetChecked() return self.checked end
    function w:SetEnabled(v) self.enabled = v and true or false end
    function w:IsEnabled() return self.enabled end
    function w:HasFocus() return false end
    function w:GetLeft() return 500 end
    function w:GetTop() return 700 end
    function w:GetRight() return 800 end
    function w:GetEffectiveScale() return 1 end
    function w:CreateTexture() return widget("Texture") end
    function w:CreateFontString() return widget("FontString") end
    return setmetatable(w, { __index = function() return noop end })
end

-- ---- Blizzard frames: any write is a taint bug; reading their list (ScrollBox) is not allowed either ----
local blizzWrites, blizzReads = {}, {}
local function blizz(name, t)
    return setmetatable(t, {
        __newindex = function(_, k) blizzWrites[#blizzWrites + 1] = name .. "." .. tostring(k) end,
    })
end
local scrollBox = setmetatable({}, {
    __index = function(_, k) blizzReads[#blizzReads + 1] = "ScrollBox." .. tostring(k); return noop end,
    __newindex = function(_, k) blizzWrites[#blizzWrites + 1] = "ScrollBox." .. tostring(k) end,
})

-- ---- client ----
local SECRET = setmetatable({ secret = true }, { __tostring = function() return "<secret>" end })
local G = setmetatable({}, { __index = function(_, k) return _G[k] end })
G._G = G
local printed = {}
G.GaarForever = {
    NewAddon = function() return { Print = function(_, m) printed[#printed + 1] = m end, title = "GaarGroupForever" } end,
    OnOff = function(v) return v and "on" or "off" end,
    IsSecret = function(v) return v == SECRET end,
    Num = function(v) return type(v) == "number" and v or nil end,
    RenderMenu = noop,
    LevelDifficultyColor = function() return 1, 1, 0 end,
}
G.SlashCmdList = {}
G.UIParent = widget("Frame")
G.GameTooltip = widget("GameTooltip")
G.CreateFrame = function(kind) return widget(kind) end
G.IsInGroup = function() return false end
G.IsInRaid = function() return false end
G.UnitIsGroupLeader = function() return false end
G.C_Timer = { After = noop }
local state = { now = 100, combat = false, level = 30, listing = false, own = { 101 } }
G.GetTime = function() return state.now end
G.InCombatLockdown = function() return state.combat end
G.UnitLevel = function() return state.level end
G.GetMaxPlayerLevel = function() return 60 end
G.CLASS_SORT_ORDER = { "WARRIOR", "DEATHKNIGHT", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
G.LOCALIZED_CLASS_NAMES_MALE = { WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue",
    PRIEST = "Priest", SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid" } -- no DK on this client
G.RAID_CLASS_COLORS = { MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
G.hooksecurefunc = function(a, b) blizzWrites[#blizzWrites + 1] = "hooksecurefunc " .. tostring(b or a) end

-- results: id -> info + player
local results, order = {}, {}
local searches = {}
G.C_LFGList = {
    GetFilteredSearchResults = function() return #order, order end,
    GetSearchResultInfo = function(id)
        local r = results[id]
        if not r then return nil end
        return { numMembers = r.num or 1, hasSelf = r.self or false, isDelisted = r.delisted or false,
            leaderName = r.name, activityIDs = r.acts or {}, comment = r.comment or "" }
    end,
    GetSearchResultPlayerInfo = function(id, i)
        local r = results[id]
        if not r or i ~= 1 then return nil end
        return { name = r.name, level = r.level, classFilename = r.class, className = r.class, areaName = r.zone,
            lfgRoles = r.roles or { tank = false, healer = false, dps = false } }
    end,
    GetActivityInfoTable = function(aid)
        local names = { [101] = "Deadmines", [102] = "Wailing Caverns", [103] = "Shadowfang Keep" }
        local r = state.acts and state.acts[aid] or {}
        return { fullName = names[aid], categoryID = 2, minLevelSuggestion = r.sMin, maxLevelSuggestion = r.sMax,
            minLevel = r.min, maxLevel = r.max }
    end,
    HasActiveEntryInfo = function() return state.listing end,
    GetActiveEntryInfo = function() if state.listing then return { activityIDs = state.own } end end,
    Search = function(...) searches[#searches + 1] = { ... } end,
}
G.LFGUtil_GetFilteredActivities = function() return { 101, 102, 103 } end
local whispers, invites = {}, {}
G.ChatFrameUtil = { SendTell = function(n) whispers[#whispers + 1] = n end }
G.C_PartyInfo = { InviteUnit = function(n) invites[#invites + 1] = n end }

-- ---- load the addon (main file + the window), with a 1.7 save that had Tank switched off ----
local function load(path, name)
    local chunk = assert(loadstring(read(path), name)); setfenv(chunk, G); chunk("GaarGroupForever")
end
load("addons/GaarGroupForever/GaarGroupForever.lua", "GaarGroupForever")
local M = G.GaarGroupForeverAPI._M
load("addons/GaarGroupForever/LfgPlayers.lua", "LfgPlayers")
local P = M.LfgPlayers
ok(P, "LfgPlayers loaded")
ok(not read("addons/GaarGroupForever/GaarGroupForever.toc"):find("LfgFilter", 1, true), "LfgFilter.lua not in the TOC")
ok(read("addons/GaarGroupForever/GaarGroupForever_Camelot.toc"):find("LfgPlayers.lua", 1, true), "LfgPlayers.lua in the Camelot TOC")
ok(not read("addons/GaarGroupForever/LfgPlayers.lua"):find("hooksecurefunc", 1, true), "no hooksecurefunc in the source")

G.GaarGroupForeverDB = { lfgTank = false, lfgHealer = true, lfgDps = true }
G.GaarGroupForeverCharDB = {}
M.BindSavedVariables()
local function fire(event, ...) P.events.scripts.OnEvent(P.events, event, ...) end

-- ---- 1. nothing loaded yet ----
eq(P.installed, false, "not installed without the group finder")
fire("PLAYER_LOGIN")
eq(P.installed, false, "still not installed after login")
eq(P.IsOn("tank"), false, "1.7 lfgTank=false carried over")
eq(G.GaarGroupForeverDB.lfgTank, false, "lfgTank kept by BindSavedVariables")
M.OnSlash("players debug")
M.OnSlash("status")
local sawDebug = false
for _, p in ipairs(printed) do if p:find("refresh mode: glow", 1, true) then sawDebug = true end end
ok(sawDebug, "debug prints the refresh mode (glow)")
eq(M.lastError, nil, "no error with the group finder missing")
M.OnSlash("players all")
eq(P.IsOn("tank"), true, "/ggf players all")

-- ---- 2. role matching ----
local all = { tank = true, healer = true, dps = true }
local dpsOnly = { tank = false, healer = false, dps = true }
eq(P.MatchesRoles({ tank = true }, all), true, "all on: shown")
eq(P.MatchesRoles({ tank = true, healer = true, dps = false }, dpsOnly), false, "tank+healer hidden with only dps on")
eq(P.MatchesRoles({ tank = false, healer = false, dps = false }, dpsOnly), true, "no listed role: shown")
eq(P.MatchesRoles(nil, dpsOnly), true, "unknown roles: shown")

-- ---- 3. the results ----
local function add(id, r) results[id] = r; order[#order + 1] = id end
local T, H, D = { tank = true, healer = false, dps = false }, { tank = false, healer = true, dps = false },
    { tank = false, healer = false, dps = true }
add(1, { self = true, name = "Me", level = 30, class = "PRIEST", roles = H, acts = { 101 } })     -- your own listing
add(2, { num = 3, name = "Leader", level = 30, class = "WARRIOR", roles = T, acts = { 101 } })   -- a group
add(3, { delisted = true, name = "Gone", level = 30, class = "MAGE", roles = D, acts = { 101 } }) -- delisted
add(4, { name = "Tom", level = 30, class = "WARRIOR", roles = T, acts = { 101 }, zone = "Westfall" })
add(5, { name = "Dee", level = 33, class = "PRIEST", roles = H, acts = { 102 }, comment = "heals" })
add(6, { name = "Far", level = 40, class = "MAGE", roles = D, acts = { 101 } })
add(7, { name = "Bob", level = 29, class = "ROGUE", roles = D, acts = { 103 } })
add(8, { name = "Ann", level = 31, class = "MAGE", acts = { 101 } }) -- no role listed
add(9, { name = "Zed", level = SECRET, class = "HUNTER", roles = D, acts = {} })
add(10, { name = "Cid", level = 27, class = "PALADIN", roles = { tank = true, healer = true, dps = false }, acts = { 101, 102 } })

local function ids()
    local out = {}
    for _, e in ipairs(P.shown) do out[#out + 1] = e.id end
    return table.concat(out, ",")
end
P.Build()
eq(ids(), "4,8,7,10,5,9", "solo players only, closest level first then name; level 40 hidden, unknown level shown")
eq(P.stats.self, 1, "own listing excluded")
eq(P.stats.group, 1, "groups excluded")
eq(P.stats.delisted, 1, "delisted excluded")
eq(P.stats.by.level, 1, "one hidden by level")
eq(P.HeaderText(), "6 shown / 1 hidden", "header text")
local lo, hi = P.LevelRange()
eq(lo .. "-" .. hi, "27-33", "auto level range = my level +-3")

-- ---- 4. roles ----
P.SetRole("tank", false)
P.Build()
eq(ids(), "8,7,10,5,9", "tank off: Tom hidden, Cid (tank+healer) stays, Ann (no role) stays")
P.SetRole("healer", false)
P.Build()
eq(ids(), "8,7,9", "healer off too: Cid and Dee hidden")
local okLast = P.SetRole("dps", false)
eq(okLast, false, "the last role cannot be switched off")
eq(P.stats.by.role, 3, "three hidden by role")
M.OnSlash("players all")

-- ---- 5. levels ----
P.SetLevelRange(30, 31)
eq(P.LevelAuto(), false, "a manual range switches auto off")
P.Build()
eq(ids(), "4,8,9", "level 30-31 (unknown level shown)")
P.SetLevelRange(0, 999)
lo, hi = P.LevelRange()
eq(lo .. "-" .. hi, "1-60", "clamped to 1..max level")
P.SetLevelRange(40, 20)
lo, hi = P.LevelRange()
eq(lo .. "-" .. hi, "20-40", "min > max swapped")
eq(G.GaarGroupForeverCharDB.lfgLevelMin, 20, "range saved per character")
P.SetLevelAuto(true)
state.level = 1
lo, hi = P.LevelRange()
eq(lo .. "-" .. hi, "1-4", "auto clamped at level 1")
state.level = 59
lo, hi = P.LevelRange()
eq(lo .. "-" .. hi, "56-60", "auto clamped at max level")
state.level = 30
M.OnSlash("players level 25 35")
lo, hi = P.LevelRange()
eq(lo .. "-" .. hi, "25-35", "/ggf players level 25 35")
M.OnSlash("players level auto")
eq(P.LevelAuto(), true, "/ggf players level auto")

-- ---- 5b. auto range follows the instance of your own listing ----
state.level = 30
do
    local function rng() local a, b = P.LevelRange(); return a .. "-" .. b end
    P.SetLevelAuto(true)
    state.listing = false
    eq(rng(), "27-33", "no listing: my level +-3")
    eq(P.AutoSource(), "Auto: your level \194\177" .. P.LEVEL_SPAN, "source text without listing")
    state.listing, state.own = true, { 102 }
    state.acts = { [102] = { sMin = 17, sMax = 24, min = 10, max = 30 } }
    eq(rng(), "17-24", "listing: suggested range preferred")
    eq(P.AutoSource(), "Auto: Wailing Caverns 17-24", "source text names the instance")
    state.acts = { [102] = { sMin = 0, sMax = 0, min = 15, max = 22 } }
    eq(rng(), "15-22", "listing: min/max when no suggestion")
    state.own = { 101, 102 }
    state.acts = { [101] = { sMin = 10, sMax = 20 }, [102] = { sMin = 17, sMax = 24 } }
    eq(rng(), "10-24", "several activities: union")
    state.acts = { [101] = {}, [102] = {} }
    eq(rng(), "27-33", "listing without usable range: +-3")
    state.acts = { [101] = { sMin = 10, sMax = 20 }, [102] = { sMin = 17, sMax = 24 } }
    P.SetLevelRange(40, 50)
    eq(rng(), "40-50", "typing a number: manual kept")
    ok(not P.LevelAuto(), "manual: auto off")
    P.SetLevelAuto(true)
    eq(rng(), "10-24", "auto re-enabled: instance range")
    state.listing, state.own, state.acts = false, { 101 }, nil
    eq(rng(), "27-33", "listing ended: back to +-3")
    state.own = { 101 }
    P.SetLevelAuto(true)
end

-- ---- 6. classes ----
local cl = table.concat(P.Classes(), ",")
eq(cl, "WARRIOR,PALADIN,HUNTER,ROGUE,PRIEST,SHAMAN,MAGE,WARLOCK,DRUID", "classes: sort order, only those the client names")
-- Classic-era: GetNumClasses()=9 but Druid is classID 11 (gaps at 10) -> Druid must still be listed
do
    local ids11 = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", false, false, "DRUID" }
    G.GetNumClasses = function() return 9 end
    G.GetClassInfo = function(i) local f = ids11[i]; if f then return f, f, i end end
    P.classList = nil
    eq(table.concat(P.Classes(), ","), cl, "classes: Druid (classID 11) present although GetNumClasses()=9")
    G.GetNumClasses, G.GetClassInfo = nil, nil
    P.classList = nil
end
ok(P.ClassOn("DRUID"), "a class with no saved key is on")
ok(P.ClassOn("NOSUCHCLASS"), "an unknown class is on")
do
    local ctx = P.Context()
    eq(P.Check({ classFile = "NOSUCHCLASS" }, ctx), nil, "unknown class token is never hidden")
end
P.ToggleClass("MAGE")
eq(G.GaarGroupForeverDB.lfgClassesOff, "MAGE", "class off saved")
P.Build()
eq(ids(), "4,7,10,5,9", "mage off: Ann hidden")
eq(P.stats.by.class, 2, "two mages hidden by class (Far fails level too)")
P.ToggleClass("MAGE")
eq(G.GaarGroupForeverDB.lfgClassesOff, "", "class on again")

-- ---- 7. same activity ----
P.SetSameActivity(true)
P.Build()
eq(ids(), "4,8,7,10,5,9", "no listing of your own: activity filter inactive")
ok(P.ActivityNote():find("inactive", 1, true), "the note says inactive")
state.listing = true
P.Build()
eq(ids(), "4,8,10,9", "same activity: only Deadmines (unknown activities shown)")
eq(P.stats.by.activity, 2, "two hidden by activity")
eq(P.ActivityNote(), "", "no note with a listing")
local tom = P.shown[1]
eq(tom.activities[1], "Deadmines", "activity name")
eq(P.shown[3].matching, 1, "Cid: one activity like yours")
P.SetSameActivity(false)
state.listing = false
P.Build()

-- ---- 8. secret values and tooltip ----
local zed = P.shown[#P.shown]
eq(zed.name, "Zed", "secret level: listed last")
eq(zed.level, nil, "secret level read as unknown")
local tip = P.TipLines(P.shown[1])
eq(tip[1][1], "Tom", "tooltip title = name")
ok(tip[3][1]:find("Westfall", 1, true), "tooltip zone")

-- ---- 9. the Blizzard group finder loads; follow show / hide ----
local parentScripts = {}
local parent = { shown = false }
function parent:HookScript(k, fn) parentScripts[k] = fn end
function parent:IsVisible() return rawget(self, "shown") end
function parent:GetName() return "LFGParentFrame" end
function parent:GetRight() return 800 end
function parent:GetTop() return 700 end
function parent:GetEffectiveScale() return 1 end
parent = blizz("LFGParentFrame", parent)
local browse = blizz("LFGBrowseFrame", { ScrollBox = scrollBox, searching = false,
    CategoryDropdown = blizz("CategoryDropdown", { GetValue = function() return 2 end }),
    ActivityDropdown = blizz("ActivityDropdown", { selectedValues = { 101 } }) })
G.LFGParentFrame, G.LFGBrowseFrame = parent, browse
fire("ADDON_LOADED", "Blizzard_GroupFinder_VanillaStyle")
eq(P.installed, true, "installed when the group finder loads")
ok(parentScripts.OnShow and parentScripts.OnHide, "OnShow / OnHide hooked with HookScript")
eq(P.IsShown(), false, "window hidden while the group finder is closed")
rawset(parent, "shown", true); parentScripts.OnShow(parent)
eq(P.IsShown(), true, "group finder opens -> window shown")
local pt = P.frame.points[1]
eq(pt and pt[1], "TOPLEFT", "anchored by its TOPLEFT")
eq(pt and pt[2], parent, "to the group finder")
eq(pt and pt[3], "TOPRIGHT", "at its right side")
rawset(parent, "shown", false); parentScripts.OnHide(parent)
eq(P.IsShown(), false, "group finder closes -> window hidden")
M.OnSlash("players off")
rawset(parent, "shown", true); parentScripts.OnShow(parent)
eq(P.IsShown(), false, "follow off: not opened with the group finder")
M.OnSlash("players")
eq(P.IsShown(), true, "/ggf players opens it by hand")
M.OnSlash("players")
eq(P.IsShown(), false, "/ggf players closes it again")
M.OnSlash("players on")
eq(P.IsShown(), true, "follow on while the group finder is open: shown")
-- drag: the offset from the group finder's top-right is saved
P.frame.GetLeft = function() return 810 end
P.frame.GetTop = function() return 690 end
P.SaveOffset()
eq(G.GaarGroupForeverDB.playersX, 10 - 52, "drag offset x saved (relative to the dock point: fallback 48 + gap 4)")
eq(G.GaarGroupForeverDB.playersY, -10, "drag offset y saved")
M.OnSlash("players reset")
eq(G.GaarGroupForeverDB.playersX, 0, "reset offset")
-- dock point: past the group finder's side tabs
eq(P.DockExtra(parent), 52, "no side tabs found: fallback 48 + gap 4")
local function tabAt(r) return { GetRight = function() return r end } end
local withTabs = { GetRight = function() return 800 end,
    ListingTab = tabAt(836), BrowsingTab = tabAt(836), WhoListingTab = tabAt(838) }
eq(P.DockExtra(withTabs), 42, "rightmost side tab right edge (838) + gap 4, relative to the right edge (800)")
local secretTabs = { GetRight = function() return 800 end, ListingTab = { GetRight = function() return SECRET end } }
eq(P.DockExtra(secretTabs), 52, "secret tab edge: fallback")
eq(P.dockX, 52, "Place docks 52 px right of the group finder (fallback)")
-- a saved offset from the 1.8.0 dock is reset once
G.GaarGroupForeverDB.playersX, G.GaarGroupForeverDB.playersY, G.GaarGroupForeverDB.playersDock = 7, -3, nil
P.Place()
eq(G.GaarGroupForeverDB.playersX, 0, "1.8.0 offset reset to the new default dock")
eq(G.GaarGroupForeverDB.playersDock, P.DOCK_VERSION, "dock version stored")
G.GaarGroupForeverDB.playersX = 5
P.Place()
eq(G.GaarGroupForeverDB.playersX, 5, "a new-dock offset is kept")
G.GaarGroupForeverDB.playersX = 0

-- ---- 10. rows, select, whisper, invite ----
P.Paint()
local row1 = P.frame.rows[1]
eq(row1.entry and row1.entry.name, "Tom", "first row = Tom")
eq(P.frame.whisper.enabled, false, "Whisper disabled with nothing selected")
row1.scripts.OnClick(row1, "LeftButton")
eq(P.selected, 4, "row click selects")
eq(P.frame.whisper.enabled, true, "Whisper enabled with a selection")
P.frame.whisper.scripts.OnClick(P.frame.whisper, "LeftButton")
eq(whispers[1], "Tom", "Whisper -> ChatFrameUtil.SendTell")
P.frame.invite.scripts.OnClick(P.frame.invite, "LeftButton")
eq(invites[1], "Tom", "Invite -> C_PartyInfo.InviteUnit")
local row2 = P.frame.rows[2]
row2.scripts.OnClick(row2, "RightButton")
eq(whispers[2], "Ann", "right-click whispers")
G.ChatFrameUtil = nil
G.ChatFrame_SendTell = function(n) whispers[#whispers + 1] = "old:" .. n end
P.Whisper("Bob")
eq(whispers[3], "old:Bob", "ChatFrame_SendTell fallback")
G.C_PartyInfo = nil
G.InviteUnit = function(n) invites[#invites + 1] = "old:" .. n end
P.Invite("Bob")
eq(invites[2], "old:Bob", "InviteUnit fallback")

-- ---- 11. refresh: glow path (the real one) ----
eq(P.SEARCH_RESTRICTED, true, "search treated as restricted (glow mode)")
local tick = P.tick
local function advance(sec) -- the window's own tick, as the client runs it while shown
    for _ = 1, sec * 4 do state.now = state.now + 0.25; tick.scripts.OnUpdate(tick, 0.25) end
end
P.SetInterval(15)
fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
advance(5)
eq(P.due, false, "not due after 5 s")
ok(P.RefreshText():find("Refresh (1", 1, true), "countdown text: " .. P.RefreshText())
advance(12)
eq(P.due, true, "due after 15 s")
eq(P.RefreshText(), "Refresh (due)", "due text")
eq(P.frame.refreshGlow.shown, true, "the Refresh button glows")
advance(120)
eq(#searches, 0, "the timer never calls C_LFGList.Search in glow mode")
P.frame.refresh.scripts.OnClick(P.frame.refresh, "LeftButton")
eq(#searches, 1, "a click on Refresh searches")
local s1 = searches[1] or {}
eq(s1[1], 2, "with Blizzard's category")
eq(s1[7] and table.concat(s1[7], ","), "101", "and Blizzard's selected activities")
P.frame.refresh.scripts.OnClick(P.frame.refresh, "LeftButton")
eq(#searches, 1, "no second search while one is running")
fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
eq(P.due, false, "results clear the due state")
eq(P.inFlight, false, "results end the search")
browse.ActivityDropdown.selectedValues[1] = nil -- nothing picked: every activity of the category
state.combat = true
P.OnRefreshClick()
eq(#searches, 1, "no search in combat")
state.combat = false
P.OnRefreshClick()
eq(#searches, 2, "click searches again")
eq(searches[2][7] and table.concat(searches[2][7], ","), "101,102,103", "all activities of the category when none is picked")
fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
rawset(browse, "searching", true)
P.OnRefreshClick()
eq(#searches, 2, "no search while Blizzard's own search runs")
rawset(browse, "searching", false)
P.SetInterval(0)
advance(200)
eq(P.due, false, "interval off: never due")
eq(P.RefreshText(), "Refresh", "plain text with the reminder off")
M.OnSlash("players interval 60")
eq(P.Interval(), 60, "/ggf players interval 60")
eq(G.GaarGroupForeverDB.playersInterval, 60, "interval saved")
P.CycleInterval(1)
eq(P.Interval(), 120, "cycle forward")
P.CycleInterval(1)
eq(P.Interval(), 0, "cycle wraps to Off")
P.CycleInterval(-1)
eq(P.Interval(), 120, "cycle back")

-- ---- 12. refresh: the auto path (only if the search were not restricted) ----
P.SEARCH_RESTRICTED = false
P.SetInterval(15)
fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
local before = #searches
advance(16)
eq(#searches, before + 1, "auto: the timer searches once when the interval ends")
eq(P.timerSearches, 1, "counted as a timer search")
advance(3)
eq(#searches, before + 1, "auto: no second search while it runs")
P.inFlight = false -- no answer came
advance(5)
eq(#searches, before + 1, "auto: at most every MIN_AUTO_GAP s")
state.combat = true
advance(30)
eq(#searches, before + 1, "auto: never in combat")
eq(P.due, true, "auto in combat: marked due instead")
state.combat = false
P.Hide()
P.Tick(state.now + 100)
eq(#searches, before + 1, "auto: never while the window is hidden")
P.SEARCH_RESTRICTED = true
P.Show()

-- ---- 13. Blizzard untouched ----
eq(#blizzWrites, 0, "nothing written on a Blizzard frame / no hooksecurefunc: " .. table.concat(blizzWrites, ", "))
eq(#blizzReads, 0, "Blizzard's list (ScrollBox) never read: " .. table.concat(blizzReads, ", "))
eq(M.lastError, nil, "no error recorded: " .. tostring(M.lastError))

if fails > 0 then print(fails .. " failure(s)"); os.exit(1) end
print("group lfg players test: ok")
