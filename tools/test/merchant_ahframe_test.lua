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
    function f:SetSize() end function f:SetHeight(h) self.h = h end function f:SetWidth() end function f:ClearAllPoints() end function f:SetPoint() end
    function f:SetAlpha(a) self.alpha = a end function f:GetAlpha() return self.alpha end
    function f:GetWidth() return 1 end function f:GetHeight() return 1 end
    function f:GetTop() return 1 end function f:GetBottom() return 1 end function f:GetLeft() return 1 end
    function f:SetScript(k, fn) self.scripts[k] = fn end
    function f:RegisterEvent() end
    function f:CreateFontString()
        local t = { text = "" }
        function t:SetWidth(w) self.w = w end function t:ClearAllPoints() end function t:SetJustifyH() end
        function t:SetPoint(...) self.point = { ... } end
        function t:SetText(x) self.text = x end function t:GetText() return self.text end
        function t:Show() self.shown = true end function t:Hide() self.shown = false end
        return t
    end
    return f
end
local ah = Frame("AuctionHouseFrame", nil, 5)
local sf = Frame("CommoditiesSellFrame", ah, 10)
sf.PostButton = Frame("PostButton", sf, 12)
sf.GetTotalPrice = function() return 1732 end
sf.GetDepositAmount = function() return 240 end
sf.GetQuantity = function() return 4 end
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
check(vis(5) and vis(6), "vendor rows shown with toggle on")
-- two-column placement: rows 1-3 left of centre (label right-aligned, value left-aligned), 4-6 right of centre,
-- each column 3 rows of 11px from the top; the grey note is centred on one line below both columns
local R, NOTE, PANEL = A.PanelRows()
local function xy(fs) return fs.point[4], fs.point[5] end
for i = 1, 6 do
    local lx, ly = xy(R[i].l); local vx, vy = xy(R[i].v)
    local left = i <= 3
    check(left == (lx < 0) and left == (vx < 0), "row " .. i .. " in the " .. (left and "left" or "right") .. " column: " .. lx .. "/" .. vx)
    check(ly == -((i - 1) % 3) * 11 and vy == ly, "row " .. i .. " y offset " .. tostring(ly))
    check(R[i].l.point[1] == "TOPRIGHT" and R[i].v.point[1] == "TOPLEFT", "row " .. i .. " label right / value left aligned")
end
check(NOTE.point[1] == "TOP" and NOTE.point[4] == 0 and NOTE.point[5] == -35, "note centred below both columns at -35")
check(PANEL.h == 51, "panel height = 3*11 + 2 + 12 + 4 with the note: " .. tostring(PANEL.h))
check(A.PanelRows()[5].v.text:find("%S") and A.PanelRows()[6].v.text:find("+", 1, true), "vs vendor is a + line: " .. tostring(A.PanelRows()[6].v.text))
_G.GaarMerchantForeverDB.ahVendor = false
evf.scripts.OnUpdate(evf, 0.5)
out = {}; _G.GaarMerchantForeverAuction.Debug(function(s) out[#out + 1] = s end)
check(table.concat(out, "\n"):find("vendor compare option off", 1, true), "toggle off reported")
check(not vis(5) and not vis(6), "vendor rows hidden with toggle off")
check(vis(4), "profit row still shown with toggle off")
check(vis(1) and vis(2) and vis(3) and vis(4) and not vis(5), "left column intact, right column is only Real profit")
check(select(3, A.PanelRows()).h == 51, "height unchanged with toggle off (left column still 3 rows)")
_G.GaarMerchantForeverDB.ahVendor = true
-- vendor price 0: can't vendor
_G.C_Item.GetItemInfo = function() return "x", "l", 1, 1, 1, "t", "s", 1, "", 0, 0 end
evf.scripts.OnUpdate(evf, 0.5)
out = {}; _G.GaarMerchantForeverAuction.Debug(function(s) out[#out + 1] = s end)
check(table.concat(out, "\n"):find("status novendor", 1, true), "novendor status")
check(vis(5) and A.PanelRows()[5].v.text:find("can't vendor", 1, true) and not vis(6), "can't vendor row, no vs line")
-- ahProfit off hides everything
_G.GaarMerchantForeverDB.ahProfit = false
evf.scripts.OnUpdate(evf, 0.5)
check(not select(3, A.PanelRows()).shown, "ahProfit off hides the panel")
if fails == 0 then print("merchant_ahframe_test: all passed") else os.exit(1) end
