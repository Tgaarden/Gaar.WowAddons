-- LuaJIT test: GaarBuffsForever 1.13 Alt-click dismissal (Dismiss.lua): a dismissed row stays out
-- until its key is no longer missing (buff gained / member gone), a dismissed header hides the whole
-- section until none of it is missing, expiring rows (no key) are never hidden, the keys leave
-- `missing`, and Clear brings everything back. Run: luajit tools/test/buffs_dismiss_test.lua
local fails, checks = 0, 0
local function eq(n, got, want)
    checks = checks + 1
    if got ~= want then fails = fails + 1; print("FAIL " .. n .. ": got " .. tostring(got) .. " want " .. tostring(want)) end
end
local ns = {}
assert(loadfile("addons/GaarBuffsForever/Dismiss.lua"))("GaarBuffsForever", ns)
local D = ns.Dismiss

local function list(...)
    local entries, missing = {}, {}
    for _, spec in ipairs({ ... }) do
        local sec, key = spec[1], spec[2]
        entries[#entries + 1] = { section = sec, key = key }
        if key then missing[key] = true end
    end
    return entries, missing
end

-- nothing dismissed: same table back
local e, m = list({ "motw", "motw:a" }, { "motw", "motw:b" })
eq("passthrough", D.Apply(e, m), e)

-- row dismissal
D.SetRow("motw:a")
local out
out = D.Apply(list({ "motw", "motw:a" }, { "motw", "motw:b" }))
eq("row hidden, other stays", #out, 1)
eq("the other is b", out[1].key, "motw:b")
e, m = list({ "motw", "motw:a" }, { "motw", "motw:b" })
out = D.Apply(e, m)
eq("key leaves missing (no sound)", m["motw:a"], nil)
eq("other key stays missing", m["motw:b"], true)
-- a gained buff (a is no longer missing, e.g. Gift of the Wild is on) re-arms; missing again shows
out = D.Apply(list({ "motw", "motw:b" }))
eq("a gained: re-armed", D.IsRow("motw:a"), false)
out = D.Apply(list({ "motw", "motw:a" }, { "motw", "motw:b" }))
eq("a missing again: shown", #out, 2)

-- header dismissal
D.SetGroup("motw")
out = D.Apply(list({ "motw", "motw:a" }, { "motw", "motw:b" }, { "thorns", "thorns:a" }))
eq("group hidden, other section stays", #out, 1)
eq("thorns stays", out[1].section, "thorns")
out = D.Apply(list({ "thorns", "thorns:a" }))
eq("group re-armed when none missing", D.IsGroup("motw"), false)
out = D.Apply(list({ "motw", "motw:c" }))
eq("new missing member shows", #out, 1)

-- expiring rows have no key and are never hidden, even under a dismissed group of a similar name
D.SetGroup("motw")
out = D.Apply(list({ "motw", "motw:a" }, { "motw_exp", nil }))
eq("expiring row stays", #out, 1)
eq("it is the expiring one", out[1].section, "motw_exp")

-- fake rows are never touched
D.SetRow("x")
out = D.Apply({ { section = "motw", key = "motw:z", fake = true } }, {})
eq("fake kept", #out, 1)

D.Clear()
eq("clear", D.Any(), false)
print(string.format("%d checks, %d failures", checks, fails))
os.exit(fails == 0 and 0 or 1)
