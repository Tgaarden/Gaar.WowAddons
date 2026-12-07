-- LuaJIT stub test: GaarBarsForever Forms.lua (1.7.0) - leave form automatically out of combat and
-- the bear form lock in combat. Pure logic (which actions get the /cancelform macro text, the mode
-- driver string, the form kind), then the secure part in the stub client of
-- bars_flyout_helper.lua (restricted handles without :Click(), wraps whose preBody may cancel,
-- SetAttribute on a protected frame from addon code in combat raises): the overlays per mode,
-- their key bindings, the arming state machine with and without a restricted clock, nothing
-- built for other classes, and the features switched off.
-- Run: luajit tools/test/bars_forms_test.lua   (from the repo root)

local function Client(class)
    local T = dofile("tools/test/bars_flyout_helper.lua")({ charDB = { flyoutsV1Done = true, flyouts2 = {} } })
    local G = T.G
    T.class = class or "DRUID"
    T.form = 0
    T.drivers = {}
    T.db.formUnshift, T.db.formBearLock = true, true
    T.NS.Bars.On = function(k) return T.on and T.db[k] ~= false end
    T.NS.Bars.SpellRank = function(id) return id == 701 and 2 or nil end
    G.UnitClass = function() return "Druid", T.class end
    T.formList = { 5487, 1066, 768, 783 }
    G.GetNumShapeshiftForms = function() return T.class == "DRUID" and #T.formList or 0 end
    G.GetShapeshiftFormInfo = function(i) return 100 + i, T.form == i, true, T.formList[i] end
    G.GetShapeshiftForm = function() return T.form end
    G.RegisterStateDriver = function(f, state, cond) T.drivers[state] = cond end
    G.UnregisterStateDriver = function(f, state) T.drivers[state] = nil end
    G.SecureCmdOptionParse = function(cond)
        local c = cond:match("^%[(%a+)%] 1; 0$")
        if c then
            if T.noCond then return nil end
            local v = c == "outdoors" and not T.indoors or c == "swimming" and T.swimming or false
            return v and "1" or "0"
        end
        if cond:find("off") then
            if cond:find("lock") and T.combat and T.form == tonumber(cond:match("form:(%d+)")) then return "lock" end
            if T.combat then return "off" end
            if cond:find("%[form%] un") and T.form > 0 then return "un" end
            return "off"
        end
        return T.page
    end
    G.C_MountJournal = { GetMountInfoByID = function(id) return "Horse", 23229 end }
    for i = 1, 10 do G["StanceButton" .. i] = T.newFrame("CheckButton", "StanceButton" .. i, G.UIParent) end
    local gbk = G.GetBindingKey
    G.GetBindingKey = function(cmd) if cmd == "SHAPESHIFTBUTTON1" then return "F5" end return gbk(cmd) end
    for id, n in pairs({ [5487] = "Bear Form", [1066] = "Aquatic Form", [768] = "Cat Form", [783] = "Travel Form",
        [5185] = "Healing Touch", [701] = "Rejuvenation", [1082] = "Claw", [6807] = "Maul", [99] = "Odd Spell",
        [23229] = "Swift Brown Steed" }) do T.spellNames[id] = n end
    -- Usable: Claw / Maul only in their forms; caster spells (and Odd Spell) not in a form.
    local casterOnly = { [5185] = true, [701] = true, [99] = true }
    G.IsUsableAction = function(s)
        local a = T.actions[s]
        if not a then return false, false end
        if a[1] == "spell" then
            if a[2] == 1082 then return T.form == 3, false end
            if a[2] == 6807 then return T.form == 1, false end
            if casterOnly[a[2]] then return T.form == 0, false end
        end
        return true, false
    end

    local fh = assert(io.open("addons/GaarBarsForever/Forms.lua")); local src = fh:read("*a"); fh:close()
    local chunk = assert(loadstring(src, "@Forms.lua")); setfenv(chunk, G)
    chunk("GaarBarsForever", T.NS)
    T.FM = T.NS.Forms

    function T.Fire(e, ...)
        for _, f in ipairs(T.frames) do
            if f.scripts.OnEvent and f.events and f.events[e] then f.scripts.OnEvent(f, e, ...) end
        end
    end
    function T.FHeader() return T.frames.GaarBarsForeverFormsHeader end
    function T.FOverlay(btn)
        for _, f in ipairs(T.frames) do
            if f.name and f.name:match("^GaarBarsForeverFormOverlay") and f.parent == btn then return f end
        end
    end
    function T.State(state, value)
        local h = T.FHeader()
        T.Run(h, h, ", stateid, newstate", h.attrs["_onstate-" .. state], state, value)
    end
    function T.SetPage(p)
        T.page = tostring(p)
        for i = 1, 12 do G["ActionButton" .. i].action = (p - 1) * 12 + i end
    end
    function T.Shift(form, page)
        T.form = form
        T.SetPage(page)
        T.Fire("UPDATE_SHAPESHIFT_FORM")
        T.Tick()
        if not T.combat and T.FHeader() then T.State("mode", G.SecureCmdOptionParse(T.drivers.mode or "off")) end
    end
    return T
