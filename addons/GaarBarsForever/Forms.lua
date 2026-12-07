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
      never usable in caster form either. Indoors (since 1.7.4) it must also have been seen usable
      in caster form indoors (GaarBarsForeverCharDB.formCasterIndoors), so an outdoors-only action
      is not taken for a form-blocked one.
    * An item you have none of, a value the client hides (secret): left alone.
    * Blocked for another reason than the form (since 1.7.4): a caster-only or fallback action that
      is on cooldown (GetActionCooldown, longer than the global cooldown) or out of range
      (IsActionInRange false), or a fallback action indoors that was never seen usable in caster
      form indoors, gets a no-op overlay (empty macro text): the press does nothing and you stay
      in the form, with no message. This client leaves the form by itself for a caster spell, so
      leaving the button alone would not be enough. A light poll (every WATCH seconds, out of
      combat, only these few slots) rebuilds when the range answer changes or a cooldown ends.
    * Stay in form (since 1.7.4): a form that can only be used outdoors (Travel Form, Flight Form,
      Swift Flight Form) or only while swimming (Aquatic Form), on an action bar or the stance
      bar, gets "/cast [outdoors] Travel Form" / "/cast [swimming] Aquatic Form" (no
      /cancelform): form to form as before where it can be used, nothing at all where it cannot.
      This client drops the current form when another form is cast where it cannot be used (Cat
      Form indoors + Travel Form = caster form and an error), the addon never caused that. The
      form you are in is left alone (pressing it leaves the form, as always). A mount gets
      "/cancelform [outdoors,noswimming]" + "/cast [outdoors,noswimming] <mount>" the same way.
      H.CondWorks checks (out of combat) that the client knows [outdoors] / [swimming]; without
      them it is decided at build time instead: blocked = the no-op, otherwise no overlay.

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
local WATCH = 0.25     -- the range / cooldown poll, seconds
local GCD = 1.5        -- a cooldown up to this long is the global cooldown, not "on cooldown"
local R_FALLBACK = "unusable in this form, usable in caster form"
local COND_MOUNT = "[outdoors,noswimming]"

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
    outdoors = { [783] = true, [33943] = true, [40120] = true },
    swimming = { [1066] = true },
}
local NAMES = {
    bear = { ["Bear Form"] = true, ["Dire Bear Form"] = true },
    moonkin = { ["Moonkin Form"] = true },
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
        ["Teleport: Moonglade"] = true,
    },
    -- Forms that can only be used outdoors / only while swimming (the macro condition they get).
    outdoors = { ["Travel Form"] = true, ["Flight Form"] = true, ["Swift Flight Form"] = true },
    swimming = { ["Aquatic Form"] = true },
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
            elseif mode == "un" and stance then
                local mt = self:GetAttribute("su" .. stance)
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
    sun = {}, whyStance = {}, -- stance bar index -> "un" macro text / reason
    watchRange = {}, watchCd = nil, watchElapsed = 0, -- the range / cooldown poll (see H.Watch)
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
-- cond (optional, e.g. "[outdoors,noswimming]") goes on both lines: where it fails, nothing runs.
function P.MacroText(a, cond)
    local c = cond and (cond .. " ") or ""
    local line
    if a.kind == "spell" and a.name then
        line = "/cast " .. c .. a.name .. (a.rank and ("(Rank " .. a.rank .. ")") or "")
    elseif a.kind == "item" and a.id then
        line = "/use " .. c .. "item:" .. a.id
    elseif a.kind == "mount" and a.name then
        line = "/cast " .. c .. a.name
    end
    return line and ("/cancelform" .. (cond and (" " .. cond) or "") .. "\n" .. line) or nil
end

-- Does this action need the form left first? (Only asked while in a form, out of combat.)
-- a = { kind, name, formSpell, moonkin, secret, usable, noMana, casterOK, count }
function P.ShouldUnshift(a)
    if a.kind ~= "spell" and a.kind ~= "item" and a.kind ~= "mount" then return false, "not a spell, item or mount" end
    if a.formSpell then return false, "form spell" end
    if a.kind == "item" and a.count ~= nil and a.count <= 0 then return false, "none in your bags" end
    if a.kind == "mount" or a.mount then return true, "mount" end
    if a.kind == "spell" and a.name then
        local list = a.moonkin and NAMES.moonkinBlocked or NAMES.casterOnly
        if list[a.name] then return true, a.moonkin and "not allowed in Moonkin Form" or "caster-only spell" end
    end
    if a.secret then return false, "usability hidden by the client" end
    if a.usable == false and a.noMana then return false, "not enough mana, rage or energy" end
    if a.usable == false and a.casterOK then return true, R_FALLBACK end
    if a.usable == false then return false, "unusable, never seen usable in caster form" end
    return false, "usable in this form"
