-- LuaJIT stub test: GaarWindowsForever error text background geometry.
-- Run: luajit tools/test/windows_errorbg_test.lua   (from the repo root)
local noop = function() end
local G = setmetatable({}, { __index = function(_, k) return _G[k] end })
G._G = G
G.GaarForever = { Num = function(v) return type(v) == "number" and v or nil end, Plain = function(v) return v end,
    IsSecret = function() return false end, InCombat = function() return false end }
G.CreateFrame = function() return setmetatable({}, { __index = function() return noop end }) end
G.hooksecurefunc = noop
local fh = assert(io.open("addons/GaarWindowsForever/ErrorBackground.lua")); local src = fh:read("*a"); fh:close()
local f = assert(loadstring(src, "errbg")); setfenv(f, G); f()
local BG = G.GaarWindowsForeverErrorBG
local B = BG.Boxes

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


-- fallback model: fade
local FA = BG.FadeAlpha
eq("fade visible", FA(1, 2, 3), 1); eq("fade start", FA(2, 2, 3), 1)
eq("fade half", FA(3.5, 2, 3), 0.5); eq("fade gone", FA(5, 2, 3), 0); eq("fade no-fade", FA(2.5, 2, 0), 0)

-- fallback model: prune drops expired and the oldest beyond max lines
local ents = { { t = 0 }, { t = 4 }, { t = 6 }, { t = 7 }, { t = 8 } }
BG.Prune(ents, 9, 2, 3, 3)
eq("prune n", #ents, 3); eq("prune oldest kept", ents[1].t, 6); eq("prune newest", ents[3].t, 8)

-- fallback model: TOP insert, centered; newest on top, rows fontH tall, lineH apart
local p = { left = 100, right = 600, top = 800, bottom = 740, fontH = 16, lineH = 20, insert = "TOP",
    justify = "CENTER", maxLines = 3, visible = 2, fade = 3, now = 10, k = 1, alpha = 1 }
local L = BG.ModelLines({ { t = 9, w = 100 }, { t = 9.5, w = 200 }, { t = 10, w = 300 } }, p)
eq("model n", #L, 3)
eq("model newest top", L[3].top, 800); eq("model newest bottom", L[3].bottom, 784)
eq("model newest left", L[3].left, 200); eq("model newest right", L[3].right, 500)
eq("model mid top", L[2].top, 780); eq("model oldest top", L[1].top, 760)
eq("model oldest left", L[1].left, 300); eq("model alpha", L[1].alpha, 1)
local bx = B(L, 20)
eq("model boxes tile", bx[1].bottom, bx[2].top); eq("model box top", bx[1].top, 820)

-- fading line: alpha follows the fade; an expired one is gone; max lines keeps the newest
L = BG.ModelLines({ { t = 0, w = 50 }, { t = 6.5, w = 50 }, { t = 10, w = 50 } }, p)
eq("model expired dropped", #L, 2); eq("model fading alpha", L[1].alpha, 0.5)
p.maxLines = 1
L = BG.ModelLines({ { t = 9, w = 50 }, { t = 10, w = 70 } }, p)
eq("model max lines", #L, 1); eq("model max keeps newest", L[1].right - L[1].left, 70)
p.maxLines = 3

-- BOTTOM insert, LEFT justify, scale k, secret (no width) = 60% of the frame, clamp to frame
p.insert, p.justify, p.k = "BOTTOM", "LEFT", 2
L = BG.ModelLines({ { t = 9 }, { t = 10, w = 900 } }, p)
eq("bottom newest bottom", L[2].bottom, 1480); eq("bottom newest top", L[2].top, 1512)
eq("bottom older bottom", L[1].bottom, 1520)
eq("left edge", L[1].left, 200); eq("secret width", L[1].right - L[1].left, 600)
eq("clamped width", L[2].right - L[2].left, 1000)
p.justify, p.k = "RIGHT", 1
L = BG.ModelLines({ { t = 10, w = 100 } }, p)
eq("right edge", L[1].right, 600); eq("right left", L[1].left, 500)

if fails == 0 then print("windows_errorbg_test: ok") else os.exit(1) end
