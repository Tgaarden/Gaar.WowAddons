--[[
  GaarWindowsForever - ErrorBackground: a dark background behind Blizzard's red error / info text
  (UIErrorsFrame), only while text is shown, only behind the lines that have text, only as wide
  as each line's text, with 20 px of padding around it.

  Nothing of Blizzard's is touched. We own an overlay frame (child of UIParent) and a pool of our
  own textures; UIErrorsFrame is only READ: hooksecurefunc(UIErrorsFrame, "AddMessage") wakes our
  OnUpdate, which reads the shown lines (visibleLines, else the fontstring pool, else the frame's
  regions), converts each line's text rect to our coordinate space and lays out one box per line.

  Geometry (pure, tested headless): Boxes(lines, pad) - every box is the line's text width + pad
  on each side; the topmost box reaches pad above its line, the bottom one pad below; between two
  adjacent lines the boxes meet halfway, so they never overlap (an overlap would double the
  opacity). The result is a stepped shape hugging the text.

  /gwf errors bg on|off      /gwf errors opacity <0-100>
  Saved in GaarWindowsForeverDB.errors: bgOff (true = off, default on), opacity (0-100, default 50).
]]

local _G = _G
local BF = _G.GaarForever
local Num, Plain = BF.Num, BF.Plain

local PAD = 20
local DEFAULT_OPACITY = 50
local THROTTLE = 1 / 30
local IDLE_STOP = 0.4 -- seconds without a visible line before the OnUpdate stops

local overlay, textures, running, idle, acc, hooked
local STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ccffGaarWindowsForever|r: " .. msg)
end

local function DB()
    local root = _G.GaarWindowsForeverDB
    return type(root) == "table" and type(root.errors) == "table" and root.errors or nil
end

local function IsOn()
    local db = DB()
    return not (db and db.bgOff)
end

local function Opacity()
    local db = DB()
    local o = db and Num(tonumber(db.opacity))
    if not o then return DEFAULT_OPACITY end
    return math.min(100, math.max(0, o))
end

-- ---------------------------------------------------------------------------
-- Geometry (pure). lines = { { left, right, top, bottom, alpha }, ... } in any order, one
-- coordinate space, y up. Returns boxes top to bottom: { left, right, top, bottom, alpha }.
-- ---------------------------------------------------------------------------

local function Boxes(lines, pad)
    local sorted = {}
    for i, l in ipairs(lines) do sorted[i] = l end
    table.sort(sorted, function(a, b)
        if a.top ~= b.top then return a.top > b.top end
        return a.left < b.left
    end)
    local out, n = {}, #sorted
    for i, l in ipairs(sorted) do
        local top = l.top + pad
        local bottom = l.bottom - pad
        if i > 1 then top = (sorted[i - 1].bottom + l.top) / 2 end
        if i < n then bottom = (l.bottom + sorted[i + 1].top) / 2 end
        out[i] = { left = l.left - pad, right = l.right + pad, top = top, bottom = bottom, alpha = l.alpha }
    end
    return out
end

-- ---------------------------------------------------------------------------
-- Reading UIErrorsFrame (read only)
-- ---------------------------------------------------------------------------

