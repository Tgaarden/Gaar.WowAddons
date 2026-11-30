-- LuaJIT test: GaarBagsForever stack hover (1.18.6) against a small model of the real client: mouse
-- focus goes to the topmost mouse-enabled frame under the cursor (by frame level, a child counts),
-- OnEnter/OnLeave are dispatched to that frame only, Blizzard's item button script shows GameTooltip
-- (SetOwner + SetBagItem) before our HookScript hook runs, a button can be re-levelled after our overlay
-- was made, and in combat a frame anchored to a protected button is protected too.
-- Run: luajit tools/test/bags_hover_test.lua   (from the repo root)
local fails, checks = 0, 0
local function eq(a, b, msg)
    checks = checks + 1
    if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end
end

-- ---- client model -------------------------------------------------------------------------------
local inCombat = false
_G.InCombatLockdown = function() return inCombat end
local blocked = 0          -- protected-frame calls made in combat (ADDON_ACTION_BLOCKED in the client)

_G.NumberFontNormalSmall = { GetFont = function() return "p" end }
_G.CreateFont = function() return { SetFont = function(self, _, size) self.size = size end } end

local function Region(kind)
    local r = { kind = kind, shown = false }
    function r:SetDrawLayer() end function r:SetJustifyH() end function r:SetWordWrap() end
    function r:SetPoint(p, _, _, x, y) self.at = { p, x, y } end function r:ClearAllPoints() end function r:SetAllPoints() self.full = true end
    function r:Show() self.shown = true end function r:Hide() self.shown = false end
    function r:SetTextColor() end function r:SetFontObject(font) self.fsize = font and font.size end function r:SetWidth(w) self.w = w end function r:SetHeight(h) self.h = h end
    function r:SetColorTexture(_, _, _, a) self.alpha = a end
    function r:SetText(t) self.text = t; self.size = tonumber(tostring(t):match(":(%d+):%d+:1:0")) end
    function r:GetStringWidth() return (self.fsize or 9) * 1.5 end
    return r
end

