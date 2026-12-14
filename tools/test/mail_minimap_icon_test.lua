-- LuaJIT stub test: GaarMailForever 1.5.3: the minimap mail icon hides once the mail is read.
-- Blizzard's MinimapCluster.IndicatorFrame.MailFrame only hides itself on UPDATE_PENDING_MAIL; on
-- Forever that event does not come again after reading, so the envelope stayed.
-- Run: luajit tools/test/mail_minimap_icon_test.lua   (from the repo root)
local fh = assert(io.open("addons/GaarMailForever/GaarMailForever.lua")); local src = fh:read("*a"); fh:close()
local noop = function() end
local function widget()
    return setmetatable({}, { __index = function(t, k)
        local f = function() return t end; rawset(t, k, f); return f end })
end

local function load()
    local S = { now = 100, hasNew = false, mail = {}, total = nil, timers = {}, printed = {} }
    local G = setmetatable({}, { __index = function(_, k) return _G[k] end })
    G._G = G
    G.GaarForever = { NewAddon = function() return { Print = function(_, m) S.printed[#S.printed + 1] = m end } end,
        OnOff = function(v) return v and "on" or "off" end, InCombat = function() return false end,
        Plain = function(v) return v end, Migrate = noop, RenderMenu = noop, PlayerFullName = function() return "Dru Tics" end }
    G.UIParent = widget(); G.GameTooltip = widget(); G.SlashCmdList = {}; G.hooksecurefunc = noop
    G.UnitName = function() return "Dru" end
    G.SendMailNameEditBox = widget(); G.SendMailSubjectEditBox = widget(); G.SendMailFrame = widget()
    G.InboxFrame = widget()
    G.GetTime = function() return S.now end
    G.HasNewMail = function() return S.hasNew end
    G.GetLatestThreeSenders = function() return "Bob" end
    G.GetInboxNumItems = function() return #S.mail, S.total or #S.mail end
    G.GetInboxHeaderInfo = function(i)
        local m = S.mail[i]; if not m then return end
        return nil, nil, m.sender or "Bob", "subj", 0, 0, 30, nil, m.read, nil, nil, true, false
    end
    G.C_Timer = { After = function(d, fn) S.timers[#S.timers + 1] = { at = S.now + d, fn = fn } end }
    -- Blizzard's mail frame: shown / hidden only from UPDATE_PENDING_MAIL (MiniMapMailFrameMixin:OnEvent).
    local layouts = 0
    local mf = { shown = false }
    function mf:IsShown() return self.shown end
    function mf:Show() self.shown = true end
    function mf:Hide() self.shown = false end
    function mf:GetParent() return { Layout = function() layouts = layouts + 1 end } end
    mf.MailIcon = { IsShown = function() return mf.shown end }
    G.MinimapCluster = { IndicatorFrame = { MailFrame = mf } }
    local handlers = {}
    G.CreateFrame = function() local f = widget(); f.SetScript = function(_, k, fn) if k == "OnEvent" then handlers[#handlers + 1] = fn end end; return f end
    G.GaarMailForeverDB = nil
    local chunk = assert(loadstring(src, "mail")); setfenv(chunk, G); chunk("GaarMailForever")
    local ours = handlers[#handlers]
    local function ev(event, ...)
        if event == "UPDATE_PENDING_MAIL" then if S.hasNew then mf:Show() else mf:Hide() end end -- Blizzard first
        ours(nil, event, ...)
    end
    -- advance the clock, running C_Timer callbacks that come due
    local function wait(sec)
        S.now = S.now + sec
        local due = {}
        for i = #S.timers, 1, -1 do if S.timers[i].at <= S.now then due[#due + 1] = table.remove(S.timers, i) end end
        table.sort(due, function(a, b) return a.at < b.at end)
        for _, t in ipairs(due) do t.fn() end
    end
    ev("ADDON_LOADED", "GaarMailForever"); ev("PLAYER_LOGIN")
    return G, S, mf, ev, wait, function() return layouts end
end

local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end

-- 1. The bug: new mail at login, read at the mailbox; the server never sends UPDATE_PENDING_MAIL
--    again and HasNewMail() stays true. The envelope must go.
do
    local G, S, mf, ev, wait, layouts = load()
    eq(G.GaarMailForeverDB.mailIcon, true, "mailIcon default on")
    S.hasNew = true; S.mail = { { read = false } }
    ev("UPDATE_PENDING_MAIL"); ev("PLAYER_ENTERING_WORLD"); wait(6)
    eq(mf.shown, true, "login: new mail shows the icon")
    ev("MAIL_SHOW"); ev("MAIL_INBOX_UPDATE"); wait(6)
    eq(mf.shown, true, "mailbox open, mail unread: icon stays")
    S.mail[1].read = true; ev("MAIL_INBOX_UPDATE"); wait(1)
    eq(mf.shown, false, "mail read, HasNewMail() still true: icon hidden")
    eq(layouts() > 0, true, "indicator frame laid out again")
    ev("MAIL_CLOSED"); wait(6)
    eq(mf.shown, false, "after closing: stays hidden")
    -- the client wipes the inbox at close: still hidden, the earlier read stands
    S.mail = {}; ev("MAIL_SHOW"); ev("MAIL_CLOSED"); wait(6)
    eq(mf.shown, false, "empty inbox at close: stays hidden")
    -- genuinely new mail later: Blizzard shows it, we leave it
    wait(60); S.hasNew = true; S.mail = { { read = false } }
    ev("UPDATE_PENDING_MAIL"); wait(6)
    eq(mf.shown, true, "new mail later: icon shown again")
    G.SlashCmdList.GAARMAILFOREVER("icondebug")
    local dbg = table.concat(S.printed, "\n")
    eq(dbg:find("HasNewMail(): true", 1, true) ~= nil, true, "icondebug prints HasNewMail()")
    eq(dbg:find("MinimapCluster.IndicatorFrame.MailFrame SHOWN", 1, true) ~= nil, true, "icondebug prints frame state")
end

-- 2. HasNewMail() goes false but no UPDATE_PENDING_MAIL: hidden at MAIL_CLOSED
do
    local _, S, mf, ev, wait = load()
    S.hasNew = true; ev("UPDATE_PENDING_MAIL")
    ev("MAIL_SHOW"); S.hasNew = false; ev("MAIL_CLOSED"); wait(1)
    eq(mf.shown, false, "HasNewMail() false at close: hidden")
end

-- 3. Mail left unread: the icon stays (Blizzard's rule)
do
    local _, S, mf, ev, wait = load()
    S.hasNew = true; S.mail = { { read = true }, { read = false } }; ev("UPDATE_PENDING_MAIL")
    ev("MAIL_SHOW"); ev("MAIL_INBOX_UPDATE"); ev("MAIL_CLOSED"); wait(6)
    eq(mf.shown, true, "unread mail left: icon stays")
end

-- 4. More mail than the inbox shows: not trusted
do
    local _, S, mf, ev, wait = load()
    S.hasNew = true; S.mail = { { read = true } }; S.total = 60; ev("UPDATE_PENDING_MAIL")
    ev("MAIL_SHOW"); ev("MAIL_INBOX_UPDATE"); wait(6)
    eq(mf.shown, true, "inbox not all shown: icon stays")
end

-- 5. Half-loaded header (wasRead nil) counts as unread
do
    local _, S, mf, ev, wait = load()
    S.hasNew = true; S.mail = { { read = nil } }; ev("UPDATE_PENDING_MAIL")
    ev("MAIL_SHOW"); ev("MAIL_INBOX_UPDATE"); wait(6)
    eq(mf.shown, true, "unknown read state: icon stays")
end

-- 6. The read inbox only counts for a while after closing; then HasNewMail() decides again
do
    local _, S, mf, ev, wait = load()
    S.hasNew = true; S.mail = { { read = true } }; ev("UPDATE_PENDING_MAIL")
    ev("MAIL_SHOW"); ev("MAIL_INBOX_UPDATE"); ev("MAIL_CLOSED"); wait(6)
    eq(mf.shown, false, "all read: hidden")
    wait(30); ev("UPDATE_PENDING_MAIL"); wait(6)
    eq(mf.shown, true, "pending mail after the grace window: Blizzard's state stands")
end

-- 7. Feature off: never touched
do
    local G, S, mf, ev, wait = load()
    G.SlashCmdList.GAARMAILFOREVER("mailicon off")
    S.hasNew = true; S.mail = { { read = true } }; ev("UPDATE_PENDING_MAIL")
    ev("MAIL_SHOW"); ev("MAIL_INBOX_UPDATE"); ev("MAIL_CLOSED"); wait(6)
    eq(mf.shown, true, "feature off: icon left alone")
end

-- 8. No mail frame on the client: no error
do
    local G, S, _, ev, wait = load()
    G.MinimapCluster = nil
    S.hasNew = false
    eq(pcall(ev, "MAIL_CLOSED"), true, "no frame: MAIL_CLOSED ok"); wait(6)
    eq(pcall(G.SlashCmdList.GAARMAILFOREVER, "icondebug"), true, "no frame: icondebug ok")
end

if fails == 0 then print("OK mail_minimap_icon_test") else os.exit(1) end