local function Candidates(f)
    local list, seen = {}, {}
    local function add(fs)
        if type(fs) == "table" and not seen[fs] and type(fs.GetText) == "function" then
            seen[fs] = true
            list[#list + 1] = fs
        end
    end
    local vl = f.visibleLines
    if type(vl) == "table" then
        for _, fs in ipairs(vl) do add(fs) end
    end
    if #list == 0 then
        local pool = f.fontStringPool
        if type(pool) == "table" and type(pool.EnumerateActive) == "function" then
            local ok = pcall(function() for fs in pool:EnumerateActive() do add(fs) end end)
            if not ok then list = {}; seen = {} end
        end
    end
    if #list == 0 and type(f.GetRegions) == "function" then
        for _, r in ipairs({ f:GetRegions() }) do
            if type(r) == "table" and type(r.GetObjectType) == "function" and r:GetObjectType() == "FontString" then add(r) end
        end
    end
    return list
end

-- One shown line -> { left, right, top, bottom, alpha } in the overlay's units, or nil.
local function ReadLine(fs, k)
    if Plain(fs:IsShown()) ~= true then return nil end
    local text = fs:GetText()
    local plain = Plain(text)
    if plain ~= nil and (type(plain) ~= "string" or plain == "") then return nil end
    local alpha = Num(fs:GetEffectiveAlpha())
    if not alpha or alpha <= 0.01 then return nil end
    local l, r, t, b = Num(fs:GetLeft()), Num(fs:GetRight()), Num(fs:GetTop()), Num(fs:GetBottom())
    if not (l and r and t and b) then return nil end
    local w = Num(fs:GetStringWidth())
    if not w or w <= 0 then return nil end
    local boxW = r - l
    if boxW > 0 and w > boxW then w = boxW end
    local just = Plain(fs:GetJustifyH()) or "CENTER"
    local tl
    if just == "LEFT" then tl = l
    elseif just == "RIGHT" then tl = r - w
    else tl = (l + r) / 2 - w / 2 end
    return { left = tl * k, right = (tl + w) * k, top = t * k, bottom = b * k, alpha = math.min(1, alpha) }
end

local function ReadLines()
    local f = _G.UIErrorsFrame
    if not f or not overlay then return {} end
    local out = {}
    local ok = pcall(function()
        for _, fs in ipairs(Candidates(f)) do
            local es = Num(fs:GetEffectiveScale())
            local os = Num(overlay:GetEffectiveScale())
            if es and os and os > 0 then
                local line = ReadLine(fs, es / os)
                if line then out[#out + 1] = line end
            end
        end
    end)
    if not ok then return {} end
    return out
end

-- ---------------------------------------------------------------------------
-- Drawing
-- ---------------------------------------------------------------------------

local function Tex(i)
    local t = textures[i]
    if not t then
        t = overlay:CreateTexture(nil, "BACKGROUND")
        t:SetTexture("Interface\\Buttons\\WHITE8X8")
        textures[i] = t
    end
    return t
end

local function HideAll(from)
    for i = from or 1, #textures do textures[i]:Hide() end
end

local function Draw()
    local boxes = IsOn() and Boxes(ReadLines(), PAD) or {}
    local op = Opacity() / 100
    for i, b in ipairs(boxes) do
        local t = Tex(i)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", b.left, b.top)
        t:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", b.right, b.bottom)
        t:SetVertexColor(0, 0, 0, b.alpha * op)
        t:Show()
    end
    HideAll(#boxes + 1)
    return #boxes
end

local function PlaceBelowText()
    local f = _G.UIErrorsFrame
    if not f or not overlay then return end
    local strata = Plain(f:GetFrameStrata()) or "DIALOG"
    local level = Num(f:GetFrameLevel()) or 0
    if level - 1 > 0 then
        overlay:SetFrameStrata(strata)
        overlay:SetFrameLevel(level - 1)
    else
        local idx = 1
        for i, s in ipairs(STRATA) do if s == strata then idx = i end end
        overlay:SetFrameStrata(STRATA[math.max(1, idx - 1)])
        overlay:SetFrameLevel(1)
    end
end

local function Stop()
    running = false
    overlay:SetScript("OnUpdate", nil)
    HideAll()
end

local function OnUpdate(_, elapsed)
    acc = acc + elapsed
    if acc < THROTTLE then return end
    local dt = acc
    acc = 0
    if Draw() > 0 then idle = 0
    else
        idle = idle + dt
        if idle >= IDLE_STOP then Stop() end
    end
end

local function Kick()
    if not overlay or not IsOn() then return end
    idle, acc = 0, THROTTLE
    if not running then
        running = true
        PlaceBelowText()
        overlay:SetScript("OnUpdate", OnUpdate)
    end
end

local function SetOn(on)
    local db = DB()
    if not db then return end
    db.bgOff = (not on) or nil
    if not on and overlay and running then Stop() end
    Print("Error text background: " .. (on and "on" or "off") .. ".")
end

local function SetOpacity(v)
    local db = DB()
    v = Num(tonumber(v))
    if not db or not v then return false end
    db.opacity = math.min(100, math.max(0, math.floor(v + 0.5)))
    Kick()
    return true
end

local function Build()
    if overlay or not _G.UIParent then return end
    overlay = CreateFrame("Frame", "GaarWindowsForeverErrorBackground", UIParent)
    overlay:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
    overlay:SetSize(1, 1)
    overlay:EnableMouse(false)
    textures, running, idle, acc = {}, false, 0, 0
end

local function Hook()
    local f = _G.UIErrorsFrame
    if hooked or not f then return end
    hooked = true
    hooksecurefunc(f, "AddMessage", function() Kick() end)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(_, _, name)
    if name ~= "GaarWindowsForever" then return end
    Build()
    Hook()
end)

_G.GaarWindowsForeverErrorBG = {
    Boxes = Boxes,
    IsOn = IsOn,
    SetOn = SetOn,
    Opacity = Opacity,
    SetOpacity = SetOpacity,
    Slash = function(arg)
        arg = (arg or ""):lower()
        local sub, rest = arg:match("^(%S+)%s*(.*)$")
        if sub == "bg" then
            if rest == "on" then SetOn(true)
            elseif rest == "off" then SetOn(false)
            else Print("Error text background is " .. (IsOn() and "on" or "off") .. ". /gwf errors bg on|off") end
        elseif sub == "opacity" then
            if SetOpacity(rest) then Print("Error text background opacity: " .. Opacity() .. "%.")
            else Print("Background opacity is " .. Opacity() .. "%. /gwf errors opacity <0-100>") end
        end
    end,
}
