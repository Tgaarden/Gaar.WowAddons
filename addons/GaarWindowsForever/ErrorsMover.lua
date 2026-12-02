--[[
  GaarWindowsForever - ErrorsMover: move (and scale) Blizzard's red error / info message text
  (UIErrorsFrame: "Out of range.", "Not enough mana", quest progress ...).

  Our own invisible holder frame carries the saved account-wide position; UIErrorsFrame is
  anchored TOP to the holder's TOP. Nothing of Blizzard's is replaced: UIErrorsFrame is not
  reparented, its strata and scripts are untouched, and it is only ever touched out of combat.
  After anything may have re-anchored it (hooksecurefunc on its SetPoint, PLAYER_ENTERING_WORLD,
  UI_SCALE_CHANGED, DISPLAY_SIZE_CHANGED) the anchor is put back. Until the user has moved it,
  Blizzard's default anchor is left alone. Reset puts back the anchor captured before the first
  change.

  /gwf errors            toggle unlock (a labelled box to drag; right-click locks)
  /gwf errors on|off     the option "Move error messages"
  /gwf errors reset      Blizzard's position and 100% scale
  Ctrl + mouse wheel over the unlocked box scales the text (50-200%).

  /gwf errors bg on|off, /gwf errors opacity <0-100>, /gwf errors debug|test: the text background,
  see ErrorBackground.lua

  Saved in GaarWindowsForeverDB.errors = { point, relPoint, x, y, scale, off, bgOff, opacity }.
]]

local _G = _G
local BF = _G.GaarForever
local InCombat, Num = BF.InCombat, BF.Num

local MIN_SCALE, MAX_SCALE, STEP = 0.5, 2.0, 0.05
local KEYS = { point = true, relPoint = true, x = true, y = true, scale = true, off = true, bgOff = true, opacity = true }

local db            -- GaarWindowsForeverDB.errors, bound at ADDON_LOADED
local orig          -- { points = { {point, rel, relPoint, x, y}, ... }, scale = n }
local holder        -- our mover frame
local applying      -- re-entrancy flag for the SetPoint hook
local pending       -- waiting for combat to end
local unlocked
local hooked

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ccffGaarWindowsForever|r: " .. msg)
end

local function Frame() return _G.UIErrorsFrame end

local function Active()
    return db and not db.off and db.point ~= nil
end

local function Capture()
    local f = Frame()
    if orig or not f then return end
    orig = { points = {}, scale = f:GetScale() }
    for i = 1, f:GetNumPoints() do
        orig.points[i] = { f:GetPoint(i) }
    end
end

local function Restore()
    local f = Frame()
    if not f or not orig then return end
    applying = true
    f:ClearAllPoints()
    for _, p in ipairs(orig.points) do f:SetPoint(p[1], p[2], p[3], p[4], p[5]) end
    f:SetScale(orig.scale or 1)
    applying = false
end

local function PlaceHolder()
    if not holder or not db or not db.point then return end
    holder:ClearAllPoints()
    holder:SetPoint(db.point, UIParent, db.relPoint or db.point, db.x or 0, db.y or 0)
end

local function Apply()
    local f = Frame()
    if not f or not db then return end
    if InCombat() then pending = true; return end
    pending = false
    Capture()
    if not Active() then
        if orig and db.off then Restore() end
        return
    end
    PlaceHolder()
    applying = true
    f:ClearAllPoints()
    f:SetPoint("TOP", holder, "TOP", 0, 0)
    f:SetScale(db.scale or 1)
    applying = false
end

local function Hook()
    local f = Frame()
    if hooked or not f then return end
    hooked = true
    hooksecurefunc(f, "SetPoint", function()
        if applying or not Active() then return end
        Apply()
    end)
end

local function SetUnlocked(on)
    if not holder then return end
    unlocked = on and true or false
    if unlocked then
        local f = Frame()
        Capture()
        if not (db.point and not db.off) and f then
            -- show the box where Blizzard puts the text now
            local cx, top = Num(f:GetCenter()), Num(f:GetTop())
            local es = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
            if cx and top then
                holder:ClearAllPoints()
                holder:SetPoint("TOP", UIParent, "BOTTOMLEFT", cx * es, top * es)
            end
        else
            PlaceHolder()
        end
        holder:EnableMouse(true)
        holder.bg:Show(); holder.label:Show()
        Print("Error messages unlocked: drag the box to move, Ctrl + wheel to scale, right-click to lock.")
    else
        holder:EnableMouse(false)
        holder.bg:Hide(); holder.label:Hide()
        Print("Error messages locked.")
    end
