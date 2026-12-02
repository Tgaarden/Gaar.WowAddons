--[[
  GaarWindowsForever - ErrorBackground: a dark background behind Blizzard's red error / info text
  (UIErrorsFrame), only while text is shown, only behind the lines that have text, only as wide
  as each line's text, with 20 px of padding around it.

  Nothing of Blizzard's is touched. We own an overlay frame (child of UIParent, always shown; only
  its textures are hidden) and a pool of our own textures; UIErrorsFrame is only READ.

  What wakes the drawing (any one is enough): our own UI_ERROR_MESSAGE / UI_INFO_MESSAGE events,
  and hooksecurefunc(UIErrorsFrame, "AddMessage"). While anything may be on screen an OnUpdate
  (30 per second) lays out one box per line; it stops by itself once nothing is left.

  Where the lines come from, in order of preference:
    1. Blizzard's own fontstrings, when readable: visibleLines, the fontstring pool, the frame's
       FontString regions (ScrollingMessageFrame-style internals).
    2. A model of our own (UIErrorsFrame is a native MessageFrame, whose lines are not exposed
       that way, so 1 can find nothing). From the hook and the events we know each message's
       text and time; its width is measured with our own invisible FontString in UIErrorsFrame's
       font, lines stack from the frame's insert edge (GetInsertMode, TOP by default) per
       GetJustifyH, at most GetMaxLines() lines (else as many as fit, else 3), and each expires
       after GetTimeVisible() + GetFadeDuration() (fallbacks 2 s + 3 s) with the same fade. A line
       whose message ID gives a real fontstring (GetFontStringByID) uses that fontstring's rect.
       Secret text cannot be measured: 60% of the frame width is used.
  A repeated error that Blizzard does not add again (it only restarts its fade) restarts ours too.
  An event whose message never reaches AddMessage is added from the event only until the hook has
  been seen following an event (then Blizzard chose not to show it).

  Geometry (pure, tested headless): Boxes(lines, pad) - every box is the line's text width + pad
  on each side; the topmost box reaches pad above its line, the bottom one pad below; between two
  adjacent lines the boxes meet halfway, so they never overlap (an overlap would double the
  opacity). The result is a stepped shape hugging the text. FadeAlpha / Prune / ModelLines are
  the model's pure parts.

  /gwf errors bg on|off      /gwf errors opacity <0-100>
  /gwf errors debug          what the background sees (source, lines, frames, hook and events)
  /gwf errors test           three sample lines in the error text (out of combat)
  Saved in GaarWindowsForeverDB.errors: bgOff (true = off, default on), opacity (0-100, default 50).
]]

local _G = _G
local BF = _G.GaarForever
local Num, Plain, IsSecret, InCombat = BF.Num, BF.Plain, BF.IsSecret, BF.InCombat

local PAD = 20
local DEFAULT_OPACITY = 50
local THROTTLE = 1 / 30
local IDLE_STOP = 0.4 -- seconds without a box (and an empty model) before the OnUpdate stops
local DEF_VISIBLE, DEF_FADE, DEF_MAXLINES, DEF_FONTSIZE = 2, 3, 3, 16
local SECRET_FRAC = 0.6 -- width of a line whose text is secret, as a share of the frame width
local MAX_MODEL = 20

local overlay, textures, measure, running, idle, acc, hooked
local model, pending = {}, {}
-- what /gwf errors debug prints
local dbg = { hook = 0, hookT = nil, hookFollows = 0, evError = 0, evInfo = 0, source = "-", count = 0,
    byId = 0, err = nil, added = 0, refreshed = 0, skipped = 0 }
local STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ccffGaarWindowsForever|r: " .. msg)
end

local function Now()
    local t = type(_G.GetTime) == "function" and Num(_G.GetTime())
    return t or 0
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

