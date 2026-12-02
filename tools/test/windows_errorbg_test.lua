-- LuaJIT stub test: GaarWindowsForever error text background geometry.
-- Run: luajit tools/test/windows_errorbg_test.lua   (from the repo root)
local noop = function() end
local G = setmetatable({}, { __index = function(_, k) return _G[k] end })
G._G = G
G.GaarForever = { Num = function(v) return type(v) == "number" and v or nil end, Plain = function(v) return v end }
G.CreateFrame = function() return setmetatable({}, { __index = function() return noop end }) end
G.hooksecurefunc = noop
local fh = assert(io.open("addons/GaarWindowsForever/ErrorBackground.lua")); local src = fh:read("*a"); fh:close()
local f = assert(loadstring(src, "errbg")); setfenv(f, G); f()
local B = G.GaarWindowsForeverErrorBG.Boxes

local fails = 0
local function eq(name, got, want)
    if got ~= want then fails = fails + 1; print("FAIL " .. name .. ": got " .. tostring(got) .. " want " .. tostring(want)) end
end

eq("empty", #B({}, 20), 0)

-- one line: padded on all sides
local one = B({ { left = 100, right = 200, top = 500, bottom = 480, alpha = 0.7 } }, 20)
eq("one n", #one, 1)
eq("one left", one[1].left, 80); eq("one right", one[1].right, 220)
eq("one top", one[1].top, 520); eq("one bottom", one[1].bottom, 460); eq("one alpha", one[1].alpha, 0.7)

-- two lines (given bottom-first): sorted top to bottom, meet halfway, own widths
local two = B({
    { left = 50, right = 350, top = 480, bottom = 460, alpha = 0.5 },
    { left = 100, right = 200, top = 500, bottom = 480, alpha = 1 },
}, 20)
eq("two n", #two, 2)
eq("two[1] left", two[1].left, 80); eq("two[1] top", two[1].top, 520); eq("two[1] bottom", two[1].bottom, 480)
eq("two[2] left", two[2].left, 30); eq("two[2] right", two[2].right, 370)
eq("two[2] top", two[2].top, 480); eq("two[2] bottom", two[2].bottom, 440); eq("two[2] alpha", two[2].alpha, 0.5)

-- a gap between lines: split at the middle, no overlap, no hole
local gap = B({
    { left = 0, right = 10, top = 100, bottom = 90, alpha = 1 },
    { left = 0, right = 10, top = 70, bottom = 60, alpha = 1 },
}, 20)
eq("gap meet", gap[1].bottom, gap[2].top); eq("gap mid", gap[1].bottom, 80)

-- three lines: boxes tile without overlap
local three = B({
    { left = 0, right = 10, top = 100, bottom = 80, alpha = 1 },
    { left = 0, right = 10, top = 80, bottom = 60, alpha = 1 },
    { left = 0, right = 10, top = 60, bottom = 40, alpha = 1 },
}, 20)
for i = 1, 2 do eq("tile " .. i, three[i].bottom, three[i + 1].top) end
eq("tile top", three[1].top, 120); eq("tile bottom", three[3].bottom, 20)

if fails == 0 then print("windows_errorbg_test: ok") else os.exit(1) end
