-- GaarBagsForever: "Sell to vendor: <coins>" in the bottom bar of the Combined Backpack (since 1.29.0).
--
-- The total vendor sell value of everything in the bags shown in that window (sum of sellPrice x
-- stack count over every slot; items without a sell price count 0; bank not included). It sits on
-- the LEFT of the bottom bar, level with Blizzard's money on the right, in the money text's font,
-- with the same coin icons: the label in gold, the value in white. Hovering it lists the split
-- (junk / other) and the five most valuable items.
--
-- Own file because GaarBagsForever.lua is close to Lua's limit of 200 locals. Everything here is
-- ours: one child frame of the bag window with one fontstring; Blizzard frames are only read
-- (money frame position and font) and hooked with HookScript. Updates are event-driven
-- (BAG_UPDATE_DELAYED, item data events, the window's OnShow) and throttled to one per 0.2 s, so
-- no hidden frame has to run an OnUpdate.
local ADDON_NAME, ns = ...
if type(ns) ~= "table" then ns = {} end

local _G = _G
local VT = {}
ns.VendorTotal = VT

VT.IsOn = function() return true end        -- replaced by the main file (setting vendorTotal)
VT.THROTTLE = 0.2
VT.TOP = 5
local LABEL, SHORT_LABEL = "Sell to vendor:", "Vendor:"

local function Plain(v)
    local f = _G.issecretvalue
    if type(f) == "function" and f(v) then return nil end
    return v
end

local function PlainNumber(v)
    v = Plain(v)
    if type(v) == "number" and v == v then return v end
    return nil
end

-- Pure: rows of { id, name, count, price, quality } -> the totals. A row with no (or a 0, negative or
-- non-number) price or count adds nothing. Quality 0 is junk (grey). The top list is per item id (the
-- same item in several slots is one entry), by value, ties by name, at most `top` entries.
function VT.Sum(rows, top)
    top = top or VT.TOP
    local r = { total = 0, junk = 0, junkItems = 0, other = 0, otherItems = 0, top = {} }
    local byId, order = {}, {}
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        local price, count = PlainNumber(row.price), PlainNumber(row.count)
        if price and count and price > 0 and count > 0 then
            local value = price * count
            r.total = r.total + value
            if row.quality == 0 then
                r.junk = r.junk + value; r.junkItems = r.junkItems + count
            else
                r.other = r.other + value; r.otherItems = r.otherItems + count
            end
            local key = row.id or row.name or (#order + 1)
            local e = byId[key]
            if not e then
                e = { id = row.id, name = row.name or "?", count = 0, value = 0 }
                byId[key] = e
                order[#order + 1] = e
            end
            e.count, e.value = e.count + count, e.value + value
        end
    end
    table.sort(order, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return tostring(a.name) < tostring(b.name)
    end)
    for i = 1, math.min(top, #order) do r.top[i] = order[i] end
    return r
end

-- ---- reading the bags -----------------------------------------------------------------------

-- The bags the window shows: backpack and bags 1-4, plus the reagent bag (5) only if the window
-- really holds item buttons of it (on the retail layout it is a separate window).
function VT.Bags(window)
    local list = { 0, 1, 2, 3, 4 }
    if type(window) == "table" and type(window.EnumerateValidItems) == "function" then
        local ok, err = pcall(function()
            for _, button in window:EnumerateValidItems() do
                local id = type(button.GetBagID) == "function" and PlainNumber(button:GetBagID())
                if id == 5 then list[#list + 1] = 5; return end
            end
        end)
        if not ok then VT.lastError = tostring(err) end
    end
    return list
end

function VT.Scan(bags)
    local rows = {}
    local C = _G.C_Container
    local get = type(C) == "table" and C.GetContainerItemInfo
    local slotsOf = type(C) == "table" and C.GetContainerNumSlots
    local price = ns.Vendor and ns.Vendor.SellPrice
    if type(get) ~= "function" or type(slotsOf) ~= "function" or type(price) ~= "function" then return rows end
    for _, bag in ipairs(bags) do
        local okN, n = pcall(slotsOf, bag)
        n = okN and PlainNumber(n) or 0
        for slot = 1, n do
            local ok, info = pcall(get, bag, slot)
            if ok and type(info) == "table" then
                local id = PlainNumber(info.itemID)
                if id and Plain(info.hasNoValue) ~= true then
                    local link = Plain(info.hyperlink)
                    local p = price(id, type(link) == "string" and link or nil)
                    rows[#rows + 1] = { id = id, name = type(link) == "string" and link or ("item:" .. id),
                        count = PlainNumber(info.stackCount) or 1, price = p, quality = PlainNumber(info.quality) }
                end
            end
        end
    end
    return rows
end

-- ---- display --------------------------------------------------------------------------------

local function Coins(copper, size)
    copper = math.floor(copper or 0)
    local f = (type(_G.C_CurrencyInfo) == "table" and _G.C_CurrencyInfo.GetCoinTextureString) or _G.GetCoinTextureString
    if type(f) == "function" then
        local ok, text = pcall(f, copper, size)
        if ok and type(text) == "string" then return text end
    end
    return string.format("%dg %ds %dc", math.floor(copper / 10000), math.floor((copper % 10000) / 100), copper % 100)
end
VT.Coins = Coins

local state = { result = nil, scheduled = false }

local function MoneyFrameOf(window)
    local m = type(window) == "table" and window.MoneyFrame or nil
    if type(m) ~= "table" then m = _G.ContainerFrameCombinedBagsMoneyFrame end
    if type(m) == "table" and type(m.GetBottom) == "function" then return m end
end

-- The coin text's font of Blizzard's money frame, so ours matches: path, size, flags (or nil).
local function MoneyFont(money)
    if type(money) ~= "table" then return nil end
    local name = type(money.GetName) == "function" and Plain(money:GetName()) or nil
    for _, key in ipairs({ "GoldButton", "SilverButton", "CopperButton" }) do
        local b = money[key]
        if type(b) ~= "table" and type(name) == "string" then b = _G[name .. key] end
        local fs = type(b) == "table" and (b.Text or (type(b.GetFontString) == "function" and b:GetFontString())
            or _G[(type(name) == "string" and name or "") .. key .. "Text"])
        if type(fs) == "table" and type(fs.GetFont) == "function" then
            local ok, path, size, flags = pcall(fs.GetFont, fs)
            if ok and type(path) == "string" and PlainNumber(size) then return path, size, flags end
        end
    end
end

function VT.Layout()
    local f, window = VT.frame, VT.window
    if not f or not window then return end
    local money = MoneyFrameOf(window)
    local path, size, flags = MoneyFont(money)
    if path and (VT.fontPath ~= path or VT.fontSize ~= size) then
        if pcall(VT.fs.SetFont, VT.fs, path, size, flags) then VT.fontPath, VT.fontSize = path, size end
    elseif not path and not VT.fontPath and _G.NumberFontNormal then
        pcall(VT.fs.SetFontObject, VT.fs, _G.NumberFontNormal)
        VT.fontPath = "object"
    end
    local y, mh, mw = 8, 16, 0
    if money then
        local mb, wb = PlainNumber(money:GetBottom()), PlainNumber(window:GetBottom())
        mh = PlainNumber(money:GetHeight()) or mh
        mw = PlainNumber(money:GetWidth()) or 0
        if mb and wb then y = (mb - wb) + (mh - 16) / 2 end
    end
    f:ClearAllPoints()
    f:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", 12, y)
    f:SetSize(16, 16)
    VT.maxWidth = (PlainNumber(window:GetWidth()) or 0) - mw - 30
end

function VT.Render()
    local f, fs = VT.frame, VT.fs
    if not f or not fs then return end
    if not VT.IsOn() or not VT.window or not VT.window:IsShown() then f:Hide(); return end
    VT.Layout()
    local r = VT.Sum(VT.Scan(VT.Bags(VT.window)))
    state.result = r
    local size = PlainNumber(VT.fontSize) or 12
    local value = "|cffffffff" .. Coins(r.total, size) .. "|r"
    local text = "|cffffd100" .. LABEL .. "|r " .. value
    fs:SetText(text)
    if VT.maxWidth and VT.maxWidth > 40 and (PlainNumber(fs:GetStringWidth()) or 0) > VT.maxWidth then
        fs:SetText("|cffffd100" .. SHORT_LABEL .. "|r " .. value)
    end
    f:SetSize(math.max(16, (PlainNumber(fs:GetStringWidth()) or 0) + 2), 16)
    f:Show()
end

-- One redraw per THROTTLE seconds however many events arrive.
function VT.Queue()
    if state.scheduled or not VT.frame or not VT.IsOn() then return end
    if not (VT.window and VT.window:IsShown()) then return end
    state.scheduled = true
    local after = type(_G.C_Timer) == "table" and _G.C_Timer.After
    local function run()
        state.scheduled = false
        local ok, err = pcall(VT.Render)
        if not ok then VT.lastError = tostring(err) end
    end
    if after then after(VT.THROTTLE, run) else run() end
end

function VT.Tooltip(owner)
    local tip, r = _G.GameTooltip, state.result
    if type(tip) ~= "table" or not r then return end
    tip:SetOwner(owner, "ANCHOR_TOPLEFT")
    tip:AddLine("Sell to vendor", 1, 0.82, 0)
    tip:AddDoubleLine("Junk (grey): " .. r.junkItems .. " items", Coins(r.junk), 0.62, 0.62, 0.62, 1, 1, 1)
    tip:AddDoubleLine("Other items: " .. r.otherItems, Coins(r.other), 1, 1, 1, 1, 1, 1)
    if #r.top > 0 then
        tip:AddLine(" ")
        tip:AddLine("Most valuable:", 1, 0.82, 0)
        for _, e in ipairs(r.top) do
            tip:AddDoubleLine(e.name .. (e.count > 1 and (" x" .. e.count) or ""), Coins(e.value), 1, 1, 1, 1, 1, 1)
        end
    end
    tip:AddLine(" ")
    tip:AddLine("What a merchant pays for it, not the auction value.", 0.7, 0.7, 0.7, true)
    tip:Show()
end

-- Called once the Combined Backpack exists (the main file calls it where it hooks the window).
function VT.Attach(window)
    if VT.window or type(window) ~= "table" or type(_G.CreateFrame) ~= "function" then return end
    VT.window = window
    local f = _G.CreateFrame("Frame", nil, window)
    VT.frame = f
    local okL, lvl = pcall(window.GetFrameLevel, window)
    if okL and PlainNumber(lvl) then f:SetFrameLevel(lvl + 5) end
    f:EnableMouse(true)
    local fs = f:CreateFontString(nil, "OVERLAY")
    fs:SetPoint("LEFT", f, "LEFT", 0, 0)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    VT.fs = fs
    f:SetScript("OnEnter", function(self) pcall(VT.Tooltip, self) end)
    f:SetScript("OnLeave", function() if _G.GameTooltip then _G.GameTooltip:Hide() end end)
    f:Hide()
    pcall(window.HookScript, window, "OnShow", function() VT.Queue(); pcall(VT.Render) end)
    pcall(window.HookScript, window, "OnHide", function() f:Hide() end)
    if window:IsShown() then pcall(VT.Render) end
end

-- Setting toggled: draw or hide now.
function VT.Refresh()
    if not VT.frame then return end
    if VT.IsOn() then pcall(VT.Render) else VT.frame:Hide() end
end

-- Always-existing event frame (a hidden frame would never run OnUpdate; events need none).
local events = type(_G.CreateFrame) == "function" and _G.CreateFrame("Frame") or nil
if events then
    for _, name in ipairs({ "BAG_UPDATE_DELAYED", "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED" }) do
        pcall(events.RegisterEvent, events, name)
    end
    events:SetScript("OnEvent", function() VT.Queue() end)
end
