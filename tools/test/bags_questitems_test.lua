-- LuaJIT test: GaarBagsForever quest-item rings (QuestItems.lua) with LibQuestieDB stubbed.
-- Run: luajit tools/test/bags_questitems_test.lua   (from the repo root)
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end

-- ---- client stubs ---------------------------------------------------------------
local timers = {}
_G.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function drain()
    local n = 0
    while #timers > 0 do
        local fn = table.remove(timers, 1)
        fn()
        n = n + 1
        assert(n < 10000, "timer loop")
    end
    return n
end

local function Region()
    local r = { shown = false }
    function r:RegisterEvent() end function r:SetScript() end function r:SetSize() end function r:SetPoint() end
    function r:SetFrameLevel() end function r:SetAlpha(a) self.alpha = a end function r:Show() self.shown = true end
    function r:Hide() self.shown = false end function r:IsProtected() return false end
    function r:CreateTexture()
        local t = {}
        function t:SetAllPoints() end function t:SetTexture() end function t:SetBlendMode() end
        function t:SetVertexColor(cr, cg, cb) self.rgb = { cr, cg, cb } end
        r.tex = t
        return t
    end
    function r:CreateAnimationGroup()
        local g = { playing = false }
        function g:SetLooping() end function g:Play() self.playing = true end function g:Stop() self.playing = false end
        function g:CreateAnimation() return { SetFromAlpha = function() end, SetToAlpha = function() end, SetDuration = function() end } end
        return g
    end
    return r
end
local built = 0
_G.CreateFrame = function() built = built + 1; return Region() end

local class = { [100] = 12, [101] = 12, [102] = 12, [103] = 0, [104] = 12, [105] = 12, [106] = 12, [107] = 12 }
_G.C_Item = { GetItemInfoInstant = function(id) return id, "Quest", "Quest", "", 0, class[id], 0 end }

local done = { [1] = true, [4] = true }
local log = { 3 }
local titles = { [3] = "Quest Three" }
_G.C_QuestLog = {
    IsQuestFlaggedCompleted = function(id) return done[id] == true end,
    GetNumQuestLogEntries = function() return #log end,
    GetInfo = function(i) return { questID = log[i], title = titles[log[i]], isHeader = false } end,
    GetQuestObjectives = function() return {} end,
}
local race = 1   -- Human
_G.UnitRace = function() return "Human", "Human", race end
_G.UnitClass = function() return "Warrior", "WARRIOR", 1 end

-- ---- LibQuestieDB stub ------------------------------------------------------------
local QUESTS = {
    [1] = { name = "Quest One", objectives = { nil, nil, { { 100, nil, 5 } } } },
    [2] = { name = "Quest Two", objectives = { nil, nil, { { 101, nil, 1 } } } },
    [3] = { name = "Quest Three", objectives = { nil, nil, { { 102, nil, 1 } } } },
    [4] = { name = "Quest Four", objectives = { nil, nil, { { 104, nil, 1 } } } },
    [5] = { name = "Orc Quest", objectives = { nil, nil, { { 104, nil, 1 } } }, requiredRaces = 2 },
    [6] = { name = "Quest Six", sourceItemId = 105, exclusiveTo = { 1 } },
    [7] = { name = "Quest Seven", requiredSourceItems = { 107 }, preQuestSingle = { 3 } },
    [9] = { name = "Quest Nine", objectives = { nil, nil, { { 101, nil, 1 } } } },
}
local ALL = {}
for i = 1, 1000 do ALL[i] = i end   -- 8..1000: quests that use none of our items
local reads = 0
local Quest = { GetAllIds = function() return ALL end }
for _, field in ipairs({ "name", "objectives", "sourceItemId", "requiredSourceItems", "startedBy", "requiredRaces",
                         "requiredClasses", "exclusiveTo", "preQuestSingle", "preQuestGroup" }) do
    Quest[field] = function(id) reads = reads + 1; local q = QUESTS[id]; return q and q[field] end
end
local Item = { relatedQuests = function() return nil end, startQuest = function() return nil end,
               name = function(id) return "Item " .. id end }