end

local function Save()
    local point, _, relPoint, x, y = holder:GetPoint(1)
    if not point then return end
    db.point, db.relPoint, db.x, db.y = point, relPoint, x, y
    db.off = nil
    Apply()
end

local function Reset(quiet)
    if not db then return end
    db.point, db.relPoint, db.x, db.y, db.scale = nil, nil, nil, nil, nil
    if InCombat() then
        pending = true
    else
        Capture()
        Restore()
    end
    if unlocked then SetUnlocked(false) end
    if not quiet then Print("Error text position and scale reset to Blizzard's.") end
end

local function SetOn(on)
    if not db then return end
    db.off = (not on) or nil
    Apply()
    Print("Move error messages: " .. (on and "on" or "off") .. ".")
end

local function BuildHolder()
    holder = CreateFrame("Frame", "GaarWindowsForeverErrorsHolder", UIParent)
    holder:SetSize(512, 60)
    holder:SetPoint("TOP", UIParent, "TOP", 0, -122)
    holder:SetClampedToScreen(true)
    holder:SetMovable(true)
    holder:EnableMouse(false)
    holder:RegisterForDrag("LeftButton")
    holder:EnableMouseWheel(true)
    holder.bg = holder:CreateTexture(nil, "BACKGROUND")
    holder.bg:SetAllPoints()
    holder.bg:SetColorTexture(0.8, 0.1, 0.1, 0.35)
    holder.label = holder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    holder.label:SetPoint("CENTER")
    holder.label:SetText("Error messages - drag to move, right-click to lock")
    holder.bg:Hide(); holder.label:Hide()
    holder:SetScript("OnDragStart", function(self) if unlocked then self:StartMoving() end end)
    holder:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); if unlocked then Save() end end)
    holder:SetScript("OnMouseUp", function(_, button) if button == "RightButton" and unlocked then SetUnlocked(false) end end)
    holder:SetScript("OnMouseWheel", function(_, delta)
        if not unlocked or not IsControlKeyDown() then return end
        local s = (db.scale or 1) + (delta > 0 and STEP or -STEP)
        db.scale = math.min(MAX_SCALE, math.max(MIN_SCALE, math.floor(s * 100 + 0.5) / 100))
        if not db.point then Save() else Apply() end
    end)
end

local function Bind()
    if type(_G.GaarWindowsForeverDB) ~= "table" then return end
    local root = _G.GaarWindowsForeverDB
    if type(root.errors) ~= "table" then root.errors = {} end
    db = root.errors
    for k in pairs(db) do if not KEYS[k] then db[k] = nil end end
    if type(db.point) ~= "string" or not Num(db.x) or not Num(db.y) then
        db.point, db.relPoint, db.x, db.y = nil, nil, nil, nil
    end
    if type(db.relPoint) ~= "string" then db.relPoint = db.point end
    db.scale = Num(tonumber(db.scale)) and math.min(MAX_SCALE, math.max(MIN_SCALE, tonumber(db.scale))) or nil
    if db.off ~= true then db.off = nil end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("UI_SCALE_CHANGED")
ev:RegisterEvent("DISPLAY_SIZE_CHANGED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= "GaarWindowsForever" then return end
        Bind()
        BuildHolder()
        Capture()
        Hook()
        Apply()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pending then Apply() end
    elseif db then
        Hook()
        Apply()
    end
end)

_G.GaarWindowsForeverErrors = {
    Reset = Reset,
    SetOn = SetOn,
    IsOn = function() return db ~= nil and not db.off end,
    IsMoved = function() return db ~= nil and db.point ~= nil end,
    Toggle = function() if db then SetUnlocked(not unlocked) end end,
    Slash = function(arg)
        arg = (arg or ""):lower()
        if not db then Print("not loaded yet."); return end
        if arg:match("^bg") or arg:match("^opacity") or arg == "debug" or arg == "test" then
            if _G.GaarWindowsForeverErrorBG then _G.GaarWindowsForeverErrorBG.Slash(arg) end
        elseif arg == "on" then SetOn(true)
        elseif arg == "off" then SetOn(false)
        elseif arg == "reset" then Reset()
        else SetUnlocked(not unlocked) end
    end,
}
