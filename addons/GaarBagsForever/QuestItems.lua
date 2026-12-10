-- GaarBagsForever: quest-item rings (since 1.31.0).
--
-- Items of item class Quest (classID 12) in the bags and the bank get a static ring that says
-- what to do with them, read from the optional third-party library QuestieDB (LibQuestieDB,
-- contract 5; read-only use, nothing in it is changed):
--
--   red   = can be destroyed: every quest that uses the item is completed by this character, or
--           can never be taken by it (requiredRaces / requiredClasses do not include it, or the
--           quest is exclusiveTo a quest already completed).
--   green = put it in the bank (blue up to 1.31.0): at least one quest that uses it is not
--           completed and not in the quest log (not started yet, or later in a chain).
--   none  = needed now (an objective of a quest in the log, or it starts a quest you can still
--           take; Blizzard's own quest border stays as it is), or unknown (the item has no row
--           in QuestieDB, or it has one but no quest references it, QuestieDB not loaded, or no
--           completed-quest API). Never a red that could be wrong.
--
-- Item -> quests that USE it: Item.relatedQuests and Item.startQuest from QuestieDB, plus a
-- reverse index built here over every quest's objectives (item and spell-item tuples),
-- sourceItemId, requiredSourceItems and item starters (startedBy[3]). Red, green and "needed
-- now" are decided from these use links only.
--
-- Item.questRewards (quests that REWARD the item) is kept apart (since 1.31.4; 1.31.3 mixed it
-- in): a quest that rewards an item does not need it. An item with reward links only, e.g.
-- Goblin Transponder 9173 <- 2843 Gnomer-gooooone!, gets no ring and a neutral tooltip line
-- "Quest item: reward from <quest>"; with use links too, it is tiered on those alone and the
-- reward only shows in /gbf questdebug. The index is built lazily, only for the
-- quest-class item IDs actually seen in the bags / bank / a tooltip, in chunks of CHUNK quests per
-- frame on C_Timer (hidden frames get no OnUpdate on this client), and cached for the session.
-- Until an item's scan is done it gets no ring.
--
-- Own file because GaarBagsForever.lua is close to Lua's limit of 200 locals. The main file calls
-- QuestItems.Update(button, bag, slot) from its per-slot refresh (the same one as the vendor
-- price), QuestItems.AddTooltip from its item tooltip hook, and binds IsOn, QueueRefresh,
-- InCombat, Blocked and Containers. Our ring is a child frame of the item button, created out of
-- combat only; nothing is set on a Blizzard frame.
local ADDON_NAME, ns = ...
if type(ns) ~= "table" then ns = {} end

local _G = _G
local Q = {}
ns.QuestItems = Q

Q.QUEST_CLASS = 12          -- Enum.ItemClass.Questitem
Q.CONTRACT = 5              -- the LibQuestieDB contract this file was written against
Q.CHUNK = 200               -- quests read per frame while the index is built
Q.BUDGET_MS = 6             -- and at most this long per frame, when debugprofilestop exists
Q.THROTTLE = 0.5            -- seconds quest / bag events are coalesced over

Q.RED = { 1.00, 0.10, 0.10 }    -- purer red since 1.31.5 (was 1.00, 0.15, 0.15)
Q.GREEN = { 0.20, 1.00, 0.30 }    -- "keep in bank"; blue (0.30, 0.55, 1.00) up to 1.31.0
Q.YELLOW = { 1.00, 0.82, 0.00 }   -- the "needed now" tooltip line: Blizzard's quest colour
Q.NEUTRAL = { 0.80, 0.80, 0.80 }  -- the "reward from" tooltip line: no action needed