local LIB = {
    Quest = Quest, Item = Item, addonName = "QuestieDB", contractVersion = 5, readMode = "baked",
    RequireContract = function(n) return n >= 1 and n <= 5 end,
    Enum = { raceMaskById = { [1] = 1, [2] = 2, [95] = 4294967296 }, classKeys = { WARRIOR = 1 },
             factionRaceMasks = { Alliance = 77 + 4294967296, Horde = 178 + 8589934592 } },
}

local ns = {}
assert(loadfile("addons/GaarBagsForever/QuestItems.lua"))("GaarBagsForever", ns)
local Q = ns.QuestItems
local refreshes = 0
Q.QueueRefresh = function() refreshes = refreshes + 1 end

local function tier(id, slotQuest) return Q.Evaluate(id, slotQuest).tier end
local function reeval() Q.Invalidate(); drain() end

-- ---- QuestieDB missing: nothing -------------------------------------------------
eq(tier(100), "unknown", "lib missing -> unknown")
eq(Q.Evaluate(100).reason, "QuestieDB not loaded", "lib missing reason")
eq(tier(103), "none", "not class 12 -> none (lib missing)")
_G.LibQuestieDB = { Quest = Quest, Item = Item, RequireContract = function() return false, "too old" end }
eq(tier(100), "unknown", "contract refused -> unknown")

