-- GaarBagsForever: RoundBorder, a solid border with rounded corners (since 1.35.0).
-- RoundBorder.Create(parent, thickness, radius, r, g, b, a, layer, sublevel) -> object with
--   :SetShown(on), :Show(), :Hide(), :IsShown(), :SetColor(r, g, b, a), .textures
-- Construction: 4 straight edges shortened by the radius at both ends, plus per corner a pixel
-- staircase quarter ring of `radius` one-pixel-tall rows (SetColorTexture, default BLEND, so no
-- black squares). 4 + 4 * radius textures at most, created once per object and hidden. Same
-- algorithm as GaarBarsForever's GearSets.lua (copied: addons stay independent).
-- Create textures out of combat only; Show/Hide on own textures is fine in combat.
local ADDON_NAME, NS = ...
if type(NS) ~= "table" then NS = {} end

local RB = {}
NS.RoundBorder = RB

RB.RADIUS = 3   -- default corner radius in px (tune here)

local CORNERS = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }

local Methods = {}
local Meta = { __index = Methods }

function Methods:SetShown(on)
    if on then
        for _, t in ipairs(self.textures) do t:Show() end
    else
        for _, t in ipairs(self.textures) do t:Hide() end
    end
    self.shown = on and true or false
end
function Methods:Show() self:SetShown(true) end
function Methods:Hide() self:SetShown(false) end
function Methods:IsShown() return self.shown and true or false end
function Methods:SetColor(r, g, b, a)
    self.color = { r, g, b, a or 1 }
    for _, t in ipairs(self.textures) do t:SetColorTexture(r, g, b, a or 1) end
end

function RB.Create(parent, thickness, radius, r, g, b, a, layer, sublevel)
    if type(parent) ~= "table" or type(parent.CreateTexture) ~= "function" then return nil end
    local t = thickness or 2
    local rad = math.max(0, radius or RB.RADIUS)
    a = a or 1
    local obj = setmetatable({ textures = {}, shown = false, color = { r, g, b, a }, parent = parent }, Meta)
    local function New()
        local tex = parent:CreateTexture(nil, layer or "OVERLAY", nil, sublevel or 0)
        tex:SetColorTexture(r, g, b, a)
        tex:Hide()
        obj.textures[#obj.textures + 1] = tex
        return tex
    end
    local function Span(p1, p2, x1, y1, x2, y2, w, h)
        local tex = New()
        tex:SetPoint(p1, parent, p1, x1, y1)
        tex:SetPoint(p2, parent, p2, x2, y2)
        if w then tex:SetWidth(w) end
        if h then tex:SetHeight(h) end
    end
    -- straight edges, shortened by the radius at both ends
    Span("TOPLEFT", "TOPRIGHT", rad, 0, -rad, 0, nil, t)
    Span("BOTTOMLEFT", "BOTTOMRIGHT", rad, 0, -rad, 0, nil, t)
    Span("TOPLEFT", "BOTTOMLEFT", 0, -rad, 0, rad, t, nil)
    Span("TOPRIGHT", "BOTTOMRIGHT", 0, -rad, 0, rad, t, nil)
    -- corners: per pixel row, the run of cells whose centre lies in the ring [rad - t, rad] around (rad, rad)
    for row = 0, rad - 1 do
        local first, last
        for col = 0, rad - 1 do
            local d = math.sqrt((rad - col - 0.5) ^ 2 + (rad - row - 0.5) ^ 2)
            if d <= rad and d >= rad - t then first = first or col; last = col end
        end
        if first then
            for _, pt in ipairs(CORNERS) do
                local tex = New()
                local sx = pt:find("LEFT") and 1 or -1
                local sy = pt:find("TOP") and -1 or 1
                tex:SetPoint(pt, parent, pt, first * sx, row * sy)
                tex:SetSize(last - first + 1, 1)
            end
        end
    end
    return obj
end