end

-- Pure logic ---------------------------------------------------------------------------------
local T = Client()
local check, P = T.check, T.FM.Pure

check(P.ModeDriver(1, true, true) == "[combat,form:1] lock; [combat] off; [form] un; off", "driver: both")
check(P.ModeDriver(1, false, true) == "[combat,form:1] lock; [combat] off; off", "driver: lock only")
check(P.ModeDriver(nil, true, true) == "[combat] off; [form] un; off", "driver: no bear form, no lock part")
check(P.ModeDriver(3, true, false) == "[combat] off; [form] un; off", "driver: unshift only")

check(P.MacroText({ kind = "spell", name = "Healing Touch" }) == "/cancelform\n/cast Healing Touch", "macro: spell")
check(P.MacroText({ kind = "spell", name = "Rejuvenation", rank = 2 }) == "/cancelform\n/cast Rejuvenation(Rank 2)", "macro: rank")
check(P.MacroText({ kind = "item", id = 1234 }) == "/cancelform\n/use item:1234", "macro: item")
check(P.MacroText({ kind = "mount", name = "Swift Brown Steed" }) == "/cancelform\n/cast Swift Brown Steed", "macro: mount")
check(P.MacroText({ kind = "macro" }) == nil, "macro: a macro gets nothing")

local function SU(a) return (P.ShouldUnshift(a)) end
check(SU({ kind = "spell", name = "Healing Touch", usable = true }) == true, "HT in bear (name list) even if reported usable")
check(SU({ kind = "spell", name = "Healing Touch", moonkin = true, usable = true }) == true, "HT blocked in Moonkin")
check(SU({ kind = "spell", name = "Wrath", moonkin = true, usable = true }) == false, "Wrath allowed in Moonkin")
check(SU({ kind = "spell", name = "Wrath", usable = true }) == true, "Wrath blocked in Bear")
check(SU({ kind = "spell", name = "Claw", usable = false }) == false, "Claw (never caster-usable) left alone")
check(SU({ kind = "spell", name = "Odd", usable = false, casterOK = true }) == true, "unusable now, caster-usable -> unshift")
check(SU({ kind = "spell", name = "Odd", usable = false, noMana = true, casterOK = true }) == false, "no mana -> no")
check(SU({ kind = "spell", name = "Odd", secret = true, casterOK = true }) == false, "secret -> no")
check(SU({ kind = "spell", name = "Maul", usable = true, casterOK = true }) == false, "usable in form -> no")
check(SU({ kind = "spell", name = "Cat Form", formSpell = true }) == false, "form spell -> no")
check(SU({ kind = "mount", name = "Horse" }) == true, "mount -> yes")
check(SU({ kind = "item", id = 5, mount = true, count = 1 }) == true, "mount item -> yes")
check(SU({ kind = "item", id = 5, count = 0, usable = false, casterOK = true }) == false, "item you have none of -> no")
check(SU({ kind = "item", id = 5, count = 3, usable = true }) == false, "potion usable in form -> no")
check(SU({ kind = "macro" }) == false, "macro -> no")
local BH = function(a, live) return (P.BearHold(a, live)) end
check(BH({ kind = "spell", name = "Healing Touch" }, false) == true, "bear hold (static): HT")
check(BH({ kind = "spell", name = "Maul" }, false) == false, "bear hold (static): Maul no")
check(BH({ kind = "spell", name = "Odd", bearSeen = true }, false) == true, "bear hold (static): seen leaving bear")
check(BH({ kind = "mount", name = "Horse" }, false) == true, "bear hold: mount")
check(BH({ kind = "item", id = 1, count = 3 }, false) == false, "bear hold (static): potion no")
check(BH({ kind = "spell", name = "Bear Form", formSpell = true }, false) == false, "bear hold: form spell is the other half")
check(BH({ kind = "spell", name = "Odd", usable = false, casterOK = true }, true) == true, "bear hold (live): unusable in bear, caster-usable")
check(BH({ kind = "spell", name = "Maul", usable = true, casterOK = true }, true) == false, "bear hold (live): usable in bear no")
check(BH({ kind = "spell", name = "Wrath", moonkin = true, usable = true }, true) == true, "bear hold ignores the moonkin list")
check(P.FormKind(9634, nil) == "bear" and P.FormKind(nil, "Bear Form") == "bear" and P.FormKind(24858) == "moonkin"
    and P.FormKind(768, "Cat Form") == "other", "form kinds")
check(P.SlotFor(9, 1, nil) == 97 and P.SlotFor(1, nil, 61) == 61 and P.SlotFor(0, 3, nil) == nil, "slot for page")