-- ---- the chunked index build ------------------------------------------------------
_G.LibQuestieDB = LIB
Q.CHUNK = 50
eq(tier(100), "pending", "first look: pending while the index builds")
for _, id in ipairs({ 101, 102, 104, 105, 106, 107 }) do Q.Want(id) end
local before = refreshes
local frames = drain()
eq(frames >= 20, true, "chunked: 1000 quests in 50-quest steps take >= 20 frames (got " .. frames .. ")")
eq(Q.QuestsFor(100) ~= nil, true, "chunked index build finishes")
eq(refreshes > before, true, "finishing the index asks for a ring refresh")
eq(table.concat(Q.QuestsFor(104), ","), "4,5", "item 104 -> quests 4 and 5")
eq(table.concat(Q.QuestsFor(105), ","), "6", "sourceItemId indexed")
eq(table.concat(Q.QuestsFor(107), ","), "7", "requiredSourceItems indexed")
eq(#Q.QuestsFor(106), 0, "no quest uses 106")

-- ---- the verdicts -----------------------------------------------------------------
eq(tier(100), "destroy", "completed -> red")
eq(tier(101), "bank", "not started -> blue")
eq(tier(102), "now", "in log -> none (needed now)")
eq(tier(103), "none", "not class 12 -> none")
eq(tier(104), "destroy", "wrong race counts as never-takeable -> red")
eq(tier(105), "destroy", "exclusiveTo a completed quest -> red")
eq(tier(106), "unknown", "not in QuestieDB -> unknown")
eq(tier(107), "bank", "later in a chain -> blue")
eq(tier(101, { isQuestItem = true, questID = 2, isActive = false }), "now", "starts a quest you can take -> needed now")

-- ---- rings on item buttons ------------------------------------------------------------
local slots = { [1] = 100, [2] = 101, [3] = 102, [4] = 103 }
_G.C_Container = { GetContainerItemInfo = function(_, s) return slots[s] and { itemID = slots[s] } end,
                   GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end }
local b1, b2, b3, b4 = {}, {}, {}, {}
Q.Update(b1, 0, 1); eq(Q.RingColor(b1), "red", "red ring on a done quest item")
Q.Update(b2, 0, 2); eq(Q.RingColor(b2), "blue", "blue ring on a not-started quest item")
Q.Update(b3, 0, 3); eq(Q.RingColor(b3), nil, "no ring when needed now")
Q.Update(b4, 0, 4); eq(Q.RingColor(b4), nil, "no ring on a non-quest item")
Q.Update(b1, nil, nil); eq(Q.RingColor(b1), nil, "off screen: ring off")
Q.Update(b1, 0, 1); eq(Q.RingColor(b1), "red", "back on")
Q.IsOn = function() return false end
Q.Update(b1, 0, 1); eq(Q.RingColor(b1), nil, "option off: ring off")
Q.IsOn = function() return true end
do  -- combat: no new ring frame is created
    local n = built
    Q.InCombat = function() return true end
    local bc = {}
    Q.Update(bc, 0, 1); eq(Q.RingColor(bc), nil, "combat: no new ring"); eq(built, n, "combat: no frame created")
    Q.InCombat = function() return false end
end

-- ---- tooltip lines ----------------------------------------------------------------------
local function Tip()
    local t = { lines = {} }
    function t:AddLine(text, r, g, b) self.lines[#self.lines + 1] = { text = text, r = r, g = g, b = b } end
    return t
end
local EN_DASH = "\226\128\147"
local t1 = Tip(); Q.AddTooltip(t1, 100)
eq(t1.lines[1] and t1.lines[1].text, "Quest item: safe to destroy (all quests done)", "tooltip: destroy")
eq(t1.lines[1] and t1.lines[1].r, 1, "tooltip: destroy is red")
local t2 = Tip(); Q.AddTooltip(t2, 101)
eq(t2.lines[1] and t2.lines[1].text, "Quest item: keep in bank " .. EN_DASH .. " Quest Two, +1 more", "tooltip: bank, +N more")
eq(t2.lines[1] and t2.lines[1].b, 1, "tooltip: bank is blue")
local t3 = Tip(); Q.AddTooltip(t3, 102)
eq(t3.lines[1] and t3.lines[1].text, "Quest item: needed now " .. EN_DASH .. " Quest Three", "tooltip: needed now (log title)")
local t4 = Tip(); Q.AddTooltip(t4, 103); eq(#t4.lines, 0, "tooltip: nothing for a non-quest item")
local t5 = Tip(); Q.AddTooltip(t5, 106); eq(#t5.lines, 0, "tooltip: nothing when unknown")
-- ---- the debug lines ------------------------------------------------------------------
do
    local text = table.concat(Q.DebugLines(), "\n")
    eq(text:find("C_QuestLog.IsQuestFlaggedCompleted", 1, true) ~= nil, true, "debug names the completion API")
    eq(text:find("contract 5 OK", 1, true) ~= nil, true, "debug: contract OK")
    eq(text:find("RED (destroy)", 1, true) ~= nil, true, "debug lists the red item")
end

-- ---- completion API missing: never red -----------------------------------------------
_G.C_QuestLog.IsQuestFlaggedCompleted = nil
reeval()
eq(tier(100), "unknown", "no completion API: a done item is not red")
eq(tier(104), "unknown", "no completion API: wrong race alone is not red either")
eq(tier(105), "unknown", "no completion API: exclusive is unknowable")
eq(tier(107), "bank", "no completion API: blue only when a prerequisite is in the log")
eq(tier(101), "unknown", "no completion API: not-started cannot be told from done")
eq(tier(102), "now", "no completion API: in log still needed now")
eq(table.concat(Q.DebugLines(), "\n"):find("completed-quest API: none", 1, true) ~= nil, true, "debug says no API")
_G.GetQuestsCompleted = function() return { [1] = true, [4] = true } end
reeval()
eq(tier(100), "destroy", "GetQuestsCompleted fallback -> red again")
_G.C_QuestLog.IsQuestFlaggedCompleted = function(id) return done[id] == true end
_G.GetQuestsCompleted = nil

-- ---- race: the player's own race is allowed ---------------------------------------------
race = 2   -- Orc
reeval()
eq(tier(104), "bank", "right race: the Orc quest is open -> blue")
race = 95  -- Skyborne (Alliance): a mask with every classic Alliance race covers it
eq(Q.RaceAllowed(77, 4294967296, LIB), true, "classic Alliance mask covers Forever's Alliance race")
eq(Q.RaceAllowed(178, 4294967296, LIB), false, "Horde mask excludes an Alliance race")
eq(Q.RaceAllowed(2, nil, LIB), true, "unknown player race: never excluded")
eq(Q.ClassAllowed(4, 1), false, "Hunter-only quest excludes a Warrior")
eq(Q.ClassAllowed(0, 1), true, "no class mask: everyone")
race = 1
reeval()

-- ---- QuestieDB gone again ------------------------------------------------------------------
_G.LibQuestieDB = nil
reeval()
eq(tier(100), "unknown", "lib gone -> unknown")
Q.Update(b2, 0, 2); eq(Q.RingColor(b2), nil, "lib gone -> ring off")

if fails == 0 then print("bags_questitems_test: ok") else os.exit(1) end
