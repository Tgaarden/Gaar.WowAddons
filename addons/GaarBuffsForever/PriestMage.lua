--[[
  GaarBuffsForever - the priest and mage modules. Loaded after GaarBuffsForever.lua, which
  owns the box, the rows, the aura scan and the settings, and before Dispel.lua, which adds each
  class's dispel panel to these modules. Both classes check one group buff, the way the druid
  checks Mark of the Wild, so one factory builds both modules from a small table.

    * Priest: Power Word: Fortitude, Divine Spirit and Shadow Protection (1.14: the last two).
      Each warns when you lack it and, in a party or raid, lists every member who lacks it. The
      group version (Prayer of Fortitude / Spirit / Shadow Protection) counts as having it.
      Divine Spirit skips classes without mana, like Arcane Intellect.
    * Mage: Arcane Intellect, the same way, but only for members whose class uses mana: a
      warrior or a rogue is never listed (hunter, paladin, priest, shaman, druid, mage and
      warlock are). A member whose class the client does not tell is listed.
      Arcane Brilliance counts as having it.
    * Only spells the character knows are checked: nothing before the buff is learned.
    * Left-click casts the highest rank you know on the member (a member too low for it gets the
      highest rank that lands on them, see GaarBuffsForever.lua) - or, since 1.14, the group
      version when you know it, are in a group and have its reagent (Best.lua, /gbuff best; the
      header and tooltip name the spell). Right-click casts the other one when you know it;
      otherwise right-click does what left-click does.
    * Expiring soon: the buff (or its group version) with less than the "expiring" minutes left
      gets a row under "Expiring Power Word: Fortitude:" / "Expiring Arcane Intellect:".
    * Low reagents, only once a group version is known: Sacred Candle (17029) for the priest's
      prayers (one shared threshold), Arcane Powder (17020) for Arcane Brilliance (default 10
      each). For the "best spell" test a priest's prayer counts Holy Candle (17028) or Sacred
      Candle (17029) in the bags.

  Spells (classic ranks; checked against WhatsTraining's class data):
    Power Word: Fortitude  1243, 1244, 1245, 2791, 10937, 10938 (ranks 1-6)
    Prayer of Fortitude    21562, 21564 (ranks 1-2, learned from a book)
    Divine Spirit          14752, 14818, 14819, 27841 (ranks 1-4)
    Prayer of Spirit       27681 (rank 1, learned from a book)
    Shadow Protection      976, 10957, 10958 (ranks 1-3)
    Prayer of Shadow Prot. 27683 (rank 1, learned from a book)
    Arcane Intellect       1459, 1460, 1461, 10156, 10157 (ranks 1-5)
    Arcane Brilliance      23028 (rank 1, learned from a book)
  The buttons cast the localized name of the highest rank known, or the spell ID when the client
  gives no name. A buff is recognised by its spell ID, else by the localized name of any rank.
]]

local _, ns = ...

local On, Matches, MakeEntry = ns.On, ns.Matches, ns.MakeEntry

-- Classes without mana: Arcane Intellect and Divine Spirit are wasted on them.
local NO_MANA = { WARRIOR = true, ROGUE = true }

local PRIEST_ITEMS = { 17029, 17028 }     -- Sacred Candle, Holy Candle: either lets a prayer be cast
local MAGE_ITEMS = { 17020 }              -- Arcane Powder

-- Each class: its families (a buff, its group version and what the prayer needs), then the shared
-- reagent warning.
local CONFIGS = {
    PRIEST = {
        name = "Priest",
        families = {
            { key = "fort", label = "Power Word: Fortitude", groupLabel = "Prayer of Fortitude",
              ids = { 10938, 10937, 2791, 1245, 1244, 1243 },     -- highest rank first
              groupIds = { 21564, 21562 }, items = PRIEST_ITEMS },
            { key = "spirit", label = "Divine Spirit", groupLabel = "Prayer of Spirit",
              ids = { 27841, 14819, 14818, 14752 }, groupIds = { 27681 }, items = PRIEST_ITEMS, manaOnly = true },
            { key = "shadowprot", label = "Shadow Protection", groupLabel = "Prayer of Shadow Protection",
              ids = { 10958, 10957, 976 }, groupIds = { 27683 }, items = PRIEST_ITEMS },
        },
        reagent = 17029, reagentName = "Sacred Candle",
        threshold = { word = "prayer", key = "prayerMin", default = 10, label = "Prayers (Sacred Candle)", choices = { 0, 5, 10, 20, 40 } },
        fakes = { "|cffc79c6eTankyboy|r", "|cff69ccf0Frostmage|r", "|cfffff569Stabsy|r" },
    },
    MAGE = {
        name = "Mage",
        families = {
            { key = "ai", label = "Arcane Intellect", groupLabel = "Arcane Brilliance",
              ids = { 10157, 10156, 1461, 1460, 1459 }, groupIds = { 23028 }, items = MAGE_ITEMS, manaOnly = true },
        },
        reagent = 17020, reagentName = "Arcane Powder",
        threshold = { word = "brilliance", key = "brillianceMin", default = 10, label = "Arcane Brilliance", choices = { 0, 5, 10, 20, 40 } },
        fakes = { "|cfff58cbaHealbot|r", "|cffffffffPriesty|r", "|cff9482c9Lockster|r" },
    },
}

local function NewModule(classFile, c)
    -- Per family: spells = { buff, group }, prefer = left-click casts the group version.
    local fams = {}
    local byKey = {}
    for i, f in ipairs(c.families) do
        fams[i] = { cfg = f, spells = {}, prefer = false }
        byKey[f.key] = fams[i]
    end
    local lower = c.name:lower()
    local labels, groupLabels, options = {}, {}, {}
    for i, f in ipairs(c.families) do
        labels[i], groupLabels[i] = f.label, f.groupLabel
        options[i] = { key = f.key, short = f.key, label = f.label .. " check" }
    end
    local M = {
        class = classFile,
        name = c.name,
        blurb = "a " .. lower .. "'s buff check: who lacks " .. table.concat(labels, ", ") .. " (the group version counts"
            .. (c.families[1].manaOnly and "; only classes with mana" or "") .. "). Click a name to buff it.",
        reagentSpells = table.concat(groupLabels, ", "),
        options = options,
        thresholds = { c.threshold },
    }

    function M.ResolveSpells()
        for _, fam in ipairs(fams) do
            fam.spells.buff = ns.ResolveSpell(fam.cfg.ids, fam.cfg.label)
            fam.spells.group = ns.ResolveSpell(fam.cfg.groupIds, fam.cfg.groupLabel)
        end
    end

    function M.WantsGroup()
        return On("group")
    end

    -- The header names the spell left-click casts (the group version while it is preferred).
    function M.Sections()
        local list = {}
        for _, fam in ipairs(fams) do
            local f = fam.cfg
            local label = ns.Best.Label(fam.spells.buff, fam.spells.group, fam.prefer, f.label)
            list[#list + 1] = { key = f.key, title = "Missing " .. label .. ":" }
        end
        for _, fam in ipairs(fams) do
            local f = fam.cfg
            local label = (fam.spells.buff and fam.spells.buff.label) or f.label
            list[#list + 1] = { key = f.key .. "_exp", title = "Expiring " .. label .. ":" }
        end
        return list
    end

    -- true / false, or nil when unknown (secret, refused); then the seconds left (nil when not
    -- plain).
    local function Scan(buffs, unknown, fam)
        for _, b in ipairs(buffs) do
            if Matches(b, fam.spells.buff) or Matches(b, fam.spells.group) then
                return true, ns.LeftOf(buffs, fam.spells.buff, fam.spells.group)
            end
        end
        if unknown then return nil end
        return false
    end

    local function Wanted(unit, f)
        if unit == "player" then return true end
        if not On("group") then return false end
        if f.manaOnly then
            local cls = ns.UnitClassFile(unit)
            if cls and NO_MANA[cls] then return false end
        end
        return true
    end

    function M.Check(units, tankSet, entries, missing, stats)
        local active = {}
        for _, fam in ipairs(fams) do
            local f, sp = fam.cfg, fam.spells
            stats[f.key] = 0
            fam.prefer = false
            if On(f.key) and sp.buff and sp.buff.value ~= nil then
                active[#active + 1] = fam
                fam.prefer = ns.Best.Prefer(sp.buff, sp.group, f.items)
            end
        end
        if #active == 0 then return end
        for _, u in ipairs(units) do
            local want = {}
            for _, fam in ipairs(active) do
                if Wanted(u, fam.cfg) then want[#want + 1] = fam end
            end
            if #want > 0 then
                local ok, eligible = pcall(ns.Eligible, u)
                if ok and eligible then
                    stats.units = stats.units + 1
                    local okR, buffs, unknown = pcall(ns.ReadBuffs, u)
                    if not okR then buffs, unknown = {}, true end
                    local tank = tankSet[u] and "tank" or nil
                    local anyUnknown = false
                    for _, fam in ipairs(want) do
                        local f, sp = fam.cfg, fam.spells
                        local ok2, has, left = pcall(Scan, buffs, unknown, fam)
                        if not ok2 then has, left = nil, nil end
                        if has == nil then anyUnknown = true end
                        if has == false then
                            local e = MakeEntry(f.key, u, sp.buff, tank)
                            ns.Best.Apply(e, sp.group, fam.prefer)
                            ns.AddMissing(entries, missing, e, f.key .. ":" .. (ns.UnitGUIDPlain(u) or u))
                            stats[f.key] = stats[f.key] + 1
                        elseif has == true and ns.Expiring(left) then
                            local e = ns.ExpiringEntry(f.key .. "_exp", u, sp.buff, left, tank)
                            ns.Best.Apply(e, sp.group, fam.prefer)
                            entries[#entries + 1] = e
                        end
                    end
                    if anyUnknown then stats.unknown = stats.unknown + 1 end
                end
            end
        end
    end

    -- The reagent of the group versions, once one is known (the priest's prayers share one).
    function M.LowReagents()
        local low, checked = {}, {}
        for _, fam in ipairs(fams) do
            local g = fam.spells.group
            if g and g.knownID then
                local t = c.threshold
                ns.CheckReagent(low, checked, c.reagent, c.reagentName, t.key, t.default, g.label)
                break
            end
        end
        return low, checked
    end

    function M.Fake()
        local list = {}
        local f = c.families[1]
        local buff = fams[1].spells.buff or { label = f.label }
        for i, text in ipairs(c.fakes) do
            local far = i == 2
            list[#list + 1] = ns.FakeEntry(f.key, text .. (far and "|cffaaaaaa (out of range)|r" or ""), buff, far)
        end
        list[#list + 1] = ns.FakeEntry(f.key .. "_exp", c.fakes[1] .. "|cffaaaaaa (1:45)|r", buff)
        return list, { { name = c.reagentName, count = 3, min = ns.Threshold(c.threshold.key, c.threshold.default) } }
    end

    function M.Help()
        local list = {}
        for _, fam in ipairs(fams) do
            local f = fam.cfg
            list[#list + 1] = "/gbuff " .. f.key .. " [on|off] - the " .. f.label .. " check (" .. f.groupLabel .. " counts"
                .. (f.manaOnly and "; warriors and rogues are skipped" or "") .. ")"
        end
        return list
    end

    function M.Slash(cmd, arg)
        local fam = byKey[cmd]
        if not fam then return false end
        local v = ns.Toggle(arg, On(cmd))
        if v == nil then ns.Print("/gbuff " .. cmd .. " [on|off]") else ns.Set(cmd, v) end
        return true
    end

    local function SpellLine(s)
        return s and s.text or "not resolved yet"
    end

    function M.StatusSpells(pending)
        local list = {}
        for i, fam in ipairs(fams) do
            local f = fam.cfg
            list[#list + 1] = f.label .. ": " .. SpellLine(fam.spells.buff)
                .. (i == 1 and pending and " (update waits for combat to end)" or "")
            list[#list + 1] = f.groupLabel .. ": " .. SpellLine(fam.spells.group)
                .. (On(f.key) and (fam.prefer and "   -> left-click casts the group version" or "   -> left-click casts the single-target spell") or "")
        end
        return list
    end

    function M.StatusLast(s)
        local parts = {}
        for _, fam in ipairs(fams) do
            parts[#parts + 1] = string.format("%d lack %s", s[fam.cfg.key] or 0, fam.cfg.label)
        end
        return string.format("last check: %d members checked, %s, %d unknown (auras secret or refused)",
            s.units or 0, table.concat(parts, ", "), s.unknown or 0)
    end

    -- For the tests: whether left-click casts the group version of a family.
    function M.Prefers(key)
        return byKey[key] and byKey[key].prefer or false
    end

    return M
end

for classFile, c in pairs(CONFIGS) do
    ns.modules[classFile] = NewModule(classFile, c)
end