-- The secure part -----------------------------------------------------------------------------
local G = T.G
-- Bars: page 1: 1 HT, 2 Rejuvenation r2, 3 Cat Form. Bear page 9 (97-108): 97 HT, 98 Cat Form,
-- 99 Bear Form, 100 Maul. Bottom-left bar (61-): Travel Form, potion, a macro, Claw, a mount,
-- Odd Spell.
local mFoo = T.AddMacro("Foo", "/say hi", true)
T.actions = { [1] = { "spell", 5185 }, [2] = { "spell", 701 }, [3] = { "spell", 768 },
    [97] = { "spell", 5185 }, [98] = { "spell", 768 }, [99] = { "spell", 5487 }, [100] = { "spell", 6807 },
    [61] = { "spell", 783 }, [62] = { "item", 1234 }, [63] = { "macro", mFoo }, [64] = { "spell", 1082 },
    [65] = { "summonmount", 7 }, [66] = { "spell", 99 } }
T.SetPage(1)
T.Fire("ADDON_LOADED", "GaarBarsForever")
T.Fire("PLAYER_ENTERING_WORLD")
T.Tick()

local h = T.FHeader()
check(h ~= nil, "druid: header built (bear lock needs it)")
local cache = G.GaarBarsForeverCharDB.formCasterOK or {}
check(cache["spell:5185"] and cache["spell:99"] and cache["item:1234"] and not cache["spell:1082"]
    and not cache["spell:6807"], "caster cache: caster-usable actions only")
check(T.drivers.mode == "[combat,form:1] lock; [combat] off; [form] un; off", "mode driver registered: " .. tostring(T.drivers.mode))
check(T.drivers.page and T.drivers.page:find("%[bonusbar:3%]9"), "page driver registered")
check(h.attrs.mode == "off", "caster, out of combat: mode off")
check(h.attrs.l99 and h.attrs.l98 and h.attrs.l3 and h.attrs.l61, "lock slots: form spells")
check(h.attrs.l97 and h.attrs.l1 and h.attrs.l2 and h.attrs.l65, "lock slots (caster): caster-only spells by name, mounts")
check(not h.attrs.l100 and not h.attrs.l64 and not h.attrs.l62 and not h.attrs.l63, "lock slots: not Maul, Claw, potion, macro")
check(not h.attrs.l66, "lock slots (caster): Odd Spell not yet seen leaving bear")
check(h.attrs.u97 == nil, "caster: no unshift slots")
check(h.attrs.rtime == false, "probe: no clock in the restricted stub")
local ab1, ab2, ab3 = T.FOverlay(G.ActionButton1), T.FOverlay(G.ActionButton2), T.FOverlay(G.ActionButton3)
local mb1 = T.FOverlay(G.MultiBarBottomLeftButton1)
local st1, st3 = T.FOverlay(G.StanceButton1), T.FOverlay(G.StanceButton3)
check(ab2 and ab3 and mb1 and st1 and st3, "overlays on buttons that may show a form spell, and the stance bar")
check(ab2.template == "SecureActionButtonTemplate" and ab2.wrap and ab2.wrap.header == h, "overlay: secure, wrapped by the header")
check(ab2.attrs.useOnKeyDown == false, "overlay: release only")
local anyShown = false
for _, f in ipairs(T.frames) do
    if f.name and f.name:match("^GaarBarsForeverFormOverlay") and f.shown then anyShown = true end
end
check(not anyShown, "caster out of combat: every overlay hidden")

-- Bear out of combat: leave form automatically.
T.Shift(1, 9)
check(h.attrs.mode == "un", "bear, out of combat: mode un")
check(h.attrs.u97 == "/cancelform\n/cast Healing Touch", "u97 = HT macro text")
check(h.attrs.u2 == "/cancelform\n/cast Rejuvenation(Rank 2)", "u2 keeps the rank")
check(h.attrs.u66 == "/cancelform\n/cast Odd Spell", "unusable in bear, caster-usable: unshift")
check(h.attrs.u65 == "/cancelform [outdoors,noswimming]\n/cast [outdoors,noswimming] Swift Brown Steed",
    "mount: unshift, only outdoors and not swimming")
check(h.attrs.u62 == nil, "potion usable in bear: left alone")
check(h.attrs.u64 == nil, "Claw: left alone")
check(h.attrs.u100 == nil, "Maul: left alone")
check(h.attrs.u63 == nil, "macro: left alone")
check(h.attrs.u98 == nil and h.attrs.u99 == nil, "form spells: left alone")
ab1 = T.FOverlay(G.ActionButton1)
check(ab1 and ab1.shown and ab1.attrs.type == "macro" and ab1.attrs.macrotext == h.attrs.u97, "ActionButton1 (slot 97) shows the HT macro")
check(ab1.bindings["1"] and ab1.bindings["1"][1] == ab1.name and ab1.bindings["1"][2] == "LeftButton", "its key 1 bound to the overlay")
check(T.Click(ab1, "LeftButton") == "cast macro=nil" and ab1.attrs.macrotext:find("cancelform"), "click runs the macro (un mode never holds back)")
check(h.attrs.l66 and G.GaarBarsForeverCharDB.formBearSeen["spell:99"], "in bear: Odd Spell seen leaving bear, locked and remembered")
check(h.attrs.l97 and not h.attrs.l100 and not h.attrs.l62, "in bear (live): HT locked, Maul and potion not")
check(T.Key(ab1, "1") == "cast macro=nil", "key 1 runs the macro")
check(not ab3.shown and not st1.shown, "un mode: form buttons untouched")
local mb6 = T.FOverlay(G.MultiBarBottomLeftButton6)
check(mb6 and mb6.shown and mb6.attrs.macrotext == h.attrs.u66, "bottom-left button 6 (slot 66) shows its macro")

