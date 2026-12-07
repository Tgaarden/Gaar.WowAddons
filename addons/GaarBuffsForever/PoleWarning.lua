--[[
  GaarBuffsForever - fishing pole warning (since 1.12.0). A red row under the self-buff strip that
  shows only IN COMBAT while a fishing pole is your main-hand weapon ("Fishing pole  click: weapon"),
  and puts your real weapons back with one click, in combat.

  Visibility in combat. Lua may not Show / Hide a secure button in combat, so the row is its own
  SecureActionButton (parent UIParent, anchored to the strip's bottom left) and a secure state
  driver shows and hides it:

      RegisterStateDriver(button, "visibility", "[combat,equipped:<pole names>] show; hide")

  <pole names> is the localized weapon subclass name from GetItemSubClassInfo(2, 20) plus the
  English "Fishing Pole" / "Fishing Poles", joined with "/" (OR). The driver is registered, changed
  and removed only out of combat (RegisterStateDriver errors in combat); it runs by itself in combat.
  The anchor is to the strip frame, which keeps its place while hidden, so the row is visible even
  when the strip has no rows.

  The click. Out of combat the button is bound: type "macro", macrotext
      /equip <main hand weapon>
      /equipslot 17 <off hand weapon>        (only when an off hand is remembered)
  Right-click does nothing (type2 ""). With no weapon known the type is cleared and the row only
  warns ("equipped!").

  Weapon memory. GaarFishingForeverCharDB.swap (itemID + link of slots 16 / 17, what the pole swap
  took off) is used when it holds a weapon; otherwise Buffs remembers it itself, per character in
  GaarBuffsForeverCharDB.poleWeapons = { main, off } (names): on login, PLAYER_EQUIPMENT_CHANGED
  and PLAYER_REGEN_ENABLED, whenever the main hand is a real weapon and not a pole, out of combat.

  Combat rules. Attributes, click registration, size, anchor and the state driver change only out
  of combat (PLAYER_REGEN_ENABLED and a 0.5 s check catch up). In combat only the icon and text
  are painted and a sound is played (OnShow, non-secure). No Blizzard function is replaced and
  nothing is set on a Blizzard frame; no secret value is compared.

  /gbuff pole [on|off]; the setting poleWarning (default on) is also in the menu.

  Since 1.16.2 the option hideOnPole (default on, in the menu) hides the "Missing ..." box and the
  self-buff strip while a pole is the main-hand weapon (see HidingForPole below).
]]

local _G = _G
local _, ns = ...
ns = ns or {}

local BF = _G.GaarForever
local Secret, Num, Str, InCombat = BF.IsSecret, BF.Num, BF.Str, BF.InCombat

local FLAT = "Interface\\Buttons\\WHITE8x8"
local FALLBACK_ICON = "Interface\\Icons\\INV_Fishingpole_01"
local ROW_H, PAD, ICON_GAP = 18, 6, 6
local MAIN_SLOT, OFF_SLOT = 16, 17

local WEAPON_CLASS, POLE_SUBCLASS = 2, 20
do
    local enum = _G.Enum
    if type(enum) == "table" then
        if type(enum.ItemClass) == "table" and Num(enum.ItemClass.Weapon) then WEAPON_CLASS = enum.ItemClass.Weapon end
        if type(enum.ItemWeaponSubclass) == "table" and Num(enum.ItemWeaponSubclass.Fishingpole) then
            POLE_SUBCLASS = enum.ItemWeaponSubclass.Fishingpole
        end
    end
end

local btn, anchorTo
local driver                      -- the condition string the state driver is registered with
local pending = true              -- something to apply once out of combat
local anchored = false
local bindKey
local weapons = { main = nil, off = nil, source = nil }
local lastSound = 0

local function Print(msg) if ns.Print then ns.Print(msg) end end
local function Fail(where, err) if ns.Fail then ns.Fail("pole warning: " .. where, err) end end
local function On(key) return ns.On and ns.On(key) or false end

-- ---------------------------------------------------------------------------
-- Pure helpers (also used by the headless test)
-- ---------------------------------------------------------------------------

-- The localized names of the fishing pole weapon subclass, de-duplicated; characters the macro
-- parser treats specially ("/" "," ";" "]" "[") are dropped from a name.
local function PoleNames()
    local names, seen = {}, {}
    local function Add(n)
        n = Str(n)
        if not n then return end
        n = n:gsub("[%[%]/,;\n]", ""):gsub("^%s+", ""):gsub("%s+$", "")
        if n ~= "" and not seen[n:lower()] then
            seen[n:lower()] = true
            names[#names + 1] = n
        end
    end
    local c = _G.C_Item
    local f = (type(c) == "table" and type(c.GetItemSubClassInfo) == "function" and c.GetItemSubClassInfo)
        or (type(_G.GetItemSubClassInfo) == "function" and _G.GetItemSubClassInfo)
    if f then
        local ok, n = pcall(f, WEAPON_CLASS, POLE_SUBCLASS)
        if ok then Add(n) end
    end
    Add("Fishing Poles")
    Add("Fishing Pole")
    return names
end

local function Condition(names)
    return "[combat,equipped:" .. table.concat(names or PoleNames(), "/") .. "] show; hide"
end

local function BuildMacro(main, off)
    local t = {}
    if main then t[#t + 1] = "/equip " .. main end
    if off then t[#t + 1] = "/equipslot " .. OFF_SLOT .. " " .. off end
    if #t == 0 then return nil end
    return table.concat(t, "\n")
end

local function NameFromLink(link)
    link = Str(link)
    return link and Str(link:match("%[(.-)%]")) or nil
end

local function ItemNameByID(id)
    id = Num(id)
    if not id then return nil end
    local c = _G.C_Item
    local f = type(c) == "table" and c.GetItemNameByID
    if type(f) ~= "function" then return nil end
    local ok, n = pcall(f, id)
    return ok and Str(n) or nil
end

-- Which weapons to put back: Fishing's memory when it holds one, else Buffs' own. Returns main,
-- off, source ("Fishing" / "Buffs") or nil.
local function PickWeapons(fishingChar, ownChar)
    local swap = type(fishingChar) == "table" and fishingChar.swap
    if type(swap) == "table" and (swap.mainID or swap.offID) then
        local main = NameFromLink(swap.mainLink) or ItemNameByID(swap.mainID)
        local off = NameFromLink(swap.offLink) or ItemNameByID(swap.offID)
        if main or off then return main, off, "Fishing" end
    end
    local own = type(ownChar) == "table" and ownChar.poleWeapons
    if type(own) == "table" then
        local main, off = Str(own.main), Str(own.off)
        if main or off then return main, off, "Buffs" end
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- Equipment
-- ---------------------------------------------------------------------------

local function SlotLink(slot)
    local f = _G.GetInventoryItemLink
    if type(f) ~= "function" then return nil end
    local ok, link = pcall(f, "player", slot)
    return ok and Str(link) or nil
end

local function IsPole(link)
    local c = _G.C_Item
    local f = (type(c) == "table" and type(c.GetItemInfoInstant) == "function" and c.GetItemInfoInstant)
        or (type(_G.GetItemInfoInstant) == "function" and _G.GetItemInfoInstant)
    if not f or not link then return false end
    local ok, _, _, _, _, _, classID, subID = pcall(f, link)
    if not ok then return false end
    classID, subID = Num(classID), Num(subID)
    return classID == WEAPON_CLASS and subID == POLE_SUBCLASS
end

-- Out of combat: remember the main / off hand names while the main hand is a real weapon.
local function Remember()
    if InCombat() then return end
    local c = ns.CharDB and ns.CharDB()
    if type(c) ~= "table" then return end
    local mainLink = SlotLink(MAIN_SLOT)
    if not mainLink or IsPole(mainLink) then return end
    local main = NameFromLink(mainLink)
    if not main then return end
    c.poleWeapons = { main = main, off = NameFromLink(SlotLink(OFF_SLOT)) }
end

local function Wanted()
    return On("enabled") and On("poleWarning")
end

-- ---------------------------------------------------------------------------
-- Hide the "missing" displays while a pole is equipped (since 1.16.2). The group buff box
-- (GaarBuffsForever.lua) and the self-buff strip (SelfBuffs.lua) ask ns.HidingForPole(); the answer
-- is cached and re-read on login, PLAYER_EQUIPMENT_CHANGED and GET_ITEM_INFO_RECEIVED (item info
-- that had not loaded). Detected by item class / subclass on the main-hand item ID, not by name.
-- Both displays only change their frames out of combat, so the change shows right after combat.
-- ---------------------------------------------------------------------------
local poleEquipped = false
local poleUnknown = false         -- the main-hand item's class was not available yet

local function PoleInSlot()
    local idFn = _G.GetInventoryItemID
    if type(idFn) ~= "function" then return false, false end
    local ok, id = pcall(idFn, "player", MAIN_SLOT)
    id = ok and Num(id) or nil
    if not id then return false, false end
    local c = _G.C_Item
    local f = (type(c) == "table" and type(c.GetItemInfoInstant) == "function" and c.GetItemInfoInstant)
        or (type(_G.GetItemInfoInstant) == "function" and _G.GetItemInfoInstant)
    if not f then return false, false end
    local ok2, _, _, _, _, _, classID, subID = pcall(f, id)
    if not ok2 then return false, false end
    classID, subID = Num(classID), Num(subID)
    if not classID then return false, true end
    return classID == WEAPON_CLASS and subID == POLE_SUBCLASS, false
end

local function UpdatePoleState()
    local now, unknown = PoleInSlot()
    poleUnknown = unknown
    if now == poleEquipped then return end
    poleEquipped = now
    if ns.Refresh then ns.Refresh() end   -- the group box; the strip notices through its signature
end

function ns.HidingForPole()
    return poleEquipped and On("hideOnPole") and true or false
end

-- ---------------------------------------------------------------------------
-- The button
-- ---------------------------------------------------------------------------

local function Tooltip(self)
    local tip = _G.GameTooltip
    if not tip then return end
    tip:SetOwner(self, "ANCHOR_RIGHT")
    tip:AddLine("Fishing pole")
    if weapons.main or weapons.off then
        local names = {}
        if weapons.main then names[#names + 1] = weapons.main end
        if weapons.off then names[#names + 1] = weapons.off end
        tip:AddLine("Fishing pole equipped in combat. Click: equip " .. table.concat(names, " and ") .. ".", 1, 1, 1, true)
    else
        tip:AddLine("Fishing pole equipped in combat. No weapon remembered: equip your weapons out of combat once.", 1, 1, 1, true)
    end
    tip:Show()
end

-- Texts and icon: safe in combat (not secure).
local function Paint()
    if not btn then return end
    local has = weapons.main or weapons.off
    btn.text:SetText("Fishing pole  |cffff5555" .. (has and "click: weapon" or "equipped!") .. "|r")
    local f = _G.GetInventoryItemTexture
    local tex
    if type(f) == "function" then
        local ok, t = pcall(f, "player", MAIN_SLOT)
        if ok and not Secret(t) and (type(t) == "number" or (type(t) == "string" and t ~= "")) then tex = t end
    end
    btn.icon:SetTexture(tex or FALLBACK_ICON)
end

-- Out of combat: the macro, the click registration, the size.
local function Bind()
    local macro = BuildMacro(weapons.main, weapons.off)
    local keyDown = ns.UseKeyDown and ns.UseKeyDown() or false
    local key = tostring(macro) .. "\031" .. tostring(keyDown)
    if bindKey ~= key then
        bindKey = key
        btn:RegisterForClicks(keyDown and "AnyDown" or "AnyUp")
        btn:SetAttribute("type", nil)
        btn:SetAttribute("macrotext", nil)
        btn:SetAttribute("type2", "")   -- right-click does nothing
        if macro then
            btn:SetAttribute("macrotext", macro)
            btn:SetAttribute("type", "macro")
        end
    end
    local w = ns.StripWidth and ns.StripWidth({ ns.TextWidth and ns.TextWidth(btn.text) or 0 }) or 150
    if btn.wantW ~= w then
        btn.wantW = w
        btn:SetSize(w, ROW_H + 6)
    end
end

local function UpdateWeapons()
    local fc = _G.GaarFishingForeverCharDB
    local main, off, source = PickWeapons(fc, ns.CharDB and ns.CharDB())
    weapons.main, weapons.off, weapons.source = main, off, source
end

-- Out of combat: everything that is secure. In combat it only marks the work for later.
local function Reconcile()
    if not btn then return end
    if InCombat() then
        pending = true
        return
    end
    pending = false
    if not anchored and anchorTo then
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", anchorTo, "BOTTOMLEFT", 0, -2)
        anchored = true
    end
    UpdateWeapons()
    Paint()
    Bind()
    local reg, unreg = _G.RegisterStateDriver, _G.UnregisterStateDriver
    if Wanted() and anchored then
        local cond = Condition()
        if driver ~= cond and type(reg) == "function" then
            if driver and type(unreg) == "function" then pcall(unreg, btn, "visibility") end
            btn:Hide()
            local ok, err = pcall(reg, btn, "visibility", cond)
            if ok then driver = cond else Fail("state driver", err) end
        end
    elseif driver then
        if type(unreg) == "function" then pcall(unreg, btn, "visibility") end
        driver = nil
        btn:Hide()
    end
end

local function PlayWarning()
    local now = Num(BF.Call(_G.GetTime)) or 0
    if now - lastSound < 1 then return end
    lastSound = now
    local kit = _G.SOUNDKIT
    local id = type(kit) == "table" and (kit.ALARM_CLOCK_WARNING_3 or kit.RAID_WARNING) or nil
    if id and type(_G.PlaySound) == "function" then pcall(_G.PlaySound, id) end
end

local function Create(panel)
    if btn then return end
    anchorTo = panel
    btn = _G.CreateFrame("Button", nil, _G.UIParent, "SecureActionButtonTemplate")
    btn:SetSize(150, ROW_H + 6)
    btn:SetFrameStrata("MEDIUM")
    btn.bg = btn:CreateTexture(nil, "BACKGROUND")
    btn.bg:SetAllPoints(btn)
    if type(btn.bg.SetColorTexture) == "function" then btn.bg:SetColorTexture(0.25, 0.05, 0.05, 0.92) end
    btn.border = btn:CreateTexture(nil, "BORDER")
    btn.border:SetSize(ROW_H - 2, ROW_H - 2)
    btn.border:SetPoint("LEFT", PAD, 0)
    btn.border:SetTexture(FLAT)
    btn.border:SetVertexColor(1, 0.33, 0.33, 1)
    btn.icon = btn:CreateTexture(nil, "ARTWORK")
    btn.icon:SetSize(ROW_H - 4, ROW_H - 4)
    btn.icon:SetPoint("CENTER", btn.border, "CENTER")
    btn.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    btn.text:SetPoint("LEFT", btn.border, "RIGHT", ICON_GAP, 0)
    btn.text:SetJustifyH("LEFT")
    btn:SetHighlightTexture(FLAT, "ADD")
    local hl = btn:GetHighlightTexture()
    if hl then hl:SetVertexColor(1, 1, 1, 0.12) end
    btn:Hide()
    btn:HookScript("OnShow", function()
        local ok, err = pcall(function() Paint() PlayWarning() end)
        if not ok then Fail("show", err) end
    end)
    btn:HookScript("OnEnter", function(self) pcall(Tooltip, self) end)
    btn:HookScript("OnLeave", function() if _G.GameTooltip then _G.GameTooltip:Hide() end end)
    Remember()
    Reconcile()
end

-- ---------------------------------------------------------------------------
-- Settings, slash, help, status
-- ---------------------------------------------------------------------------

local function Slash(cmd, arg)
    if cmd ~= "pole" then return false end
    local v = ns.Toggle(arg or "", On("poleWarning"))
    if v == nil then
        Print("/gbuff pole [on|off]")
    else
        ns.Set("poleWarning", v, true)
        Print("fishing pole warning in combat: " .. (v and "on" or "off") .. "."
            .. (InCombat() and " The row changes after combat." or ""))
        pending = true
        Reconcile()
    end
    return true
end

local function Help()
    return { "/gbuff pole [on|off] - in combat with a fishing pole equipped, a red row warns you; click puts your weapons back" }
end

local function Status()
    local names = {}
    if weapons.main then names[#names + 1] = weapons.main end
    if weapons.off then names[#names + 1] = weapons.off end
    return {
        "fishing pole warning: " .. ns.OnOff(On("poleWarning")) .. "   weapons: "
            .. (#names > 0 and (table.concat(names, " + ") .. " (from " .. tostring(weapons.source) .. ")") or "no weapon remembered")
            .. "   driver: " .. (driver or "not registered")
            .. ((pending and InCombat()) and "   (changes after combat)" or ""),
    }
end

local function Bind_(db, charDb)
    if type(charDb) ~= "table" then return end
    local p = charDb.poleWeapons
    if type(p) == "table" and (Str(p.main) or Str(p.off)) then
        charDb.poleWeapons = { main = Str(p.main), off = Str(p.off) }
    else
        charDb.poleWeapons = nil
    end
end

ns.extras = ns.extras or {}
ns.extras[#ns.extras + 1] = {
    options = {
        { key = "poleWarning", short = "pole", label = "Fishing pole warning in combat (click re-equips your weapons)" },
        { key = "hideOnPole", short = "hidepole", label = "Hide expired buffs while a fishing pole is equipped" },
    },
    charKeys = { poleWeapons = true, selfBuffDismissed = true },
    Bind = Bind_, Slash = Slash, Help = Help, Status = Status,
}

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

local ticker = _G.CreateFrame("Frame")
local acc = 0
ticker:SetScript("OnUpdate", function(_, dt)
    acc = acc + (Num(dt) or 0)
    if acc < 0.5 then return end
    acc = 0
    if InCombat() or not btn then return end
    local ok, err = pcall(function()
        if pending or (Wanted() and true or false) ~= (driver ~= nil) then Reconcile() end
    end)
    if not ok then Fail("update", err) end
end)

local events = _G.CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_REGEN_ENABLED" }) do
    events:RegisterEvent(e)
end
events:SetScript("OnEvent", function(_, event)
    local ok, err = pcall(function()
        if not btn then return end
        if InCombat() then
            Paint()           -- the icon of the pole just equipped; the rest waits
            pending = true
            return
        end
        Remember()
        Reconcile()
    end)
    if not ok then Fail(event, err) end
end)

local poleEvents = _G.CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_EQUIPMENT_CHANGED", "GET_ITEM_INFO_RECEIVED" }) do
    pcall(poleEvents.RegisterEvent, poleEvents, e)
end
poleEvents:SetScript("OnEvent", function(_, event)
    if event == "GET_ITEM_INFO_RECEIVED" and not poleUnknown then return end
    local ok, err = pcall(UpdatePoleState)
    if not ok then Fail(event, err) end
end)

ns.Pole = {
    UpdatePoleState = UpdatePoleState, PoleEvents = poleEvents,
    Init = function(panel) local ok, err = pcall(Create, panel) if not ok then Fail("create", err) end end,
    PoleNames = PoleNames, Condition = Condition, BuildMacro = BuildMacro, PickWeapons = PickWeapons,
    Button = function() return btn end, Weapons = function() return weapons end,
    Driver = function() return driver end, Events = events, Reconcile = Reconcile, Remember = Remember,
}