local function Frame(parent, level)
    local f = { parent = parent, level = level or 1, mouse = false, shown = true, kids = {}, scripts = {}, regions = {} }
    if parent then parent.kids[#parent.kids + 1] = f end
    local function guard(self) if inCombat and self:IsProtected() then blocked = blocked + 1; return true end end
    function f:IsProtected() return self.protected or (self.anchor and self.anchor.protected) or false end
    function f:EnableMouse(m) if guard(self) then return end self.mouse = m and true or false end
    function f:IsMouseEnabled() return self.mouse end
    function f:SetMouseClickEnabled(m) self.click = m end
    function f:SetMouseMotionEnabled(m) self.motion = m end
    function f:SetPropagateMouseMotion(p) self.propMotion = p end
    function f:SetPropagateMouseClicks(p) if guard(self) then return end self.propClicks = p end
    function f:SetAllPoints(t) self.anchor = t end
    function f:GetFrameLevel() return self.level end
    function f:SetFrameLevel(l) if guard(self) then return end self.level = l end
    function f:Show() if guard(self) then return end self.shown = true end
    function f:Hide() if guard(self) then return end self.shown = false end
    function f:IsVisible() local p = self while p do if not p.shown then return false end p = p.parent end return true end
    function f:GetWidth() return 37 end function f:GetHeight() return 37 end
    function f:CreateFontString() local r = Region("fs"); self.regions[#self.regions + 1] = r; return r end
    function f:CreateTexture() local r = Region("tex"); self.regions[#self.regions + 1] = r; self.tex = r; return r end
    function f:RegisterEvent() end
    function f:SetScript(ev, fn) self.scripts[ev] = { fn } end
    function f:HookScript(ev, fn)
        self.scripts[ev] = self.scripts[ev] or {}
        table.insert(self.scripts[ev], fn)
    end
    function f:Fire(ev) for _, fn in ipairs(self.scripts[ev] or {}) do fn(self) end end
    return f
end
_G.CreateFrame = function(_, _, parent) return Frame(parent, parent and parent.level + 1 or 1) end

-- Mouse focus: the visible, mouse-enabled frame under the cursor with the highest level (the button
-- and every descendant of it count). A frame that propagates motion passes OnEnter to its parent.
local cursorOver               -- the item button under the cursor, or nil
local focus
local function Descendants(f, out)
    out[#out + 1] = f
    for _, k in ipairs(f.kids) do Descendants(k, out) end
    return out
end
local function Focus()
    if not cursorOver or not cursorOver:IsVisible() then return nil end
    local best
    for _, f in ipairs(Descendants(cursorOver, {})) do
        if f.mouse and f:IsVisible() and (not best or f.level >= best.level) then best = f end
    end
    while best and best ~= cursorOver and best.propMotion do best = best.parent end
    return best
end
local function MoveMouse(button)
    cursorOver = button
    local new = Focus()
    if new ~= focus then
        if focus then focus:Fire("OnLeave") end
        focus = new
        if focus then focus:Fire("OnEnter") end
    end
end

-- GameTooltip: SetOwner + SetBagItem, as Blizzard's item button OnEnter does; Hide fires OnHide.
local tip = Frame(nil, 100); tip.shown = false
function tip:SetOwner(o) self.owner = o end
function tip:GetOwner() return self.owner end
function tip:SetBagItem(bag, slot) self.item = { bag, slot }; self.shown = true end
function tip:Hide() if self.shown then self.shown = false; self.owner = nil; self:Fire("OnHide") end end
_G.GameTooltip = tip
_G.hooksecurefunc = function(t, name, fn)
    local orig = t[name]
    t[name] = function(...) local r = { orig(...) }; fn(...); return unpack(r) end
end

-- Blizzard's own item button: its OnEnter shows the tooltip, OnLeave hides it.
local function ItemButton(bag, slot)
    local b = Frame(nil, 5); b.bag, b.slot, b.mouse = bag, slot, true
    function b:IsMouseOver() return cursorOver == self end
    b.scripts.OnEnter = { function(self) tip:SetOwner(self, "ANCHOR_NONE"); tip:SetBagItem(self.bag, self.slot) end }
    b.scripts.OnLeave = { function() tip:Hide() end }
    return b
end

local slots = { [1] = { itemID = 10, hyperlink = "item:10", stackCount = 10 }, [2] = { itemID = 10, hyperlink = "item:10", stackCount = 1 } }
_G.C_Container = { GetContainerItemInfo = function(_, slot) return slots[slot] end }
_G.C_Item = { GetItemInfo = function() return "n", "l", 1, 1, 1, "t", "s", 20, "", 0, 135040 end }

local ns = {}
-- The layout tests pin the sizes to 9 (normal) and 12 (hover); the defaults (11 / 14) are tested separately.
local function PinnedVendor()
    local chunk = assert(loadfile("addons/GaarBagsForever/VendorPrice.lua"))
    return function(name, nsx) chunk(name, nsx); nsx.Vendor.GetFontSize = function() return 9 end; nsx.Vendor.GetHoverFontSize = function() return 12 end end
end
PinnedVendor()("GaarBagsForever", ns)
assert(loadfile("addons/GaarBagsForever/AuctionPrice.lua"))("GaarBagsForever", ns)
local V = ns.Vendor
eq(V.tooltipHooked, true, "GameTooltip hooked at load")

local function VendorLabel(b) local o = b.kids[1]; return o and o.regions[1] end

-- ---- 1. the overlay never takes the mouse focus ------------------------------------------------
local b1 = ItemButton(0, 1)
V.Update(b1, 0, 1)
local o1 = b1.kids[1]
eq(o1 ~= nil, true, "overlay child frame made")
eq(o1.level, 7, "overlay 2 levels above the button")
eq(o1.mouse, false, "overlay takes no mouse"); eq(o1.propMotion, true, "overlay passes motion on"); eq(o1.propClicks, true, "overlay passes clicks on")
MoveMouse(b1)
eq(focus, b1, "mouse focus is the button, not the overlay above it")
eq(V.hovered, b1, "hovered"); eq(VendorLabel(b1).fsize, 10, "stack mode: the automatic size (10 on a 37px button), the same as in normal mode"); eq(o1.tex.full, true, "stack mode: backdrop fills the whole button")
eq(V.diag.tipEnters >= 1 and V.diag.enters >= 1, true, "both sources saw the enter")
MoveMouse(nil)
eq(V.hovered, nil, "leave clears"); eq(VendorLabel(b1).fsize, 10, "leave: same size"); eq(o1.tex.full, true, "leave: whole-button backdrop"); eq(o1.tex.alpha, 0.5, "leave: normal alpha"); eq(VendorLabel(b1).at[1], "BOTTOMLEFT", "vendor label bottom-left")

-- Something turns the overlay's mouse on (another addon, a template): the next redraw turns it off,
-- and even before that the motion propagates to the button.
o1.mouse = true
MoveMouse(b1); eq(focus, b1, "mouse-enabled overlay that propagates: the button still gets OnEnter"); eq(V.hovered, b1, "hovered through propagation")
eq(o1.mouse, false, "the redraw turned the overlay's mouse off again")
MoveMouse(nil)

-- ---- 2. our OnEnter hook never runs: the tooltip still switches stack mode on ------------------
local b2 = ItemButton(0, 1)
V.Update(b2, 0, 1)
b2.scripts.OnEnter = { b2.scripts.OnEnter[1] }; b2.scripts.OnLeave = { b2.scripts.OnLeave[1] }   -- hooks lost
local enters = V.diag.enters
MoveMouse(b2)
eq(V.hovered, b2, "no hook: hovered via the tooltip owner"); eq(VendorLabel(b2).fsize, 10, "no hook: stack mode on")
eq(V.diag.enters, enters, "no hook: nothing came through the button")
MoveMouse(nil)
eq(V.hovered, nil, "no hook: tooltip hide clears"); eq(VendorLabel(b2).fsize, 10, "no hook: same size")
-- The tooltip hides while the mouse is still on the button: the hover stays.
MoveMouse(b2); tip.shown = true; cursorOver = b2; tip:Hide()
eq(V.hovered, b2, "tooltip hidden under the mouse: still hovered")
MoveMouse(nil); V.OnTooltipHide()
-- A tooltip owned by a frame that is not ours changes nothing.
local other = Frame(nil, 3); tip:SetOwner(other); tip:SetBagItem(0, 1)
eq(V.hovered, nil, "tooltip of a foreign owner: no hover"); tip:Hide()

-- ---- 3. hooks on every drawn button, whichever label is on ---------------------------------------
local b3 = ItemButton(0, 1)
V.IsOn = function() return false end
_G.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 100 end } } }
ns.Auction.Update(b3, 0, 1)
eq(#(b3.scripts.OnEnter or {}), 2, "auction only: OnEnter hooked on the button")
local hooked = V.diag.hooked
V.Update(b3, 0, 1); ns.Auction.Update(b3, 0, 1)
eq(V.diag.hooked, hooked, "hooked once per button")
MoveMouse(b3); eq(ns.Vendor.auctionFS[b3].fsize, 10, "auction only: stack mode on hover"); MoveMouse(nil)
V.IsOn = function() return true end
_G.Auctionator = nil

-- ---- 4. re-levelled button: the overlay goes back above it on the next redraw ------------------
local b4 = ItemButton(0, 1)
V.Update(b4, 0, 1)
local o4 = b4.kids[1]
b4.level = 20                              -- the bag frame raised / re-levelled after we made the overlay
V.Update(b4, 0, 1)
eq(o4.level, 22, "overlay back above the re-levelled button")

-- ---- 5. combat: a protected button's overlay is not shown, hidden or re-levelled ---------------
local b5 = ItemButton(0, 1); b5.protected = true
V.Update(b5, 0, 1)
local o5 = b5.kids[1]
eq(o5.anchor, b5, "overlay anchored to the button"); eq(o5.propClicks, true, "propagation set before anchoring")
inCombat = true; blocked = 0
b5.level = 30
MoveMouse(b5); MoveMouse(nil)
V.IsOn = function() return false end; V.Update(b5, 0, 1); V.IsOn = function() return true end
eq(blocked, 0, "no protected call in combat"); eq(o5.shown, true, "overlay left as it was in combat")
inCombat = false
V.Update(b5, 0, 1); eq(o5.level, 32, "out of combat: re-levelled")

-- A protected button first drawn in combat: no overlay (and no blocked call) until combat ends.
local b7 = ItemButton(0, 1); b7.protected = true
inCombat = true; blocked = 0
V.Update(b7, 0, 1)
eq(#b7.kids, 0, "combat, protected button: overlay waits"); eq(blocked, 0, "combat: nothing blocked")
inCombat = false
V.Update(b7, 0, 1)
eq(#b7.kids, 1, "after combat: overlay made"); eq(VendorLabel(b7) and VendorLabel(b7).shown, true, "after combat: label shown")

-- ---- 6. count 1 and the report ------------------------------------------------------------------
local b6 = ItemButton(0, 2)
V.Update(b6, 0, 2); MoveMouse(b6)
eq(VendorLabel(b6).fsize, 10, "count 1: no stack mode"); eq(V.diag.lastBig, false, "report: count 1")
MoveMouse(nil)
V.lastError = nil
local line = V.HoverReport()
eq(line:find("buttons hooked", 1, true) ~= nil, true, "report: hooked buttons")
eq(line:find("via the tooltip", 1, true) ~= nil, true, "report: tooltip enters")
eq(line:find("no error", 1, true) ~= nil, true, "report: no error")

if fails == 0 then print("bags_hover_test: ok (" .. checks .. " checks)") else print(fails .. " of " .. checks .. " failed"); os.exit(1) end
