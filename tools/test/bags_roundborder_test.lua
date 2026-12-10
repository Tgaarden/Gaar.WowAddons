-- LuaJIT test: GaarBagsForever RoundBorder helper. Run: luajit tools/test/bags_roundborder_test.lua (repo root)
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end

local parent = { texs = {} }
function parent:CreateTexture(_, layer, _, sub)
    local t = { layer = layer, sub = sub, shown = true }
    function t:SetColorTexture(r, g, b, a) self.col = { r, g, b, a } end
    function t:SetPoint() end function t:SetSize(w, h) self.w, self.h = w, h end
    function t:SetWidth(w) self.w = w end function t:SetHeight(h) self.h = h end
    function t:Show() self.shown = true end function t:Hide() self.shown = false end
    self.texs[#self.texs + 1] = t
    return t
end

local ns = {}
assert(loadfile("addons/GaarBagsForever/RoundBorder.lua"))("GaarBagsForever", ns)
local RB = ns.RoundBorder
eq(RB.Create(nil, 2, 3, 1, 1, 1, 1, "OVERLAY", 5), nil, "no parent -> nil")

local b = RB.Create(parent, 2, 3, 0.1, 0.2, 0.3, 0.9, "OVERLAY", 5)
eq(#b.textures, 4 + 4 * 3, "texture count 4 + 4*RADIUS (radius 3, thickness 2)")
eq(#parent.texs, 16, "all textures on the parent")
for i, t in ipairs(parent.texs) do
    eq(t.col[1], 0.1, i .. " r"); eq(t.col[2], 0.2, i .. " g"); eq(t.col[3], 0.3, i .. " b"); eq(t.col[4], 0.9, i .. " a")
    eq(t.layer, "OVERLAY", i .. " layer"); eq(t.sub, 5, i .. " sublevel")
    eq(t.shown, false, i .. " hidden at start")
end
eq(parent.texs[1].h, 2, "top edge 2px"); eq(parent.texs[3].w, 2, "left edge 2px")
eq(b:IsShown(), false, "not shown at start")
b:SetShown(true); eq(b:IsShown(), true, "shown")
for i, t in ipairs(parent.texs) do eq(t.shown, true, i .. " shown") end
b:Hide(); for i, t in ipairs(parent.texs) do eq(t.shown, false, i .. " hidden") end
b:Show(); b:SetShown(false); eq(b:IsShown(), false, "SetShown(false)")
b:SetColor(1, 0, 0)
for i, t in ipairs(parent.texs) do eq(t.col[1], 1, i .. " new r"); eq(t.col[4], 1, i .. " new a default 1") end

-- other sizes: radius 0 -> only the 4 edges; thickness >= radius fills the quarter
local p2 = { texs = {}, CreateTexture = parent.CreateTexture }
eq(#RB.Create(p2, 2, 0, 1, 1, 1, 1).textures, 4, "radius 0: 4 edges")

if fails == 0 then print("ok") else print(fails .. " failures"); os.exit(1) end