-- obj:method(...) when the method exists and does not error, else nil. Read-only calls only.
local function Call(obj, method, ...)
    if type(obj) ~= "table" then return nil end
    local fn = obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, obj, ...)
    if not ok then dbg.err = method .. ": " .. tostring(a); return nil end
    return a, b, c, d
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
-- The model (pure parts). entries = { { t = time added or restarted, w = text width or nil } },
-- oldest first.
-- ---------------------------------------------------------------------------

-- 1 while visible, then a linear fade to 0 over `fade` seconds.
local function FadeAlpha(age, visible, fade)
    if age < 0 then age = 0 end
    if age <= visible then return 1 end
    if fade <= 0 then return 0 end
    local a = 1 - (age - visible) / fade
    return a > 0 and a or 0
end

-- Drops expired entries and the oldest beyond maxLines (in place).
local function Prune(entries, now, visible, fade, maxLines)
    local i = 1
    while i <= #entries do
        if FadeAlpha(now - entries[i].t, visible, fade) <= 0 then table.remove(entries, i)
        else i = i + 1 end
    end
    while #entries > maxLines do table.remove(entries, 1) end
end

-- One line per live entry, in the frame's units times p.k:
-- p = { left, right, top, bottom (the frame's rect), fontH, lineH, insert ("TOP"|"BOTTOM"),
--       justify ("LEFT"|"CENTER"|"RIGHT"), maxLines, visible, fade, now, k, alpha }
-- The newest line sits at the insert edge. Each line carries .e = its entry.
local function ModelLines(entries, p)
    local live = {}
    for _, e in ipairs(entries) do
        local a = FadeAlpha(p.now - e.t, p.visible, p.fade)
        if a > 0.01 then live[#live + 1] = { e = e, a = a } end
    end
    while #live > p.maxLines do table.remove(live, 1) end
    local out, n = {}, #live
    local fw = p.right - p.left
    local k = p.k or 1
    for i, L in ipairs(live) do
        local row = n - i
        local top, bottom
        if p.insert == "BOTTOM" then
            bottom = p.bottom + row * p.lineH
            top = bottom + p.fontH
        else
            top = p.top - row * p.lineH
            bottom = top - p.fontH
        end
        local w = L.e.w or (fw > 0 and fw * SECRET_FRAC or 200)
        if fw > 0 and w > fw then w = fw end
        local left
        if p.justify == "LEFT" then left = p.left
        elseif p.justify == "RIGHT" then left = p.right - w
        else left = (p.left + p.right) / 2 - w / 2 end
        out[#out + 1] = { left = left * k, right = (left + w) * k, top = top * k, bottom = bottom * k,
            alpha = math.min(1, L.a * (p.alpha or 1)), e = L.e }
    end
    return out
end

-- ---------------------------------------------------------------------------
-- Reading UIErrorsFrame (read only)
-- ---------------------------------------------------------------------------

-- Blizzard's own line fontstrings, if this frame exposes them; and which internal gave them.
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
        if #list > 0 then return list, "visibleLines" end
    end
    local pool = f.fontStringPool
    if type(pool) == "table" and type(pool.EnumerateActive) == "function" then
        local ok = pcall(function() for fs in pool:EnumerateActive() do add(fs) end end)
        if not ok then list, seen = {}, {} end
        if #list > 0 then return list, "pool" end
    end
    if type(f.GetRegions) == "function" then
        local ok, regions = pcall(function() return { f:GetRegions() } end)
        if ok then
            for _, r in ipairs(regions) do
                if Plain(Call(r, "GetObjectType")) == "FontString" then add(r) end
            end
        end
        if #list > 0 then return list, "regions" end
    end
    return list, nil
end

-- One shown fontstring -> { left, right, top, bottom, alpha } in the overlay's units, or nil.
local function ReadLine(fs, f)
    local vis = Call(fs, "IsVisible")
    if vis == nil then vis = Call(fs, "IsShown") end
    if Plain(vis) ~= true then return nil end
    local plain = Plain(Call(fs, "GetText"))
    if plain ~= nil and (type(plain) ~= "string" or plain == "") then return nil end
    local alpha = Num(Call(fs, "GetEffectiveAlpha"))
    if not alpha then
        alpha = (Num(Call(fs, "GetAlpha")) or 1) * (Num(Call(f, "GetEffectiveAlpha")) or 1)
    end
    if alpha <= 0.01 then return nil end
    local l, r = Num(Call(fs, "GetLeft")), Num(Call(fs, "GetRight"))
    local t, b = Num(Call(fs, "GetTop")), Num(Call(fs, "GetBottom"))
    if not (l and r and t and b) then return nil end
    local w = Num(Call(fs, "GetStringWidth"))
    if not w or w <= 0 then return nil end
    local es = Num(Call(fs, "GetEffectiveScale")) or Num(Call(f, "GetEffectiveScale"))
    local os = Num(Call(overlay, "GetEffectiveScale"))
    if not (es and os and os > 0) then return nil end
    local k = es / os
    local boxW = r - l
    if boxW > 0 and w > boxW then w = boxW end
    local just = Plain(Call(fs, "GetJustifyH")) or "CENTER"
    local tl
    if just == "LEFT" then tl = l
    elseif just == "RIGHT" then tl = r - w
    else tl = (l + r) / 2 - w / 2 end
    return { left = tl * k, right = (tl + w) * k, top = t * k, bottom = b * k, alpha = math.min(1, alpha) }
end

local function ReadReal(f)
    local list, src = Candidates(f)
    local out = {}
    for _, fs in ipairs(list) do
        local line = ReadLine(fs, f)
        if line then out[#out + 1] = line end
    end
    return out, src
end

-- UIErrorsFrame's settings, each with a fallback.
local function Params(f)
    local font, size, flags = Call(f, "GetFont")
    font, size, flags = Plain(font), Num(size), Plain(flags)
    local insert = Plain(Call(f, "GetInsertMode"))
    insert = (type(insert) == "string" and insert:upper() == "BOTTOM") and "BOTTOM" or "TOP"
    local justify = Plain(Call(f, "GetJustifyH"))
    justify = (justify == "LEFT" or justify == "RIGHT") and justify or "CENTER"
    local visible = Num(Call(f, "GetTimeVisible"))
    local fade = Num(Call(f, "GetFadeDuration"))
    local maxLines = Num(Call(f, "GetMaxLines"))
    return {
        font = type(font) == "string" and font or nil,
        size = (size and size > 0) and size or DEF_FONTSIZE,
        flags = type(flags) == "string" and flags or "",
        spacing = Num(Call(f, "GetSpacing")) or 0, insert = insert, justify = justify,
        visible = (visible and visible > 0) and visible or DEF_VISIBLE,
        fade = (fade and fade >= 0) and fade or DEF_FADE,
        maxLines = (maxLines and maxLines >= 1) and math.floor(maxLines) or nil,
    }
end

-- Our invisible FontString set to UIErrorsFrame's font; true when it is usable.
local function SetMeasureFont(f, pr)
    if not measure then return false end
    local key = tostring(pr.font) .. "|" .. pr.size .. "|" .. pr.flags
    if measure.key == key then return true end
    local ok, res = false, nil
    if pr.font then ok, res = pcall(measure.SetFont, measure, pr.font, pr.size, pr.flags) end
    ok = ok and res ~= false
    if not ok then
        local fo = Call(f, "GetFontObject") or _G.ErrorFont or _G.GameFontNormalLarge
        ok = fo and pcall(measure.SetFontObject, measure, fo) or false
    end
    measure.key = ok and key or nil
    return ok
end

-- Width of an entry's text in UIErrorsFrame's units, or nil (secret, or cannot measure).
local function Measure(e, f, pr)
    if e.secret or type(e.text) ~= "string" then return nil end
    if not SetMeasureFont(f, pr) then return nil end
    if e.wKey == measure.key then return e.w end
    measure:SetText(e.text)
    local w = Num(measure:GetStringWidth())
    measure:SetText("")
    e.w, e.wKey = (w and w > 0) and w or nil, measure.key
    return e.w
end

local function FontHeight(f, pr)
    if SetMeasureFont(f, pr) then
        measure:SetText("Ag")
        local h = Num(measure:GetStringHeight())
        measure:SetText("")
        if h and h > 0 then return math.max(h, pr.size) end
    end
    return pr.size
end

-- Settings + line metrics, and the model pruned to what can still be on screen.
local function Layout(f, now)
    local pr = Params(f)
    pr.fontH = FontHeight(f, pr)
    pr.lineH = pr.fontH + pr.spacing
    pr.l, pr.r = Num(Call(f, "GetLeft")), Num(Call(f, "GetRight"))
    pr.t, pr.b = Num(Call(f, "GetTop")), Num(Call(f, "GetBottom"))
    if not pr.maxLines then
        local fit = (pr.t and pr.b and pr.lineH > 0) and math.floor((pr.t - pr.b) / pr.lineH + 0.01) or 0
        pr.maxLines = (fit >= 1 and fit <= 10) and fit or DEF_MAXLINES
    end
    Prune(model, now, pr.visible, pr.fade, pr.maxLines)
    return pr
end

local function ReadModel(f, pr, now)
    dbg.byId = 0
    if #model == 0 then return {} end
    if not (pr.l and pr.r and pr.t and pr.b) then dbg.err = "UIErrorsFrame rect not readable"; return {} end
    if Plain(Call(f, "IsVisible")) == false then return {} end
    local fscale = Num(Call(f, "GetEffectiveScale"))
    local oscale = Num(Call(overlay, "GetEffectiveScale"))
    if not (fscale and oscale and oscale > 0) then return {} end
    for _, e in ipairs(model) do Measure(e, f, pr) end
    local lines = ModelLines(model, {
        left = pr.l, right = pr.r, top = pr.t, bottom = pr.b, fontH = pr.fontH, lineH = pr.lineH,
        insert = pr.insert, justify = pr.justify, maxLines = pr.maxLines, visible = pr.visible,
        fade = pr.fade, now = now, k = fscale / oscale, alpha = Num(Call(f, "GetEffectiveAlpha")) or 1,
    })
    -- a line Blizzard hands us by its message ID: use that fontstring's real rect
    if type(f.GetFontStringByID) == "function" then
        for i, l in ipairs(lines) do
            if l.e.id then
                local real = ReadLine(Call(f, "GetFontStringByID", l.e.id), f)
                if real then lines[i] = real; dbg.byId = dbg.byId + 1 end
            end
        end
    end
    return lines
end

-- ---------------------------------------------------------------------------
-- Model input: the AddMessage hook and our events
-- ---------------------------------------------------------------------------

local function Same(e, text, id)
    if id and e.id then return e.id == id end
    return type(text) == "string" and e.text == text
end

local function FindEntry(text, id)
    for i = #model, 1, -1 do
        if Same(model[i], text, id) then return model[i] end
    end
end

local function AddEntry(text, id, now)
    local secret = text ~= nil and IsSecret(text)
    local e = { t = now, id = id, secret = secret or nil,
        text = (not secret and type(text) == "string") and text or nil }
    if id then
        for i = #model, 1, -1 do
            if model[i].id == id then table.remove(model, i) end
        end
    end
    model[#model + 1] = e
    while #model > MAX_MODEL do table.remove(model, 1) end
    dbg.added = dbg.added + 1
end

-- Our events, resolved one update later (after Blizzard's own handler has run too).
local function Resolve()
    for i = 1, #pending do
        local p = pending[i]
        local e = FindEntry(p.text, p.id)
        local viaHook = dbg.hookT == p.t or dbg.hook > p.hooks
        if viaHook then dbg.hookFollows = dbg.hookFollows + 1 end
        if e then
            -- already shown: a repeat restarts the line's fade (Blizzard does the same)
            if e.t < p.t then e.t = p.t; dbg.refreshed = dbg.refreshed + 1 end
        elseif viaHook then
            -- the hook has it
        elseif dbg.hookFollows == 0 then
            AddEntry(p.text, p.id, p.t) -- the hook is bypassed on this client: the event is all we get
        else
            dbg.skipped = dbg.skipped + 1 -- Blizzard chose not to show this one
        end
        pending[i] = nil
    end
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

local function Collect()
    local f = _G.UIErrorsFrame
    if not f or not overlay then return {} end
    local now = Now()
    Resolve()
    local okL, pr = pcall(Layout, f, now)
    local ok, lines, src = pcall(ReadReal, f)
    if ok and #lines > 0 then
        dbg.source = src or "?"
        return lines
    end
    if not ok then dbg.err = "real: " .. tostring(lines) end
    if not okL then dbg.err = "layout: " .. tostring(pr); return {} end
    local okM, mlines = pcall(ReadModel, f, pr, now)
    if not okM then dbg.err = "model: " .. tostring(mlines); return {} end
    dbg.source = dbg.byId > 0 and "model+byID" or "model"
    return mlines
end

local function Draw()
    if not IsOn() then
        model, pending = {}, {}
        HideAll()
        return 0
    end
    local boxes = Boxes(Collect(), PAD)
    dbg.count = #boxes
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
    local strata = Plain(Call(f, "GetFrameStrata")) or "DIALOG"
    local level = Num(Call(f, "GetFrameLevel")) or 0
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
        if idle >= IDLE_STOP and #model == 0 and #pending == 0 then Stop() end
    end
end

local function Kick()
    if not overlay or not IsOn() then return end
    idle, acc = 0, THROTTLE
    if not overlay:IsShown() then overlay:Show() end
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
    overlay:Show()
    measure = overlay:CreateFontString(nil, "ARTWORK")
    measure:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", 0, 0)
    measure:SetAlpha(0)
    textures, running, idle, acc = {}, false, 0, 0
end

local function OnAddMessage(_, text, _, _, _, _, id)
    dbg.hook = dbg.hook + 1
    local now = Now()
    dbg.hookT = now
    if not overlay or not IsOn() then return end
    AddEntry(text, Num(id), now)
    Kick()
end

local function Hook()
    local f = _G.UIErrorsFrame
    if hooked or not f then return end
    hooked = true
    hooksecurefunc(f, "AddMessage", function(...)
        local ok, err = pcall(OnAddMessage, ...)
        if not ok then dbg.err = "hook: " .. tostring(err) end
    end)
end

local function OnMessageEvent(event, id, text)
    if event == "UI_ERROR_MESSAGE" then dbg.evError = dbg.evError + 1 else dbg.evInfo = dbg.evInfo + 1 end
    if not overlay or not IsOn() then return end
    pending[#pending + 1] = { t = Now(), id = Num(id), hooks = dbg.hook,
        text = (not IsSecret(text) and type(text) == "string") and text or nil }
    Kick()
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
pcall(ev.RegisterEvent, ev, "UI_ERROR_MESSAGE")
pcall(ev.RegisterEvent, ev, "UI_INFO_MESSAGE")
ev:SetScript("OnEvent", function(_, event, a1, a2)
    if event == "UI_ERROR_MESSAGE" or event == "UI_INFO_MESSAGE" then
        local ok, err = pcall(OnMessageEvent, event, a1, a2)
        if not ok then dbg.err = "event: " .. tostring(err) end
        return
    end
    if event == "ADDON_LOADED" and a1 ~= "GaarWindowsForever" then return end
    Build()
    Hook()
end)

-- ---------------------------------------------------------------------------
-- Commands
-- ---------------------------------------------------------------------------

local function Fmt(v)
    if v == nil then return "nil" end
    if IsSecret(v) then return "secret" end
    if type(v) == "number" then return string.format("%.2f", v) end
    return tostring(v)
end

local function Debug()
    local f = _G.UIErrorsFrame
    Print(string.format("background %s, opacity %d%%; last source: %s; boxes last update: %d; model lines: %d (by ID: %d); pending events: %d",
        IsOn() and "on" or "off", Opacity(), dbg.source, dbg.count, #model, dbg.byId, #pending))
    Print(string.format("AddMessage hook: %s, fired %d (last at %s, followed an event %d); events: UI_ERROR_MESSAGE %d, UI_INFO_MESSAGE %d; model added %d, restarted %d, skipped %d",
        hooked and "installed" or "NOT installed", dbg.hook, Fmt(dbg.hookT), dbg.hookFollows, dbg.evError, dbg.evInfo,
        dbg.added, dbg.refreshed, dbg.skipped))
    if overlay then
        Print(string.format("overlay: shown %s, visible %s, strata %s, level %s, scale %s, OnUpdate running %s, textures %d",
            Fmt(Call(overlay, "IsShown")), Fmt(Call(overlay, "IsVisible")), Fmt(Call(overlay, "GetFrameStrata")),
            Fmt(Call(overlay, "GetFrameLevel")), Fmt(Call(overlay, "GetEffectiveScale")), tostring(running), #textures))
    else
        Print("overlay: not built")
    end
    if not f then Print("UIErrorsFrame: missing"); return end
    Print(string.format("UIErrorsFrame (%s): visible %s, strata %s, level %s, scale %s, eff. scale %s, alpha %s, rect L %s R %s T %s B %s",
        Fmt(Call(f, "GetObjectType")), Fmt(Call(f, "IsVisible")), Fmt(Call(f, "GetFrameStrata")), Fmt(Call(f, "GetFrameLevel")),
        Fmt(Call(f, "GetScale")), Fmt(Call(f, "GetEffectiveScale")), Fmt(Call(f, "GetEffectiveAlpha")),
        Fmt(Call(f, "GetLeft")), Fmt(Call(f, "GetRight")), Fmt(Call(f, "GetTop")), Fmt(Call(f, "GetBottom"))))
    local pr = Params(f)
    local _, src = Candidates(f)
    Print(string.format("font %s size %s; spacing %s; insert %s; justify %s; visible %s s + fade %s s; max lines %s; Blizzard lines via: %s; GetFontStringByID: %s",
        Fmt(pr.font), Fmt(pr.size), Fmt(pr.spacing), pr.insert, pr.justify, Fmt(pr.visible), Fmt(pr.fade),
        pr.maxLines and tostring(pr.maxLines) or "unknown", src or "none",
        type(f.GetFontStringByID) == "function" and "yes" or "no"))
    if dbg.err then Print("last error: " .. dbg.err) end
end

local TEST_LINES = { "Test message", "Test message - a longer line to show the width", "Test" }

local function Test()
    local f = _G.UIErrorsFrame
    if not f then Print("UIErrorsFrame is missing."); return end
    if InCombat() then Print("not in combat - try again after the fight."); return end
    if not IsOn() then Print("the error text background is off: /gwf errors bg on") end
    for _, text in ipairs(TEST_LINES) do f:AddMessage(text, 1, 0.1, 0.1) end
    Kick()
    Print("three test lines sent to the error text; /gwf errors debug shows what the background found.")
end

_G.GaarWindowsForeverErrorBG = {
    Boxes = Boxes,
    FadeAlpha = FadeAlpha,
    Prune = Prune,
    ModelLines = ModelLines,
    IsOn = IsOn,
    SetOn = SetOn,
    Opacity = Opacity,
    SetOpacity = SetOpacity,
    Debug = Debug,
    Test = Test,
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
        elseif sub == "debug" then
            Debug()
        elseif sub == "test" then
            Test()
        end
    end,
}
