-- LuaJIT stub test: GaarFishingForever 1.11 SkillBonus.lua - skill line, remainder maths, lure time,
-- tooltip parsing, secret skip.
-- Run: luajit tools/test/fishing_bonus_test.lua   (from the repo root)
local fails = 0
local function eq(n, got, want) if got ~= want then fails = fails + 1; print("FAIL " .. n .. ": got " .. tostring(got) .. " want " .. tostring(want)) end end
local secret = {}
local G = setmetatable({}, { __index = function(_, k) return _G[k] end })
G._G = G
G.GaarForever = {
    Num = function(v) return type(v) == "number" and v == v and v or nil end,
    Str = function(v) return type(v) == "string" and v ~= "" and v or nil end,
    IsSecret = function(v) return v == secret end,
}
local fh = assert(io.open("addons/GaarFishingForever/SkillBonus.lua")); local src = fh:read("*a"); fh:close()
local ns = {}
local chunk = assert(loadstring(src, "bonus")); setfenv(chunk, G); chunk("GaarFishingForever", ns)
local B = ns.bonus
-- skill line
eq("bonus 0", B.SkillText(144, 0, 150, 13), "Skill |cffffffff144|r/150 (+13)")
eq("bonus nil", B.SkillText(144, nil, 150, 13), "Skill |cffffffff144|r/150 (+13)")
eq("bonus >0", B.SkillText(144, 35, 150, 13), "Skill |cffffffff144|r |cff40ff40+35|r/150 (+13)")
eq("no cap/gain", B.SkillText(10, 5, nil, nil), "Skill |cffffffff10|r |cff40ff40+5|r")
eq("secret mod ignored", B.SkillText(10, secret, 75, 0), "Skill |cffffffff10|r/75 (+0)")
-- remainder
eq("remainder", B.Remainder(35, 10, 25), nil)
eq("remainder food", B.Remainder(45, 10, 25), 10)
eq("remainder lure unknown", B.Remainder(35, 10, nil), 25)
eq("remainder negative", B.Remainder(5, 10, 25), nil)
eq("remainder secret total", B.Remainder(secret, 1, 1), nil)
eq("remainder secret part", B.Remainder(30, secret, 10), 20)
-- lure time
eq("left 4:12", B.Left(252000), "4:12")
eq("left rounds up", B.Left(59001), "1:00")
eq("left 0", B.Left(0), "0:00")
eq("left nil", B.Left(nil), "0:00")
eq("lure grey", B.LureText(252000), "|cffa0a0a0Lure 4:12|r")
eq("lure orange", B.LureText(59000), "|cffff8000Lure 0:59|r")
eq("lure none", B.LureText(0), nil)
eq("lure secret", B.LureText(secret), nil)
-- parsing
eq("Fishing +N", B.ParseBonus("Equip: Fishing +20", "Fishing"), 20)
eq("+N Fishing", B.ParseBonus("+35 Fishing", "Fishing"), 35)
eq("none", B.ParseBonus("Use: sings", "Fishing"), nil)
local pole, lure = B.ParseWeapon({ "Strong Fishing Pole", "Equip: Fishing +20", "Fishing Lure (+75 Fishing Skill) (9 min)" }, "Fishing")
eq("pole", pole, 20); eq("lure from tooltip", lure, 75)
pole, lure = B.ParseWeapon({ "Fishing Pole", "Fishing +5", "Bright Baubles (10 min)" }, "Fishing")
eq("pole2", pole, 5); eq("lure from table", lure, 75)
-- full breakdown through stubbed APIs
G.PROFESSIONS_FISHING = "Fishing"
G.C_TooltipInfo = {
    GetInventoryItem = function() return { lines = { { leftText = "Pole" }, { leftText = "Equip: Fishing +10" }, { leftText = secret }, { leftText = "Shiny Bauble (9 min)" } } } end,
    GetUnitBuffByAuraInstanceID = function() return { lines = { { leftText = "Well Fed" }, { leftText = "Increases Fishing by +5" } } } end,
}
G.C_UnitAuras = { GetAuraDataByIndex = function(_, i) if i == 1 then return { auraInstanceID = 7, name = "Dragonbreath Chili" } end end }
local out = B.Breakdown(40, 252000)
eq("breakdown n", #out, 3)
eq("breakdown pole", out[1], "Pole +10")
eq("breakdown lure", out[2], "Lure +25 (4:12 left)")
eq("breakdown food", out[3], "Dragonbreath Chili +5")
G.C_UnitAuras = nil
eq("buffs fallback", B.Breakdown(40, 252000)[3], "Buffs +5")
eq("no lure", B.Breakdown(15, nil)[2], "Buffs +5")
eq("total 0", #B.Breakdown(0, nil), 0)
eq("secret total", #B.Breakdown(secret, nil), 0)
G.GetWeaponEnchantInfo = function() return true, 59000, 0, 1 end
eq("lure ms", B.LureMs(), 59000)
G.GetWeaponEnchantInfo = function() return true, secret, 0, 1 end
eq("lure secret ms", B.LureMs(), nil)
G.GetWeaponEnchantInfo = function() return false end
eq("no enchant", B.LureMs(), nil)
print(fails == 0 and "ok" or (fails .. " failures"))
os.exit(fails == 0 and 0 or 1)
