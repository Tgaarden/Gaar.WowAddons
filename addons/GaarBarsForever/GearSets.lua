--[[
  GaarBarsForever - GearSets.lua: equipped-set border on action buttons (since 1.8.0, quest-ring look 1.9.0).

  An Equipment Manager set dragged onto a bar is a button whose GetActionInfo(slot) says
  "equipmentset". While that set is the equipped one the button gets the same deep-orange
  ring as gear-set items in GaarBagsForever's bags: the quest-item ring look (ADD-blended
  UI-ActionButton-Border, 1.8x the button, 2 stacked layers, colour 0.95 / 0.35 / 0.00; since 1.9.0).
  Not equipped, or not a set: no ring.

  * Slot -> set: GetActionInfo(button.action) -> "equipmentset", id. On this client id is the set
    NAME (a number is also accepted as a set ID). Name -> ID with C_EquipmentSet.GetEquipmentSetID,
    falling back to a scan of GetEquipmentSetIDs.
  * Equipped: C_EquipmentSet.GetEquipmentSetInfo(id) returns name, icon, setID, isEquipped, ...
    (isEquipped is the 4th value). Every call is pcall'd and type-checked, secrets are skipped.
  * Events (no OnUpdate, so it works while frames are hidden): EQUIPMENT_SETS_CHANGED,
    PLAYER_EQUIPMENT_CHANGED, EQUIPMENT_SWAP_FINISHED, ACTIONBAR_SLOT_CHANGED,
    ACTIONBAR_PAGE_CHANGED, UPDATE_BONUS_ACTIONBAR, UPDATE_SHAPESHIFT_FORM(S) (druid bar paging),
    PLAYER_ENTERING_WORLD, PLAYER_REGEN_ENABLED. A refresh runs on the next frame, after
    Blizzard's own handlers have moved button.action.
  * Own textures only, created out of combat; nothing on a Blizzard frame is changed except those
    textures being shown or hidden (fine in combat).
  * /gbars gearsets on|off (default on), /gbars gearsetdebug.
]]
local ADDON_NAME, NS = ...
if type(NS) ~= "table" then NS = {} end

local _G = _G
local G = {}
NS.GearSets = G

