-- LuaJIT test: AuctionProfit frame is shown, parented to the sell frame, above it, after an update with total > 0.
-- Run: luajit tools/test/merchant_ahframe_test.lua   (from the repo root)
local function Frame(name, parent, level)
    local f = { name = name, parent = parent, level = level or 1, shown = true, scripts = {}, alpha = 1, strata = "HIGH" }
    function f:IsShown() return self.shown end
    function f:IsVisible() return self.shown end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    function f:GetParent() return self.parent end
    function f:SetParent(p) self.parent = p end
    function f:GetName() return self.name end
    function f:GetFrameLevel() return self.level end
    function f:SetFrameLevel(l) self.level = l end
    function f:GetFrameStrata() return self.strata end
    function f:SetFrameStrata(s) self.strata = s end
    function f:SetSize() end function f:SetHeight(h) self.h = h end function f:SetWidth(w) self.w = w end function f:ClearAllPoints() end function f:SetPoint(...) self.point = { ... } end
    function f:SetAlpha(a) self.alpha = a end function f:GetAlpha() return self.alpha end
    function f:GetWidth() return self.fw or 1 end function f:GetHeight() return 1 end
    function f:GetTop() return 1 end function f:GetBottom() return self.bottom or 1 end function f:GetLeft() return 1 end
    function f:SetScript(k, fn) self.scripts[k] = fn end
    function f:RegisterEvent() end
    function f:CreateFontString()
        local t = { text = "" }
        function t:SetWidth(w) self.w = w end function t:ClearAllPoints() end function t:SetJustifyH() end
        function t:SetWordWrap(b) self.wrap = b end function t:SetNonSpaceWrap(b) self.nsw = b end function t:SetMaxLines(n) self.maxl = n end
        function t:GetUnboundedStringWidth() return #(self.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) * 5 end
        function t:SetPoint(...) self.point = { ... } end
        function t:SetText(x) self.text = x end function t:GetText() return self.text end
        function t:Show() self.shown = true end function t:Hide() self.shown = false end
        return t
    end
    return f
end
local ah = Frame("AuctionHouseFrame", nil, 5)
local sf = Frame("CommoditiesSellFrame", ah, 10)
sf.fw = 320
sf.PostButton = Frame("PostButton", sf, 12)
sf.PostButton.bottom = 200; sf.bottom = 100
local QTY = 4
sf.GetTotalPrice = function() return 1732 end
sf.GetDepositAmount = function() return 240 end
sf.GetQuantity = function() return QTY end
sf.SetItem = function() end
sf.ItemDisplay = Frame("ItemDisplay", sf, 11)
_G.C_Item = { GetItemInfo = function() return "x", "l", 1, 1, 1, "t", "s", 1, "", 0, 30 end,
    GetItemID = function() return 1234 end, GetItemLink = function() return "|cffffffff|Hitem:1234::::::::|h[X]|h|r" end,
    DoesItemExist = function() return true end }
ah.CommoditiesSellFrame = sf
_G.AuctionHouseFrame = ah
_G.GaarMerchantForeverDB = { enabled = true, ahProfit = true }
local created = {}
_G.hooksecurefunc = function(obj, name, fn)
    local o = obj[name]; obj[name] = function(...) if o then o(...) end fn(...) end
end
_G.CreateFrame = function(_, name, parent) return Frame(name, parent, parent and parent:GetFrameLevel() + 1 or 1) end
local evf
local orig = _G.CreateFrame
_G.CreateFrame = function(...) local f = orig(...); evf = evf or f; return f end

