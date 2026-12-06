--[[
  GaarBarsForever - Forms.lua: two druid shapeshift helpers on the action bars (since 1.7.0).

  What it does:
    * formUnshift (on), "Leave form automatically (out of combat)": out of combat, while you are
      in a form (Bear, Dire Bear, Cat, Travel, Aquatic, Moonkin), pressing a bar button whose
      action that form does not allow - a caster spell (Healing Touch, Rejuvenation, Mark of the
      Wild, ...), an item the form blocks, a mount - leaves the form and does the action in the
      same press: an overlay of ours over the button runs the macro text
      "/cancelform\n/cast <spell>(Rank N)" ("/use item:<id>" for an item, "/cast <mount>" for a
      mount). Completely inert in combat: the overlays are hidden, the Blizzard button underneath
      works exactly as always.
    * formBearLock (on), "Bear form lock in combat (press twice to leave)": in combat and in Bear
      or Dire Bear Form, a press that would take you out of bear - Bear Form again (toggle off),
      another form (Cat, Travel, Aquatic, Moonkin) on an action bar or the stance bar, or (since
      1.7.1) an action this engine leaves bear for by itself: a caster spell (Healing Touch,
      Rejuvenation, ...), an item that needs caster form, a mount - is held back on the first press, with a centred "Press again to leave Bear Form". The next press of
      the same button goes through (within 1.5 seconds when the restricted environment has a
      clock; otherwise simply the next press of that button, see "Timing"). Out of combat, or in
      any other form, there is no lock.
    * Druids only: for any other class nothing is built (no frames, no options in the menu).
    * /gbars unshift on|off, /gbars bearlock on|off, /gbars formdebug, a line in /gbars status.

  Which actions leave the form (formUnshift), decided out of combat for every bar slot 1-180 while
  you are in a form, and re-decided on every form, slot, page, bar, spell, binding or bag change:
    * Only spells, items and mounts (mount journal actions, companion mounts, mount items).
      Macros (GaarBarsForever's flyout macros included) and empty slots are never touched.
    * Form spells are never touched (the stance bar's spells by id, plus their names).
    * A mount: always (you cannot mount in a form).
    * A spell on the caster-only list (English names; in Moonkin Form only the healing / buff list,
      as Moonkin may cast Balance spells): always.
    * Anything else only when IsUsableAction says "not usable" (and not "not enough mana") now AND
      the same action was seen usable in caster form (a per-character cache,
      GaarBarsForeverCharDB.formCasterOK, filled out of combat whenever you are in caster form).
      That keeps cat / bear abilities shown on the wrong form's bar (Claw in bear) out: they are
      never usable in caster form either.
    * An item you have none of, a value the client hides (secret): left alone.

  The secure part (all frames are ours; no Blizzard button, script, attribute or binding is
  touched; with no overlay shown the bars are exactly Blizzard's):
    * A header (SecureHandlerStateTemplate) with two state drivers:
        page: the main bar's page, the same conditions Flyouts.lua uses
              ("[overridebar][vehicleui][possessbar]0;[bar:2]2;...;[bonusbar:3]9;...;1");
        mode: "[combat,form:<bear>] lock; [combat] off; [form] un; off" (the parts of switched-off
              features left out; <bear> is the Bear / Dire Bear index on the stance bar, found out
              of combat by spell id 5487 / 9634 or the name, rebuilt when the forms change).
      Both run the restricted snippet "sync", which for every overlay works out the slot its
      Blizzard button shows (main bar: (page - 1) * 12 + n; other bars: their fixed slot; stance
      buttons: their form), and sets it up for the mode:
        un:   type "macro", macrotext = the header's "u<slot>" (only slots that need it);
        lock: type "action", action = slot for a slot holding a form spell or an action that
              leaves bear ("l<slot>": the unshift rule, live while you are in bear out of
              combat, else mounts + caster-only names + actions seen leaving bear before,
              GaarBarsForeverCharDB.formBearSeen; Maul, potions, anything usable in bear: no), or on the
              stance bar type "spell" with the form's spell id (Bear itself: macro "/cancelform");
        off / nothing for this slot: hidden, no type.
      A shown overlay also gets the Blizzard button's keys (GetBindingKey of ACTIONBUTTONn,
      MULTIACTIONBARmBUTTONn, SHAPESHIFTBUTTONn) as override-click bindings to itself
      (SetBindingClick from restricted code, cleared on every sync), so keys are covered too.
    * Each overlay is a SecureActionButtonTemplate child of the Blizzard button, a level above the
      button (and above a flyout overlay), release-only (useOnKeyDown = false). Its OnClick is
      wrapped (SecureHandlerWrapScript): in mode "lock" the pre-snippet holds the press back
      (returns false) unless this overlay is the armed one; holding back arms it, letting through
      disarms. Pressing another overlay arms that one instead; a mode or page change (combat
      ends, bear ends, the bar pages) disarms.
    * Timing: the 1.5 s window needs a clock inside restricted code. Out of combat the addon runs
      a probe snippet once (does GetTime exist there?); /gbars formdebug says the answer. With a
      clock: armed + within 1.5 s = through, later = held back and armed again. Without one:
      armed = through on the very next press of the same button, however much later. Addon
      (insecure) code may not change secure attributes in combat, so it cannot time it out.
    * The "Press again" text is ours (a plain frame, centred): the overlay's PostClick reads the
      header's "armed" (reading is allowed in combat) and shows or hides it; it fades by itself.
    * A flyout overlay (Flyouts.lua) and ours never show on the same slot: flyouts live on macro
      slots, which this file never handles. Ours sits one frame level higher.
    * Cannot be blocked: right-clicking the Bear Form buff off, a /cancelform or /cancelaura
      macro, another addon's button, and your own macros that cast a form.
    * Frames, attributes, frame refs, wraps, drivers and bindings are changed only out of combat;
      anything that changes in combat waits for PLAYER_REGEN_ENABLED. No COMBAT_LOG event. Secret
      values are never compared (the main file's Secret / Num / Str / FieldOf / CallOf helpers).
]]

local _G = _G
local ADDON_NAME, NS = ...
if type(NS) ~= "table" or type(NS.Bars) ~= "table" then return end

local B = NS.Bars
local Secret, Num, Str, FieldOf, CallOf, InCombat = B.Secret, B.Num, B.Str, B.FieldOf, B.CallOf, B.InCombat

local F_UNSHIFT, F_LOCK = "formUnshift", "formBearLock"
local MAX_SLOT = 180
local WINDOW = 1.5
local DELAY = 0.15
local MSG = "Press again to leave Bear Form"

-- The main bar's page: the same conditions and order as Flyouts.lua.
local PAGE_COND = "[overridebar][vehicleui][possessbar]0;[bar:2]2;[bar:3]3;[bar:4]4;[bar:5]5;[bar:6]6;"
    .. "[bonusbar:1]7;[bonusbar:2]8;[bonusbar:3]9;[bonusbar:4]10;[bonusbar:5]11;1"
local PAGE_COND_SHORT = "[bar:2]2;[bar:3]3;[bar:4]4;[bar:5]5;[bar:6]6;"
    .. "[bonusbar:1]7;[bonusbar:2]8;[bonusbar:3]9;[bonusbar:4]10;[bonusbar:5]11;1"

-- The bars we cover, with the binding each button's keys come from (as Flyouts.lua).
local BARS = {
    { "ActionButton", "ACTIONBUTTON", main = true },
    { "MultiBarBottomLeftButton", "MULTIACTIONBAR1BUTTON" },
    { "MultiBarBottomRightButton", "MULTIACTIONBAR2BUTTON" },
    { "MultiBarRightButton", "MULTIACTIONBAR3BUTTON" },
    { "MultiBarLeftButton", "MULTIACTIONBAR4BUTTON" },
    { "MultiBar5Button", "MULTIACTIONBAR5BUTTON" },
    { "MultiBar6Button", "MULTIACTIONBAR6BUTTON" },
    { "MultiBar7Button", "MULTIACTIONBAR7BUTTON" },
}

-- Spell ids and English names. The names are a fallback; the stance bar's own spells count first.
local IDS = {
    bear = { [5487] = true, [9634] = true },
    moonkin = { [24858] = true },
    cat = { [768] = true },
}
-- Faerie Fire (Feral): the feral version castable in Bear / Cat Form (rank 1..5 spell ids).
local FERAL_FF = "Faerie Fire (Feral)"
local FERAL_FF_IDS = { 16857, 17390, 17391, 17392, 27011 }
local NAMES = {
    bear = { ["Bear Form"] = true, ["Dire Bear Form"] = true },
    moonkin = { ["Moonkin Form"] = true },
    cat = { ["Cat Form"] = true },
    form = { ["Bear Form"] = true, ["Dire Bear Form"] = true, ["Cat Form"] = true, ["Travel Form"] = true,
        ["Aquatic Form"] = true, ["Moonkin Form"] = true },
    -- Caster-only druid spells (vanilla rules): blocked in Bear, Cat, Travel and Aquatic Form.
    -- Barkskin, Nature's Swiftness and Omen of Clarity are left to the usability check.
    casterOnly = {
        ["Healing Touch"] = true, ["Regrowth"] = true, ["Rejuvenation"] = true, ["Tranquility"] = true,
        ["Rebirth"] = true, ["Swiftmend"] = true, ["Mark of the Wild"] = true, ["Gift of the Wild"] = true,
        ["Thorns"] = true, ["Innervate"] = true, ["Remove Curse"] = true, ["Cure Poison"] = true,
        ["Abolish Poison"] = true, ["Wrath"] = true, ["Moonfire"] = true, ["Starfire"] = true,
        ["Insect Swarm"] = true, ["Hurricane"] = true, ["Entangling Roots"] = true,
        ["Nature's Grasp"] = true, ["Hibernate"] = true, ["Soothe Animal"] = true,
        ["Faerie Fire"] = true, ["Teleport: Moonglade"] = true,
    },
    -- Moonkin Form may cast Balance spells and Remove Curse; these it may not.
    moonkinBlocked = {
        ["Healing Touch"] = true, ["Regrowth"] = true, ["Rejuvenation"] = true, ["Tranquility"] = true,
        ["Rebirth"] = true, ["Swiftmend"] = true, ["Mark of the Wild"] = true, ["Gift of the Wild"] = true,
        ["Cure Poison"] = true, ["Abolish Poison"] = true,
    },
}

-- ---------------------------------------------------------------------------
-- Restricted snippets (run by the client's secure code, also in combat)
-- ---------------------------------------------------------------------------

local SNIP = {}

-- Header: set every overlay up for the mode ("un", "lock", "off") and the main bar's page.
SNIP.sync = [[
    local mode = self:GetAttribute("mode") or "off"
    local page = tonumber(self:GetAttribute("page")) or 1
    local n = self:GetAttribute("novs") or 0
    for j = 1, n do
        local o = self:GetFrameRef("ov" .. j)
        if o then
            local slot = o:GetAttribute("fixedslot")
            local mid = o:GetAttribute("mainid")
            if mid then slot = (page - 1) * 12 + mid end
            if slot and slot <= 0 then slot = nil end
            local stance = o:GetAttribute("stance")
            local t, k, v
            if mode == "un" and slot and not stance then
                local mt = self:GetAttribute("u" .. slot)
                if mt then t, k, v = "macro", "macrotext", mt end
            elseif mode == "lock" then
                if stance then
                    local st = self:GetAttribute("st" .. stance .. "t")
                    if st then t, k, v = st, st == "macro" and "macrotext" or "spell", self:GetAttribute("st" .. stance .. "v") end
                elseif slot and self:GetAttribute("l" .. slot) then
                    t, k, v = "action", "action", slot
                end
            end
            o:ClearBindings()
            o:SetAttribute("macrotext", nil)
            o:SetAttribute("spell", nil)
            o:SetAttribute("action", nil)
            o:SetAttribute("type", t)
            if t and v ~= nil then
                o:SetAttribute(k, v)
                o:SetAttribute("curslot", slot or 0)
                o:Show()
                local me = o:GetAttribute("myname")
                local nk = o:GetAttribute("nkeys") or 0
                for i = 1, nk do
                    local key = o:GetAttribute("key" .. i)
                    if key and me then o:SetBindingClick(false, key, me, "LeftButton") end
                end
            else
                o:SetAttribute("type", nil)
                o:SetAttribute("curslot", 0)
                o:Hide()
            end
        end
    end
]]

SNIP.page = [[
    self:SetAttribute("page", newstate)
    self:SetAttribute("armed", 0)
    self:RunAttribute("sync")
]]

SNIP.mode = [[
    self:SetAttribute("mode", newstate)
    self:SetAttribute("armed", 0)
    self:RunAttribute("sync")
]]

-- Does the restricted environment have a clock? (Run once out of combat.)
SNIP.probe = [[
    local ok = false
    if GetTime then
        local t = GetTime()
        ok = type(t) == "number"
    end
    self:SetAttribute("rtime", ok)
]]

-- Overlay OnClick wrap (header environment, self = the overlay). Only "lock" holds anything back:
-- the first press arms this overlay and is cancelled; the next press of the same overlay (within
-- the window when there is a clock) goes through and disarms.
SNIP.pre = [[
    local h = owner or self:GetFrameRef("h")
    if not h or h:GetAttribute("mode") ~= "lock" then return end
    local me = self:GetAttribute("ovid") or 0
    local now
    if h:GetAttribute("rtime") then now = GetTime() end
    if (h:GetAttribute("armed") or 0) == me then
        local at = h:GetAttribute("armedat")
        if not now or not at or now - at <= (h:GetAttribute("window") or 1.5) then
            h:SetAttribute("armed", 0)
            h:SetAttribute("armedat", nil)
            return
        end
    end
    h:SetAttribute("armed", me)
    h:SetAttribute("armedat", now)
    return false
]]

-- ---------------------------------------------------------------------------
-- State
-- ---------------------------------------------------------------------------

local FM = {}          -- public: Apply, StatusLine, Debug, IsDruid, Pure
NS.Forms = FM
B.Forms = FM

local P = {}           -- pure logic (no client calls), for the headless tests
FM.Pure = P
FM.SNIP = SNIP

local H = {}           -- helpers

local S = {
    loaded = false, pending = false, dirty = false, err = nil, elapsed = 0,
    header = nil, clock = nil, msg = nil,
    ovs = {},           -- overlay list (index = its "ovid")
    ovByButton = {},    -- Blizzard button -> overlay
    attrs = {},         -- header attribute names set for slots / stances (to clear next build)
    forms = {},         -- { index, spellID, name, kind } as last read
    bear = nil, cur = 0, moonkin = false,
    un = {}, lock = {}, why = {},
    driverOn = { page = false, mode = false }, modeCond = nil, cond = PAGE_COND,
    pagingOk = true, pagingNote = "not checked",
    rtime = nil,        -- restricted clock: nil = not probed, true / false
    built = false,
}

-- ---------------------------------------------------------------------------
-- Pure logic
-- ---------------------------------------------------------------------------

-- The mode driver: "[combat,form:<bear>] lock; [combat] off; [form] un; off".
function P.ModeDriver(bear, unshiftOn, lockOn)
    local parts = {}
    if lockOn and bear then parts[#parts + 1] = "[combat,form:" .. bear .. "] lock" end
    parts[#parts + 1] = "[combat] off"
    if unshiftOn then parts[#parts + 1] = "[form] un" end
    parts[#parts + 1] = "off"
    return table.concat(parts, "; ")
end

-- The overlay's macro text for an action that leaves the form first, or nil.
-- a = { kind = "spell", name, rank } | { kind = "item", id } | { kind = "mount", name }
function P.MacroText(a)
    local line
    if a.kind == "spell" and a.name then
        line = "/cast " .. a.name .. (a.rank and ("(Rank " .. a.rank .. ")") or "")
    elseif a.kind == "item" and a.id then
        line = "/use item:" .. a.id
    elseif a.kind == "mount" and a.name then
        line = "/cast " .. a.name
    end
    return line and ("/cancelform\n" .. line) or nil
end

-- Faerie Fire in Bear / Cat Form: never leave the form. The exact name only, so "Faerie Fire
-- (Feral)" and rank suffixes never match. With Feral known the button casts it instead:
-- returns the macro text, or nil (leave the button alone).
function P.FeralMacro(a)
    if a.kind == "spell" and a.name == "Faerie Fire" and a.feralForm and a.feralKnown then
        return "/cast " .. FERAL_FF
    end
    return nil
end

-- Does this action need the form left first? (Only asked while in a form, out of combat.)
-- a = { kind, name, formSpell, moonkin, feralForm, secret, usable, noMana, casterOK, count }
function P.ShouldUnshift(a)
    if a.kind ~= "spell" and a.kind ~= "item" and a.kind ~= "mount" then return false, "not a spell, item or mount" end
    if a.formSpell then return false, "form spell" end
    if a.kind == "item" and a.count ~= nil and a.count <= 0 then return false, "none in your bags" end
    if a.kind == "mount" or a.mount then return true, "mount" end
    if a.kind == "spell" and a.name == "Faerie Fire" and a.feralForm then return false, "Faerie Fire in Bear / Cat Form" end
    if a.kind == "spell" and a.name then
        local list = a.moonkin and NAMES.moonkinBlocked or NAMES.casterOnly
        if list[a.name] then return true, a.moonkin and "not allowed in Moonkin Form" or "caster-only spell" end
    end
    if a.secret then return false, "usability hidden by the client" end
    if a.usable == false and a.noMana then return false, "not enough mana, rage or energy" end
    if a.usable == false and a.casterOK then return true, "unusable in this form, usable in caster form" end
    if a.usable == false then return false, "unusable, never seen usable in caster form" end
    return false, "usable in this form"
end

-- Bear lock: would this action take you out of bear (this engine cancels the form itself for a
-- caster spell, an item that needs caster form, a mount)? In bear (live): the unshift rule on the
-- real usability. Out of bear (the lock is set up for later): the same rule without usability -
-- mounts, the caster-only names - plus what was seen leaving bear before (a.bearSeen).
-- Form spells are the lock's other half and are not asked here.
function P.BearHold(a, live)
    if a.formSpell then return false, "form spell" end
    if a.kind == "spell" and a.name == "Faerie Fire" then return false, "Faerie Fire in Bear Form" end
    if live then return P.ShouldUnshift({ kind = a.kind, name = a.name, mount = a.mount, count = a.count,
        secret = a.secret, usable = a.usable, noMana = a.noMana, casterOK = a.casterOK }) end
    if a.bearSeen and (a.kind == "spell" or a.kind == "item" or a.kind == "mount") then
        if a.kind == "item" and a.count ~= nil and a.count <= 0 then return false, "none in your bags" end
        return true, "seen leaving bear"
    end
    return P.ShouldUnshift({ kind = a.kind, name = a.name, mount = a.mount, count = a.count })
end

-- What kind of form a stance bar spell is: "bear", "moonkin" or "other".
function P.FormKind(spellID, name)
    if (spellID and IDS.bear[spellID]) or (name and NAMES.bear[name]) then return "bear" end
    if (spellID and IDS.moonkin[spellID]) or (name and NAMES.moonkin[name]) then return "moonkin" end
    if (spellID and IDS.cat[spellID]) or (name and NAMES.cat[name]) then return "cat" end
    return "other"
end

-- The slot a Blizzard button shows: main bar by page, else its fixed slot (as "sync" does it).
function P.SlotFor(page, mainid, fixed)
    if mainid then
        local s = (page - 1) * 12 + mainid
        return s > 0 and s or nil
    end
    return fixed
end

-- ---------------------------------------------------------------------------
-- Small helpers
-- ---------------------------------------------------------------------------

function H.Print(msg) if type(B.Print) == "function" then B.Print(msg) end end

function H.Err(where, err)
    S.err = where .. ": " .. tostring(err)
    if type(B.Fail) == "function" then B.Fail("forms " .. where, err) end
end

function H.Safe(where, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then H.Err(where, err) end
    return ok
end

function H.Call(fn, ...)
    if type(fn) ~= "function" then return false end
    return pcall(fn, ...)
end

function H.Exec(frame, body)
    if type(_G.SecureHandlerExecute) == "function" then
        _G.SecureHandlerExecute(frame, body)
    elseif type(frame.Execute) == "function" then
        frame:Execute(body)
    end
end

function H.On(key) return type(B.On) == "function" and B.On(key) == true end

function H.CharDB()
    local d = _G.GaarBarsForeverCharDB
    if type(d) ~= "table" then
        d = {}
        _G.GaarBarsForeverCharDB = d
    end
    return d
end

-- action key -> true once seen usable in caster form.
function H.CasterOK()
    local d = H.CharDB()
    if type(d.formCasterOK) ~= "table" then d.formCasterOK = {} end
    return d.formCasterOK
end

-- action key -> true once seen leaving Bear Form (the unshift rule, live, in bear).
function H.BearSeen()
    local d = H.CharDB()
    if type(d.formBearSeen) ~= "table" then d.formBearSeen = {} end
    return d.formBearSeen
end

function FM.IsDruid()
    local ok, _, class = H.Call(_G.UnitClass, "player")
    return ok and Str(class) == "DRUID"
end

function H.SpellName(id)
    return id and type(B.SpellName) == "function" and B.SpellName(id) or nil
end

function H.HasAction(slot)
    local ok, v = H.Call(_G.HasAction, slot)
    if not ok then return false end
    if Secret(v) then return true end
    return v and true or false
end

-- The stance bar's forms, the bear index, the current form (0 = none).
function H.ReadForms()
    local forms, bear, moonkinIdx = {}, nil, nil
    local ok, n = H.Call(_G.GetNumShapeshiftForms)
    n = ok and Num(n) or 0
    for i = 1, n do
        local okI, _, _, _, spellID = H.Call(_G.GetShapeshiftFormInfo, i)
        local id = okI and Num(spellID) or nil
        local name = H.SpellName(id)
        local kind = P.FormKind(id, name)
        forms[i] = { index = i, spellID = id, name = name, kind = kind }
        if kind == "bear" and not bear then bear = i end
        if kind == "moonkin" and not moonkinIdx then moonkinIdx = i end
    end
    local okC, cur = H.Call(_G.GetShapeshiftForm)
    cur = okC and Num(cur) or 0
    S.forms, S.bear, S.cur = forms, bear, cur
    S.moonkin = cur > 0 and cur == moonkinIdx
    S.feralForm = cur > 0 and forms[cur] ~= nil and (forms[cur].kind == "bear" or forms[cur].kind == "cat")
end

-- Does the druid know Faerie Fire (Feral)? By spell id, else by name.
function H.FeralKnown()
    if type(_G.IsSpellKnown) == "function" then
        for _, id in ipairs(FERAL_FF_IDS) do
            local ok, known = H.Call(_G.IsSpellKnown, id)
            if ok and not Secret(known) and known then return true end
        end
    end
    if type(_G.GetSpellInfo) == "function" then
        local ok, n = H.Call(_G.GetSpellInfo, FERAL_FF)
        if ok and Str(n) then return true end
    end
    return false
end

-- Is a spell one of the forms? (The stance bar's spell ids and names, plus the English names.)
function H.IsFormSpell(id, name)
    for _, f in ipairs(S.forms) do
        if (id and f.spellID == id) or (name and f.name == name) then return true end
    end
    return name ~= nil and NAMES.form[name] == true
end

function H.ItemCount(id)
    local C = _G.C_Item
    local f = (type(C) == "table" and type(C.GetItemCount) == "function" and C.GetItemCount) or _G.GetItemCount
    local ok, n = H.Call(f, id)
    if not ok or Secret(n) then return nil end
    return Num(n)
end

function H.ItemName(id)
    local C = _G.C_Item
    local ok, n = H.Call(type(C) == "table" and C.GetItemNameByID or nil, id)
    return ok and Str(n) or nil
end

-- A mount's spell name from the mount journal.
function H.MountName(mountID)
    local MJ = _G.C_MountJournal
    if type(MJ) ~= "table" then return nil end
    local ok, name, spellID = H.Call(MJ.GetMountInfoByID, mountID)
    if not ok then return nil end
    return H.SpellName(Num(spellID)) or Str(name)
end

-- What a slot holds, for the unshift rule: { kind, id, name, rank, key, formSpell, ... }.
function H.SlotInfo(slot)
    local ok, kind, id, sub = H.Call(_G.GetActionInfo, slot)
    if not ok or Secret(kind) or Secret(id) then return { kind = "unknown" } end
    local a = { kind = Str(kind) or "none" }
    local n = Num(id)
    if kind == "spell" and n then
        a.id, a.name = n, H.SpellName(n)
        a.rank = type(B.SpellRank) == "function" and B.SpellRank(n) or nil
        a.formSpell = H.IsFormSpell(n, a.name)
        a.key = "spell:" .. n
    elseif kind == "item" and n then
        a.id, a.count, a.key, a.name = n, H.ItemCount(n), "item:" .. n, H.ItemName(n)
        -- A mount item counts as a mount, but is still used as the item.
        local MJ = _G.C_MountJournal
        local okM, mountID = H.Call(type(MJ) == "table" and MJ.GetMountFromItem or nil, n)
        mountID = okM and Num(mountID) or nil
        a.mount = (mountID and mountID > 0) and true or nil
    elseif kind == "summonmount" and n then
        a.kind, a.name, a.key = "mount", H.MountName(n), "mount:" .. n
    elseif kind == "companion" and n and Str(sub) == "MOUNT" then
        local okC, _, cname, spellID = H.Call(_G.GetCompanionInfo, "MOUNT", n)
        a.kind, a.key = "mount", "mount:c" .. n
        a.name = okC and (H.SpellName(Num(spellID)) or Str(cname)) or nil
    end
    if type(_G.IsUsableAction) == "function" then
        local okU, usable, noMana = pcall(_G.IsUsableAction, slot)
        if okU then
            if Secret(usable) or Secret(noMana) then
                a.secret = true
            else
                a.usable, a.noMana = usable and true or false, noMana and true or false
            end
        end
    end
    return a
end

-- The action slot a Blizzard button shows now (read only).
function H.ButtonSlot(btn)
    local a = Num(FieldOf(btn, "action"))
    if not a or a <= 0 then a = Num(CallOf(btn, "GetAttribute", "action")) end
    return (a and a > 0) and a or nil
end

function H.Command(btn, prefix, i)
    return Str(FieldOf(btn, "commandName")) or Str(FieldOf(btn, "bindingAction")) or (prefix .. i)
end

-- The button's keys onto the overlay's attributes.
function H.SetKeys(o, cmd)
    local keys = {}
    if cmd and type(_G.GetBindingKey) == "function" then
        local res = { pcall(_G.GetBindingKey, cmd) }
        if res[1] then
            for i = 2, #res do
                local k = Str(res[i])
                if k then keys[#keys + 1] = k end
            end
        end
    end
    for i = 1, math.max(#keys, o.nkeys or 0) do o:SetAttribute("key" .. i, keys[i]) end
    o:SetAttribute("nkeys", #keys)
    o.nkeys, o.keys = #keys, keys
end

-- ---------------------------------------------------------------------------
-- The "Press again" text (insecure, ours)
-- ---------------------------------------------------------------------------

function H.EnsureMsg()
    if S.msg then return S.msg end
    local f = CreateFrame("Frame", nil, _G.UIParent)
    f:SetSize(600, 40)
    f:SetPoint("CENTER", _G.UIParent, "CENTER", 0, 160)
    f:SetFrameStrata("HIGH")
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    f.text:SetPoint("CENTER", f, "CENTER", 0, 0)
    f.text:SetTextColor(1, 0.55, 0.1)
    f.left = 0
    f:SetScript("OnUpdate", function(self, elapsed)
        self.left = self.left - (Num(elapsed) or 0)
        if self.left <= 0 then
            self:Hide()
        elseif self.left < 0.5 then
            self:SetAlpha(self.left / 0.5)
        end
    end)
    f:Hide()
    S.msg = f
    return f
end

function H.Say(text)
    local f = H.EnsureMsg()
    f.text:SetText(text)
    f.left = WINDOW
    f:SetAlpha(1)
    f:Show()
end

function H.Unsay()
    if S.msg then S.msg:Hide() end
end

-- After a click on an overlay: held back (this overlay is armed) -> the text; through -> gone.
function H.AfterClick(o)
    local h = S.header
    if not h or Str(h:GetAttribute("mode")) ~= "lock" then return end
    local armed = Num(h:GetAttribute("armed")) or 0
    if armed ~= 0 and armed == Num(o:GetAttribute("ovid")) then H.Say(MSG) else H.Unsay() end
end

-- ---------------------------------------------------------------------------
-- Frames (created out of combat only)
-- ---------------------------------------------------------------------------

function H.EnsureHeader()
    if S.header then return S.header end
    local h = CreateFrame("Frame", "GaarBarsForeverFormsHeader", _G.UIParent, "SecureHandlerStateTemplate")
    h:SetAttribute("mode", "off")
    h:SetAttribute("page", 1)
    h:SetAttribute("novs", 0)
    h:SetAttribute("armed", 0)
    h:SetAttribute("window", WINDOW)
    h:SetAttribute("sync", SNIP.sync)
    h:SetAttribute("_onstate-page", SNIP.page)
    h:SetAttribute("_onstate-mode", SNIP.mode)
    S.header = h
    return h
end

function H.OverlayTooltip(o)
    local tt = _G.GameTooltip
    if not tt then return end
    if type(_G.GameTooltip_SetDefaultAnchor) == "function" then
        _G.GameTooltip_SetDefaultAnchor(tt, o)
    else
        tt:SetOwner(o, "ANCHOR_RIGHT")
    end
    local stance = Num(o:GetAttribute("stance"))
    local slot = Num(o:GetAttribute("curslot"))
    if stance and type(tt.SetShapeshift) == "function" then
        pcall(tt.SetShapeshift, tt, stance)
    elseif slot and slot > 0 and type(tt.SetAction) == "function" then
        pcall(tt.SetAction, tt, slot)
    end
    local mode = S.header and Str(S.header:GetAttribute("mode"))
    if mode == "un" then
        tt:AddLine("Leaves your form first (GaarBarsForever).", 0.6, 0.6, 0.6)
    elseif mode == "lock" then
        tt:AddLine("Bear lock: press twice to leave Bear Form.", 0.6, 0.6, 0.6)
    end
    tt:Show()
end

-- Drag the button's action off / drop onto it (out of combat, as Blizzard allows it).
function H.OverlayDrag(o)
    if InCombat() or o.stance then return end
    local slot = H.ButtonSlot(o.btn)
    if not slot or type(_G.PickupAction) ~= "function" then return end
    local locked = false
    local get = (type(_G.C_CVar) == "table" and _G.C_CVar.GetCVar) or _G.GetCVar
    if type(get) == "function" then
        local ok, v = pcall(get, "lockActionBars")
        locked = ok and v == "1"
    end
    if locked and type(_G.IsModifiedClick) == "function" then
        local ok, v = pcall(_G.IsModifiedClick, "PICKUPACTION")
        if ok and v and not Secret(v) then locked = false end
    end
    if not locked then pcall(_G.PickupAction, slot) end
end

function H.OverlayDrop(o)
    if InCombat() or o.stance then return end
    local slot = H.ButtonSlot(o.btn)
    if slot and type(_G.PlaceAction) == "function" then pcall(_G.PlaceAction, slot) end
end

function H.EnsureOverlay(btn)
    local o = S.ovByButton[btn]
    if o then return o end
    local j = #S.ovs + 1
    local name = "GaarBarsForeverFormOverlay" .. j
    o = CreateFrame("Button", name, btn, "SecureActionButtonTemplate")
    o:SetAllPoints(btn)
    -- One above a flyout overlay (button + 6), which never shows on the same slot anyway.
    o:SetFrameLevel((Num(CallOf(btn, "GetFrameLevel")) or 0) + 7)
    o:RegisterForClicks("AnyUp")
    o:RegisterForDrag("LeftButton")
    o:SetAttribute("useOnKeyDown", false)
    o:SetAttribute("ovid", j)
    o:SetAttribute("myname", name)
    o:SetAttribute("curslot", 0)
    o:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    o.btn = btn
    o:SetScript("OnEnter", function(self) H.Safe("tooltip", H.OverlayTooltip, self) end)
    o:SetScript("OnLeave", function() if _G.GameTooltip then _G.GameTooltip:Hide() end end)
    o:SetScript("OnDragStart", function(self) H.Safe("pickup", H.OverlayDrag, self) end)
    o:SetScript("OnReceiveDrag", function(self) H.Safe("place", H.OverlayDrop, self) end)
    o:SetScript("PostClick", function(self) H.Safe("postclick", H.AfterClick, self) end)
    _G.SecureHandlerSetFrameRef(o, "h", S.header)
    _G.SecureHandlerSetFrameRef(S.header, "ov" .. j, o)
    _G.SecureHandlerWrapScript(o, "OnClick", S.header, SNIP.pre)
    o:Hide()
    S.ovs[j] = o
    S.ovByButton[btn] = o
    return o
end

-- ---------------------------------------------------------------------------
-- Build
-- ---------------------------------------------------------------------------

-- The main bar's page by our conditions (string), and whether ActionButton1 agrees.
function H.CheckPaging()
    local parse = _G.SecureCmdOptionParse
    if type(parse) ~= "function" then
        S.pagingOk, S.pagingNote = false, "no SecureCmdOptionParse"
        return "1"
    end
    local ok, page = pcall(parse, S.cond)
    if not ok and S.cond ~= PAGE_COND_SHORT then
        S.cond = PAGE_COND_SHORT
        ok, page = pcall(parse, S.cond)
    end
    page = ok and Str(page) or nil
    local p = page and tonumber(page)
    if not p then
        S.pagingOk, S.pagingNote = false, "conditions not understood"
        return "1"
    end
    local b1 = _G.ActionButton1
    local actual = type(b1) == "table" and H.ButtonSlot(b1) or nil
    if p == 0 or not actual then
        S.pagingOk, S.pagingNote = true, "ok (not checkable now)"
    elseif actual == p * 12 - 11 then
        S.pagingOk, S.pagingNote = true, "ok (page " .. p .. ")"
    else
        S.pagingOk = false
        S.pagingNote = "differs (page " .. p .. " gives slot " .. (p * 12 - 11) .. ", ActionButton1 shows "
            .. actual .. "; the main bar keeps its out-of-combat slot)"
    end
    return page
end

function H.Driver(state, cond)
    local h = S.header
    if S.driverOn[state] == cond then return end
    if S.driverOn[state] and type(_G.UnregisterStateDriver) == "function" then
        pcall(_G.UnregisterStateDriver, h, state)
    end
    S.driverOn[state] = false
    if cond and type(_G.RegisterStateDriver) == "function" then
        S.driverOn[state] = pcall(_G.RegisterStateDriver, h, state, cond) and cond or false
    end
end

function H.Probe()
    if S.rtime ~= nil or not S.header then return end
    local ok = pcall(H.Exec, S.header, SNIP.probe)
    S.rtime = ok and S.header:GetAttribute("rtime") == true or false
    if not ok then S.header:SetAttribute("rtime", false) end
end

function H.ClearAttrs(h)
    for k in pairs(S.attrs) do h:SetAttribute(k, nil) end
    S.attrs = {}
end

function H.SetAttr(h, k, v)
    h:SetAttribute(k, v)
    S.attrs[k] = true
end

function H.Teardown()
    S.un, S.lock, S.why = {}, {}, {}
    if not S.header then return end
    if InCombat() then S.pending = true return end
    local h = S.header
    H.Driver("page", nil)
    H.Driver("mode", nil)
    S.modeCond = nil
    H.ClearAttrs(h)
    h:SetAttribute("mode", "off")
    h:SetAttribute("armed", 0)
    H.Exec(h, [[ self:RunAttribute("sync") ]])
    for _, o in ipairs(S.ovs) do
        o:SetAttribute("mainid", nil)
        o:SetAttribute("fixedslot", nil)
        o:SetAttribute("stance", nil)
        o.feat, o.stance = nil, nil
        if type(_G.ClearOverrideBindings) == "function" then _G.ClearOverrideBindings(o) end
    end
    H.Unsay()
    S.built = false
end

-- Fill the caster-form cache: every slot usable now (only called in caster form).
function H.LearnCaster()
    local ok = H.CasterOK()
    for slot = 1, MAX_SLOT do
        if H.HasAction(slot) then
            local a = H.SlotInfo(slot)
            if a.key and a.usable == true then ok[a.key] = true end
        end
    end
end

function H.Build()
    if not FM.IsDruid() then return H.Teardown() end
    local unOn, lockOn = H.On(F_UNSHIFT), H.On(F_LOCK)
    if not unOn and not lockOn then return H.Teardown() end
    H.ReadForms()
    lockOn = lockOn and S.bear ~= nil
    if S.cur == 0 then H.LearnCaster() end

    local casterOK, bearSeen = H.CasterOK(), H.BearSeen()
    local un, lock, why = {}, {}, {}
    local feralKnown
    for slot = 1, MAX_SLOT do
        if H.HasAction(slot) then
            local a = H.SlotInfo(slot)
            a.moonkin = S.moonkin
            a.feralForm = S.feralForm
            if a.feralForm and a.name == "Faerie Fire" and feralKnown == nil then feralKnown = H.FeralKnown() end
            a.feralKnown = feralKnown
            a.casterOK = a.key and casterOK[a.key] or nil
            if lockOn then
                if a.kind == "spell" and a.formSpell then
                    lock[slot] = "form"
                else
                    -- In bear now: the live rule (and remember it); else the static rule + memory.
                    local inBear = S.cur > 0 and S.cur == S.bear
                    a.bearSeen = a.key and bearSeen[a.key] or nil
                    local hold = P.BearHold(a, inBear)
                    if hold then
                        lock[slot] = "cast"
                        if inBear and a.key then bearSeen[a.key] = true end
                    end
                end
            end
            if unOn and S.cur > 0 then
                local yes, reason = P.ShouldUnshift(a)
                local mt = yes and P.MacroText(a) or P.FeralMacro(a)
                if mt then un[slot] = mt end
                why[slot] = (a.name or a.kind) .. ": " .. reason
            end
        end
    end
    S.un, S.lock, S.why = un, lock, why
    -- Nothing to do and nothing built: the bars stay exactly Blizzard's.
    if not S.header and next(un) == nil and next(lock) == nil and not lockOn then return end

    local h = H.EnsureHeader()
    local page = H.CheckPaging()
    H.ClearAttrs(h)
    for slot, mt in pairs(un) do H.SetAttr(h, "u" .. slot, mt) end
    for slot in pairs(lock) do H.SetAttr(h, "l" .. slot, true) end

    -- Which buttons need an overlay, and how each finds its slot.
    local need = {}
    for _, bar in ipairs(BARS) do
        for i = 1, 12 do
            local btn = _G[bar[1] .. i]
            if type(btn) == "table" then
                local cur = H.ButtonSlot(btn)
                local cfg = { cmd = H.Command(btn, bar[2], i) }
                if bar.main and S.pagingOk then
                    for p = 1, 11 do
                        local s = (p - 1) * 12 + i
                        if un[s] then cfg.un = true end
                        if lock[s] then cfg.lock = true end
                    end
                    cfg.main = i
                elseif cur then
                    cfg.un, cfg.lock, cfg.fixed = un[cur] and true, lock[cur] and true, cur
                end
                if cfg.un or cfg.lock then need[btn] = cfg end
            end
        end
    end
    if lockOn then
        for _, f in ipairs(S.forms) do
            local btn = _G["StanceButton" .. f.index]
            if type(btn) == "table" and f.spellID then
                need[btn] = { stance = f.index, lock = true, cmd = H.Command(btn, "SHAPESHIFTBUTTON", f.index) }
                if f.kind == "bear" then
                    H.SetAttr(h, "st" .. f.index .. "t", "macro")
                    H.SetAttr(h, "st" .. f.index .. "v", "/cancelform")
                else
                    H.SetAttr(h, "st" .. f.index .. "t", "spell")
                    H.SetAttr(h, "st" .. f.index .. "v", f.spellID)
                end
            end
        end
    end

    for btn, cfg in pairs(need) do
        local o = H.EnsureOverlay(btn)
        o:SetAttribute("mainid", cfg.main)
        o:SetAttribute("fixedslot", cfg.fixed)
        o:SetAttribute("stance", cfg.stance)
        o.stance = cfg.stance
        o.feat = (cfg.un and cfg.lock) and "both" or (cfg.un and "unshift" or "lock")
        H.SetKeys(o, cfg.cmd)
    end
    for btn, o in pairs(S.ovByButton) do
        if not need[btn] then
            o:SetAttribute("mainid", nil)
            o:SetAttribute("fixedslot", nil)
            o:SetAttribute("stance", nil)
            o.feat, o.stance = nil, nil
        end
    end

    h:SetAttribute("novs", #S.ovs)
    h:SetAttribute("page", page)
    S.modeCond = P.ModeDriver(S.bear, unOn, lockOn)
    local okM, mode = H.Call(_G.SecureCmdOptionParse, S.modeCond)
    h:SetAttribute("mode", okM and Str(mode) or "off")
    H.Driver("page", S.cond)
    H.Driver("mode", S.modeCond)
    H.Probe()
    H.Exec(h, [[ self:RunAttribute("sync") ]])
    S.built = true
end

-- Rebuild (out of combat; in combat it waits for the fight to end).
function FM.Refresh()
    S.dirty = false
    if not S.loaded then return end
    if InCombat() then
        S.pending = true
        return
    end
    S.pending = false
    H.Safe("build", H.Build)
end

function FM.Apply() H.MarkDirty() end

-- ---------------------------------------------------------------------------
-- Status and /gbars formdebug
-- ---------------------------------------------------------------------------

function H.Names(feat)
    local out, shown = {}, {}
    for _, o in ipairs(S.ovs) do
        if o.feat and (feat == nil or o.feat == feat or o.feat == "both") then
            out[#out + 1] = (o.btn and CallOf(o.btn, "GetName")) or o:GetName()
        end
        if o:IsShown() then shown[#shown + 1] = o end
    end
    return out, shown
end

function H.Count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

function FM.StatusLine()
    local D = " \194\183 "
    if not FM.IsDruid() then return "forms: druids only (nothing built)" end
    local un, lk = H.Names("unshift"), H.Names("lock")
    return string.format("forms: leave form %s (%d buttons)" .. D .. "bear lock %s (%d buttons)" .. D
        .. "mode %s%s" .. D .. "last error: %s",
        H.On(F_UNSHIFT) and "on" or "off", #un, H.On(F_LOCK) and "on" or "off", #lk,
        S.header and tostring(S.header:GetAttribute("mode")) or "not built",
        S.pending and D .. "waits for combat to end" or "", S.err or "none")
end

function FM.Debug()
    local p = H.Print
    local okC, _, class = H.Call(_G.UnitClass, "player")
    if not S.built and FM.IsDruid() and not InCombat() then FM.Refresh() end
    H.ReadForms()
    local fl = {}
    for _, f in ipairs(S.forms) do
        fl[#fl + 1] = f.index .. " " .. tostring(f.name or "?") .. " (" .. tostring(f.spellID or "?") .. ", " .. f.kind .. ")"
    end
    p("formdebug: class " .. tostring(okC and Str(class) or "?") .. ", druid " .. (FM.IsDruid() and "yes" or "no")
        .. ", form now " .. S.cur .. (S.moonkin and " (Moonkin)" or "") .. ", bear index " .. tostring(S.bear or "none"))
    p("forms: " .. (#fl > 0 and table.concat(fl, "; ") or "none"))
    p("leave form (out of combat): " .. (H.On(F_UNSHIFT) and "on" or "off") .. ", bear lock (in combat): "
        .. (H.On(F_LOCK) and "on" or "off") .. ", in combat: " .. (InCombat() and "yes" or "no")
        .. (S.pending and " (rebuild waits for combat to end)" or ""))
    local h = S.header
    if not h then
        p("not built (not a druid, both off, or nothing on the bars needs it)")
        return
    end
    local armed = Num(h:GetAttribute("armed")) or 0
    local armedName = "none"
    if armed > 0 and S.ovs[armed] then armedName = (S.ovs[armed].btn and CallOf(S.ovs[armed].btn, "GetName")) or tostring(armed) end
    p("mode " .. tostring(h:GetAttribute("mode")) .. ", page " .. tostring(h:GetAttribute("page")) .. ", armed: " .. armedName)
    p("mode driver: " .. tostring(S.modeCond) .. "  (registered: " .. (S.driverOn.mode and "yes" or "no")
        .. ", page driver: " .. (S.driverOn.page and "yes" or "no") .. ", paging " .. S.pagingNote .. ")")
    p("restricted timer (GetTime in secure snippets): " .. (S.rtime == nil and "not probed" or (S.rtime and
        "yes - second press within " .. WINDOW .. " s" or "no - the very next press of the same button goes through")))
    local un, lk = H.Names("unshift"), H.Names("lock")
    p(string.format("unshift: %d slots, %d overlays: %s", H.Count(S.un), #un, #un > 0 and table.concat(un, ", ") or "-"))
    local nf, nc = 0, 0
    for _, k in pairs(S.lock) do if k == "form" then nf = nf + 1 else nc = nc + 1 end end
    p(string.format("bear lock: %d slots (%d form spells, %d that leave bear: caster spells, items, mounts), %d overlays: %s",
        H.Count(S.lock), nf, nc, #lk, #lk > 0 and table.concat(lk, ", ") or "-"))
    local _, shown = H.Names(nil)
    local sh = {}
    for _, o in ipairs(shown) do
        local nm = (o.btn and CallOf(o.btn, "GetName")) or o:GetName()
        local keys = (o.keys and #o.keys > 0) and table.concat(o.keys, "/") or "no key"
        sh[#sh + 1] = nm .. " [" .. tostring(o:GetAttribute("type")) .. ", " .. keys .. "]"
    end
    p("shown now (keybind overrides): " .. (#sh > 0 and table.concat(sh, "; ") or "none"))
    local wl, n = {}, 0
    for slot = 1, MAX_SLOT do
        if S.why[slot] and n < 12 then
            n = n + 1
            wl[#wl + 1] = slot .. " " .. S.why[slot]
        end
    end
    if n > 0 then p("unshift decisions (first 12): " .. table.concat(wl, "; ")) end
    p("last error: " .. (S.err or "none"))
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

S.clock = CreateFrame("Frame")
S.clock:Hide()
S.clock:SetScript("OnUpdate", function(self, elapsed)
    S.elapsed = S.elapsed + (Num(elapsed) or 0)
    if S.elapsed < DELAY then return end
    S.elapsed = 0
    self:Hide()
    if S.dirty and not InCombat() then FM.Refresh() end
end)

function H.MarkDirty()
    if InCombat() then
        S.pending = true
        return
    end
    S.dirty = true
    S.elapsed = 0
    S.clock:Show()
end
FM.MarkDirty = H.MarkDirty

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
-- Not every client knows every event; registering an unknown one raises an error.
for _, e in ipairs({ "UPDATE_SHAPESHIFT_FORM", "UPDATE_SHAPESHIFT_FORMS", "ACTIONBAR_SLOT_CHANGED",
    "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR", "SPELLS_CHANGED", "LEARNED_SPELL_IN_TAB",
    "UPDATE_BINDINGS", "BAG_UPDATE_DELAYED", "UPDATE_MULTI_ACTIONBAR" }) do
    pcall(events.RegisterEvent, events, e)
end
events:SetScript("OnEvent", function(_, event, arg1)
    local ok, err = pcall(function()
        if event == "ADDON_LOADED" then
            if arg1 == (ADDON_NAME or "GaarBarsForever") then S.loaded = true end
        elseif not S.loaded then
            return
        elseif event == "PLAYER_REGEN_ENABLED" then
            H.Unsay()
            if S.pending or S.dirty then H.MarkDirty() end
        elseif event == "BAG_UPDATE_DELAYED" then
            if next(S.un) ~= nil then H.MarkDirty() end
        else
            H.MarkDirty()
        end
    end)
    if not ok then H.Err(event, err) end
end)
