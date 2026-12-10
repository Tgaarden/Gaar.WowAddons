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

-- A frame: shown when created (as in the client), visible only while it and every parent are shown.
local function Region(parent, name)
    local r = { shown = true, parent = parent, name = name, alpha = 1, level = 0, w = 0, h = 0, texs = {} }
    function r:RegisterEvent() end function r:SetScript() end function r:HookScript() end
    function r:SetSize(w, h) self.w, self.h = w, h end function r:GetWidth() return self.w end
    function r:SetPoint() end function r:SetAllPoints() end function r:GetName() return self.name end
    function r:SetFrameLevel(l) self.level = l end function r:GetFrameLevel() return self.level end
    function r:SetAlpha(a) self.alpha = a end function r:GetAlpha() return self.alpha end
    function r:Show() self.shown = true end function r:Hide() self.shown = false end
    function r:SetShown(v) self.shown = v and true or false end
    function r:IsShown() return self.shown end
    function r:IsVisible()
        if not self.shown then return false end
        local p = self.parent
        if type(p) == "table" and type(p.IsVisible) == "function" then return p:IsVisible() end
        return true
    end
    function r:IsProtected() return false end
    function r:CreateTexture(_, layer, _, sub)
        local t = { layer = layer, sub = sub, alpha = 1 }
        function t:SetAllPoints() end function t:SetPoint() end function t:SetSize(w) self.w = w end
        function t:SetTexture(file) self.file = file end function t:SetBlendMode(m) self.blend = m end
        function t:SetAlpha(a) self.alpha = a end
        t.shown = true
        function t:Show() self.shown = true end function t:Hide() self.shown = false end
        function t:IsShown() return self.shown end
        function t:SetVertexColor(cr, cg, cb) self.rgb = { cr, cg, cb } end
        r.texs[#r.texs + 1] = t
        return t
    end
    function r:CreateAnimationGroup()
        local g = { playing = false }
        function g:SetLooping(l) self.looping = l end function g:Play() self.playing = true end
        function g:Stop() self.playing = false end function g:IsPlaying() return self.playing end
        function g:CreateAnimation()
            local a = {}
            function a:SetFromAlpha(v) g.from = v end function a:SetToAlpha(v) g.to = v end
            function a:SetDuration(v) g.duration = v end
            return a
        end
        return g
    end
    return r
end
local built = 0
_G.CreateFrame = function(_, name, parent) built = built + 1; return Region(parent, name) end

local class = { [100] = 12, [101] = 12, [102] = 12, [103] = 0, [104] = 12, [105] = 12, [106] = 12, [107] = 12, [108] = 12,
                [9173] = 12, [268811] = 12, [999999] = 12 }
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
    [10] = { name = "Quest Ten", objectives = { nil, nil, { { 108, nil, 1 } } } },
    -- Decoded from the live QuestieDB (Forever, v1.1.11) X-Quest-2843-* rows: the only link to
    -- Goblin Transponder 9173 is on the item side (X-Item-9173-6 questRewards = {2843}); the
    -- quest's own objective is an event at Scooty (7853), not the item.
    [2843] = { name = "Gnomer-gooooone!", objectives = { { { 7853, nil, 3 } } }, preQuestSingle = { 2842 },
               requiredRaces = 8589934770 },
}
local ALL = {}
for i = 1, 1000 do ALL[i] = i end   -- 8..1000: quests that use none of our items
ALL[#ALL + 1] = 2843
-- Item rows as decoded from X-Item-<id>-S / -6: 9173 = { name, questRewards = {2843} };
-- 268811 (Forever-custom) = { name } only, no quest references it anywhere; 999999 has no row.
local ITEMS = { [9173] = { name = "Goblin Transponder", questRewards = { 2843 } },
                [268811] = { name = "Friz's Secret Stash" } }
for id = 100, 108 do ITEMS[id] = ITEMS[id] or { name = "Item " .. id } end
-- 108 is used by quest 10 AND rewarded by 2843: tiered on the use link only.
ITEMS[108].questRewards = { 2843 }
local reads = 0
local Quest = { GetAllIds = function() return ALL end }
for _, field in ipairs({ "name", "objectives", "sourceItemId", "requiredSourceItems", "startedBy", "requiredRaces",
                         "requiredClasses", "exclusiveTo", "preQuestSingle", "preQuestGroup" }) do
    Quest[field] = function(id) reads = reads + 1; local q = QUESTS[id]; return q and q[field] end
end
local Item = { relatedQuests = function() return nil end, startQuest = function() return nil end,
               name = function(id) return ITEMS[id] and ITEMS[id].name end,
               questRewards = function(id) return ITEMS[id] and ITEMS[id].questRewards end,
               Exists = function(id) return ITEMS[id] ~= nil end }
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
Q.Update(b2, 0, 2); eq(Q.RingColor(b2), "green", "green ring on a not-started quest item")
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

-- ---- the ring is visible: shown, parent shown, static, 1.8x the button -----------
do
    local bag = Region(nil, "TestBag")
    local button = Region(bag, "TestBagItem1")
    button:SetSize(37, 37); button:SetFrameLevel(10)
    Q.Update(button, 0, 1)
    local f = Q.RingFrame(button)
    eq(f ~= nil, true, "ring frame built")
    if f then
        eq(f.parent, button, "ring is a child of the item button")
        eq(f:IsShown(), true, "ring shown")
        eq(f:IsVisible(), true, "ring visible while the bag is shown")
        eq(f:GetAlpha(), 1, "ring alpha 1")
        eq(f:GetFrameLevel() > button:GetFrameLevel(), true, "ring above the button")
        eq(f.pulse, nil, "no animation: static ring")
        eq(f:GetWidth(), 37 * 1.8, "ring is 1.8x the button (" .. f:GetWidth() .. ")")
        local function shownLayers(fr)
            local n, ok = 0, true
            for _, t in ipairs(fr.texs) do
                if t:IsShown() then
                    n = n + 1
                    if t.blend ~= "ADD" or t.file ~= "Interface\\Buttons\\UI-ActionButton-Border" or not t.rgb then ok = false end
                end
            end
            return n, ok
        end
        local n, ok = shownLayers(f)
        eq(n, 2, "red: two stacked ADD layers")
        eq(f.texs[1].alpha == 0.7 and f.texs[2].alpha == 0.7, true, "red layers alpha 0.7 (softer glow)")
        eq(ok, true, "red layers are additive edge-ring textures")
        eq(f.texs[1].rgb[1] == Q.RED[1] and f.texs[1].rgb[2] == Q.RED[2] and f.texs[2].rgb[2] == Q.RED[2], true, "both layers red")
        eq(f.texs[1].w, f.texs[2].w, "layers are the same size")
        eq(f:GetAlpha(), 1, "static alpha 1")
        bag:Hide()
        eq(f:IsVisible(), false, "bag hidden: ring not visible")
        bag:Show()
        eq(f:IsVisible(), true, "bag shown again: ring visible again")
        local line = table.concat(Q.DebugLines(), "\n")
        eq(line:find("ring: RED on TestBagItem1 - shown yes, visible yes, alpha 1.00, level 13 (button 10, button visible yes), static, 2 layers, size 67 (button 37)", 1, true) ~= nil,
            true, "debug ring line: " .. (line:match("ring: [^\n]*") or "none"))
        Q.Update(b2, nil, nil)      -- b2 (a bare table above) showed slot 2 too; one button per slot here
        local g = Region(bag, "TestBagItem2"); g:SetSize(37, 37)
        Q.Update(g, 0, 2)
        local gf = Q.RingFrame(g)
        eq(gf and gf.ring.rgb[2] == Q.GREEN[2] and gf.ring.rgb[1] == Q.GREEN[1], true, "bank ring is green")
        if gf then
            local gn, gok = shownLayers(gf)
            eq(gn, 1, "green: one ADD layer"); eq(gok, true, "green layer is additive")
            eq(gf:GetWidth(), f:GetWidth(), "green and red rings are the same size")
            eq(gf:GetAlpha(), 1, "green is static, alpha 1")
        eq(gf.texs[1].alpha, 0.7, "green layer alpha 0.7 (softer glow)")
        end
        eq(table.concat(Q.DebugLines(), "\n"):find("static, 1 layer, size", 1, true) ~= nil, true, "debug line: green reports 1 layer")
        eq(table.concat(Q.DebugLines(), "\n"):find("ring: GREEN on TestBagItem2", 1, true) ~= nil, true, "debug ring line: green")
        Q.Update(g, nil, nil)
        Q.Update(b2, 0, 2)
    end
    Q.Update(button, nil, nil)
    eq(table.concat(Q.DebugLines(), "\n"):find("RED on TestBagItem1", 1, true), nil, "debug: a ring moved off screen is not reported as up")
end

-- ---- Blizzard's yellow quest border is hidden under a red ring, kept under green, restored when off ----
do
    local bag = Region(nil, "QBBag")
    local function mk(name)
        local b = Region(bag, name); b:SetSize(37, 37); b:SetFrameLevel(10)
        local qb = Region(b, name .. "IconQuestTexture")
        b.IconQuestTexture = qb
        return b, qb
    end
    local rb, rqb = mk("QBRed")
    Q.Update(rb, 0, 1)
    eq(Q.RingColor(rb), "red", "qb: red ring")
    eq(rqb:IsShown(), false, "red hides Blizzard's yellow quest border")
    rqb:Show(); Q.Update(rb, 0, 1)
    eq(rqb:IsShown(), false, "Blizzard re-shows it on refresh: hidden again by our Update")
    Q.Update(rb, nil, nil)
    eq(rqb:IsShown(), true, "ring off: quest border restored")
    Q.Update(rb, 0, 1)
    eq(rqb:IsShown(), false, "red again: hidden")
    Q.IsOn = function() return false end
    Q.Update(rb, 0, 1)
    eq(rqb:IsShown(), true, "feature off: quest border restored")
    Q.IsOn = function() return true end
    local g, gqb = mk("QBGreen")
    Q.Update(g, 0, 2)
    eq(Q.RingColor(g), "green", "qb: green ring")
    eq(gqb:IsShown(), true, "green leaves the yellow border alone")
    Q.Update(rb, nil, nil)
    Q.Update(g, nil, nil)
end

-- ---- the index finishes after the first refresh: the ring comes without reopening the bags ------
do
    slots[5] = 108
    _G.C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 5 or 0 end
    local bag = Region(nil, "TestBag2")
    local button = Region(bag, "TestBag2Item5"); button:SetSize(37, 37)
    -- What the main file's RefreshLocks does: Update every button on screen.
    local saved = Q.QueueRefresh
    Q.QueueRefresh = function() refreshes = refreshes + 1; Q.Update(button, 0, 5) end
    Q.Update(button, 0, 5)      -- the bags open: item 108 is not indexed yet
    eq(Q.Evaluate(108).tier, "pending", "new item: pending on the first refresh")
    eq(Q.RingColor(button), nil, "new item: no ring while pending")
    drain()                     -- the scan runs and finishes; nothing reopens the bags
    eq(Q.RingColor(button), "green", "scan done: the ring shows without reopening the bags")
    local f = Q.RingFrame(button)
    eq(f and f:IsVisible(), true, "scan done: ring visible")
    -- A quest event re-evaluates it: quest 10 completed -> red.
    done[10] = true
    reeval()
    eq(Q.RingColor(button), "red", "quest turned in: the ring turns red on the next refresh")
    done[10] = nil
    reeval()
    Q.QueueRefresh = saved
    slots[5] = nil
    _G.C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end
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
do
    local l = t2.lines[1] or {}
    eq(l.r == Q.GREEN[1] and l.g == Q.GREEN[2] and l.b == Q.GREEN[3], true, "tooltip: bank line is green")
    eq(l.g > l.r and l.g > l.b, true, "tooltip: green is mostly green")
end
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
    eq(text:find("BLUE", 1, true), nil, "debug: no BLUE label any more")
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

-- ---- real rows: Goblin Transponder (questRewards only) and Friz's Secret Stash (no links) ----
-- A reward link is not a use link: 9173 never gets a ring, whatever state 2843 is in.
do
    for _, id in ipairs({ 9173, 268811, 999999 }) do Q.Want(id) end
    drain()
    eq(#(Q.QuestsFor(9173) or { 0 }), 0, "9173: no use link (the questRewards link is not a use)")
    eq(table.concat(Q.RewardsFor(9173) or {}, ","), "2843", "9173: the questRewards link is indexed apart")
    eq(#(Q.QuestsFor(268811) or { 0 }), 0, "268811: no quest references it")
    eq(#(Q.RewardsFor(268811) or { 0 }), 0, "268811: no reward link either")
    local savedSlots = { slots[1], slots[2] }
    slots[1], slots[2] = 9173, 108
    local function rewardOnly(why)
        local res = Q.Evaluate(9173)
        eq(res.tier, "reward", "9173 " .. why .. ": reward-only tier")
        eq(res.show, 2843, "9173 " .. why .. ": names 2843")
        Q.Update(b1, 0, 1)
        eq(Q.RingColor(b1), nil, "9173 " .. why .. ": no ring")
        local text, rgb = Q.TooltipLine(res)
        eq(text, "Quest item: reward from Gnomer-gooooone!", "9173 " .. why .. ": reward tooltip line")
        eq(rgb, Q.NEUTRAL, "9173 " .. why .. ": neutral colour")
    end
    race = 2   -- Orc: 2843 is a Horde quest
    reeval()
    rewardOnly("not started")
    log[#log + 1] = 2843
    reeval()
    rewardOnly("in the log")
    log[#log] = nil
    done[2843] = true
    reeval()
    rewardOnly("completed")
    done[2843] = nil
    race = 1   -- Human: the Horde quest can never be taken
    reeval()
    rewardOnly("never takeable")
    -- 108: used by quest 10 and rewarded by 2843 -> tiered on quest 10 alone.
    eq(tier(108), "bank", "108: use link open -> green, the reward is ignored")
    eq(Q.Evaluate(108).show, 10, "108: green names the using quest 10")
    eq(table.concat(Q.RewardsFor(108) or {}, ","), "2843", "108: the reward link is still recorded")
    eq(Q.Evaluate(108).rewards[1], 2843, "108: reward in the verdict (debug only)")
    local t = Q.TooltipLine(Q.Evaluate(108))
    eq(t:find("reward", 1, true), nil, "108: tooltip does not mention the reward")
    done[10] = true
    reeval()
    eq(tier(108), "destroy", "108: use quest done -> red even though 2843 is open")
    done[10] = nil
    reeval()
    local dbg = table.concat(Q.DebugLines(), "\n")
    eq(dbg:find("reward (no ring)", 1, true) ~= nil, true, "debug: reward tier text")
    eq(dbg:find("reward from (no ring effect): 2843 Gnomer-gooooone!", 1, true) ~= nil, true, "debug: reward note on 108")
    slots[1], slots[2] = savedSlots[1], savedSlots[2]
    Q.Update(b1, 0, 1)
    eq(tier(268811), "unknown", "268811: no quest references it -> unknown")
    eq(Q.Evaluate(268811).reason, "in QuestieDB, but no quest uses, starts or rewards it", "268811: reason says the row is there")
    eq(tier(999999), "unknown", "999999: no row -> unknown")
    eq(Q.Evaluate(999999).reason, "item not in QuestieDB", "999999: reason says the row is missing")
    eq(Q.Evaluate(106).reason, "in QuestieDB, but no quest uses, starts or rewards it", "106: row but no quest")
    local saved = Item.Exists
    Item.Exists = nil
    reeval()
    eq(Q.Evaluate(999999).reason, "item not in QuestieDB", "no Exists API: a nil name means no row")
    eq(Q.Evaluate(268811).reason, "in QuestieDB, but no quest uses, starts or rewards it", "no Exists API: a name means a row")
    Item.Exists = saved
    reeval()
end

-- ---- QuestieDB gone again ------------------------------------------------------------------
_G.LibQuestieDB = nil
reeval()
eq(tier(100), "unknown", "lib gone -> unknown")
Q.Update(b2, 0, 2); eq(Q.RingColor(b2), nil, "lib gone -> ring off")

-- ---- the mail glow (GaarBagsForever.lua) never touches a quest ring --------------------------
-- The main file is loaded in an environment of its own; the quest ring on the same button comes
-- from QuestItems.lua above. The cyan mail ring is put on the button and taken off again (mail
-- closed), and refreshed with no mail ring at all; the quest ring must stay up throughout.
_G.LibQuestieDB = LIB
reeval()
do
    local path = "addons/GaarBagsForever/GaarBagsForever.lua"
    local fh = assert(io.open(path)); local src = fh:read("*a"); fh:close()
    src = src .. "\n_G.__T = { Mail = Mail, Lock = Lock, Bind = function() BindSavedVariables(); BindCharacterVariables() end }\n"
    local noop = function() end
    local function widget()
        return setmetatable({}, { __index = function(t, k)
            local f = function() return t end; rawset(t, k, f); return f end })
    end
    local mailSlots = {}     -- slot -> { itemID, stackCount, isLocked } in bag 0
    local G = setmetatable({}, { __index = function(_, k) return _G[k] end })
    G._G = G
    G.GaarForever = {
        NewAddon = function() return { Print = noop } end,
        OnOff = function(v) return v and "on" or "off" end,
        InCombat = function() return false end,
        Plain = function(v) return v end,
        Str = function(v) return type(v) == "string" and v or nil end,
        -- No C_Timer: queued refreshes run at once. The container API for the mail glow's slot scan.
        API = function(a, b) if a == "C_Container" then return G.C_Container[b] end return nil end,
        Migrate = noop, Call = noop, RenderMenu = noop,
    }
    G.C_Container = {
        GetContainerNumSlots = function(bagID) return bagID == 0 and 1 or 0 end,
        GetContainerItemInfo = function(bagID, slot) return bagID == 0 and mailSlots[slot] or nil end,
    }
    G.CreateFrame = function(kind, name, parent)
        if parent then return Region(parent, name) end
        return widget()
    end
    G.SlashCmdList = {}
    G.UIParent = widget()
    G.GameTooltip = widget()
    G.hooksecurefunc = noop
    G.ATTACHMENTS_MAX_SEND = 12
    G.GetTime = function() return 100 end
    local attached = {}
    G.GetSendMailItemLink = function(i)
        local m = attached[i]
        return m and ("|cffffffff|Hitem:" .. m.id .. "::::::::|h[Item " .. m.id .. "]|h|r") or nil
    end
    G.GetSendMailItem = function(i)
        local m = attached[i]
        if not m then return nil end
        return "Item " .. m.id, m.id, 134400, m.count, 1, true
    end
    G.GetCursorInfo = function() return nil end
    G.StaticPopupDialogs = {}
    G.StaticPopup_Show = noop
    local chunk = assert(loadstring(src, "@GBF")); setfenv(chunk, G)
    local okLoad, err = pcall(chunk, "GaarBagsForever", {})
    eq(okLoad, true, "main file loads: " .. tostring(err))
    local T = G.__T
    T.Bind()

    local bagFrame = Region(nil, "TestMailBag")
    local button = Region(bagFrame, "TestMailBagItem1"); button:SetSize(37, 37); button:SetFrameLevel(5)
    T.Lock.Buttons = function() return { button } end
    T.Lock.ButtonSlot = function() return 0, 1 end
    Q.Update(button, 0, 1)                    -- item 100 -> red quest ring
    local qf = Q.RingFrame(button)
    local function questRingUp() return qf ~= nil and qf:IsVisible() and Q.RingColor(button) == "red" end
    eq(questRingUp(), true, "mail: quest ring up before the mail opens")

    mailSlots[1] = { itemID = 100, stackCount = 1, isLocked = true }   -- the item sits in a mail slot
    attached[1] = { id = 100, count = 1 }
    T.Mail.OnEvent("MAIL_SHOW")
    eq(T.Mail.Status():find("1 ring shown", 1, true) ~= nil, true, "mail: the cyan ring is on the same button")
    eq(questRingUp(), true, "mail: quest ring still up beside the mail ring")
    attached[1] = nil; mailSlots[1].isLocked = false
    T.Mail.OnEvent("MAIL_SEND_INFO_UPDATE")
    eq(T.Mail.Status():find("0 rings shown", 1, true) ~= nil, true, "mail: the cyan ring goes off")
    eq(questRingUp(), true, "mail: taking the mail ring off leaves the quest ring")
    T.Mail.OnEvent("MAIL_CLOSED")
    T.Mail.OnEvent("BAG_UPDATE_DELAYED")
    eq(questRingUp(), true, "mail: closing the mail leaves the quest ring")
    T.Mail.SetGlow(false)
    eq(questRingUp(), true, "mail: mail glow off leaves the quest ring")
end

if fails == 0 then print("bags_questitems_test: ok") else os.exit(1) end