dofile("addons/GaarMerchantForever/AuctionProfit.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1; print("FAIL: " .. m) end end
-- the always-shown driver (not the panel) must run the refresh
check(evf and evf.scripts.OnUpdate, "driver frame has OnUpdate")
evf.scripts.OnUpdate(evf, 0.5)
local out = {}
_G.GaarMerchantForeverAuction.Debug(function(s) out[#out + 1] = s end)
local text = table.concat(out, "\n")
check(text:find("our frame: parent=CommoditiesSellFrame shown=true visible=true", 1, true), "frame shown, parented to sell frame:\n" .. text)
local panel
for _, line in ipairs(out) do local lv = line:match("level=(%d+) %(sell frame (%d+), PostButton (%d+)%)")
    if lv then local a, b, c = line:match("level=(%d+) %(sell frame (%d+), PostButton (%d+)%)"); panel = { tonumber(a), tonumber(b), tonumber(c) } end end
check(panel and panel[1] > panel[2] and panel[1] > panel[3], "level above sell frame and PostButton")
check(text:find("profit line=", 1, true) and not text:find("profit line=nil", 1, true), "profit text set")
-- the SetItem hook supplies the item; vendor 30 x 4 = 120, profit 1645 -> +1525
sf.SetItem(sf, { loc = true })
evf.scripts.OnUpdate(evf, 0.5)
out = {}
_G.GaarMerchantForeverAuction.Debug(function(s) out[#out + 1] = s end)
text = table.concat(out, "\n")
check(text:find("from SetItem hook; status ok", 1, true), "item via SetItem hook:\n" .. text)
check(text:find("vendor per item=30 total=120 (qty 4) diff=1525", 1, true), "vendor numbers:\n" .. text)
local A = _G.GaarMerchantForeverAuction
local function vis(i) local r = A.PanelRows(); return r[i].l.shown ~= false and r[i].l.text ~= "" end
-- qty 4: left = cut, receive, per item, deposit; right = profit, vendor, vs vendor, deposit risk
check(vis(6) and vis(7), "vendor rows shown with toggle on")
-- two-column placement: label right-aligned in a measured width, value anchored LEFT to the label's RIGHT
-- (3px gap); rows 1-3 left column, 4-6 right column; the grey note is below the taller column, never overlapping
local R, NOTE, PANEL = A.PanelRows()
local function lw(i) return R[i].l.w end
for i = 1, 8 do
    local l, v = R[i].l, R[i].v
    check(l.wrap == false and v.wrap == false and l.nsw == false and v.nsw == false and l.maxl == 1 and v.maxl == 1, "row " .. i .. " no wrap, one line")
    check(l.point[1] == "TOPLEFT" and v.point[1] == "LEFT" and v.point[2] == l and v.point[3] == "RIGHT" and v.point[4] == 3, "row " .. i .. " value anchored LEFT to label RIGHT, gap 3")
    check(l.point[5] == -((i - 1) % 4) * 11, "row " .. i .. " y offset " .. tostring(l.point[5]))
    local left = i <= 4
    check(left == (l.point[4] < 20), "row " .. i .. " in the " .. (left and "left" or "right") .. " column")
end
check(NOTE.wrap == false, "note does not wrap")
-- label width = longest label of the column + 2 (5px per char in the stub)
check(R[3].l.text == "Per item:" and R[3].v.text:find("411", 1, true), "per item row: " .. tostring(R[3].v.text))
check(R[4].l.text == "Deposit back:", "deposit back is row 4")
check(lw(1) == lw(2) and lw(2) == lw(3) and lw(3) == lw(4) and lw(1) == #"Deposit back:" * 5 + 2, "left label width from the longest label: " .. tostring(lw(1)))
check(lw(5) == lw(6) and lw(6) == lw(7) and lw(7) == lw(8) and lw(5) == #"Vendor value:" * 5 + 2, "right label width from the longest label: " .. tostring(lw(5)))
local leftW = lw(1) + 3 + math.max(#"13s 27c" * 5, #"-" * 5 + 0)
check(R[5].l.point[4] > R[1].l.point[4] + lw(1), "right column starts right of the left column")
check(PANEL.w <= sf.fw - 20, "panel width " .. tostring(PANEL.w) .. " within sell frame width")
-- note below the last row of the taller column, at least 3px gap, panel tall enough for it
local lastRowBottom = 4 * 11
check(NOTE.point[1] == "TOP" and -NOTE.point[5] >= lastRowBottom + 3, "note at least 3px below the last row: " .. tostring(NOTE.point[5]))
check(PANEL.h >= -NOTE.point[5] + 12, "panel height holds the note: " .. tostring(PANEL.h))
check(R[6].v.text:find("%S") and R[7].v.text:find("+", 1, true), "vs vendor is a + line: " .. tostring(R[7].v.text))
-- deposit risk: 240 / 1645 = 14.6% -> orange
check(R[8].l.text == "Deposit risk:" and R[8].v.text:find("14.6%", 1, true) and R[8].v.text:find("|cffff9020", 1, true), "risk 14.6% orange: " .. tostring(R[8].v.text))
-- vertical centring: PostButton bottom 200, sell frame bottom 100, inset 4 -> free 96
do
    local free, off, h = A.Vertical()
    check(free == 96, "free space 96: " .. tostring(free))
    check(h == PANEL.h and off == (96 - h) / 2, "offset centred: " .. tostring(off) .. " for block " .. tostring(h))
    check(PANEL.point[1] == "TOP" and PANEL.point[2] == sf.PostButton and PANEL.point[3] == "BOTTOM" and PANEL.point[5] == -off, "anchored with -offset")
    out = {}; A.Debug(function(x) out[#out + 1] = x end)
    check(table.concat(out, "\n"):find("free space=96", 1, true) and table.concat(out, "\n"):find("offset=" .. off, 1, true), "debug prints free space and offset")
end
-- the pure offset helper: block 51, free 100 -> 24.5; nil / secret-like -> 2; tight space -> 2
check(A.CenterOffset(100, 51) == 24.5, "CenterOffset 100/51 -> 24.5"); check(A.CenterOffset(nil, 51) == 2, "nil free -> 2")
check(A.CenterOffset(10, 51) == 2, "tight -> 2"); check(A.CenterOffset(100, nil) == 2, "nil height -> 2")
-- toggles
_G.GaarMerchantForeverDB.ahRisk = false
evf.scripts.OnUpdate(evf, 0.5)
check(not vis(8), "risk row hidden with ahRisk off")
_G.GaarMerchantForeverDB.ahRisk = true
_G.GaarMerchantForeverDB.ahPerItem = false
evf.scripts.OnUpdate(evf, 0.5)
check(R[3].l.text == "Deposit back:" and R[4].l.text:find("Real profit", 1, true), "per item off: 3 left rows, right starts at row 4: " .. R[3].l.text .. "/" .. R[4].l.text)
_G.GaarMerchantForeverDB.ahPerItem = true
QTY = 1
evf.scripts.OnUpdate(evf, 0.5)
check(R[3].l.text == "Deposit back:", "qty 1 hides per item")
QTY = 4
evf.scripts.OnUpdate(evf, 0.5)
check(R[3].l.text == "Per item:", "qty 4 shows per item")
_G.GaarMerchantForeverDB.ahVendor = false
evf.scripts.OnUpdate(evf, 0.5)
out = {}; _G.GaarMerchantForeverAuction.Debug(function(s) out[#out + 1] = s end)
check(table.concat(out, "\n"):find("vendor compare option off", 1, true), "toggle off reported")
check(R[5].l.text:find("Real profit", 1, true) and R[6].l.text:find("Deposit risk", 1, true), "vendor rows hidden with toggle off, risk follows Real profit: " .. R[6].l.text)
check(not vis(7) and not vis(8), "no further rows")
check(-NOTE.point[5] >= 44, "note still below the left column with toggle off")
_G.GaarMerchantForeverDB.ahVendor = true
-- vendor price 0: can't vendor
_G.C_Item.GetItemInfo = function() return "x", "l", 1, 1, 1, "t", "s", 1, "", 0, 0 end
evf.scripts.OnUpdate(evf, 0.5)
out = {}; _G.GaarMerchantForeverAuction.Debug(function(s) out[#out + 1] = s end)
check(table.concat(out, "\n"):find("status novendor", 1, true), "novendor status")
check(R[6].v.text:find("can't vendor", 1, true) and R[7].l.text == "Deposit risk:", "can't vendor row, no vs line")
-- narrow sell frame: compact labels so the panel fits
sf.fw = 150
_G.C_Item.GetItemInfo = function() return "x", "l", 1, 1, 1, "t", "s", 1, "", 0, 30 end
evf.scripts.OnUpdate(evf, 0.5)
check(R[1].l.text == "Cut 5%:" and R[2].l.text == "Receive:" and R[4].l.text == "Deposit:" and R[6].l.text == "Vendor:", "compact labels: " .. R[1].l.text .. "/" .. R[2].l.text .. "/" .. R[4].l.text .. "/" .. R[6].l.text)
check(R[5].l.text:find("Real profit", 1, true) and R[7].l.text == "vs vendor:", "Real profit / vs vendor stay")
sf.fw = 320
evf.scripts.OnUpdate(evf, 0.5)
check(R[1].l.text == "AH cut (5%):" and R[4].l.text == "Deposit back:", "full labels again on a wide frame")
-- ahProfit off hides everything
_G.GaarMerchantForeverDB.ahProfit = false
evf.scripts.OnUpdate(evf, 0.5)
check(not select(3, A.PanelRows()).shown, "ahProfit off hides the panel")
if fails == 0 then print("merchant_ahframe_test: all passed") else os.exit(1) end
