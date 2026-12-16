-- GaarBarsForever BookTab.lua: spells on the stance / shapeshift bar count as on the bars, and
-- shift-click toggles a per-character exclusion from the Missing list (not with chat edit open).
-- Run from the repo root: luajit tools/test/bars_book_hide_test.lua
local passes, fails = 0, 0
local function check(cond, msg)
    if cond then passes = passes + 1 else fails = fails + 1; print("FAIL " .. msg) end
end

-- A permissive frame stub: every method exists and does nothing, scripts are remembered.
local Obj = {}
Obj.__index = function(t, k)
    if Obj[k] then return Obj[k] end
    if type(k) == "string" and k:match("^%u") then return function() return nil end end
end
function Obj:SetScript(k, f) self.scripts[k] = f end
function Obj:HookScript(k, f) self.scripts["hook" .. k] = f end
function Obj:SetShown(v) self.shown = v and true or false end
function Obj:Show() self.shown = true end
function Obj:Hide() self.shown = false end
function Obj:IsShown() return self.shown end
function Obj:SetAttribute(k, v) self.attrs[k] = v end
function Obj:CreateTexture() return setmetatable({ scripts = {}, attrs = {} }, Obj) end
local created = {}
function CreateFrame(kind, _, parent)
    local f = setmetatable({ kind = kind, parent = parent, scripts = {}, attrs = {}, shown = true }, Obj)
    created[#created + 1] = f
    return f
end
UIParent = CreateFrame("Frame")
GameTooltip = CreateFrame("Frame")

local NAMES = { [20218] = "Sanctity Aura", [10290] = "Devotion Aura", [1459] = "Arcane Intellect", [100] = "Charge" }
local ICONS = {}
C_Spell = {
    GetSpellName = function(id) return NAMES[id] end,
    GetSpellSubtext = function() return "" end,
    GetSpellTexture = function() return 1 end,
    IsSpellPassive = function() return false end,
}
C_Texture = { GetAtlasInfo = function() return { file = 1 } end }
Enum = { SpellBookItemType = { Spell = 1 }, SpellBookSpellBank = { Player = 0 } }
local book = { { 20218, "Sanctity Aura" }, { 10290, "Devotion Aura" }, { 1459, "Arcane Intellect" }, { 100, "Charge" } }
C_SpellBook = {
    GetNumSpellBookSkillLines = function() return 1 end,
    GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #book } end,
    GetSpellBookItemInfo = function(slot)
        local b = book[slot]
        return { itemType = 1, spellID = b[1], actionID = b[1], name = b[2], subName = "", iconID = 1 }
    end,
}
C_ActionBar = { HasAction = function() return false end, FindSpellActionButtons = function() return {} end }
function GetActionInfo() end
function issecretvalue() return false end

-- Stance bar: Devotion Aura (retail/classic signature: icon, active, castable, spellID)
local forms = { { 1, false, true, 10290 } }
function GetNumShapeshiftForms() return #forms end
function GetShapeshiftFormInfo(i) return unpack(forms[i]) end

local printed = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
local shift, chat, now = false, nil, 100
function IsShiftKeyDown() return shift end
function ChatEdit_GetActiveWindow() return chat end
function GetTime() return now end

local db = { enabled = true, bookMissingTab = true }
local B = {
    On = function(k) return db[k] == true end,
    InCombat = function() return false end,
    Secret = function() return false end,
    Num = function(v) return type(v) == "number" and v or tonumber(v) end,
    FieldOf = function(t, k) local ok, v = pcall(function() return t[k] end); return ok and v or nil end,
    CallOf = function(t, m, ...) local f = t[m]; if type(f) == "function" then local ok, a = pcall(f, t, ...); return ok and a or nil end end,
    SpellName = function(id) return NAMES[id] end,
    SpellRank = function() return nil end,
    DB = function() return db end,
    Fail = function(w, e) print("ADDON FAIL " .. tostring(w) .. ": " .. tostring(e)) end,
}
local NS = { Bars = B }
assert(loadfile("addons/GaarBarsForever/BookTab.lua"))("GaarBarsForever", NS)
local BT = NS.BookTab

local function names()
    local out = {}
    for _, e in ipairs(BT.List()) do out[e.name] = e.kind end
    return out
end

-- 1. Stance bar ------------------------------------------------------------------------------------
BT.Dirty()
local n = names()
check(n["Devotion Aura"] == nil, "Devotion Aura on the stance bar is not missing")
check(n["Sanctity Aura"] == "missing", "Sanctity Aura not on the stance bar is missing")
check(n["Charge"] == "missing" and n["Arcane Intellect"] == "missing", "other spells still missing")
-- name-only return (older signature: icon, name, active, castable)
forms = { { 1, "Sanctity Aura", false, true } }
BT.Dirty()
n = names()
check(n["Sanctity Aura"] == nil and n["Devotion Aura"] == "missing", "name-only form info is matched by name")
forms = {}
BT.Dirty()
check(names()["Devotion Aura"] == "missing", "no forms: nothing excluded")
forms = { { 1, false, true, 10290 } }

-- 2. Shift-click toggle -----------------------------------------------------------------------------
GaarBarsForeverCharDB = { flyouts2 = { keep = true } }
BT.Dirty()
shift = false
check(BT.ShiftClick(100, "LeftButton") == false, "plain click does nothing")
check(names()["Charge"] == "missing", "plain click leaves Charge in the list")
shift = true
check(BT.ShiftClick(100, "RightButton") == false, "right shift-click does nothing")
check(BT.ShiftClick(100, "LeftButton") == true, "shift-click toggles")
check(names()["Charge"] == nil, "Charge hidden from the list at once")
check(GaarBarsForeverCharDB.missingHidden and GaarBarsForeverCharDB.missingHidden["Charge"] == true, "saved per character by name")
check(GaarBarsForeverCharDB.flyouts2.keep == true, "existing SavedVariables kept")
check(printed[#printed] and printed[#printed]:find("Charge hidden from Missing from bars", 1, true), "chat confirmation: hidden")
check(BT.IsHidden(100) == true, "IsHidden true")
-- double fire within a moment (press + release) is one toggle
check(BT.ShiftClick(100, "LeftButton") == true and BT.IsHidden(100), "second event within 0.25s ignored")
now = 101
check(BT.ShiftClick(100, "LeftButton") == true, "later shift-click toggles back")
check(names()["Charge"] == "missing", "Charge back in the list")
check(printed[#printed]:find("Charge shown again in Missing from bars", 1, true), "chat confirmation: shown again")
-- chat edit box open: Blizzard's behaviour, no toggle
now = 102
chat = { editbox = true }
check(BT.ShiftClick(100, "LeftButton") == false and not BT.IsHidden(100), "chat edit open: no toggle")
chat = nil
-- stored by name: another rank hidden together
now = 103
BT.ShiftClick(1459, "LeftButton")
check(names()["Arcane Intellect"] == nil, "Arcane Intellect hidden")
-- old saved data without the field still works
GaarBarsForeverCharDB = {}
BT.Dirty()
check(names()["Arcane Intellect"] == "missing", "no missingHidden field: nothing hidden")

print(string.format("%d passed, %d failed", passes, fails))
os.exit(fails == 0 and 0 or 1)