-- In combat (still bear): lock mode, unshift inert.
T.combat = true
T.Fire("PLAYER_REGEN_DISABLED")
T.State("mode", "lock")
check(ab1.shown and ab1.attrs.type == "action" and ab1.attrs.action == 97 and ab1.attrs.macrotext == nil,
    "lock: HT (slot 97) overlaid as type action")
check(ab1.bindings["1"] and ab1.bindings["1"][2] == "LeftButton", "lock: HT's key bound to the overlay")
local ab4 = T.FOverlay(G.ActionButton4)
check(not (ab4 and ab4.shown), "lock: Maul (slot 100) not overlaid")
local mb2 = T.FOverlay(G.MultiBarBottomLeftButton2)
check(not (mb2 and mb2.shown), "lock: potion not overlaid")
check(mb6.shown and mb6.attrs.action == 66, "lock: Odd Spell (multibar, seen leaving bear) overlaid")
check(T.Click(ab1, "LeftButton") == "cancelled" and h.attrs.armed == ab1.attrs.ovid, "combat bear: HT first press held back")
ab1.scripts.PostClick(ab1)
local m1
for _, f in ipairs(T.frames) do if f.text and f.text.text == "Press again to leave Bear Form" then m1 = f end end
check(m1 and m1.shown, "HT held: the Press again text shows")
check(T.Click(ab1, "LeftButton") == "cast action=97" and h.attrs.armed == 0, "HT second press: through (the client casts and leaves bear)")
check(T.Key(ab1, "1") == "cancelled" and T.Key(ab1, "1") == "cast action=97", "HT by key: press twice")
check(ab3.shown and ab3.attrs.type == "action" and ab3.attrs.action == 99, "ActionButton3: Bear Form (slot 99), type action")
check(ab3.bindings["3"] and ab3.bindings["3"][2] == "LeftButton", "ActionButton3's key bound to the overlay")
check(ab2.shown and ab2.attrs.action == 98, "ActionButton2: Cat Form (slot 98)")
check(mb1.shown and mb1.attrs.action == 61 and mb1.bindings.F1, "bottom-left 1: Travel Form, key F1")
check(st1.shown and st1.attrs.type == "macro" and st1.attrs.macrotext == "/cancelform", "stance 1 (bear): /cancelform")
check(st1.bindings.F5, "stance 1's key bound")
check(st3.shown and st3.attrs.type == "spell" and st3.attrs.spell == 768, "stance 3 (cat): spell 768")

local id3, id2 = ab3.attrs.ovid, ab2.attrs.ovid
check(T.Click(ab3, "LeftButton") == "cancelled" and h.attrs.armed == id3, "first press: held back, armed")
ab3.scripts.PostClick(ab3)
local msg
for _, f in ipairs(T.frames) do if f.text and f.text.text == "Press again to leave Bear Form" then msg = f end end
check(msg and msg.shown, "the Press again text shows")
check(T.Click(ab3, "LeftButton") == "cast action=99" and h.attrs.armed == 0, "second press: through, disarmed")
ab3.scripts.PostClick(ab3)
check(not msg.shown, "the text goes when it goes through")
check(T.Click(ab3, "LeftButton") == "cancelled", "arm ab3")
check(T.Click(ab2, "LeftButton") == "cancelled" and h.attrs.armed == id2, "another overlay: held back, arms that one")
check(T.Click(ab3, "LeftButton") == "cancelled" and h.attrs.armed == id3, "back to ab3: held back again")
check(T.Click(ab3, "LeftButton") == "cast action=99", "then through")
check(T.Key(ab3, "3") == "cancelled" and T.Key(ab3, "3") == "cast action=99", "keys: press twice")
check(T.Click(st1, "LeftButton") == "cancelled" and T.Click(st1, "LeftButton") == "cast macro=nil", "stance bear: press twice")
check(T.Click(st3, "LeftButton") == "cancelled" and T.Click(st3, "LeftButton") == "cast spell=768", "stance cat: press twice")
check(T.Click(ab3, "LeftButton") == "cancelled", "arm before a mode change")
T.State("mode", "off")
check(h.attrs.armed == 0 and not ab3.shown and not st1.shown, "mode change: disarmed, all hidden")
T.State("mode", "lock")

-- With a restricted clock: within 1.5 s through, later held back again.
T.now = 10
T.Run(h, h, "...", "GetTime = ...", function() return T.now end)
h.attrs.rtime = true
check(T.Click(ab3, "LeftButton") == "cancelled" and h.attrs.armedat == 10, "clock: armed at 10")
T.now = 11.2
check(T.Click(ab3, "LeftButton") == "cast action=99", "clock: 1.2 s later goes through")
T.now = 20
check(T.Click(ab3, "LeftButton") == "cancelled", "clock: arm at 20")
T.now = 22
check(T.Click(ab3, "LeftButton") == "cancelled" and h.attrs.armedat == 22, "clock: 2 s later held back, re-armed")
T.now = 22.5
check(T.Click(ab3, "LeftButton") == "cast action=99", "clock: then through")
h.attrs.rtime = false