end

-- The macro condition a form needs ("outdoors", "swimming"), or nil when it works anywhere.
function P.FormNeeds(id, name)
    for _, need in ipairs({ "outdoors", "swimming" }) do
        if (id and IDS[need][id]) or (name and NAMES[need][name]) then return need end
    end
    return nil
end

-- Blocked for another reason than the form? (Asked only for an action that would leave the form.)
-- a.cooldown = on cooldown (longer than the GCD), a.range = false out of range / true / nil (no
-- range or no target), a.indoors, a.casterIndoors = seen usable in caster form indoors.
function P.Blocked(a, fallback)
    if a.cooldown then return "on cooldown" end
    if a.range == false then return "out of range" end
    if fallback and a.indoors and not a.casterIndoors then return "not usable here (indoors)" end
    return nil
end

-- What the overlay does in "un" mode (in a form, out of combat): macro text, "" (a no-op: the press
-- does nothing, you stay in the form) or nil (no overlay: the Blizzard button as always); the
-- reason (/gbars formdebug); and whether the answer hangs on range / cooldown (polled, H.Watch).
-- a: as ShouldUnshift, plus id, currentForm, indoors, swimming, cooldown, range, casterIndoors,
-- noCond = { outdoors = true, swimming = true } for macro conditions the client does not know (then
-- the answer is decided now instead: "" where blocked, else as without this addon).
function P.Unshift(a)
    local noCond = a.noCond or {}
    if a.kind == "spell" and a.formSpell then
        if a.currentForm then return nil, "form spell (the form you are in)" end
        local need = P.FormNeeds(a.id, a.name)
        if not need or not a.name then return nil, "form spell (form to form as always)" end
        local mt = "/cast [" .. need .. "] " .. a.name
        local blocked = (need == "outdoors" and a.indoors) and "indoors"
            or (need == "swimming" and a.swimming == false) and "not swimming" or nil
        if noCond[need] then mt = blocked and "" or nil end
        if blocked then return mt, "blocked: not usable here (" .. blocked .. ")" end
        if not mt then return nil, "form spell (no [" .. need .. "] macro condition on this client)" end
        return mt, "form spell, only [" .. need .. "]"
    end
    local yes, why = P.ShouldUnshift(a)
    if not yes then return nil, why end
    if a.kind == "mount" or a.mount then
        local blocked = a.indoors and "indoors" or a.swimming and "swimming" or nil
        local mt = P.MacroText(a, COND_MOUNT)
        if noCond.outdoors or noCond.swimming then mt = blocked and "" or P.MacroText(a) end
        if blocked then return mt, "blocked: not usable here (" .. blocked .. ")" end
        return mt, why .. ((noCond.outdoors or noCond.swimming) and "" or (", only " .. COND_MOUNT))
    end
    local block = P.Blocked(a, why == R_FALLBACK)
    if block then return "", "blocked: " .. block, true end
    return P.MacroText(a), why, true
end

-- Bear lock: would this action take you out of bear (this engine cancels the form itself for a
-- caster spell, an item that needs caster form, a mount)? In bear (live): the unshift rule on the
-- real usability. Out of bear (the lock is set up for later): the same rule without usability -
-- mounts, the caster-only names - plus what was seen leaving bear before (a.bearSeen).
-- Form spells are the lock's other half and are not asked here.
function P.BearHold(a, live)
    if a.formSpell then return false, "form spell" end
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

-- action key -> true once seen usable in caster form while indoors.
function H.CasterIndoors()
    local d = H.CharDB()
    if type(d.formCasterIndoors) ~= "table" then d.formCasterIndoors = {} end
    return d.formCasterIndoors
end

-- Where you are: indoors (IsIndoors, else not IsOutdoors), swimming (IsSwimming); nil = unknown.
function H.Where()
    local w = {}
    local okI, i = H.Call(_G.IsIndoors)
    if okI and not Secret(i) then
        w.indoors = i and true or false
    else
        local okO, o = H.Call(_G.IsOutdoors)
        if okO and not Secret(o) then w.indoors = not o end
    end
    local okS, sw = H.Call(_G.IsSwimming)
    if okS and not Secret(sw) then w.swimming = sw and true or false end
    return w
end

-- Does the client know a macro condition? "[<cond>] 1; 0" must give "1" or "0", and agree with
-- what the API says (expect) when it answers.
function H.CondWorks(cond, expect)
    local ok, r = H.Call(_G.SecureCmdOptionParse, "[" .. cond .. "] 1; 0")
    r = ok and Str(r) or nil
    if r ~= "1" and r ~= "0" then return false end
    if expect ~= nil and (r == "1") ~= expect then return false end
    return true
