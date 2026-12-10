-- GaarBagsForever: gear-set rings (since 1.32.0).
--
-- Items in the bags (and the bank while it is open) that belong to ANY Equipment Manager set
-- (C_EquipmentSet) get a static deep orange ring (the quest-item ring look) and a tooltip line "Gear set: Tank, PvP". Which set
-- is currently equipped or active makes no difference.
--
-- Detection, per set, always BOTH methods, unioned (everything is type-checked and pcall'd; a client
-- without the API simply gets no rings, and /gbf gearsetdebug says why):
--   locations: C_EquipmentSet.GetItemLocations(setID), each location decoded with
--              EquipmentManager_UnpackLocation to an exact bag + slot (bank slots: bag -1).
--              Ignored / empty / missing slots (location <= 1) and equipped items are skipped.
--   itemIDs:   C_EquipmentSet.GetItemIDs(setID), matched against the item ID in each slot.
-- The map is cached and rebuilt on the next use after EQUIPMENT_SETS_CHANGED,
-- PLAYER_EQUIPMENT_CHANGED, BAG_UPDATE_DELAYED or PLAYER_ENTERING_WORLD.
--
-- Own file like QuestItems.lua (the main file is near Lua's limit of 200 locals). The border is a
-- ring frame like the quest ring (ADD-blended UI-ActionButton-Border), own frame, separate from the quest ring; if the button has a
-- quest ring the gear ring stays off. Created out of combat only; nothing is set on a Blizzard frame.
local ADDON_NAME, ns = ...
if type(ns) ~= "table" then ns = {} end

local _G = _G
local G = {}
ns.GearSets = G

G.COLOR = { 0.95, 0.35, 0.00 }   -- deep orange ring (not gold, not red; quest ring is g=0.10). Tooltip line uses it too
G.LAYERS = 2                     -- stacked ADD layers (1 or 2); one layer looked gold-ish, the quest ring's red also uses 2
G.RING_SCALE = 1.8               -- ring size as a multiple of the button, same as the quest / mail ring
G.RING_ALPHA = 0.7               -- glow intensity factor on every ring layer (ADD blend: scales the added light)
G.RING_TEXTURE = "Interface\\Buttons\\UI-ActionButton-Border"
G.THROTTLE = 0.5
G.LockOn = function() return true end   -- bound by the main file: "Auto-lock gear-set items" (since 1.33.0)
G.EVENTS = { "EQUIPMENT_SETS_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD" }

-- NOTE: no glow texture any more. If "Interface\\Buttons\\UI-ActionButton-Border" is ever used again it
-- must NEVER use BLEND (it has an opaque black background, no alpha; only ADD hides it).

-- Bound by the main file once the DB is there.
G.IsOn = function() return true end
G.QueueRefresh = function() end
G.InCombat = function()
    local f = _G.InCombatLockdown
    return type(f) == "function" and f() and true or false
end
G.Blocked = function(region)
    if not G.InCombat() then return false end
    if region and region.IsProtected then return region:IsProtected() and true or false end
    return true
end
G.Containers = function() return { 0, 1, 2, 3, 4 } end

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

-- ---- the API -------------------------------------------------------------------

local function API()
    local es = _G.C_EquipmentSet
    if type(es) == "table" and type(es.GetEquipmentSetIDs) == "function" then return es end
    return nil
end

local function SlotItemID(bag, slot)
    local cc = _G.C_Container
    if type(cc) ~= "table" or type(cc.GetContainerItemInfo) ~= "function" then return nil end
    local ok, info = pcall(cc.GetContainerItemInfo, bag, slot)
    if ok and type(info) == "table" then return PlainNumber(info.itemID) end
    return nil
end

-- bag, slot for a set location, or nil (equipped, ignored, empty, not decodable).
local function Decode(loc)
    loc = PlainNumber(loc)
    if not loc or loc <= 1 then return nil end
    local f = _G.EquipmentManager_UnpackLocation
    if type(f) ~= "function" then return nil end
    local r = table.pack and table.pack(pcall(f, loc)) or { pcall(f, loc) }
    if not r[1] then return nil end
    local n = r.n or #r
    local player, bank, bags = r[2], r[3], r[4]
    local slot, bag
    if n >= 7 then slot, bag = r[6], r[7]       -- player, bank, bags, voidStorage, slot, bag
    else slot, bag = r[5], r[6] end             -- player, bank, bags, slot, bag
    slot, bag = PlainNumber(slot), PlainNumber(bag)
    if bags and slot and bag then return bag, slot end
    if bank and not bags and slot then return -1, slot end
    return nil
end

-- ---- the map -------------------------------------------------------------------

local dirty = true
local slotSets = {}     -- "bag:slot" -> { set names } (locations method)
local itemSets = {}     -- itemID -> { set names } (both methods; the tooltip uses it)
local idSets = {}       -- itemID -> { set names } from GetItemIDs (always built for every set)
local info = { api = false, sets = 0, names = {}, locations = 0, itemIDs = 0, error = nil }

local function AddName(list, name)
    for _, n in ipairs(list) do if n == name then return end end
    list[#list + 1] = name
end

local function SetInfo(es, id)
    local name
    if type(es.GetEquipmentSetInfo) == "function" then
        local ok, n = pcall(es.GetEquipmentSetInfo, id)
        name = ok and Plain(n) or nil
    end
    if type(name) ~= "string" or name == "" then name = "Set " .. tostring(id) end
    return name
end

function G.Rebuild()
    dirty = false
    slotSets, itemSets, idSets = {}, {}, {}
    info = { api = false, sets = 0, names = {}, locations = 0, itemIDs = 0, error = nil }
    local es = API()
    if not es then info.error = "C_EquipmentSet.GetEquipmentSetIDs missing (this client has no Equipment Manager API)"; return end
    info.api = true
    local ok, ids = pcall(es.GetEquipmentSetIDs)
    if not ok or type(ids) ~= "table" then info.error = "GetEquipmentSetIDs failed"; return end
    for _, id in ipairs(ids) do
        local name = SetInfo(es, id)
        info.sets = info.sets + 1
        info.names[#info.names + 1] = name
        if type(es.GetItemLocations) == "function" and type(_G.EquipmentManager_UnpackLocation) == "function" then
            local okL, locs = pcall(es.GetItemLocations, id)
            if okL and type(locs) == "table" then
                for _, loc in pairs(locs) do
                    local bag, slot = Decode(loc)
                    if bag then
                        info.locations = info.locations + 1
                        local key = bag .. ":" .. slot
                        slotSets[key] = slotSets[key] or {}
                        AddName(slotSets[key], name)
                        local item = SlotItemID(bag, slot)
                        if item then
                            itemSets[item] = itemSets[item] or {}
                            AddName(itemSets[item], name)
                        end
                    end
                end
            end
        end
        if type(es.GetItemIDs) == "function" then
            local okI, items = pcall(es.GetItemIDs, id)
            if okI and type(items) == "table" then
                for _, item in pairs(items) do
                    item = PlainNumber(item)
                    if item and item > 0 then
                        itemSets[item] = itemSets[item] or {}
                        AddName(itemSets[item], name)
                        idSets[item] = idSets[item] or {}
                        AddName(idSets[item], name)
                        info.itemIDs = info.itemIDs + 1
                    end
                end
            end
        end
    end
end

local function Fresh()
    if dirty then pcall(G.Rebuild) end
end

-- The set names for a bag slot, or nil: union of the exact-slot match and the item-ID match.
function G.SetsFor(bag, slot)
    Fresh()
    local s = slotSets[bag .. ":" .. slot]
    local ids
    if next(idSets) then
        local id = SlotItemID(bag, slot)
        if id then ids = idSets[id] end
    end
    if not ids then return s end
    if not s then return ids end
    local out = {}
    for _, n in ipairs(s) do AddName(out, n) end
    for _, n in ipairs(ids) do AddName(out, n) end
    return out
end

function G.NamesForItem(id)
    Fresh()
    local list = itemSets[id]
    if not list or #list == 0 then return nil end
    return list
end

-- Virtual lock (since 1.33.0): an item in any set counts as locked while it belongs to one. Never saved.
-- Returns the set names, or nil when the item is not in a set or auto-lock / the feature is off.
function G.LockNames(id)
    if id == nil or not G.IsOn() or not G.LockOn() then return nil end
    return G.NamesForItem(id)
end

-- Item IDs currently virtually locked (for lookups by name).
function G.LockIDs()
    local out = {}
    if not G.IsOn() or not G.LockOn() then return out end
    Fresh()
    for id in pairs(itemSets) do out[#out + 1] = id end
    return out
end

function G.Invalidate()
    dirty = true
    pcall(G.QueueRefresh)
end

-- ---- the ring ------------------------------------------------------------------

local rings = setmetatable({}, { __mode = "k" })

-- The quest ring's look (QuestItems.lua BuildRing), static: our own frame on the button (frame level +3),
-- 1.8x the button, centred, G.LAYERS ADD-blended UI-ActionButton-Border textures (OVERLAY 1 and 2) tinted
-- G.COLOR. Never BLEND (the texture's opaque black background would show as black squares).
local function PlainNumber(v)
    if type(v) == "number" and (not _G.issecretvalue or not _G.issecretvalue(v)) then return v end
    return nil
end

local function BuildRing(button)
    local create = _G.CreateFrame
    if type(create) ~= "function" then return nil end
    local w = type(button.GetWidth) == "function" and PlainNumber(button:GetWidth()) or nil
    if not (w and w > 0) then w = 37 end
    local size = w * G.RING_SCALE
    local f = create("Frame", nil, button)
    f:SetSize(size, size)
    f:SetPoint("CENTER", button, "CENTER", 0, 0)
    f:SetFrameLevel((type(button.GetFrameLevel) == "function" and PlainNumber(button:GetFrameLevel()) or 0) + 3)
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
    f.owner = button
    f:Hide()
    rings[button] = f
    return f
end

-- on: show the ring, else hide it.
function G.SetRing(button, on)
    local f = rings[button]
    if on then
        if f and f.on then return end
        if not f then
            if G.InCombat() then return end
            f = BuildRing(button)
            if not f then return end
        end
        if G.Blocked(button) then return end
        f:Show()
        f.on = true
    elseif f and f.on then
        if G.Blocked(button) then return end
        f:Hide()
        f.on = nil
    end
end

function G.RingOn(button)
    local f = rings[button]
    return f and f.on and true or false
end

function G.RingFrame(button) return rings[button] end

-- Called for every item button on every refresh. bag/slot are nil for a button not on screen.
function G.Update(button, bag, slot)
    local on = false
    if G.IsOn() and bag ~= nil and slot ~= nil then
        local sets = G.SetsFor(bag, slot)
        on = sets ~= nil and #sets > 0
        -- A quest ring wins (practically never both).
        local q = ns.QuestItems
        if on and q and type(q.RingColor) == "function" and q.RingColor(button) then on = false end
    end
    G.SetRing(button, on)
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

function G.TooltipLine(id)
    local list = G.NamesForItem(id)
    if not list then return nil end
    return "Gear set: " .. table.concat(list, ", ") .. (G.LockOn() and " (locked)" or ""), G.COLOR
end

function G.AddTooltip(tooltip, itemID)
    if not G.IsOn() or type(tooltip) ~= "table" or type(tooltip.AddLine) ~= "function" then return end
    local id = PlainNumber(itemID)
    if not id then return end
    if tipGuard[tooltip] == id then return end
    local text, rgb = G.TooltipLine(id)
    if FollowClears(tooltip) then tipGuard[tooltip] = id end
    if not text then return end
    tooltip:AddLine(text, rgb[1], rgb[2], rgb[3], true)
    if type(tooltip.IsShown) == "function" and tooltip:IsShown() and type(tooltip.Show) == "function" then
        tooltip:Show()
    end
end

-- ---- events --------------------------------------------------------------------

local invalidatePending = false
local function Soon()
    dirty = true
    if invalidatePending then return end
    invalidatePending = true
    local function run()
        invalidatePending = false
        pcall(G.QueueRefresh)
    end
    if not After(G.THROTTLE, run) then run() end
end

local frame = type(_G.CreateFrame) == "function" and _G.CreateFrame("Frame") or nil
if frame then
    for _, e in ipairs(G.EVENTS) do pcall(frame.RegisterEvent, frame, e) end
    frame:SetScript("OnEvent", function() Soon() end)
end

-- Used by the on/off toggle.
function G.Toggled() Soon() end

-- ---- /gbf gearsetdebug ---------------------------------------------------------

function G.DebugLines()
    local out = {}
    local function add(s) out[#out + 1] = s end
    add("gear-set rings: " .. (G.IsOn() and "on" or "off"))
    pcall(G.Rebuild)
    local es = API()
    add("C_EquipmentSet API: " .. (es and "present" or "MISSING - the feature does nothing") ..
        "; GetItemLocations " .. ((es and type(es.GetItemLocations) == "function") and "yes" or "NO") ..
        ", EquipmentManager_UnpackLocation " .. (type(_G.EquipmentManager_UnpackLocation) == "function" and "yes" or "NO") ..
        ", GetItemIDs " .. ((es and type(es.GetItemIDs) == "function") and "yes" or "NO"))
    if info.error then add("note: " .. info.error) end
    add(string.format("sets: %d%s", info.sets, #info.names > 0 and (" (" .. table.concat(info.names, ", ") .. ")") or ""))
    add(string.format("method: locations + itemIDs (union); %d location match%s, %d itemID entr%s", info.locations,
        info.locations == 1 and "" or "es", info.itemIDs, info.itemIDs == 1 and "y" or "ies"))
    local matched = 0
    for _, bag in ipairs(G.Containers() or {}) do
        local cc = _G.C_Container
        local num = type(cc) == "table" and type(cc.GetContainerNumSlots) == "function" and PlainNumber(select(2, pcall(cc.GetContainerNumSlots, bag))) or 0
        for slot = 1, num do
            local sets = G.SetsFor(bag, slot)
            if sets then
                matched = matched + 1
                local item = SlotItemID(bag, slot)
                add(string.format("  bag %d slot %d: item %s -> %s", bag, slot, tostring(item), table.concat(sets, ", ")))
            end
        end
    end
    add("bag items matched: " .. matched)
    return out
end