-- Events in combat: nothing is set (a SetAttribute here would raise), the rebuild waits.
local okEv = pcall(function()
    T.Fire("ACTIONBAR_SLOT_CHANGED", 5)
    T.Fire("UPDATE_SHAPESHIFT_FORM")
    T.Tick()
end)
check(okEv and not T.failed, "events in combat raise nothing")
check(T.FM.StatusLine():find("waits for combat to end"), "status: waits for combat")

-- Cat in combat: lock off, unshift off: everything hidden.
T.form = 3
T.SetPage(7)
T.State("page", "7")
T.State("mode", "off")
local shown = 0
for _, f in ipairs(T.frames) do
    if f.name and f.name:match("^GaarBarsForeverFormOverlay") and f.shown then shown = shown + 1 end
end
check(shown == 0 and not ab1.shown and next(ab1.bindings) == nil, "cat in combat: inert (HT not held, unbound)")

-- Combat ends (in caster): rebuild.
T.form = 0
T.SetPage(1)
T.combat = false
T.Fire("PLAYER_REGEN_ENABLED")
T.Tick()
T.State("page", "1")
T.State("mode", "off")
check(not T.FM.StatusLine():find("waits"), "rebuilt after combat")
check(h.attrs.l66, "back in caster: Odd Spell still locked from memory")

-- Switches: unshift off -> no "un" part; both off -> torn down.
T.db.formUnshift = false
T.FM.Apply()
T.Tick()
check(T.drivers.mode == "[combat,form:1] lock; [combat] off; off", "unshift off: driver without un")
T.Shift(1, 9)
check(h.attrs.mode == "off" and h.attrs.u97 == nil, "unshift off: bear out of combat does nothing")
T.db.formBearLock = false
T.FM.Apply()
T.Tick()
check(T.drivers.mode == nil and T.drivers.page == nil, "both off: drivers gone")
check(h.attrs.mode == "off" and h.attrs.l99 == nil, "both off: header cleared")
shown = 0
for _, f in ipairs(T.frames) do
    if f.name and f.name:match("^GaarBarsForeverFormOverlay") and f.shown then shown = shown + 1 end
end
check(shown == 0, "both off: every overlay hidden")

-- Faerie Fire (1.7.3): one spell on this client, castable in and out of form: never casterOnly.
check(SU({ kind = "spell", name = "Faerie Fire" }) == false, "FF: no unshift")
check(SU({ kind = "spell", name = "Faerie Fire", moonkin = true }) == false, "FF in moonkin: no unshift")
check(BH({ kind = "spell", name = "Faerie Fire" }, false) == false, "bear hold: FF never held")

local function FFClient(form)
    local F = Client()
    F.spellNames[770] = "Faerie Fire"
    F.actions = { [1] = { "spell", 770 }, [97] = { "spell", 770 }, [73] = { "spell", 770 } }
    F.SetPage(1)
    F.Fire("ADDON_LOADED", "GaarBarsForever")
    F.Fire("PLAYER_ENTERING_WORLD")
    F.Tick()
    if form > 0 then F.Shift(form, form == 1 and 9 or 7) end
    return F
end
for _, c in ipairs({ { 1, "bear" }, { 3, "cat" }, { 0, "caster" } }) do
    local F = FFClient(c[1])
    local at = F.FHeader().attrs
    check(at.u1 == nil and at.u97 == nil and at.u73 == nil, c[2] .. ": FF gets no overlay")
    check(at.l97 == nil and at.l1 == nil and at.l73 == nil, c[2] .. ": FF not held by the bear lock")
end

