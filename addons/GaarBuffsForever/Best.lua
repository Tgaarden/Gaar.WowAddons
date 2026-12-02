--[[
  GaarBuffsForever - "best spell" choice, shared by every module. Loaded after
  GaarBuffsForever.lua and before the class modules.

  For a buff that comes in a single-target and a group version (Mark of the Wild / Gift of the
  Wild, Fortitude / Prayer of Fortitude, Spirit, Shadow Protection, Arcane Intellect / Brilliance,
  Blessing / Greater Blessing), LEFT-click casts the group version when
    (a) you know it, (b) you are in a party or raid, and (c) its reagent is in your bags
  (a reagent item ID list per family; when the client gives no bag count, the spell's own
  usability, which is false while a reagent is missing), and the option "Prefer group buffs
  automatically" (/gbuff best) is on. Otherwise left-click casts the single-target spell. Right-click
  is always "the other one" (when you know it). The header and the row tooltip name the left-click
  spell. Everything here only picks spell names for a row; the attributes are still set by Layout
  out of combat, and the check itself runs out of combat only.
]]

local _, ns = ...

local B = {}
ns.Best = B

-- The spell's own answer to "can I cast it now": true / false, nil when no API answers. A spell
-- with a missing reagent is not usable.
local function Usable(spell)
    local name = spell and spell.value
    if name == nil then return nil end
    local c = _G.C_Spell
    if type(c) == "table" and type(c.IsSpellUsable) == "function" then
        local ok, usable = pcall(c.IsSpellUsable, name)
        if ok and not ns.Secret(usable) and type(usable) == "boolean" then return usable end
    end
    if type(_G.IsUsableSpell) == "function" then
        local ok, usable = pcall(_G.IsUsableSpell, name)
        if ok and not ns.Secret(usable) and usable ~= nil then return usable and true or false end
    end
    return nil
end

-- Whether the group spell's reagent is in the bags. items: reagent item IDs, any one of which is
-- enough; nil/empty = no known item, ask the spell.
function B.HasReagent(spell, items)
    local answered = false
    for _, item in ipairs(items or {}) do
        local n = ns.BagCount(item)
        if n ~= nil then
            answered = true
            if n > 0 then return true end
        end
    end
    if answered then return false end
    return Usable(spell) == true
end

-- true when left-click should cast the group spell.
function B.Prefer(single, group, items)
    if not ns.On("best") then return false end
    if not (single and single.value ~= nil and group and group.value ~= nil) then return false end
    if not ns.InGroup() then return false end
    return B.HasReagent(group, items)
end

local function GroupNote()
    return ns.InRaid() and " (raid)" or " (party)"
end

-- Sets the left/right-click spells of a row made by MakeEntry for `single`:
--   prefer:  left = group spell (leftText names it), right = the single spell on this member
--   else:    left = the single spell (as MakeEntry made it), right = the group spell when known
--            and in a group
-- groupNote: what to say after the group spell's name ("(party)" by default).
function B.Apply(e, group, prefer, groupNote)
    if not (e and group and group.value ~= nil) then return end
    local note = groupNote or GroupNote()
    if prefer then
        local single, singleLabel = e.spell, e.spellLabel
        e.spell, e.spellLabel = group.value, group.label
        e.rank, e.rankNote = nil, nil
        e.leftText = "Left-click: " .. tostring(group.label) .. note
        e.spell2, e.spell2Label = single, tostring(singleLabel) .. " (this member)"
    elseif ns.InGroup() then
        e.spell2, e.spell2Label = group.value, group.label .. (groupNote or "")
    end
end

-- The header's spell label: the group spell while left-click casts it.
function B.Label(single, group, prefer, fallback)
    if prefer and group and group.label then return group.label end
    return (single and single.label) or fallback
end