end

-- IsActionInRange as a number: 1 in range, 0 out of range, -1 no answer (no range, no target).
function H.Range(slot)
    local ok, r = H.Call(_G.IsActionInRange, slot)
    if not ok or r == nil or Secret(r) then return -1 end
    return (r == false or r == 0) and 0 or 1
end

-- On cooldown (longer than the global cooldown)? Returns the time it ends, or nil.
function H.Cooldown(slot)
    local ok, start, dur = H.Call(_G.GetActionCooldown, slot)
    if not ok then return nil end
    start, dur = Num(start), Num(dur)
    if start and dur and start > 0 and dur > GCD then return start + dur end
    return nil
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
    local mt = o:GetAttribute("macrotext") -- our own attribute; "" is the no-op
    mt = type(mt) == "string" and mt or nil
    if mode == "un" and mt == "" then
        tt:AddLine("Not usable here: does nothing, you stay in your form (GaarBarsForever).", 0.6, 0.6, 0.6)
    elseif mode == "un" and mt and not mt:find("^/cancelform") then
        tt:AddLine("Only where it can be used; elsewhere you stay in your form (GaarBarsForever).", 0.6, 0.6, 0.6)
    elseif mode == "un" then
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
    S.un, S.lock, S.why, S.sun, S.whyStance = {}, {}, {}, {}, {}
    S.watchRange, S.watchCd = {}, nil
    if S.watcher then S.watcher:Hide() end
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
    local inside = H.Where().indoors and H.CasterIndoors() or nil
    for slot = 1, MAX_SLOT do
        if H.HasAction(slot) then
            local a = H.SlotInfo(slot)
            if a.key and a.usable == true then
                ok[a.key] = true
                if inside then inside[a.key] = true end
            end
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

    local casterOK, bearSeen, casterIn = H.CasterOK(), H.BearSeen(), H.CasterIndoors()
    local where = H.Where()
    local outdoors = nil
    if where.indoors ~= nil then outdoors = not where.indoors end
    local noCond = {}
    if unOn and S.cur > 0 then
        if not H.CondWorks("outdoors", outdoors) then noCond.outdoors = true end
        if not H.CondWorks("swimming", where.swimming) then noCond.swimming = true end
    end
    S.noCond = noCond
    if next(noCond) == nil then noCond = nil end
    local curForm = S.forms[S.cur]
    local un, lock, why, sun, whyStance = {}, {}, {}, {}, {}
    local watchRange, watchCd = {}, nil
    for slot = 1, MAX_SLOT do
        if H.HasAction(slot) then
            local a = H.SlotInfo(slot)
            a.moonkin = S.moonkin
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
                a.indoors, a.swimming, a.noCond = where.indoors, where.swimming, noCond
                a.casterIndoors = a.key and casterIn[a.key] or nil
                a.currentForm = curForm and a.kind == "spell" and ((a.id and a.id == curForm.spellID)
                    or (a.name and a.name == curForm.name)) or nil
                local cdEnd = H.Cooldown(slot)
                local r = H.Range(slot)
                a.cooldown = cdEnd and true or nil
                if r >= 0 then a.range = r == 1 end
                local mt, reason, live = P.Unshift(a)
                if mt then un[slot] = mt end
                why[slot] = (a.name or a.kind) .. ": " .. reason
                if live then
                    watchRange[slot] = r
                    if cdEnd and (not watchCd or cdEnd < watchCd) then watchCd = cdEnd end
                end
            end
        end
    end
    -- The stance bar's other forms (out of combat, in a form): the outdoors / swimming condition.
    if unOn and S.cur > 0 then
        for _, f in ipairs(S.forms) do
            if f.index ~= S.cur and f.spellID then
                local mt, reason = P.Unshift({ kind = "spell", formSpell = true, id = f.spellID, name = f.name,
                    indoors = where.indoors, swimming = where.swimming, noCond = noCond })
                if mt then sun[f.index] = mt end
                whyStance[f.index] = tostring(f.name or f.spellID) .. ": " .. reason
            end
        end
    end
    S.un, S.lock, S.why, S.sun, S.whyStance = un, lock, why, sun, whyStance
    S.watchRange, S.watchCd = watchRange, watchCd
    S.watcher:SetShown(next(watchRange) ~= nil or watchCd ~= nil)
    -- Nothing to do and nothing built: the bars stay exactly Blizzard's.
    if not S.header and next(un) == nil and next(lock) == nil and next(sun) == nil and not lockOn then return end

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
    for _, f in ipairs(S.forms) do
        local btn = _G["StanceButton" .. f.index]
        local su = sun[f.index]
        if type(btn) == "table" and f.spellID and (lockOn or su) then
            need[btn] = { stance = f.index, lock = lockOn or nil, un = su and true or nil,
                cmd = H.Command(btn, "SHAPESHIFTBUTTON", f.index) }
            if su then H.SetAttr(h, "su" .. f.index, su) end
            if lockOn then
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
    local w = H.Where()
    local function yn(v) return v == nil and "?" or (v and "yes" or "no") end
    p("where: indoors " .. yn(w.indoors) .. ", swimming " .. yn(w.swimming) .. ", range / cooldown poll: "
        .. H.Count(S.watchRange) .. " slots" .. (S.watchCd and ", a cooldown ends" or "")
        .. ", macro conditions [outdoors] " .. ((S.noCond or {}).outdoors and "no" or "yes")
        .. ", [swimming] " .. ((S.noCond or {}).swimming and "no" or "yes"))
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
    local bl = {}
    for slot = 1, MAX_SLOT do
        if S.why[slot] and #bl < 12 and S.why[slot]:find(": blocked: ", 1, true) then bl[#bl + 1] = slot .. " " .. S.why[slot] end
    end
    if #bl > 0 then p("blocked here, the press does nothing (first 12): " .. table.concat(bl, "; ")) end
    local sl = {}
    for i, r in pairs(S.whyStance) do sl[#sl + 1] = "stance " .. i .. " " .. r end
    table.sort(sl)
    if #sl > 0 then p("stance bar (leave form mode): " .. table.concat(sl, "; ")) end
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

-- Throttled: the first event starts the DELAY, later ones before the rebuild do not push it back.
function H.MarkDirty()
    if InCombat() then
        S.pending = true
        return
    end
    if not S.dirty then S.elapsed = 0 end
    S.dirty = true
    S.clock:Show()
end

-- The range / cooldown poll (out of combat, only the slots whose answer hangs on them): rebuild
-- when a range answer changes or a cooldown has ended.
function H.Watch()
    if S.watchCd then
        local ok, now = H.Call(_G.GetTime)
        now = ok and Num(now) or nil
        if now and now >= S.watchCd then return H.MarkDirty() end
    end
    for slot, r in pairs(S.watchRange) do
        if H.Range(slot) ~= r then return H.MarkDirty() end
    end
end

S.watcher = CreateFrame("Frame")
S.watcher:Hide()
S.watcher:SetScript("OnUpdate", function(self, elapsed)
    S.watchElapsed = S.watchElapsed + (Num(elapsed) or 0)
    if S.watchElapsed < WATCH then return end
    S.watchElapsed = 0
    if InCombat() or S.dirty or not S.loaded then return end
    H.Safe("watch", H.Watch)
end)
FM.MarkDirty = H.MarkDirty

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
-- Not every client knows every event; registering an unknown one raises an error.
for _, e in ipairs({ "UPDATE_SHAPESHIFT_FORM", "UPDATE_SHAPESHIFT_FORMS", "ACTIONBAR_SLOT_CHANGED",
    "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR", "SPELLS_CHANGED", "LEARNED_SPELL_IN_TAB",
    "UPDATE_BINDINGS", "BAG_UPDATE_DELAYED", "UPDATE_MULTI_ACTIONBAR",
    "ZONE_CHANGED_INDOORS", "ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA" }) do
    pcall(events.RegisterEvent, events, e)
end
-- Frequent ones: they only matter in leave form mode (in a form, out of combat).
local LIVE = { SPELL_UPDATE_USABLE = true, ACTIONBAR_UPDATE_USABLE = true, ACTIONBAR_UPDATE_COOLDOWN = true,
    SPELL_UPDATE_COOLDOWN = true, PLAYER_TARGET_CHANGED = true, MIRROR_TIMER_START = true, MIRROR_TIMER_STOP = true }
for e in pairs(LIVE) do pcall(events.RegisterEvent, events, e) end
events:SetScript("OnEvent", function(_, event, arg1)
    local ok, err = pcall(function()
        if event == "ADDON_LOADED" then
            if arg1 == (ADDON_NAME or "GaarBarsForever") then S.loaded = true end
        elseif not S.loaded then
            return
        elseif event == "PLAYER_REGEN_ENABLED" then
            H.Unsay()
            -- In a form with leave form on: always re-decide (range, cooldowns, indoors moved on).
            if S.pending or S.dirty or (S.cur > 0 and H.On(F_UNSHIFT)) then H.MarkDirty() end
        elseif event == "BAG_UPDATE_DELAYED" then
            if next(S.un) ~= nil then H.MarkDirty() end
        elseif LIVE[event] then
            if S.cur > 0 and H.On(F_UNSHIFT) and not InCombat() then H.MarkDirty() end
        else
            H.MarkDirty()
        end
    end)
    if not ok then H.Err(event, err) end
end)