-- The ring, in our own frame per button: one ADD layer of UI-ActionButton-Border at 1.8x the
-- button (as the mail glow's ring), constant alpha 1, no animation. 1.31.1 made it three pulsing
-- layers (edge ring, halo, icon tint); that was too violent, so since 1.31.2 it is the 1.31.0 look
-- again, but static. Since 1.31.5 the RED ring has two identical stacked ADD layers (about twice
-- the intensity, same thin edge look); green keeps one. While red is up, Blizzard's yellow quest
-- border on the button is hidden (it mixed with the red into orange) and restored when it goes off.
local RING_TEXTURE = "Interface\\Buttons\\UI-ActionButton-Border"
local RING_SCALE = 1.8
local RING_ALPHA = 0.7   -- glow intensity factor on every ring layer (ADD blend: scales the added light)
local EN_DASH = "\226\128\147"

-- Bound by the main file once the DB is there.
Q.IsOn = function() return true end
Q.QueueRefresh = function() end
Q.InCombat = function()
    local f = _G.InCombatLockdown
    return type(f) == "function" and f() and true or false
end
Q.Blocked = function(region)
    if not Q.InCombat() then return false end
    if region and region.IsProtected then return region:IsProtected() and true or false end
    return true
end
-- Carried containers and (when open) bank containers, for /gbf questdebug.
Q.Containers = function() return { 0, 1, 2, 3, 4 } end

local function Plain(v)
    local f = _G.issecretvalue
    if type(f) == "function" and f(v) then return nil end
    return v
end

local function PlainNumber(v)
    v = Plain(v)
    if type(v) == "number" then return v end
    return nil
end

local function After(delay, fn)
    local t = _G.C_Timer
    if type(t) == "table" and type(t.After) == "function" then
        t.After(delay, fn)
        return true
    end
    return false
end

-- ---- the library ------------------------------------------------------------

local contractLib, contractOk, contractMsg

-- LibQuestieDB when it is loaded and supports our contract; else nil and the reason.
function Q.Lib()
    local lib = _G.LibQuestieDB
    if type(lib) ~= "table" or type(lib.Quest) ~= "table" or type(lib.Item) ~= "table" then
        return nil, "QuestieDB not loaded"
    end
    if contractLib ~= lib then
        contractLib, contractOk, contractMsg = lib, false, "RequireContract missing"
        if type(lib.RequireContract) == "function" then
            local ok, good, msg = pcall(lib.RequireContract, Q.CONTRACT)
            contractOk = ok and good == true
            contractMsg = contractOk and nil or (ok and tostring(msg) or "RequireContract failed")
        end
    end
    if not contractOk then return nil, contractMsg end
    return lib
end

local function Read(entity, field, id)
    local f = type(entity) == "table" and entity[field]
    if type(f) ~= "function" then return nil end
    local ok, v = pcall(f, id)
    if ok then return v end
    return nil
end
Q.Read = Read

-- ---- item class -------------------------------------------------------------

function Q.ItemClass(id)
    local ci = _G.C_Item
    local f = type(ci) == "table" and ci.GetItemInfoInstant or _G.GetItemInfoInstant
    if type(f) == "function" then
        local ok, _, _, _, _, _, classID = pcall(f, id)
        if ok and PlainNumber(classID) then return PlainNumber(classID) end
    end
    f = type(ci) == "table" and ci.GetItemInfo or _G.GetItemInfo
    if type(f) == "function" then
        local ok, _, _, _, _, _, _, _, _, _, _, _, classID = pcall(f, id)
        if ok and PlainNumber(classID) then return PlainNumber(classID) end
    end
    return nil
end

function Q.ItemName(id, lib)
    local ci = _G.C_Item
    local f = type(ci) == "table" and ci.GetItemNameByID
    if type(f) == "function" then
        local ok, name = pcall(f, id)
        if ok and type(Plain(name)) == "string" and name ~= "" then return name end
    end
    f = type(ci) == "table" and ci.GetItemInfo or _G.GetItemInfo
    if type(f) == "function" then
        local ok, name = pcall(f, id)
        if ok and type(Plain(name)) == "string" and name ~= "" then return name end
    end
    local name = lib and Read(lib.Item, "name", id)
    if type(name) == "string" and name ~= "" then return name end
    return nil
end

-- ---- the reverse index: item ID -> quests that use it ----------------------

local index = {}        -- itemID -> { [questID] = true } of quests that use it, complete once indexed[itemID]
local rewardIndex = {}  -- itemID -> { [questID] = true } of quests that reward it
local indexed = {}      -- itemID -> true when its scan is done
local wanted = {}       -- itemID -> true, waiting for the next scan
local scan              -- the running scan, or nil
local scanStarting = false
local scansDone, lastScanQuests, lastScanSteps, scanError = 0, 0, 0, nil
local gen = 0           -- bumped on quest / bag events and when a scan finishes
local ctx               -- per-generation context: completion API, the log, player bits

local function AddList(list, items, found, q, pos)
    if type(list) ~= "table" then return end
    for _, e in pairs(list) do
        local item = e
        if pos then item = type(e) == "table" and e[pos] or nil end
        if type(item) == "number" and items[item] then found[item][q] = true end
    end
end

-- Records quest q against every wanted item it uses.
function Q.CollectItems(lib, q, items, found)
    local quest = lib.Quest
    local obj = Read(quest, "objectives", q)
    if type(obj) == "table" then
        AddList(obj[3], items, found, q, 1)     -- item objectives {itemID, text, count}
        AddList(obj[6], items, found, q, 3)     -- spell objectives {spellID, text, itemID}
    end
    local src = Read(quest, "sourceItemId", q)
    if type(src) == "number" and items[src] then found[src][q] = true end
    AddList(Read(quest, "requiredSourceItems", q), items, found, q)
    local starters = Read(quest, "startedBy", q)
    if type(starters) == "table" then AddList(starters[3], items, found, q) end
end

local function Now()
    local f = _G.debugprofilestop
    if type(f) == "function" then return f() end
    return nil
end

local function FinishScan(lib, s)
    for item in pairs(s.items) do
        local set = s.found[item]
        local related = Read(lib.Item, "relatedQuests", item)
        if type(related) == "table" then
            for _, q in pairs(related) do if type(q) == "number" then set[q] = true end end
        end
        local starts = Read(lib.Item, "startQuest", item)
        if type(starts) == "number" and starts > 0 then set[starts] = true end
        -- Quests that give the item as a reward (Item field 6): kept apart, a reward is no use.
        local rset = {}
        local rewards = Read(lib.Item, "questRewards", item)
        if type(rewards) == "table" then
            for _, q in pairs(rewards) do if type(q) == "number" and q > 0 then rset[q] = true end end
        end
        index[item] = set
        rewardIndex[item] = rset
        indexed[item] = true
    end
    scan = nil
    scansDone = scansDone + 1
    lastScanQuests, lastScanSteps = s.count, s.steps
    gen = gen + 1
    pcall(Q.QueueRefresh)
    if next(wanted) then Q.StartScan() end
end

function Q.Step()
    local s = scan
    if not s then return end
    local lib = Q.Lib()
    if not lib then scan = nil; scanError = "QuestieDB went away during the scan"; return end
    s.steps = s.steps + 1
    local start = Now()
    local n = 0
    while s.pos <= s.count do
        local q = s.ids[s.pos]
        s.pos = s.pos + 1
        if type(q) == "number" then pcall(Q.CollectItems, lib, q, s.items, s.found) end
        n = n + 1
        if n >= Q.CHUNK then break end
        if start and n % 25 == 0 and Now() - start > Q.BUDGET_MS then break end
    end
    if s.pos > s.count then return FinishScan(lib, s) end
    if not After(0, Q.Step) then return Q.Step() end
end

-- Starts a scan for every wanted item (one pass over all quests), unless one is running.
function Q.StartScan()
    scanStarting = false
    if scan or not next(wanted) then return end
    local lib, why = Q.Lib()
    if not lib then scanError = why; return end
    local items, found = {}, {}
    for id in pairs(wanted) do items[id] = true; found[id] = {} end
    wanted = {}
    local ok, ids = pcall(lib.Quest.GetAllIds)
    if not ok or type(ids) ~= "table" then
        scanError = "Quest.GetAllIds failed"
        return
    end
    scanError = nil
    scan = { ids = ids, count = #ids, pos = 1, items = items, found = found, steps = 0 }
    if not After(0, Q.Step) then return Q.Step() end
end

-- Asks for item id to be indexed; the scan starts on the next frame.
function Q.Want(id)
    if indexed[id] then return end
    if scan and scan.items[id] then return end
    wanted[id] = true   -- set again on every ask, so a scan that could not start is retried
    if scan or scanStarting then return end
    scanStarting = true
    if not After(0, Q.StartScan) then Q.StartScan() end
end

function Q.QuestsFor(id)
    if not indexed[id] then return nil end
    local list = {}
    for q in pairs(index[id]) do list[#list + 1] = q end
    table.sort(list)
    return list
end

function Q.RewardsFor(id)
    if not indexed[id] then return nil end
    local list = {}
    for q in pairs(rewardIndex[id] or {}) do list[#list + 1] = q end
    table.sort(list)
    return list
end

-- ---- the character: completed quests, the log, race and class ---------------

-- function(questID) -> true when completed, and the API's name; nil, "none" without one.
function Q.CompletionAPI()
    local ql = _G.C_QuestLog
    if type(ql) == "table" and type(ql.IsQuestFlaggedCompleted) == "function" then
        local f = ql.IsQuestFlaggedCompleted
        return function(id) local ok, v = pcall(f, id); return ok and Plain(v) == true end,
            "C_QuestLog.IsQuestFlaggedCompleted"
    end
    if type(_G.IsQuestFlaggedCompleted) == "function" then
        local f = _G.IsQuestFlaggedCompleted
        return function(id) local ok, v = pcall(f, id); return ok and Plain(v) == true end,
            "IsQuestFlaggedCompleted"
    end
    if type(_G.GetQuestsCompleted) == "function" then
        local ok, t = pcall(_G.GetQuestsCompleted)
        if ok and type(t) == "table" then
            return function(id) return t[id] == true end, "GetQuestsCompleted"
        end
    end
    return nil, "none"
end

-- The quest log: questID -> true, questID -> title, and every objective line { q, text }.
function Q.ReadLog()
    local inLog, titles, lines, api = {}, {}, {}, "none"
    local ql = _G.C_QuestLog
    local ids = {}
    if type(ql) == "table" and type(ql.GetNumQuestLogEntries) == "function" and type(ql.GetInfo) == "function" then
        api = "C_QuestLog.GetInfo"
        local ok, n = pcall(ql.GetNumQuestLogEntries)
        n = ok and PlainNumber(n) or 0
        for i = 1, n do
            local okInfo, info = pcall(ql.GetInfo, i)
            if okInfo and type(info) == "table" and not Plain(info.isHeader) then
                local q = PlainNumber(info.questID)
                if q and q > 0 then
                    ids[#ids + 1] = { q = q, index = i }
                    titles[q] = Plain(info.title)
                end
            end
        end
    elseif type(_G.GetNumQuestLogEntries) == "function" and type(_G.GetQuestLogTitle) == "function" then
        api = "GetQuestLogTitle"
        local ok, n = pcall(_G.GetNumQuestLogEntries)
        n = ok and PlainNumber(n) or 0
        for i = 1, n do
            local okT, title, _, _, isHeader, _, _, _, q = pcall(_G.GetQuestLogTitle, i)
            q = okT and PlainNumber(q) or nil
            if q and q > 0 and not isHeader then
                ids[#ids + 1] = { q = q, index = i }
                titles[q] = Plain(title)
            end
        end
    end
    for _, e in ipairs(ids) do
        inLog[e.q] = true
        local got = false
        if type(ql) == "table" and type(ql.GetQuestObjectives) == "function" then
            local ok, objectives = pcall(ql.GetQuestObjectives, e.q)
            if ok and type(objectives) == "table" then
                got = true
                for _, o in ipairs(objectives) do
                    local text = type(o) == "table" and Plain(o.text)
                    if type(text) == "string" then lines[#lines + 1] = { q = e.q, text = text } end
                end
            end
        end
        if not got and type(_G.GetNumQuestLeaderBoards) == "function" and type(_G.GetQuestLogLeaderBoard) == "function" then
            local ok, n = pcall(_G.GetNumQuestLeaderBoards, e.index)
            for j = 1, (ok and PlainNumber(n) or 0) do
                local okL, text = pcall(_G.GetQuestLogLeaderBoard, j, e.index)
                if okL and type(Plain(text)) == "string" then lines[#lines + 1] = { q = e.q, text = text } end
            end
        end
    end
    return inLog, titles, lines, api
end

local function HasBit(mask, bit)
    return math.floor(mask / bit) % 2 == 1
end
Q.HasBit = HasBit

-- The player's bit in Questie's requiredRaces / requiredClasses masks (nil when unknown).
function Q.PlayerBits(lib)
    local enum = type(lib.Enum) == "table" and lib.Enum or {}
    local raceBit, classBit
    if type(_G.UnitRace) == "function" then
        local ok, _, _, raceID = pcall(_G.UnitRace, "player")
        raceID = ok and PlainNumber(raceID) or nil
        if raceID and type(enum.raceMaskById) == "table" then raceBit = enum.raceMaskById[raceID] end
    end
    if type(_G.UnitClass) == "function" then
        local ok, _, token, classID = pcall(_G.UnitClass, "player")
        if ok then
            token, classID = Plain(token), PlainNumber(classID)
            if type(token) == "string" and type(enum.classKeys) == "table" then classBit = enum.classKeys[token] end
            if not classBit and classID and classID > 0 then classBit = 2 ^ (classID - 1) end
        end
    end
    return raceBit, classBit
end

local CLASSIC_SIDES = {
    Alliance = { 1, 4, 8, 64 },     -- Human, Dwarf, Night Elf, Gnome
    Horde = { 2, 16, 32, 128 },     -- Orc, Undead, Tauren, Troll
}

-- False only when the mask clearly leaves the player's race out. A mask holding every classic race
-- of a faction stands for the whole faction, Forever's newer races of it included.
function Q.RaceAllowed(mask, raceBit, lib)
    if type(mask) ~= "number" or mask <= 0 or type(raceBit) ~= "number" then return true end
    if HasBit(mask, raceBit) then return true end
    local sides = type(lib) == "table" and type(lib.Enum) == "table" and lib.Enum.factionRaceMasks
    for side, bits in pairs(CLASSIC_SIDES) do
        local all = true
        for _, b in ipairs(bits) do if not HasBit(mask, b) then all = false; break end end
        if all then
            local fm = type(sides) == "table" and sides[side]
            if type(fm) ~= "number" or HasBit(fm, raceBit) then return true end
        end
    end
    return false
end

function Q.ClassAllowed(mask, classBit)
    if type(mask) ~= "number" or mask <= 0 or type(classBit) ~= "number" then return true end
    return HasBit(mask, classBit)
end

function Q.Context(lib)
    if ctx and ctx.gen == gen and ctx.lib == lib then return ctx end
    ctx = { gen = gen, lib = lib, items = {} }
    ctx.done, ctx.doneAPI = Q.CompletionAPI()
    ctx.inLog, ctx.titles, ctx.lines, ctx.logAPI = Q.ReadLog()
    ctx.raceBit, ctx.classBit = Q.PlayerBits(lib)
    return ctx
end

-- "done", "log", "never" (and why) or "open" for quest q.
function Q.QuestState(lib, c, q)
    if c.inLog[q] then return "log" end
    if c.done and c.done(q) then return "done" end
    local quest = lib.Quest
    if not Q.RaceAllowed(Read(quest, "requiredRaces", q), c.raceBit, lib) then return "never", "race" end
    if not Q.ClassAllowed(Read(quest, "requiredClasses", q), c.classBit) then return "never", "class" end
    if c.done then
        local ex = Read(quest, "exclusiveTo", q)
        if type(ex) == "table" then
            for _, other in pairs(ex) do
                if type(other) == "number" and c.done(other) then return "never", "exclusive" end
            end
        end
    end
    return "open"
end

local function QuestName(lib, c, q)
    local name = c and c.titles[q]
    if type(name) ~= "string" or name == "" then name = Read(lib.Quest, "name", q) end
    if type(name) ~= "string" or name == "" then name = "quest " .. tostring(q) end
    return name
end
Q.QuestName = QuestName

-- A quest in the log whose objective text names the item (independent of QuestieDB's data).
local function LogLineFor(c, name)
    if not name then return nil end
    for _, line in ipairs(c.lines) do
        if line.text:find(name, 1, true) then return line.q end
    end
    return nil
end

-- A prerequisite of quest q is in the log: q is certainly not completed yet.
-- Why an item has no quests: no row in QuestieDB at all, or a row that no quest references.
function Q.NoQuestsReason(lib, id)
    local exists = Read(lib.Item, "Exists", id)
    if type(exists) ~= "boolean" then
        -- No Exists API: QuestieDB reads nil for every field of an ID it does not have.
        local name = Read(lib.Item, "name", id)
        exists = type(name) == "string" and name ~= ""
    end
    if not exists then return "item not in QuestieDB" end
    return "in QuestieDB, but no quest uses, starts or rewards it"
end

local function PrereqInLog(lib, c, q)
    for _, field in ipairs({ "preQuestSingle", "preQuestGroup" }) do
        local list = Read(lib.Quest, field, q)
        if type(list) == "table" then
            for _, p in pairs(list) do
                if type(p) == "number" and c.inLog[p] then return true end
            end
        end
    end
    return false
end

-- The verdict for item id: { tier = "destroy" | "bank" | "now" | "reward" | "unknown" | "pending" | "none",
-- reason, quests = { {q, state, why}, ... }, show = questID for the tooltip, more = n }.
-- slotQuest is GetContainerItemQuestInfo's table for the slot (may be nil).
function Q.Evaluate(id, slotQuest)
    if Q.ItemClass(id) ~= Q.QUEST_CLASS then return { tier = "none", reason = "not a quest-class item" } end
    local lib, why = Q.Lib()
    if not lib then return { tier = "unknown", reason = why } end
    local c = Q.Context(lib)
    -- Starts a quest you can still take (Blizzard's "!" on the item).
    if type(slotQuest) == "table" then
        local sq = PlainNumber(slotQuest.questID)
        if sq and sq > 0 and not Plain(slotQuest.isActive) and not (c.done and c.done(sq)) then
            return { tier = "now", reason = "starts a quest (Blizzard)", show = sq }
        end
    end
    local cached = c.items[id]
    if cached then return cached end
    local res
    local logQ = LogLineFor(c, Q.ItemName(id, lib))
    if logQ then
        res = { tier = "now", reason = "named in a quest log objective", show = logQ }
    elseif not indexed[id] then
        Q.Want(id)
        return { tier = "pending", reason = scan and "QuestieDB index is being built" or "waiting for the index" }
    end
    if not res then
        local list = Q.QuestsFor(id)
        local quests = {}
        local starts = Read(lib.Item, "startQuest", id)
        local nOpen, firstOpen, nowQ, safeOpen = 0, nil, nil, nil
        for _, q in ipairs(list) do
            local state, because = Q.QuestState(lib, c, q)
            quests[#quests + 1] = { q = q, state = state, why = because }
            if state == "log" then nowQ = nowQ or q
            elseif state == "open" then
                if q == starts and c.done then nowQ = nowQ or q end
                nOpen = nOpen + 1
                firstOpen = firstOpen or q
                if not safeOpen and PrereqInLog(lib, c, q) then safeOpen = q end
            end
        end
        local rewards = Q.RewardsFor(id) or {}
        if #list == 0 and #rewards > 0 then
            res = { tier = "reward", reason = "only rewarded by quests, no quest uses it", show = rewards[1], more = #rewards - 1 }
        elseif #list == 0 then
            res = { tier = "unknown", reason = Q.NoQuestsReason(lib, id) }
        elseif nowQ then
            res = { tier = "now", reason = c.inLog[nowQ] and "a quest in the log uses it" or "starts a quest you can take", show = nowQ }
        elseif not c.done then
            -- Without a completed-quest API "done" is unknowable: never red; green only when a
            -- quest using it is later in a chain that is in the log right now.
            if safeOpen then
                res = { tier = "bank", reason = "later in a chain you are on (no completed-quest API)", show = safeOpen, more = 0 }
            else
                res = { tier = "unknown", reason = "no completed-quest API" }
            end
        elseif nOpen == 0 then
            res = { tier = "destroy", reason = "every quest is done or can never be taken" }
        else
            res = { tier = "bank", reason = "a quest that uses it is not started yet", show = firstOpen, more = nOpen - 1 }
        end
        res.quests = quests
        res.rewards = rewards
    end
    c.items[id] = res
    return res
end

-- ---- the ring ----------------------------------------------------------------

local rings = setmetatable({}, { __mode = "k" })

local function ButtonWidth(button)
    local w = type(button.GetWidth) == "function" and PlainNumber(button:GetWidth()) or nil
    return (w and w > 0) and w or 37
end

local function BuildRing(button)
    local create = _G.CreateFrame
    if type(create) ~= "function" then return nil end
    local w = ButtonWidth(button)
    local f = create("Frame", nil, button)
    f:SetSize(w * RING_SCALE, w * RING_SCALE)
    f:SetPoint("CENTER", button, "CENTER", 0, 0)
    f:SetFrameLevel((type(button.GetFrameLevel) == "function" and PlainNumber(button:GetFrameLevel()) or 0) + 3)
    local tex = f:CreateTexture(nil, "OVERLAY", nil, 1)
    tex:SetPoint("CENTER", f, "CENTER", 0, 0)
    tex:SetSize(w * RING_SCALE, w * RING_SCALE)
    tex:SetTexture(RING_TEXTURE)
    tex:SetBlendMode("ADD")
    tex:SetAlpha(RING_ALPHA)
    local tex2 = f:CreateTexture(nil, "OVERLAY", nil, 2)
    tex2:SetPoint("CENTER", f, "CENTER", 0, 0)
    tex2:SetSize(w * RING_SCALE, w * RING_SCALE)
    tex2:SetTexture(RING_TEXTURE)
    tex2:SetBlendMode("ADD")
    tex2:SetAlpha(RING_ALPHA)
    tex2:Hide()
    f.ring = tex
    f.layers = { tex, tex2 }
    f.owner = button
    f:SetAlpha(0)
    f:Hide()
    rings[button] = f
    return f
end

local SlotQuestInfo

-- Blizzard's yellow quest-item border on a button (IconQuestTexture), nil when there is none.
local function QuestBorder(button)
    local t = button.IconQuestTexture
    if type(t) ~= "table" then
        local name = type(button.GetName) == "function" and button:GetName()
        t = type(name) == "string" and _G[name .. "IconQuestTexture"] or nil
    end
    if type(t) == "table" and type(t.Hide) == "function" and type(t.Show) == "function" then return t end
    return nil
end

-- Hide the yellow border while our red ring is up. Called on every Update (after Blizzard's own
-- refresh, which may have re-shown it). Never in combat on a protected button.
local function HideBorder(f)
    local button = f.owner
    if Q.Blocked(button) then return end
    local t = QuestBorder(button)
    if not t then return end
    if type(t.IsShown) == "function" and t:IsShown() then
        pcall(t.Hide, t)
        f.borderHidden = t
    end
end

-- Give the border back, but only if the slot still holds a quest item (Blizzard sets it per item).
local function RestoreBorder(f)
    local t = f.borderHidden
    if not t then return end
    if Q.Blocked(f.owner) then return end
    f.borderHidden = nil
    local info = f.bag ~= nil and f.slot ~= nil and SlotQuestInfo(f.bag, f.slot) or nil
    if info and not (info.isQuestItem or info.questID) then return end
    pcall(t.Show, t)
end

-- color: "red", "green" or nil (off).
function Q.SetRing(button, color)
    local f = rings[button]
    if color then
        if f and f.color == color then
            if color == "red" then HideBorder(f) end
            return
        end
        if not f then
            if Q.InCombat() then return end
            f = BuildRing(button)
            if not f then return end
        end
        if Q.Blocked(f) then return end
        local rgb = color == "red" and Q.RED or Q.GREEN
        for _, tex in ipairs(f.layers) do tex:SetVertexColor(rgb[1], rgb[2], rgb[3]) end
        if color == "red" then f.layers[2]:Show() else f.layers[2]:Hide() end
        if color == "red" then HideBorder(f) else RestoreBorder(f) end
        f:SetAlpha(1)
        f:Show()
        f.color = color
    elseif f and f.color then
        RestoreBorder(f)
        f:SetAlpha(0)
        if not Q.Blocked(f) then f:Hide() end
        f.color = nil
    end
end

function Q.RingColor(button)
    local f = rings[button]
    return f and f.color or nil
end

function Q.RingFrame(button)
    return rings[button]
end

SlotQuestInfo = function(bag, slot)
    local cc = _G.C_Container
    if type(cc) == "table" and type(cc.GetContainerItemQuestInfo) == "function" then
        local ok, info = pcall(cc.GetContainerItemQuestInfo, bag, slot)
        if ok and type(info) == "table" then return info end
    end
    return nil
end

local function SlotItem(bag, slot)
    local cc = _G.C_Container
    if type(cc) ~= "table" or type(cc.GetContainerItemInfo) ~= "function" then return nil end
    local ok, info = pcall(cc.GetContainerItemInfo, bag, slot)
    if ok and type(info) == "table" then return info end
    return nil
end

-- Called for every item button on every refresh. bag/slot are nil for a button not on screen.
function Q.Update(button, bag, slot)
    local color
    if Q.IsOn() and bag ~= nil and slot ~= nil then
        local info = SlotItem(bag, slot)
        local id = info and PlainNumber(info.itemID)
        if id then
            local res = Q.Evaluate(id, SlotQuestInfo(bag, slot))
            if res.tier == "destroy" then color = "red" elseif res.tier == "bank" then color = "green" end
        end
    end
    local f = rings[button]
    if f then f.bag, f.slot = bag, slot end   -- before SetRing: RestoreBorder checks the new slot
    Q.SetRing(button, color)
    f = rings[button]
    if f then f.bag, f.slot = bag, slot end
end

-- ---- the tooltip line ----------------------------------------------------------

local tipGuard = setmetatable({}, { __mode = "k" })
local tipHooked = setmetatable({}, { __mode = "k" })

local function FollowClears(tooltip)
    if tipHooked[tooltip] then return true end
    if type(tooltip.HookScript) ~= "function" then return false end
    if type(tooltip.HasScript) == "function" and not tooltip:HasScript("OnTooltipCleared") then return false end
    local ok = pcall(tooltip.HookScript, tooltip, "OnTooltipCleared", function(tt) tipGuard[tt] = nil end)
    if ok then tipHooked[tooltip] = true end
    return ok
end

-- The tooltip text and colour for a verdict, or nil.
function Q.TooltipLine(res)
    local lib = Q.Lib()
    if res.tier == "destroy" then
        return "Quest item: safe to destroy (all quests done)", Q.RED
    elseif res.tier == "bank" and lib then
        local text = "Quest item: keep in bank " .. EN_DASH .. " " .. QuestName(lib, ctx, res.show)
        if (res.more or 0) > 0 then text = text .. ", +" .. res.more .. " more" end
        return text, Q.GREEN
    elseif res.tier == "now" and lib then
        return "Quest item: needed now " .. EN_DASH .. " " .. QuestName(lib, ctx, res.show), Q.YELLOW
    elseif res.tier == "reward" and lib then
        local text = "Quest item: reward from " .. QuestName(lib, ctx, res.show)
        if (res.more or 0) > 0 then text = text .. ", +" .. res.more .. " more" end
        return text, Q.NEUTRAL
    end
    return nil
end

function Q.AddTooltip(tooltip, itemID)
    if not Q.IsOn() or type(tooltip) ~= "table" or type(tooltip.AddLine) ~= "function" then return end
    local id = PlainNumber(itemID)
    if not id or Q.ItemClass(id) ~= Q.QUEST_CLASS then return end
    if tipGuard[tooltip] == id then return end
    if FollowClears(tooltip) then tipGuard[tooltip] = id end
    local text, rgb = Q.TooltipLine(Q.Evaluate(id, nil))
    if not text then return end
    tooltip:AddLine(text, rgb[1], rgb[2], rgb[3], true)
    if type(tooltip.IsShown) == "function" and tooltip:IsShown() and type(tooltip.Show) == "function" then
        tooltip:Show()
    end
end

-- ---- events --------------------------------------------------------------------

local invalidatePending = false

-- Re-evaluate everything soon (throttled): the log, completed quests and every ring.
function Q.Invalidate()
    if invalidatePending then return end
    invalidatePending = true
    local function run()
        invalidatePending = false
        gen = gen + 1
        pcall(Q.QueueRefresh)
    end
    if not After(Q.THROTTLE, run) then run() end
end

Q.EVENTS = { "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED",
             "BAG_UPDATE_DELAYED", "PLAYERBANKSLOTS_CHANGED", "BANKFRAME_OPENED" }

local frame = type(_G.CreateFrame) == "function" and _G.CreateFrame("Frame") or nil
if frame then
    for _, e in ipairs(Q.EVENTS) do pcall(frame.RegisterEvent, frame, e) end
    frame:SetScript("OnEvent", function() Q.Invalidate() end)
end

-- ---- /gbf questdebug -------------------------------------------------------------

local TIER_TEXT = { destroy = "RED (destroy)", bank = "GREEN (bank)", now = "needed now (no ring)",
                    reward = "reward (no ring)", unknown = "unknown (no ring)", pending = "pending (no ring)", none = "not a quest item" }

local function Yes(v) return v and "yes" or "NO" end

local function Call(obj, method)
    local f = type(obj) == "table" and obj[method]
    if type(f) ~= "function" then return nil end
    local ok, v = pcall(f, obj)
    if ok then return Plain(v) end
    return nil
end

local function FrameName(frame)
    local name = Call(frame, "GetName")
    if type(name) == "string" and name ~= "" then return name end
    local parent = Call(frame, "GetParent")
    name = Call(parent, "GetName")
    if type(name) == "string" and name ~= "" then return "an unnamed button in " .. name end
    return "an unnamed button"
end

-- The ring on the button showing bag/slot, as one line: whether it is up and where.
-- Called for the red and green tiers only.
local function Layers(f)
    local n = 0
    for _, tex in ipairs(f.layers) do if Call(tex, "IsShown") ~= false then n = n + 1 end end
    return n
end

function Q.RingDebugLine(bag, slot)
    -- More than one button can show a slot (the Combined Backpack and a separate bag frame):
    -- prefer a ring that is on and visible, then one that is on, then any.
    local f, best = nil, -1
    for _, r in pairs(rings) do
        if r.bag == bag and r.slot == slot then
            local score = (r.color and 2 or 0) + (Call(r, "IsVisible") and 1 or 0)
            if score > best then f, best = r, score end
        end
    end
    if not f then return "    ring: NO RING FRAME on this slot (open the bags; none is created in combat)" end
    local button = f.owner
    local alpha = PlainNumber(Call(f, "GetAlpha"))
    local level, buttonLevel = PlainNumber(Call(f, "GetFrameLevel")), PlainNumber(Call(button, "GetFrameLevel"))
    return string.format("    ring: %s on %s - shown %s, visible %s, alpha %s, level %s (button %s, button visible %s), static, %d layer%s, size %.0f (button %.0f)",
        f.color and string.upper(f.color) or "off", FrameName(button), Yes(Call(f, "IsShown")), Yes(Call(f, "IsVisible")),
        alpha and string.format("%.2f", alpha) or "?", tostring(level), tostring(buttonLevel), Yes(Call(button, "IsVisible")),
        Layers(f), Layers(f) == 1 and "" or "s",
        PlainNumber(Call(f, "GetWidth")) or 0, ButtonWidth(button))
end

function Q.DebugLines()
    local out = {}
    local function add(s) out[#out + 1] = s end
    local raw = _G.LibQuestieDB
    local lib, why = Q.Lib()
    add("quest-item rings: " .. (Q.IsOn() and "on" or "off"))
    if type(raw) == "table" then
        add(string.format("LibQuestieDB: loaded (%s, contract %s, read mode %s) - contract %d %s",
            tostring(raw.addonName), tostring(raw.contractVersion), tostring(raw.readMode), Q.CONTRACT,
            lib and "OK" or ("REFUSED: " .. tostring(why))))
    else
        add("LibQuestieDB: MISSING - the feature does nothing without QuestieDB")
    end
    local _, doneAPI = Q.CompletionAPI()
    add("completed-quest API: " .. doneAPI .. (doneAPI == "none" and " (never red; green only later in a chain you are on)" or ""))
    local c = lib and Q.Context(lib)
    if c then
        local n = 0
        for _ in pairs(c.inLog) do n = n + 1 end
        add(string.format("quest log: %s, %d quests, %d objective lines; race bit %s, class bit %s",
            c.logAPI, n, #c.lines, tostring(c.raceBit), tostring(c.classBit)))
    end
    local nIndexed = 0
    for _ in pairs(indexed) do nIndexed = nIndexed + 1 end
    if scan then
        add(string.format("index: building, quest %d / %d (step %d), %d items in this pass", scan.pos - 1, scan.count, scan.steps, (function() local k = 0 for _ in pairs(scan.items) do k = k + 1 end return k end)()))
    else
        add(string.format("index: %d items indexed, %d scans done (last: %d quests in %d frames)%s",
            nIndexed, scansDone, lastScanQuests, lastScanSteps, scanError and (", error: " .. scanError) or ""))
    end
    local seen, items = {}, 0
    local bags = Q.Containers() or {}
    for _, bag in ipairs(bags) do
        local cc = _G.C_Container
        local num = type(cc) == "table" and type(cc.GetContainerNumSlots) == "function" and PlainNumber(select(2, pcall(cc.GetContainerNumSlots, bag))) or 0
        for slot = 1, num do
            local info = SlotItem(bag, slot)
            local id = info and PlainNumber(info.itemID)
            if id and not seen[id] and Q.ItemClass(id) == Q.QUEST_CLASS then
                seen[id] = true
                items = items + 1
                local sq = SlotQuestInfo(bag, slot)
                local res = Q.Evaluate(id, sq)
                local label = Plain(info.hyperlink) or ("item " .. id)
                local flags = sq and string.format(" [Blizzard: isQuestItem %s, questID %s, isActive %s]",
                    tostring(Plain(sq.isQuestItem)), tostring(Plain(sq.questID)), tostring(Plain(sq.isActive))) or ""
                add(string.format("%s (bag %d): %s - %s%s", label, bag, TIER_TEXT[res.tier] or res.tier, tostring(res.reason), flags))
                if res.quests and lib then
                    local parts = {}
                    for _, e in ipairs(res.quests) do
                        parts[#parts + 1] = string.format("%d %s (%s%s)", e.q, QuestName(lib, ctx, e.q), e.state, e.why and (": " .. e.why) or "")
                    end
                    if #parts > 0 then add("    quests: " .. table.concat(parts, "; ")) end
                end
                if res.rewards and #res.rewards > 0 and lib then
                    local parts = {}
                    for _, q in ipairs(res.rewards) do parts[#parts + 1] = string.format("%d %s", q, QuestName(lib, ctx, q)) end
                    add("    reward from (no ring effect): " .. table.concat(parts, "; "))
                end
                if res.tier == "destroy" or res.tier == "bank" then add(Q.RingDebugLine(bag, slot)) end
            end
        end
    end
    if items == 0 then add("no quest-class items in the bags" .. (#bags > 5 and " or the bank" or " (open the bank to include it)")) end
    return out
end
