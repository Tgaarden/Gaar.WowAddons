-- GaarBagsForever: "Sell to vendor: <coins>" in the bottom bar of the Combined Backpack (since 1.29.0).
-- Since 1.30.0 also the auction total "(AH <coins>)" / "Sell on auction: <coins>" (Auctionator price x
-- stack count over every item that can be auctioned: bound items are skipped, items without an AH price
-- are only counted), own option auctionTotal.
--
-- The total vendor sell value of everything in the carried bags - the ones in that window and a
-- bag in a window of its own (Forever's fifth bag slot) alike (sum of sellPrice x stack count over
-- every slot; items without a sell price count 0; bank and keyring not included). It sits on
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
VT.AuctionIsOn = function() return true end -- replaced by the main file (setting auctionTotal)
VT.IsLocked = function() return false end -- replaced by the main file (the central IsItemLocked: manual lock OR gear-set)
VT.THROTTLE = 0.2
VT.TOP = 5
local LABEL, SHORT_LABEL, AUCTION_LABEL = "Sell to vendor:", "Vendor:", "Sell on auction:"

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

-- Pure: rows of { id, name, count, ah (per-item AH price or nil), bound } -> the auction totals. A bound
-- row is only counted (bound); a row with no usable AH price is counted (noData); the rest is
-- price x count. Top list as in Sum.
function VT.AuctionSum(rows, top)
    top = top or VT.TOP
    local r = { total = 0, priced = 0, noData = 0, bound = 0, top = {} }
    local byId, order = {}, {}
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        local count = PlainNumber(row.count) or 1
        if count < 1 then count = 1 end
        if row.bound == true then
            r.bound = r.bound + count
        else
            local price = PlainNumber(row.ah)
            if price and price > 0 then
                local value = price * count
                r.total = r.total + value
                r.priced = r.priced + count
                local key = row.id or row.name or (#order + 1)
                local e = byId[key]
                if not e then
                    e = { id = row.id, name = row.name or "?", count = 0, value = 0 }
                    byId[key] = e
                    order[#order + 1] = e
                end
                e.count, e.value = e.count + count, e.value + value
            else
                r.noData = r.noData + count
            end
        end
    end
    table.sort(order, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return tostring(a.name) < tostring(b.name)
    end)
    for i = 1, math.min(top, #order) do r.top[i] = order[i] end
    return r
end

-- Pure: the footer text. o = { vendor = bool, auction = bool (option AND Auctionator present),
-- vTotal, aTotal (copper), level = 0 full labels / 1 short labels / 2 short + compact AH value,
-- coins = function(copper) -> string, compact = function(copper) -> string, color = "ff9933" }.
-- Returns nil when nothing is to be shown.
function VT.BuildText(o)
    local gold, white = "|cffffd100", "|cffffffff"
    local level = o.level or 0
    local coins = o.coins or tostring
    local ahValue = (level >= 2 and o.compact) and o.compact(o.aTotal or 0) or coins(o.aTotal or 0)
    local col = "|cff" .. (o.color or "ff9933")
    if o.vendor then
        local text = gold .. (level >= 1 and SHORT_LABEL or LABEL) .. "|r " .. white .. coins(o.vTotal or 0) .. "|r"
        if o.auction then text = text .. " " .. col .. "(AH " .. ahValue .. ")|r" end
        return text
    elseif o.auction then
        if level >= 1 then return col .. "AH:|r " .. col .. ahValue .. "|r" end
        return gold .. AUCTION_LABEL .. "|r " .. col .. ahValue .. "|r"
    end
    return nil
end

-- ---- reading the bags -----------------------------------------------------------------------

-- The bags the totals cover: every bag the character carries - backpack, bags 1-4 and the fifth
-- bag slot (Enum.BagIndex.ReagentBag) - whether its items sit in the Combined Backpack or in a
-- window of their own; never the bank or the keyring. VT.Containers (set by the main file: its
-- CarriedContainers, the same list as the tooltip counts) gives the bag IDs. Without it: bags 0-4,
-- plus 5 when the window holds item buttons of it.
-- Up to 1.36.1 only the bags with item buttons in the window were read, so on Forever (bag 5 has its
-- own window) an unlocked stack there never reached the totals: with every other item padlocked,
-- "Sell on auction" read 0 (1.36.2).
VT.Containers = nil
function VT.Bags(window)
    local list, seen = {}, {}
    local function add(id)
        id = PlainNumber(id)
        if id and not seen[id] then seen[id] = true; list[#list + 1] = id end
    end
    local keyring = PlainNumber(_G.KEYRING_CONTAINER)
    local enum = type(_G.Enum) == "table" and type(_G.Enum.BagIndex) == "table" and _G.Enum.BagIndex or nil
    if enum and PlainNumber(enum.Keyring) then keyring = PlainNumber(enum.Keyring) end
    if type(VT.Containers) == "function" then
        local ok, ids = pcall(VT.Containers)
        if ok and type(ids) == "table" then
            for _, id in ipairs(ids) do
                if PlainNumber(id) ~= keyring then add(id) end
            end
        elseif not ok then
            VT.lastError = tostring(ids)
        end
    end
    if #list == 0 then for id = 0, 4 do add(id) end end
    if type(window) == "table" and type(window.EnumerateValidItems) == "function" then
        local ok, err = pcall(function()
            for _, button in window:EnumerateValidItems() do
                local id = type(button.GetBagID) == "function" and PlainNumber(button:GetBagID())
                if id == 5 then add(5); return end
            end
        end)
        if not ok then VT.lastError = tostring(err) end
    end
    return list
end

-- Is the item in bag/slot bound? true / false; nil when it cannot be told (then it counts as sellable).
local function IsBound(info, bag, slot)
    local b = Plain(info.isBound)
    if type(b) == "boolean" then return b end
    local I, L = _G.C_Item, _G.ItemLocation
    if type(I) == "table" and type(I.IsBound) == "function" and type(L) == "table"
        and type(L.CreateFromBagAndSlot) == "function" then
        local ok, loc = pcall(L.CreateFromBagAndSlot, L, bag, slot)
        if ok and loc then
            local ok2, r = pcall(I.IsBound, loc)
            r = ok2 and Plain(r) or nil
            if type(r) == "boolean" then return r end
        end
    end
    return nil
end

-- One slot as the totals see it, or nil when it is empty: { bag, slot, id, count, link, locked
-- (true / false; true too when the lock check fails), row (nil when locked) }. Shared by VT.Scan
-- and /gbf totaldebug, so the debug lines show exactly what the footer counts.
function VT.ReadSlot(bag, slot, wantAH)
    local C = _G.C_Container
    local get = type(C) == "table" and C.GetContainerItemInfo
    local price = ns.Vendor and ns.Vendor.SellPrice
    if type(get) ~= "function" or type(price) ~= "function" then return nil end
    local ok, info = pcall(get, bag, slot)
    if not ok or type(info) ~= "table" then return nil end
    local id = PlainNumber(info.itemID)
    if not id then return nil end
    local link = Plain(info.hyperlink)
    link = type(link) == "string" and link or nil
    local e = { bag = bag, slot = slot, id = id, link = link, count = PlainNumber(info.stackCount) or 1 }
    -- Locked items (padlock: manual or gear-set) are left out of both totals (since 1.34.0).
    local okL, locked = pcall(VT.IsLocked, id)
    e.locked = (okL and locked) and true or false
    if not okL then e.lockError = tostring(locked) end
    if e.locked then return e end
    local row = { id = id, name = link or ("item:" .. id), count = e.count, quality = PlainNumber(info.quality) }
    if Plain(info.hasNoValue) ~= true then row.price = price(id, link) end
    local A = ns.Auction
    if wantAH and A and A.Lookup then
        row.bound = IsBound(info, bag, slot) == true
        if not row.bound then
            local okA, p = pcall(A.Lookup, id, link)
            row.ah = okA and PlainNumber(p) or nil
        end
    end
    e.row = row
    return e
end

-- Rows for both totals (locked items are skipped): { id, name, count, price (vendor), quality, ah (Auctionator per item), bound }.
-- A hasNoValue item has no vendor price but may still have an AH price.
function VT.Scan(bags, wantAH)
    local rows = {}
    local C = _G.C_Container
    local slotsOf = type(C) == "table" and C.GetContainerNumSlots
    if type(slotsOf) ~= "function" then return rows end
    for _, bag in ipairs(bags) do
        local okN, n = pcall(slotsOf, bag)
        n = okN and PlainNumber(n) or 0
        for slot = 1, n do
            local e = VT.ReadSlot(bag, slot, wantAH)
            if e and e.row then rows[#rows + 1] = e.row end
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

local function AuctionWanted()
    local A = ns.Auction
    return VT.AuctionIsOn() and A ~= nil and type(A.Available) == "function" and A.Available() == true
end

local function AuctionHex()
    local A = ns.Auction
    local c = A and A.GetColor and A.GetColor() or { 1, 0.6, 0.2 }
    local function h(v) return string.format("%02x", math.max(0, math.min(255, math.floor((PlainNumber(v) or 1) * 255 + 0.5)))) end
    return h(c[1]) .. h(c[2]) .. h(c[3])
end

function VT.Render()
    local f, fs = VT.frame, VT.fs
    if not f or not fs then return end
    local vendorOn, ahOn = VT.IsOn(), AuctionWanted()
    if (not vendorOn and not ahOn) or not VT.window or not VT.window:IsShown() then f:Hide(); return end
    VT.Layout()
    local rows = VT.Scan(VT.Bags(VT.window), ahOn)
    local r = VT.Sum(rows)
    local a = ahOn and VT.AuctionSum(rows) or nil
    state.result, state.auction = r, a
    state.vendorOn = vendorOn
    local size = PlainNumber(VT.fontSize) or 12
    local o = { vendor = vendorOn, auction = ahOn, vTotal = r.total, aTotal = a and a.total or 0, color = AuctionHex(),
        coins = function(c) return Coins(c, size) end,
        compact = function(c) return (ns.Vendor and ns.Vendor.Compact and ns.Vendor.Compact(c)) or Coins(c, size) end }
    for level = 0, 2 do
        o.level = level
        fs:SetText(VT.BuildText(o))
        if not (VT.maxWidth and VT.maxWidth > 40) or (PlainNumber(fs:GetStringWidth()) or 0) <= VT.maxWidth then break end
    end
    f:SetSize(math.max(16, (PlainNumber(fs:GetStringWidth()) or 0) + 2), 16)
    f:Show()
    -- Tooltip open while the totals change (e.g. a padlock toggled): redraw it from the new numbers.
    local tip = _G.GameTooltip
    if type(tip) == "table" and type(tip.GetOwner) == "function" and tip:GetOwner() == f then pcall(VT.Tooltip, f) end
end

-- One redraw per THROTTLE seconds however many events arrive.
function VT.Queue()
    if state.scheduled or not VT.frame or not (VT.IsOn() or VT.AuctionIsOn()) then return end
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
    local tip, r, a = _G.GameTooltip, state.result, state.auction
    if type(tip) ~= "table" or not r then return end
    tip:SetOwner(owner, "ANCHOR_TOPLEFT")
    if state.vendorOn then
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
    end
    if a then
        if state.vendorOn then tip:AddLine(" ") end
        tip:AddLine("Auction", 1, 0.82, 0)
        tip:AddDoubleLine("Total", Coins(a.total), 1, 1, 1, 1, 1, 1)
        tip:AddDoubleLine("Items priced", tostring(a.priced), 1, 1, 1, 1, 1, 1)
        tip:AddDoubleLine("No AH data", a.noData .. " items", 0.7, 0.7, 0.7, 0.7, 0.7, 0.7)
        tip:AddDoubleLine("Bound (can't auction)", a.bound .. " items", 0.7, 0.7, 0.7, 0.7, 0.7, 0.7)
        if #a.top > 0 then
            tip:AddLine(" ")
            tip:AddLine("Most valuable on the AH:", 1, 0.82, 0)
            for _, e in ipairs(a.top) do
                tip:AddDoubleLine(e.name .. (e.count > 1 and (" x" .. e.count) or ""), Coins(e.value), 1, 1, 1, 1, 1, 1)
            end
        end
        tip:AddLine(" ")
        tip:AddLine("Auctionator's price per item x stack; before the AH cut.", 0.7, 0.7, 0.7, true)
    end
    tip:Show()
end

-- /gbf totaldebug: what the footer counts, slot by slot, from the same VT.ReadSlot the totals use.
-- One line per item: bag/slot, item ID, count, locked?, vendor, auction and whether it is in the
-- auction total (and why not). Then the bags left out (bank, keyring) and the totals.
function VT.DebugLines()
    local out = {}
    local function add(s) out[#out + 1] = s end
    local A = ns.Auction
    local ahFound = A ~= nil and type(A.Available) == "function" and A.Available() == true
    local ahOn = VT.AuctionIsOn() and ahFound
    local window = VT.window
    add("totaldebug: vendor total " .. (VT.IsOn() and "on" or "off") .. " \194\183 auction total "
        .. (VT.AuctionIsOn() and "on" or "off") .. " \194\183 Auctionator " .. (ahFound and "found" or "not found")
        .. " \194\183 bag window " .. (window and (window:IsShown() and "open" or "closed") or "not hooked"))
    local bags = VT.Bags(window)
    local counted = {}
    for _, b in ipairs(bags) do counted[b] = true end
    add("bags counted: " .. table.concat(bags, ", "))
    local C = _G.C_Container
    local slotsOf = type(C) == "table" and C.GetContainerNumSlots
    if type(slotsOf) ~= "function" then add("C_Container.GetContainerNumSlots missing: nothing can be read"); return out end
    local function Size(bag)
        local ok, n = pcall(slotsOf, bag)
        return ok and PlainNumber(n) or 0
    end
    local rows, lockedSlots = {}, 0
    for _, bag in ipairs(bags) do
        for slot = 1, Size(bag) do
            local e = VT.ReadSlot(bag, slot, ahOn)
            if e then
                local line = "bag " .. bag .. " slot " .. slot .. ": item " .. e.id .. " x" .. e.count
                    .. (e.link and (" " .. e.link) or "")
                if e.locked then
                    lockedSlots = lockedSlots + 1
                    local g = ns.GearSets
                    local okG, names = false, nil
                    if g and type(g.LockNames) == "function" then okG, names = pcall(g.LockNames, e.id) end
                    local why = (okG and type(names) == "table" and #names > 0) and ("gear set: " .. table.concat(names, ", ")) or "manual"
                    add(line .. " \194\183 locked (" .. why .. ") \194\183 AH total: no (locked)")
                else
                    local r = e.row
                    rows[#rows + 1] = r
                    local v = PlainNumber(r.price)
                    local vendor = (v and v > 0) and ("vendor " .. Coins(v) .. " each, " .. Coins(v * e.count)) or "vendor none"
                    local ah, inAH
                    if not ahOn then
                        ah, inAH = "AH -", "no (" .. (ahFound and "auction total off" or "Auctionator not found") .. ")"
                    elseif r.bound then
                        ah, inAH = "AH -", "no (bound)"
                    elseif r.ah and r.ah > 0 then
                        ah, inAH = "AH " .. Coins(r.ah) .. " each, " .. Coins(r.ah * e.count), "yes"
                    else
                        ah, inAH = "AH none", "no (no AH price)"
                    end
                    add(line .. " \194\183 unlocked" .. (e.lockError and (" (lock check failed: " .. e.lockError .. ")") or "")
                        .. " \194\183 " .. vendor .. " \194\183 " .. ah .. " \194\183 AH total: " .. inAH)
                end
            end
        end
    end
    -- Bags with slots that are not counted (bank, keyring, anything unexpected).
    for bag = -3, 20 do
        if not counted[bag] then
            local n = Size(bag)
            if n > 0 then add("bag " .. bag .. " (" .. n .. " slots): not counted (bank or keyring)") end
        end
    end
    local r = VT.Sum(rows)
    local a = VT.AuctionSum(rows)
    add("vendor total " .. Coins(r.total) .. " \194\183 auction total " .. Coins(a.total) .. " (priced " .. a.priced
        .. ", no AH data " .. a.noData .. ", bound " .. a.bound .. " items; locked " .. lockedSlots .. " slots)")
    local fs = VT.fs
    local shown = VT.frame and VT.frame:IsShown()
    add("footer now: " .. ((shown and fs and type(fs.GetText) == "function" and fs:GetText()) or "(hidden)"))
    if VT.lastError then add("last error: " .. VT.lastError) end
    return out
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
    if VT.IsOn() or VT.AuctionIsOn() then pcall(VT.Render) else VT.frame:Hide() end
end

-- Always-existing event frame (a hidden frame would never run OnUpdate; events need none).
local events = type(_G.CreateFrame) == "function" and _G.CreateFrame("Frame") or nil
if events then
    for _, name in ipairs({ "BAG_UPDATE_DELAYED", "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED" }) do
        pcall(events.RegisterEvent, events, name)
    end
    events:SetScript("OnEvent", function() VT.Queue() end)
end
