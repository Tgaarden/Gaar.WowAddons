--[[
  GaarBuffsForever - Well-Rested helpers (since 1.16.0), used by SelfBuffs.lua (a file of its own:
  SelfBuffs.lua is near LuaJIT's 200-locals-per-file limit).

  WoW Forever has a Sleeping Bag item that gives the buff "Well-Rested" ("Experience gains
  increased by 3%.", about 30 minutes). Two things live here:

    * IsWellRested(name): the aura name test. SelfBuffs.lua uses it FIRST when it classifies an aura,
      so Well-Rested is never mistaken for the XP food buff (its tooltip mentions experience and a
      gain, which is all the XP food keywords ask for; that was the 1.15 bug: Well-Rested was learned
      as the XP food buff and the food row never showed again while it was on).
    * The Sleeping Bag row: IsSleepingBag(name) finds the bag by item name in the bags, and Applies()
      says whether the row is wanted at all (not at max level, where the XP buff is useless).

  Plain strings only (the callers pass BF.Str results); nothing here touches a frame or a secret.
]]

local _G = _G
local _, ns = ...
ns = ns or {}

local BF = _G.GaarForever
local Num, PCall = BF.Num, BF.Call

local Rested = {}
ns.Rested = Rested

-- Lower case, dashes / underscores / runs of spaces folded to one space: "Well-Rested" and
-- "Well Rested" read the same.
local function Fold(name)
    if type(name) ~= "string" then return nil end
    return (name:lower():gsub("[%-_]", " "):gsub("%s+", " "))
end

-- The buff's name: "Well-Rested" (an aura that merely contains the words, e.g. a later
-- "Well-Rested (rank 2)", counts as well).
function Rested.IsWellRested(name)
    local f = Fold(name)
    return f ~= nil and f:find("well rested", 1, true) ~= nil
end

-- A sleeping bag item by name.
function Rested.IsSleepingBag(name)
    local f = Fold(name)
    return f ~= nil and f:find("sleeping bag", 1, true) ~= nil
end

-- The level cap the client reports, else nil (unknown).
local function MaxLevel()
    for _, fname in ipairs({ "GetMaxPlayerLevel", "GetMaxLevelForPlayerExpansion", "GetMaxLevelForLatestExpansion" }) do
        local n = Num(PCall(_G[fname]))
        if n and n > 0 then return n end
    end
    local n = Num(_G.MAX_PLAYER_LEVEL)
    if n and n > 0 then return n end
    return nil
end

-- True while the player is known to be below the level cap. Unknown level or cap: false (the row
-- would only be noise).
function Rested.Applies()
    local lvl = Num(PCall(_G.UnitLevel, "player"))
    local max = MaxLevel()
    return lvl ~= nil and max ~= nil and lvl < max
end

-- Per-session cache of the bag item IDs already looked at: true / false, unset = name not loaded yet.
local bagCache = {}
function Rested.CheckItem(id, name)
    if bagCache[id] ~= nil then return bagCache[id] end
    if type(name) ~= "string" or name == "" then return nil end
    bagCache[id] = Rested.IsSleepingBag(name)
    return bagCache[id]
end
function Rested.ResetCache() bagCache = {} end