-- Stay in form (1.7.4): blocked for another reason than the form -> the press does nothing. -------
-- Runs macro text as the client would under the given conditions: the lines whose [conditions] all
-- hold (a "no" prefix negates), as "/cmd arg".
local function RunMacro(text, cond)
    local ran = {}
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        local cmd, rest = line:match("^(/%S+)%s*(.*)$")
        if cmd then
            local ok, arg = true, rest
            local cs, a2 = rest:match("^%[([^%]]*)%]%s*(.*)$")
            if cs then
                arg = a2
                for c in cs:gmatch("[^,]+") do
                    local want = true
                    if c:sub(1, 2) == "no" then want, c = false, c:sub(3) end
                    if (cond[c] and true or false) ~= want then ok = false end
                end
            end
            if ok then ran[#ran + 1] = arg ~= "" and (cmd .. " " .. arg) or cmd end
        end
    end
    return table.concat(ran, " | ")
end
check(RunMacro("/cast [outdoors] Travel Form", { outdoors = true }) == "/cast Travel Form", "RunMacro: condition holds")
check(RunMacro("/cast [outdoors] Travel Form", { indoors = true }) == "", "RunMacro: condition fails")

-- Pure: P.Unshift.
local function UN(a) return (P.Unshift(a)) end
local function UR(a) return select(2, P.Unshift(a)) end
local travel = { kind = "spell", formSpell = true, id = 783, name = "Travel Form" }
check(UN(travel) == "/cast [outdoors] Travel Form", "unshift: Travel Form gets [outdoors], no /cancelform")
check(UR({ kind = "spell", formSpell = true, id = 783, name = "Travel Form", indoors = true })
    == "blocked: not usable here (indoors)", "unshift: Travel indoors reason")
check(UN({ kind = "spell", formSpell = true, id = 783, name = "Travel Form", currentForm = true }) == nil,
    "unshift: the form you are in is left alone")
check(UN({ kind = "spell", formSpell = true, name = "Aquatic Form" }) == "/cast [swimming] Aquatic Form", "unshift: Aquatic by name")
check(UR({ kind = "spell", formSpell = true, name = "Aquatic Form", swimming = false })
    == "blocked: not usable here (not swimming)", "unshift: Aquatic not swimming reason")
check(UN({ kind = "spell", formSpell = true, id = 33943, name = "Flight Form" }) == "/cast [outdoors] Flight Form", "unshift: Flight Form outdoors")
check(UN({ kind = "spell", formSpell = true, id = 5487, name = "Bear Form" }) == nil, "unshift: Bear Form form to form as before")
check(UN({ kind = "spell", name = "Healing Touch", usable = false }) == "/cancelform\n/cast Healing Touch", "unshift: static list")
check(UN({ kind = "spell", name = "Healing Touch", cooldown = true }) == "", "unshift: static list on cooldown -> no-op")
check(UN({ kind = "spell", name = "Healing Touch", range = false }) == "", "unshift: static list out of range -> no-op")
check(UN({ kind = "spell", name = "Healing Touch", range = true, indoors = true }) == "/cancelform\n/cast Healing Touch",
    "unshift: static list in range indoors")
check(UN({ kind = "spell", name = "Odd", usable = false, casterOK = true }) == "/cancelform\n/cast Odd", "fallback: form-blocked")
check(UN({ kind = "spell", name = "Odd", usable = false, noMana = true, casterOK = true }) == nil, "fallback: no mana -> no unshift")
check(UN({ kind = "spell", name = "Odd", usable = false, casterOK = true, cooldown = true }) == "", "fallback: cooldown -> no-op")
check(UR({ kind = "spell", name = "Odd", usable = false, casterOK = true, cooldown = true }) == "blocked: on cooldown", "fallback: cooldown reason")
check(UN({ kind = "spell", name = "Odd", usable = false, casterOK = true, range = false }) == "", "fallback: out of range -> no-op")
check(UR({ kind = "spell", name = "Odd", usable = false, casterOK = true, indoors = true })
    == "blocked: not usable here (indoors)", "fallback: indoors, never caster-usable indoors -> blocked")
check(UN({ kind = "spell", name = "Odd", usable = false, casterOK = true, indoors = true, casterIndoors = true })
    == "/cancelform\n/cast Odd", "fallback: indoors, caster-usable indoors -> unshift")
check(UN({ kind = "spell", name = "Odd", usable = false }) == nil, "fallback: never caster-usable -> nothing")
check(UR({ kind = "mount", name = "Horse", indoors = true }) == "blocked: not usable here (indoors)", "mount indoors reason")
check(UN({ kind = "item", id = 9, mount = true, count = 1 }) == "/cancelform [outdoors,noswimming]\n/use [outdoors,noswimming] item:9",
    "mount item: conditional")
check(BH({ kind = "spell", name = "Odd", usable = false, casterOK = true, cooldown = true, range = false, indoors = true }, true) == true,
    "bear lock (live) unchanged: ignores cooldown / range / indoors")

-- The client: bottom-left bar 61 Travel, 62 Aquatic, 63 Bear Form, 64 HT, 65 Odd Spell (fallback),
-- 66 mount, 67 Rejuvenation, 68 Cat Form. Forms: 1 bear, 2 aquatic, 3 cat, 4 travel.
local function Stay(o)
    local F = Client()
    local FG = F.G
    F.indoors, F.swimming, F.cd, F.range, F.now = o.loginIndoors or false, false, {}, {}, 101
    FG.IsIndoors = function() return F.indoors end
    FG.IsSwimming = function() return F.swimming end
    FG.GetActionCooldown = function(s) if F.cd[s] then return 100, F.cd[s], 1 end return 0, 0, 1 end
    FG.GetTime = function() return F.now end
    FG.IsActionInRange = function(s) return F.range[s] end
    local usable = FG.IsUsableAction
    FG.IsUsableAction = function(s)
        if s == 65 and F.noMana and F.form > 0 then return false, true end
        return usable(s)
    end
    F.actions = { [61] = { "spell", 783 }, [62] = { "spell", 1066 }, [63] = { "spell", 5487 }, [64] = { "spell", 5185 },
        [65] = { "spell", 99 }, [66] = { "summonmount", 7 }, [67] = { "spell", 701 }, [68] = { "spell", 768 } }
    F.SetPage(1)
    F.Fire("ADDON_LOADED", "GaarBarsForever")
    F.Fire("PLAYER_ENTERING_WORLD")
    F.Tick()
    F.indoors = o.indoors or false
    F.swimming = o.swimming or false
    for s, v in pairs(o.cd or {}) do F.cd[s] = v end
    for s, v in pairs(o.range or {}) do F.range[s] = v end
    F.noMana = o.noMana
    F.Shift(o.form or 3, 7)
    F.h = F.FHeader()
    F.mb = function(i) return F.FOverlay(FG["MultiBarBottomLeftButton" .. i]) end
    F.st = function(i) return F.FOverlay(FG["StanceButton" .. i]) end
    F.debug = function()
        F.printed = {}
        F.FM.Debug()
        return table.concat(F.printed, "\n")
    end
    return F
end

-- Cat indoors + Travel Form: no /cancelform, no cast; the overlay is there (keys too).
local C = Stay({ indoors = true })
local at = C.h.attrs
check(at.mode == "un", "cat indoors: mode un")
check(at.u61 == "/cast [outdoors] Travel Form" and not at.u61:find("cancelform"), "cat indoors: Travel = /cast [outdoors], no /cancelform")
check(RunMacro(at.u61, { indoors = true }) == "", "cat indoors + Travel: nothing runs (no cancelform, no cast)")
local tmb = C.mb(1)
check(tmb and tmb.shown and tmb.attrs.type == "macro" and tmb.attrs.macrotext == at.u61, "cat indoors: Travel button overlaid")
check(tmb.bindings.F1, "cat indoors: Travel's key bound to the overlay")
check(C.st(4) and C.st(4).shown and C.st(4).attrs.macrotext == "/cast [outdoors] Travel Form", "cat indoors: stance bar Travel overlaid too")
check(C.st(2).shown and C.st(2).attrs.macrotext == "/cast [swimming] Aquatic Form", "stance bar Aquatic: [swimming]")
check(not C.st(3).shown and not C.st(1).shown, "stance bar: Cat (current) and Bear untouched")
check(at.u68 == nil and at.u63 == nil, "cat: Cat Form (current) and Bear Form left alone")
check(RunMacro(at.u62, { indoors = true }) == "", "not swimming + Aquatic: nothing runs")
check(at.u64 == "/cancelform\n/cast Healing Touch", "cat indoors: HT (static list) still unshifts")
check(at.u65 == "", "cat indoors: Odd Spell never caster-usable indoors -> no-op")
check(RunMacro(at.u66, { indoors = true }) == "", "cat indoors: mount does nothing")
local dbg = C.debug()
check(dbg:find("Travel Form: blocked: not usable here (indoors)", 1, true), "formdebug: Travel blocked indoors")
check(dbg:find("stance 4 Travel Form: blocked: not usable here (indoors)", 1, true), "formdebug: stance bar reason")
check(dbg:find("Aquatic Form: blocked: not usable here (not swimming)", 1, true), "formdebug: Aquatic reason")
check(dbg:find("where: indoors yes, swimming no", 1, true), "formdebug: where")

-- Cat outdoors + Travel Form: form to form as before.
C = Stay({})
at = C.h.attrs
check(RunMacro(at.u61, { outdoors = true }) == "/cast Travel Form", "cat outdoors + Travel: shifts (no cancelform)")
check(C.debug():find("Travel Form: form spell, only [outdoors]", 1, true), "formdebug: Travel outdoors")
check(at.u65 == "/cancelform\n/cast Odd Spell", "fallback genuinely form-blocked: unshifts")
check(at.u64 == "/cancelform\n/cast Healing Touch", "static list: unshifts")
check(RunMacro(at.u66, { outdoors = true }) == "/cancelform | /cast Swift Brown Steed", "outdoors: mount leaves the form and mounts")
-- Swimming + Aquatic.
C = Stay({ swimming = true })
check(RunMacro(C.h.attrs.u62, { swimming = true, outdoors = true }) == "/cast Aquatic Form", "swimming + Aquatic: shifts")
check(RunMacro(C.h.attrs.u66, { swimming = true, outdoors = true }) == "", "swimming: mount does nothing")

-- Fallback blocked for another reason: no unshift.
C = Stay({ noMana = true })
check(C.h.attrs.u65 == nil, "fallback, not enough mana: no unshift (no overlay)")
C = Stay({ cd = { [65] = 30 } })
check(C.h.attrs.u65 == "" and C.mb(5).shown and C.mb(5).attrs.macrotext == "", "fallback on cooldown: no-op overlay")
check(C.debug():find("Odd Spell: blocked: on cooldown", 1, true), "formdebug: on cooldown")
C.cd[65], C.now = nil, 131
C.Tick() C.Tick()
check(C.h.attrs.u65 == "/cancelform\n/cast Odd Spell", "cooldown ends: the poll rebuilds, unshift again")
C = Stay({ range = { [65] = 0, [67] = false } })
check(C.h.attrs.u65 == "" and C.h.attrs.u67 == "", "out of range (0 / false): no-op (fallback and static list)")
check(C.debug():find("Odd Spell: blocked: out of range", 1, true), "formdebug: out of range")
C.range[65] = 1
C.Tick() C.Tick()
check(C.h.attrs.u65 == "/cancelform\n/cast Odd Spell", "back in range: the poll rebuilds, unshift again")
C = Stay({ cd = { [64] = 600 } })
check(C.h.attrs.u64 == "", "static list on cooldown: no-op")
C = Stay({ cd = { [65] = 1.5 } })
check(C.h.attrs.u65 == "/cancelform\n/cast Odd Spell", "the global cooldown is not 'on cooldown'")
C = Stay({ indoors = true, loginIndoors = true })
check(C.h.attrs.u65 == "/cancelform\n/cast Odd Spell", "fallback indoors, seen caster-usable indoors: unshifts")

-- Events re-decide (out of combat): going indoors.
C = Stay({})
check(C.debug():find("Travel Form: form spell, only [outdoors]", 1, true), "outdoors first")
C.indoors = true
C.Fire("ZONE_CHANGED_INDOORS")
C.Tick()
check(C.debug():find("Travel Form: blocked: not usable here (indoors)", 1, true), "ZONE_CHANGED_INDOORS: re-decided")
C.cd[65] = 30
C.Fire("ACTIONBAR_UPDATE_COOLDOWN")
C.Tick()
check(C.h.attrs.u65 == "", "ACTIONBAR_UPDATE_COOLDOWN: re-decided")

-- A client without [outdoors] / [swimming]: decided now instead of a macro condition.
check(UN({ kind = "spell", formSpell = true, id = 783, name = "Travel Form", indoors = true, noCond = { outdoors = true } }) == "",
    "no [outdoors]: Travel indoors -> no-op")
check(UN({ kind = "spell", formSpell = true, id = 783, name = "Travel Form", indoors = false, noCond = { outdoors = true } }) == nil,
    "no [outdoors]: Travel outdoors -> the Blizzard button (form to form)")
check(UN({ kind = "mount", name = "Horse", indoors = false, noCond = { outdoors = true } }) == "/cancelform\n/cast Horse",
    "no [outdoors]: mount outdoors -> plain unshift")
check(UN({ kind = "mount", name = "Horse", indoors = true, noCond = { outdoors = true } }) == "", "no [outdoors]: mount indoors -> no-op")
local NC = Client()
NC.noCond = true
NC.indoors = true
NC.G.IsIndoors = function() return NC.indoors end
NC.actions = { [61] = { "spell", 783 } }
NC.SetPage(1)
NC.Fire("ADDON_LOADED", "GaarBarsForever")
NC.Fire("PLAYER_ENTERING_WORLD")
NC.Tick()
NC.Shift(3, 7)
check(NC.FHeader().attrs.u61 == "", "client without [outdoors], cat indoors: Travel -> no-op")
NC.indoors = false
NC.Fire("ZONE_CHANGED_INDOORS")
NC.Tick()
check(NC.FHeader().attrs.u61 == nil, "client without [outdoors], cat outdoors: Travel -> Blizzard button")

-- Combat is unchanged: cat in combat inert, bear in combat the lock as before.
C = Stay({ indoors = true })
C.combat = true
C.Fire("PLAYER_REGEN_DISABLED")
C.State("mode", "off")
local shownN = 0
for _, f in ipairs(C.frames) do
    if f.name and f.name:match("^GaarBarsForeverFormOverlay") and f.shown then shownN = shownN + 1 end
end
check(shownN == 0, "cat in combat: every overlay hidden (Travel too), as before")
local okL = pcall(function() C.Fire("ACTIONBAR_UPDATE_USABLE") C.Fire("ZONE_CHANGED_INDOORS") C.Tick() end)
check(okL and not C.failed, "events in combat raise nothing")
C = Stay({ indoors = true, form = 1 })
C.combat = true
C.State("mode", "lock")
check(C.mb(1).shown and C.mb(1).attrs.type == "action" and C.mb(1).attrs.action == 61, "bear combat: Travel (bar) held by the lock as before")
check(C.st(4).shown and C.st(4).attrs.type == "spell" and C.st(4).attrs.spell == 783, "bear combat: stance Travel = spell as before")
check(C.Click(C.st(4), "LeftButton") == "cancelled" and C.Click(C.st(4), "LeftButton") == "cast spell=783", "bear combat: press twice as before")
check(C.mb(4).shown and C.mb(4).attrs.type == "action", "bear combat: HT held by the lock as before")

-- Not a druid: nothing at all.
local W = Client("WARRIOR")
W.actions = { [1] = { "spell", 5185 } }
W.Fire("ADDON_LOADED", "GaarBarsForever")
W.Fire("PLAYER_ENTERING_WORLD")
W.Tick()
check(W.FHeader() == nil, "warrior: no header, no overlays")
check(W.FM.StatusLine():find("druids only"), "warrior: status says druids only")

T.done()