G.COLOR = { 0.95, 0.35, 0.00 }   -- the same as GaarBagsForever's GearSets.lua
G.LAYERS = 2                     -- stacked ADD layers (1 or 2); one layer looked gold-ish, the quest ring's red also uses 2
G.RING_SCALE = 1.8               -- ring size as a multiple of the button, same as GaarBagsForever's quest / mail ring
G.RING_ALPHA = 0.7               -- glow intensity factor on every ring layer (ADD blend: scales the added light)
G.RING_TEXTURE = "Interface\\Buttons\\UI-ActionButton-Border"
G.KEY = "gearSets"
G.EVENTS = { "EQUIPMENT_SETS_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "EQUIPMENT_SWAP_FINISHED",
    "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR",
    "UPDATE_SHAPESHIFT_FORM", "UPDATE_SHAPESHIFT_FORMS", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED" }

local PREFIXES = {
    { "ActionButton", 12 }, { "MultiBarBottomLeftButton", 12 }, { "MultiBarBottomRightButton", 12 },
    { "MultiBarRightButton", 12 }, { "MultiBarLeftButton", 12 }, { "MultiBar5Button", 12 },
    { "MultiBar6Button", 12 }, { "MultiBar7Button", 12 }, { "BonusActionButton", 12 },
    { "OverrideActionBarButton", 6 },
}

local function Plain(v)
    local f = _G.issecretvalue
    if type(f) == "function" and f(v) then return nil end
    return v
end

local function Bars() return NS.Bars or {} end

local function IsOn()
    local B = Bars()
    return type(B.On) == "function" and B.On(G.KEY) and true or false
end

local function InCombat()
    local B = Bars()
    if type(B.InCombat) == "function" then return B.InCombat() and true or false end
    local f = _G.InCombatLockdown
    return type(f) == "function" and f() and true or false
end

local function Fail(where, err)
    local B = Bars()
    if type(B.Fail) == "function" then B.Fail(where, err) end
end

local rings = setmetatable({}, { __mode = "k" })
local info = { buttons = 0, sets = 0, lit = 0, pending = false, last = "" }

-- ---- set lookup ----------------------------------------------------------------

local function API()
    local es = _G.C_EquipmentSet
    if type(es) == "table" and type(es.GetEquipmentSetInfo) == "function" then return es end
    return nil
end

local function SetIDFor(es, v)
    if type(v) == "number" then return v end
    if type(v) ~= "string" or v == "" then return nil end
    if type(es.GetEquipmentSetID) == "function" then
        local ok, id = pcall(es.GetEquipmentSetID, v)
        id = ok and Plain(id) or nil
        if type(id) == "number" then return id end
    end
    if type(es.GetEquipmentSetIDs) == "function" then
        local ok, ids = pcall(es.GetEquipmentSetIDs)
        if ok and type(ids) == "table" then
            for _, id in ipairs(ids) do
                local okN, name = pcall(es.GetEquipmentSetInfo, id)
                if okN and Plain(name) == v then return id end
            end
        end
    end
    return nil
end

-- The set name on this slot, or nil.
function G.SlotSet(slot)
    if type(slot) ~= "number" or slot <= 0 or type(_G.GetActionInfo) ~= "function" then return nil end
    local ok, kind, id = pcall(_G.GetActionInfo, slot)
    if not ok or Plain(kind) ~= "equipmentset" then return nil end
    return Plain(id)
end

-- true while the set (name, or set ID) is equipped.
function G.IsEquipped(setRef)
    local es = API()
    if not es or setRef == nil then return false end
    local id = SetIDFor(es, setRef)
    if not id then return false end
    local ok, _, _, _, equipped = pcall(es.GetEquipmentSetInfo, id)
    return ok and Plain(equipped) == true
end

-- ---- the border ----------------------------------------------------------------

-- The look of GaarBagsForever's quest-item ring, static: our own frame on the button (frame level +3),
-- 1.8x the button, centred, G.LAYERS ADD-blended UI-ActionButton-Border textures (OVERLAY 1 and 2) tinted
-- G.COLOR. Never BLEND (the texture's opaque black background would show as black squares).
local function BuildRing(button)
    local create = _G.CreateFrame
    if type(create) ~= "function" then return nil end
    local w = type(button.GetWidth) == "function" and Plain(button:GetWidth()) or nil
    if type(w) ~= "number" or w <= 0 then w = 36 end
    local size = w * G.RING_SCALE
    local f = create("Frame", nil, button)
    f:SetSize(size, size)
    f:SetPoint("CENTER", button, "CENTER", 0, 0)
    local lvl = type(button.GetFrameLevel) == "function" and Plain(button:GetFrameLevel()) or nil
    f:SetFrameLevel((type(lvl) == "number" and lvl or 0) + 3)
    local c = G.COLOR
    local layers = {}
    for i = 1, math.max(1, math.min(2, G.LAYERS)) do
        local tex = f:CreateTexture(nil, "OVERLAY", nil, i)
        tex:SetPoint("CENTER", f, "CENTER", 0, 0)
        tex:SetSize(size, size)
        tex:SetTexture(G.RING_TEXTURE)
        tex:SetBlendMode("ADD")
        tex:SetVertexColor(c[1], c[2], c[3])
        tex:SetAlpha(G.RING_ALPHA)
        layers[i] = tex
    end
    f.layers = layers
    f:Hide()
    local r = { frame = f, layers = layers }
    rings[button] = r
    return r
end

function G.SetRing(button, on)
    local f = rings[button]
    if on then
        if f and f.on then return end
        if not f then
            if InCombat() then info.pending = true; return end
            f = BuildRing(button)
            if not f then return end
        end
        f.frame:Show()
        f.on = true
    elseif f and f.on then
        f.frame:Hide()
        f.on = nil
    end
end

function G.RingOn(button)
    local f = rings[button]
    return f and f.on and true or false
end

local function Buttons()
    local out = {}
    for _, p in ipairs(PREFIXES) do
        for i = 1, p[2] do
            local b = _G[p[1] .. i]
            if type(b) == "table" then out[#out + 1] = b end
        end
    end
    return out
end

local function SlotOf(b)
    local a = b.action
    if type(a) == "number" and a > 0 then return a end
    return nil
end

function G.Refresh()
    info.buttons, info.sets, info.lit, info.pending = 0, 0, 0, false
    local on = IsOn()
    local names = {}
    for _, b in ipairs(Buttons()) do
        info.buttons = info.buttons + 1
        local show = false
        if on then
            local ok, set = pcall(G.SlotSet, SlotOf(b))
            if ok and set ~= nil then
                info.sets = info.sets + 1
                local okE, eq = pcall(G.IsEquipped, set)
                show = okE and eq and true or false
                if show then names[#names + 1] = tostring(set) end
            end
        end
        local okR, err = pcall(G.SetRing, b, show)
        if not okR then Fail("gearsets", err) end
        if show then info.lit = info.lit + 1 end
    end
    info.last = table.concat(names, ", ")
end

function G.Apply() G.Refresh() end

-- ---- events --------------------------------------------------------------------

local pending = false
local function Soon()
    if pending then return end
    pending = true
    local function run()
        pending = false
        local ok, err = pcall(G.Refresh)
        if not ok then Fail("gearsets", err) end
    end
    local t = _G.C_Timer
    if type(t) == "table" and type(t.After) == "function" then t.After(0, run) else run() end
end
G.Soon = Soon

local frame = type(_G.CreateFrame) == "function" and _G.CreateFrame("Frame") or nil
if frame then
    for _, e in ipairs(G.EVENTS) do pcall(frame.RegisterEvent, frame, e) end
    frame:SetScript("OnEvent", function() Soon() end)
end

-- ---- status / debug ------------------------------------------------------------

function G.StatusLine()
    return string.format("gear-set borders: %s, %d set button%s, %d equipped%s", IsOn() and "on" or "off",
        info.sets, info.sets == 1 and "" or "s", info.lit, info.last ~= "" and (" (" .. info.last .. ")") or "")
end

function G.Debug()
    local B = Bars()
    local P = type(B.Print) == "function" and B.Print or print
    pcall(G.Refresh)
    local es = API()
    P("gear-set borders: " .. (IsOn() and "on" or "off") .. "; C_EquipmentSet " .. (es and "present" or "MISSING"))
    P(G.StatusLine() .. "; " .. info.buttons .. " buttons scanned")
    for _, b in ipairs(Buttons()) do
        local slot = SlotOf(b)
        local set = slot and G.SlotSet(slot)
        if set ~= nil then
            local name = type(b.GetName) == "function" and b:GetName() or "?"
            P(string.format("  %s slot %s: set %s equipped %s ring %s", tostring(name), tostring(slot),
                tostring(set), tostring(G.IsEquipped(set)), tostring(G.RingOn(b))))
        end
    end
end
