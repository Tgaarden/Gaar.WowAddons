--[[
  GaarBuffsForever - Alt-click dismissal of "Missing X" rows (since 1.13). Session only: nothing
  is saved, a reload or logout brings every row back.

    * Alt-click a row: hides that buff for that unit. Alt-click a header ("Missing Mark of the
      Wild:"): hides the whole group for every unit.
    * A dismissal ends when the row (or, for a header, the whole section) is no longer missing:
      the unit gained the buff (the group version counts, see the modules) or left the group.
      When it is missing again later, it shows again.
    * /gbuff undismiss (or the menu entry) brings everything back at once.

  This file only keeps the sets and filters the entries; the click handlers are in
  GaarBuffsForever.lua. Rows are keyed by the entry key the modules give AddMissing
  ("motw:<guid>", "bless:<guid>:might", ...); a header by its section key ("motw", "bless_might").
]]

local _, ns = ...

local rows, groups = {}, {}     -- entry key / section key -> true

local D = {}
ns.Dismiss = D

function D.SetRow(key) if key then rows[key] = true end end
function D.SetGroup(section) if section then groups[section] = true end end
function D.IsRow(key) return key ~= nil and rows[key] == true end
function D.IsGroup(section) return section ~= nil and groups[section] == true end

function D.Any()
    return next(rows) ~= nil or next(groups) ~= nil
end

function D.Clear()
    rows, groups = {}, {}
end

-- Called with the fresh "missing" entries of one check (before the range filter). First re-arms:
-- a dismissed row that is no longer in the list (buff gained, member gone) and a dismissed group
-- with no row left are forgotten. Then returns the entries without the dismissed ones and takes
-- their keys out of `missing` (so they do not trigger the sound). Expiring rows have no key and
-- are never touched.
function D.Apply(entries, missing)
    if not D.Any() then return entries end
    local presentKey, presentSection = {}, {}
    for _, e in ipairs(entries) do
        if e.key and not e.fake then
            presentKey[e.key] = true
            presentSection[e.section] = true
        end
    end
    for k in pairs(rows) do
        if not presentKey[k] then rows[k] = nil end
    end
    for s in pairs(groups) do
        if not presentSection[s] then groups[s] = nil end
    end
    if not D.Any() then return entries end
    local kept = {}
    for _, e in ipairs(entries) do
        if e.key and not e.fake and (rows[e.key] or groups[e.section]) then
            if missing then missing[e.key] = nil end
        else
            kept[#kept + 1] = e
        end
    end
    return kept
end
