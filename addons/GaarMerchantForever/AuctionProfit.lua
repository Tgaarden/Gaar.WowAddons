--[[
  GaarMerchantForever - AuctionProfit.lua: what an auction really nets, shown under the "Create Auction"
  button of the Auction House sell tab.

      Two columns, centred under the button (since 1.4.1; widths measured, no wrapping, since 1.4.2;
      block centred vertically between the button and the bottom of the sell frame since 1.5.0):

      AH cut (5%):  -70c          | Real profit:  13s 27c
      You receive:  13s 27c       | Vendor value: 1s 20c    (since 1.4.0: vendor price per item x quantity)
      Per item:     411c          | vs vendor:    +12s 7c   (green + / red - / grey "same"; Real profit - Vendor value)
      Deposit back: +1s 20c       | Deposit risk: 14.6%     (since 1.5.0; see below)
                 Deposit is lost if it doesn't sell        (grey note, centred below both)

  Since 1.5.0: "Per item" = floor(receive / qty), only when qty > 1 (left column, after You receive).
  "Deposit risk" = deposit as % of Real profit, only when deposit > 0 and profit > 0 (right column, last):
  white under 10%, orange 10-25%, red above 25%.

  Since 1.9.0 (with a recorded cost, ahCost): right column ends with "Break-even: 40c" after vs cost = lowest unit
  price that nets what was paid (Auction.BreakEven); red below it, green at/above.

  Cut rule (one place, NetProfit): cut = floor(total * rate + 0.5), i.e. rounded to the nearest copper,
  half up. receive = total - cut. The deposit is returned when the auction sells, so it nets to zero:
  profit = receive (the deposit line is informational; the grey note says it is gone if the item does not sell).
  Rate: 5% normally, 15% at the neutral auction houses (Booty Bay, Gadgetzan, Everlook). A client API
  that reports the cut is used first when one exists (tried defensively); otherwise the zone / sub-zone
  names decide.

  Frames: the retail sell frames AuctionHouseFrame.ItemSellFrame and .CommoditiesSellFrame
  (Blizzard_AuctionHouseUI, load-on-demand), read through their pure getters (every name is
  type-checked and pcall'd; fallbacks read the price / quantity inputs); and the classic AuctionFrame
  (AuctionsCreateAuctionButton, BuyoutPrice / StartPrice) when that is what exists. Taint: only our own
  frame and FontStrings are created; Blizzard frames are only read, hooksecurefunc'd (the hook just marks
  our frame dirty) and used as anchors. A secret value is never compared: it counts as no value.
  Vendor comparison: the item comes from our SetItem hook (itemLocation), else sellFrame:GetItem(), else
  sellFrame.ItemDisplay; sell price = 11th return of C_Item.GetItemInfo / GetItemInfo (requested and
  refreshed on GET_ITEM_INFO_RECEIVED when not cached yet). Price 0 = "can't vendor", no comparison line.
  Switches: GaarMerchantForeverDB.ahProfit (default on), .ahVendor, .ahPerItem, .ahRisk (default on, need
  ahProfit), /gmerch ahprofit|ahvendor|ahperitem|ahrisk on|off, /gmerch ahdebug.
]]

local _G = _G
local Auction = {}
_G.GaarMerchantForeverAuction = Auction

local NEUTRAL_RATE, NORMAL_RATE = 0.15, 0.05

-- Pure: copper in, copper out. total <= 0 (or not a number) -> nil (nothing to show).
-- Returns cut, receive, profit, deposit.
function Auction.NetProfit(total, deposit, rate)
    if type(total) ~= "number" or total ~= total or total <= 0 then return nil end
    deposit = (type(deposit) == "number" and deposit == deposit and deposit > 0) and math.floor(deposit) or 0
    rate = (type(rate) == "number" and rate > 0 and rate < 1) and rate or NORMAL_RATE
    total = math.floor(total)
    local cut = math.floor(total * rate + 0.5)
    local receive = total - cut
    -- the deposit comes back when it sells, so it nets to zero against the profit
    return cut, receive, receive, deposit
end

-- Pure: vs the vendor. perItem = vendor sell price of one item, qty = stack being auctioned.
-- Returns vendorTotal, diff (profit - vendorTotal); nil when the item can't be vendored (price missing / 0).
function Auction.VendorDiff(profit, perItem, qty)
    if type(perItem) ~= "number" or perItem ~= perItem or perItem <= 0 then return nil end
    if type(profit) ~= "number" or profit ~= profit then return nil end
    qty = (type(qty) == "number" and qty >= 1) and math.floor(qty) or 1
    local total = math.floor(perItem) * qty
    return total, math.floor(profit) - total
end

-- Pure (since 1.9.0): break-even = the lowest UNIT price (copper) at which the auction nets at least what was paid.
-- The panel's cut is rounded on the TOTAL, so the test is total - cut(total) >= paid * qty with total = p * qty,
-- using NetProfit's own rounding. Starts at ceil(paid / (1 - rate)) and nudges down/up to the exact minimum.
-- paid = copper per item (may be fractional), qty = stack size. Returns nil without a usable paid price.
function Auction.BreakEven(paid, qty, rate)
    if type(paid) ~= "number" or paid ~= paid or paid <= 0 then return nil end
    qty = (type(qty) == "number" and qty >= 1) and math.floor(qty) or 1
    rate = (type(rate) == "number" and rate > 0 and rate < 1) and rate or NORMAL_RATE
    local need = math.floor(paid * qty + 0.5) -- same total as Cost.Compare
    local function passes(p)
        local _, receive = Auction.NetProfit(p * qty, 0, rate)
        return receive ~= nil and receive >= need
    end
    local p = math.max(1, math.ceil(paid / (1 - rate)))
    local guard = 0
    while p > 1 and passes(p - 1) and guard < 100 do p = p - 1; guard = guard + 1 end
    while not passes(p) and guard < 200 do p = p + 1; guard = guard + 1 end
    return p
end

-- Pure: net per item after the cut = floor(receive / qty) copper; only for qty > 1, else nil.
function Auction.PerItem(receive, qty)
    if type(receive) ~= "number" or receive ~= receive or receive < 0 then return nil end
    if type(qty) ~= "number" or qty ~= qty or qty <= 1 then return nil end
    return math.floor(receive / math.floor(qty))
end

-- Pure: deposit as a percent of Real profit. Only when deposit > 0 and profit > 0, else nil.
-- Returns pct, level: "low" (< 10), "mid" (10 - 25, orange), "high" (> 25, red).
function Auction.DepositRisk(deposit, profit)
    if type(deposit) ~= "number" or deposit ~= deposit or deposit <= 0 then return nil end
    if type(profit) ~= "number" or profit ~= profit or profit <= 0 then return nil end
    local pct = deposit / profit * 100
    return pct, (pct > 25 and "high") or (pct >= 10 and "mid") or "low"
end

if type(_G.CreateFrame) ~= "function" then return end -- headless test: only the pure part

local BF = _G.GaarForever
local function Plain(v)
    local f = _G.issecretvalue
    if type(f) == "function" and f(v) then return nil end
    return v
end
local function Num(v)
    v = Plain(v)
    if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return nil end
    return v
end
local function Str(v)
    v = Plain(v)
    if type(v) ~= "string" or v == "" then return nil end
    return v
end

local function On()
    local db = _G.GaarMerchantForeverDB
    return type(db) == "table" and db.enabled ~= false and db.ahProfit ~= false
end

local function VendorOn()
    local db = _G.GaarMerchantForeverDB
    return On() and type(db) == "table" and db.ahVendor ~= false
end

local function PerItemOn()
    local db = _G.GaarMerchantForeverDB
    return On() and type(db) == "table" and db.ahPerItem ~= false
end

local function RiskOn()
    local db = _G.GaarMerchantForeverDB
    return On() and type(db) == "table" and db.ahRisk ~= false
end

local function Money(copper)
    copper = math.floor(Num(copper) or 0)
    local s
    if type(_G.GetCoinTextureString) == "function" then
        local ok, r = pcall(_G.GetCoinTextureString, copper)
        if ok and type(r) == "string" and r ~= "" then s = r end
    end
    if s then return s end
    if BF and type(BF.Coins) == "function" then return BF.Coins(copper) end
    return copper .. "c"
end

-- ---- cut rate ------------------------------------------------------------------------------------
local NEUTRAL_NAMES = { "booty bay", "gadgetzan", "everlook" }

local function ZoneNames()
    local out = {}
    for _, fn in ipairs({ "GetRealZoneText", "GetZoneText", "GetSubZoneText", "GetMinimapZoneText" }) do
        local f = _G[fn]
        if type(f) == "function" then
            local ok, r = pcall(f)
            r = ok and Str(r)
            if r then out[#out + 1] = r end
        end
    end
    return out
end

local function IsNeutralZone()
    for _, z in ipairs(ZoneNames()) do
        local l = z:lower()
        for _, n in ipairs(NEUTRAL_NAMES) do
            if l:find(n, 1, true) then return true, z end
        end
    end
    return false
end

-- API guess first (names unverified on this client), the zone names otherwise. -> rate, source
local function CutRate()
    local c = _G.C_AuctionHouse
    if type(c) == "table" then
        for _, name in ipairs({ "GetAuctionHouseCutRate", "GetCutRate", "GetAuctionCutRate" }) do
            if type(c[name]) == "function" then
                local ok, r = pcall(c[name])
                r = ok and Num(r)
                if r and r > 1 and r < 100 then r = r / 100 end
                if r and r > 0 and r < 1 then return r, "C_AuctionHouse." .. name end
            end
        end
    end
    local neutral, z = IsNeutralZone()
    if neutral then return NEUTRAL_RATE, "zone " .. tostring(z) end
    return NORMAL_RATE, "default"
end
Auction.CutRate = CutRate -- used by MerchantFlip.lua

-- ---- reading the sell frames -----------------------------------------------------------------------
local function Getter(obj, name, ...)
    if type(obj) ~= "table" then return nil end
    local f = obj[name]
    if type(f) ~= "function" then return nil end
    local ok, r = pcall(f, obj, ...)
    if ok then return Num(r) end
    return nil
end

local function ReadRetail(sf)
    local info = { names = {} }
    local function try(label, obj, name)
        local v = Getter(obj, name)
        info.names[#info.names + 1] = label .. "=" .. (v ~= nil and tostring(v) or "-")
        return v
    end
    local qty = try("GetQuantity", sf, "GetQuantity") or try("QuantityInput:GetQuantity", sf.QuantityInput, "GetQuantity") or 1
    local total = try("GetTotalPrice", sf, "GetTotalPrice")
    if not total then
        local unit = try("GetUnitPrice", sf, "GetUnitPrice") or try("GetPrice", sf, "GetPrice")
            or try("PriceInput:GetAmount", sf.PriceInput, "GetAmount")
        if unit then total = unit * math.max(qty, 1) end
    end
    local dep = try("GetDepositAmount", sf, "GetDepositAmount")
        or (type(sf.Deposit) == "table" and try("Deposit.MoneyDisplayFrame:GetAmount", sf.Deposit.MoneyDisplayFrame, "GetAmount"))
    info.total, info.deposit, info.qty = total, dep, qty
    return info
end

local function ReadClassic()
    local info = { names = {} }
    local get = _G.MoneyInputFrame_GetCopper
    if type(get) ~= "function" then return info end
    local function copper(f)
        if type(f) ~= "table" then return nil end
        local ok, r = pcall(get, f)
        return ok and Num(r) or nil
    end
    local buy, start = copper(_G.BuyoutPrice), copper(_G.StartPrice)
    info.names[#info.names + 1] = "buyout=" .. tostring(buy) .. " start=" .. tostring(start)
    info.total = (buy and buy > 0) and buy or start
    local dm = _G.AuctionsDepositMoneyFrame
    local dep = type(dm) == "table" and Num(dm.staticMoney)
    info.deposit = dep or nil
    if type(_G.GetAuctionSellItemInfo) == "function" then
        local ok, _, _, count = pcall(_G.GetAuctionSellItemInfo)
        info.qty = ok and Num(count) or nil
    end
    return info
end

-- Which sell UI is up. -> kind ("item"/"commodities"/"classic"), frame, anchor button
local function Active()
    local ah = _G.AuctionHouseFrame
    if type(ah) == "table" and type(ah.IsShown) == "function" and ah:IsShown() then
        for _, key in ipairs({ "ItemSellFrame", "CommoditiesSellFrame" }) do
            local sf = ah[key]
            if type(sf) == "table" and type(sf.IsShown) == "function" and sf:IsShown() and sf.PostButton then
                return key, sf, sf.PostButton, ah
            end
        end
    end
    local af, btn = _G.AuctionFrame, _G.AuctionsCreateAuctionButton
    local ac = _G.AuctionFrameAuctions
    if type(af) == "table" and af:IsShown() and btn and type(ac) == "table" and ac:IsShown() then
        return "classic", ac, btn, af
    end
end

-- ---- the item being auctioned / its vendor price ------------------------------------------------------
local stored = setmetatable({}, { __mode = "k" }) -- sell frame -> what its SetItem hook last received
local requested = {}

local function Call(obj, name, ...)
    if type(obj) ~= "table" then return nil end
    local f = obj[name]
    if type(f) ~= "function" then return nil end
    local ok, a = pcall(f, obj, ...)
    if ok then return Plain(a) end
    return nil
end

-- value (ItemLocation table / item link / itemID) -> id, link
local function FromValue(v)
    v = Plain(v)
    if type(v) == "number" and v > 0 then return v, nil end
    if type(v) == "string" and v ~= "" then
        return tonumber(v:match("item:(%d+)")), v
    end
    if type(v) == "table" then
        local C = _G.C_Item
        if type(C) == "table" then
            if type(C.DoesItemExist) == "function" then
                local ok, ex = pcall(C.DoesItemExist, v)
                if ok and ex == false then return nil end
            end
            local id, link
            if type(C.GetItemID) == "function" then
                local ok, r = pcall(C.GetItemID, v); id = ok and Num(r) or nil
            end
            if type(C.GetItemLink) == "function" then
                local ok, r = pcall(C.GetItemLink, v); link = ok and Str(r) or nil
            end
            if id or link then return id or tonumber((link or ""):match("item:(%d+)")), link end
        end
        local lid, llink = Num(Call(v, "GetItemID")), Str(Call(v, "GetItemLink"))
        if lid or llink then return lid, llink end
    end
end

-- -> id, link, source ("SetItem hook" / "GetItem()" / "ItemDisplay" / "classic sell slot")
function Auction.ResolveItem(kind, sf)
    if kind == "classic" then
        if type(_G.GetAuctionSellItemInfo) == "function" then
            local ok, name = pcall(_G.GetAuctionSellItemInfo)
            name = ok and Str(name)
            if name and type(_G.GetItemInfo) == "function" then
                local ok2, _, link = pcall(_G.GetItemInfo, name)
                link = ok2 and Str(link)
                if link then return tonumber(link:match("item:(%d+)")), link, "classic sell slot" end
            end
        end
        return nil
    end
    local id, link = FromValue(stored[sf])
    if id or link then return id, link, "SetItem hook" end
    id, link = FromValue(Call(sf, "GetItem"))
    if id or link then return id, link, "GetItem()" end
    local d = type(sf) == "table" and sf.ItemDisplay
    if type(d) == "table" then
        id, link = FromValue(Call(d, "GetItemLink"))
        if id or link then return id, link, "ItemDisplay:GetItemLink()" end
        id, link = FromValue(Call(d, "GetItemLocation"))
        if id or link then return id, link, "ItemDisplay:GetItemLocation()" end
    end
end

-- vendor sell price of one item -> copper, or nil + "pending" / "unknown"
local function SellPrice(id, link)
    local fns = {}
    if type(_G.C_Item) == "table" and type(_G.C_Item.GetItemInfo) == "function" then fns[#fns + 1] = _G.C_Item.GetItemInfo end
    if type(_G.GetItemInfo) == "function" then fns[#fns + 1] = _G.GetItemInfo end
    for _, fn in ipairs(fns) do
        for _, arg in ipairs({ link or false, id or false }) do
            if arg then
                local ok, r1, _, _, _, _, _, _, _, _, _, price = pcall(fn, arg)
                if ok then
                    if type(r1) == "table" then price = r1.sellPrice end
                    price = Num(price)
                    if price then return price end
                end
            end
        end
    end
    if id and not requested[id] then
        requested[id] = true
        local C = _G.C_Item
        if type(C) == "table" and type(C.RequestLoadItemDataByID) == "function" then pcall(C.RequestLoadItemDataByID, id) end
    end
    return nil, id and "pending" or "unknown"
end

-- -> { id, link, source, per, total, diff, status = "ok" | "novendor" | "pending" | "noitem" }
function Auction.Vendor(info, profit)
    local id, link, source = Auction.ResolveItem(info.kind, info.frame)
    local v = { id = id, link = link, source = source }
    if not (id or link) then v.status = "noitem"; return v end
    local per, why = SellPrice(id, link)
    if not per then v.status = why or "pending"; return v end
    v.per = per
    if per <= 0 then v.status = "novendor"; return v end
    v.total, v.diff = Auction.VendorDiff(profit, per, info.qty)
    v.status = v.total and "ok" or "novendor"
    return v
end

-- ---- our frame ---------------------------------------------------------------------------------
-- Root cause of 1.3.0 showing nothing: Refresh() was only driven by the OnUpdate of our own panel, but the
-- panel was created (and shown) inside Refresh() - so it never ran. The driver is now the always-shown
-- event frame `ev` (below). The panel is also parented to the active sell frame itself, above it and its
-- PostButton in frame level, so the sell panel's own background can never cover it.
local panel, rows, note
local anchoredTo
local lastProfitText
local lastFree, lastOffset, lastBlockH
local dirty, acc = true, 0
local INTERVAL = 0.2
-- Two columns side by side, centred under the Create Auction button: left = AH cut, You receive, [Per
-- item], Deposit back; right = Real profit, [Vendor value, vs vendor], [Bought for, vs cost, Break-even],
-- [Deposit risk]. Rows are a pool of 12 label/value pairs (the most the panel can show: 4 left + 7 right)
-- handed out left column first. The grey deposit note sits on one line below the
-- taller column. Height = taller column's rows * ROW_H + note line + padding. The whole block is centred
-- vertically between the PostButton's bottom and the sell frame's bottom (minus BORDER_INSET).
-- Widths are measured from the real text at every refresh (labels / values never wrap, no fixed width):
-- label width = longest label of the column + 2, value anchored LEFT to the label's RIGHT with 3px gap,
-- column = label + 3 + longest value, panel = left column + COL_GAP + right column. If that is wider than
-- the sell frame minus MARGIN, the compact label set is used.
local COL_GAP, VAL_GAP, LABEL_PAD, MARGIN = 16, 3, 2, 20
local ROW_H = 11
local MAX_ROWS = 12
local BORDER_INSET, MIN_OFFSET = 4, 2
local NOTE_GAP, NOTE_H, PAD = 3, 12, 4

local NOTE_DEPOSIT = "|cff9d9d9dDeposit is lost if it doesn't sell|r"
local NOTE_BELOW = "|cffff6060Selling below what you paid!|r"

local function NoWrap(fs)
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    if fs.SetNonSpaceWrap then fs:SetNonSpaceWrap(false) end
    if fs.SetMaxLines then fs:SetMaxLines(1) end
end

local function TextW(fs)
    local w
    if fs.GetUnboundedStringWidth then w = fs:GetUnboundedStringWidth()
    elseif fs.GetStringWidth then w = fs:GetStringWidth() end
    w = Num(w)
    if not w then w = #(fs:GetText() or "") * 5 end
    return w
end

local function Build(parent)
    panel = CreateFrame("Frame", nil, parent)
    panel:SetSize(300, 3 * ROW_H + 2 + NOTE_H + PAD)
    panel:Hide()
    rows = {}
    for i = 1, MAX_ROWS do
        local l = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        l:SetJustifyH("RIGHT")
        NoWrap(l)
        local v = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        v:SetJustifyH("LEFT")
        NoWrap(v)
        rows[i] = { l = l, v = v }
    end
    note = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    note:SetJustifyH("CENTER")
    NoWrap(note)
    note:SetText(NOTE_DEPOSIT)
end

local function Hide() if panel then panel:Hide() end end

function Auction.PanelRows() return rows, note, panel end
function Auction.Vertical() return lastFree, lastOffset, lastBlockH end

-- Pure: vertical offset below the button. free = button bottom - sell frame bottom (inset already taken
-- off by the caller), h = block height. nil / non-numbers -> MIN_OFFSET; never less than MIN_OFFSET.
function Auction.CenterOffset(free, h)
    if type(free) ~= "number" or free ~= free or type(h) ~= "number" or h ~= h then return MIN_OFFSET end
    local off = (free - h) / 2
    off = math.floor(off * 2 + 0.5) / 2
    return math.max(MIN_OFFSET, off)
end -- for the tests

function Auction.Read()
    local kind, sf, btn, root = Active()
    if not kind then return nil end
    local info = (kind == "classic") and ReadClassic() or ReadRetail(sf)
    info.kind, info.frame, info.button, info.root = kind, sf, btn, root
    return info
end

function Auction.Refresh()
    if not On() then Hide(); return end
    local ok, info = pcall(Auction.Read)
    if not ok or not info then Hide(); return end
    local rate = CutRate()
    local cut, receive, profit, dep = Auction.NetProfit(info.total, info.deposit, rate)
    if not cut then Hide(); return end
    if not panel then Build(info.frame) end
    if anchoredTo ~= info.button or panel:GetParent() ~= info.frame then
        panel:SetParent(info.frame)
        panel:ClearAllPoints()
        panel:SetPoint("TOP", info.button, "BOTTOM", 0, -MIN_OFFSET)
        anchoredTo = info.button
        lastOffset = MIN_OFFSET
    end
    -- re-applied every refresh: Blizzard re-levels its children on show
    if panel.SetFrameStrata and info.frame.GetFrameStrata then panel:SetFrameStrata(info.frame:GetFrameStrata()) end
    local lvl = math.max(info.frame.GetFrameLevel and info.frame:GetFrameLevel() or 0,
        info.button.GetFrameLevel and info.button:GetFrameLevel() or 0)
    panel:SetFrameLevel(lvl + 20)
    panel:SetAlpha(1)
    local pct = string.format("%g", math.floor(rate * 1000 + 0.5) / 10)
    local warn = false
    -- label = { full, compact }
    local function lines_for()
        local left = {
            { { "AH cut (" .. pct .. "%):", "Cut " .. pct .. "%:" }, "|cffff6060-|r" .. Money(cut) },
            { { "You receive:", "Receive:" }, Money(receive) },
        }
        local per = PerItemOn() and Auction.PerItem(receive, info.qty)
        if per then left[#left + 1] = { { "Per item:", "Per item:" }, Money(per) } end
        left[#left + 1] = { { "Deposit back:", "Deposit:" }, dep > 0 and ("|cff60ff60+|r" .. Money(dep)) or Money(0) }
        local right = {
            { { "|cffffd100Real profit:|r", "|cffffd100Real profit:|r" }, "|cffffd100" .. Money(profit) .. "|r" },
        }
        if VendorOn() then
            local v = Auction.Vendor(info, profit)
            local VL = { "Vendor value:", "Vendor:" }
            if v.status == "ok" then
                right[#right + 1] = { VL, Money(v.total) }
                local d = v.diff
                right[#right + 1] = { { "vs vendor:", "vs vendor:" }, d > 0 and ("|cff60ff60+|r|cff60ff60" .. Money(d) .. "|r")
                    or d < 0 and ("|cffff6060-|r" .. Money(-d)) or "|cff9d9d9dsame|r" }
            elseif v.status == "novendor" then
                right[#right + 1] = { VL, "\226\128\148  |cff9d9d9d(can't vendor)|r" }
            elseif v.status == "pending" then
                right[#right + 1] = { VL, "|cff9d9d9d...|r" }
            end
        end
        warn = false
        local Cost = _G.GaarMerchantForeverCost
        if Cost and Cost.PanelOn() then
            local id = Auction.ResolveItem(info.kind, info.frame)
            local total, diff = Cost.Compare(Cost.Get(id), info.qty, profit)
            if total then
                right[#right + 1] = { { "Bought for:", "Cost:" }, Money(total) }
                warn = diff < 0
                right[#right + 1] = { { "vs cost:", "vs cost:" }, diff > 0 and ("|cff60ff60+|r|cff60ff60" .. Money(diff) .. "|r")
                    or diff < 0 and ("|cffff6060-|r" .. Money(-diff)) or "|cff9d9d9dsame|r" }
                local be = Auction.BreakEven(Cost.Get(id).paid, info.qty, rate)
                if be then
                    local q = (type(info.qty) == "number" and info.qty >= 1) and math.floor(info.qty) or 1
                    local colour = (info.total < be * q) and "|cffff6060" or "|cff60ff60"
                    right[#right + 1] = { { "Break-even:", "Break-even:" }, colour .. Money(be) .. "|r" }
                end
            end
        end
        if warn then
            right[1] = { { "|cffff6060Real profit:|r", "|cffff6060Real profit:|r" }, "|cffff6060" .. Money(profit) .. "|r" }
        end
        local risk, level = nil, nil
        if RiskOn() then risk, level = Auction.DepositRisk(dep, profit) end
        if risk then
            local txt = string.format("%g", math.floor(risk * 10 + 0.5) / 10) .. "%"
            local colour = (level == "high" and "|cffff6060") or (level == "mid" and "|cffff9020") or nil
            right[#right + 1] = { { "Deposit risk:", "Risk:" }, colour and (colour .. txt .. "|r") or txt }
        end
        -- flatten: left column first, remembering the column of each row
        local out = {}
        for _, ln in ipairs(left) do ln.col = 1; out[#out + 1] = ln end
        for _, ln in ipairs(right) do ln.col = 2; out[#out + 1] = ln end
        return out, #left, #right
    end
    local lines, leftN, rightN = lines_for()
    local showNote = dep > 0 or warn
    note:SetText(warn and NOTE_BELOW or NOTE_DEPOSIT)
    local noteW = showNote and TextW(note) or 0
    local colW, panelW
    local function layout(compact)
        local maxL, maxV = { 0, 0 }, { 0, 0 }
        for i, r in ipairs(rows) do
            local ln = lines[i]
            if ln then
                r.l:SetText(ln[1][compact and 2 or 1]); r.v:SetText(ln[2])
                local c = ln.col
                maxL[c] = math.max(maxL[c], TextW(r.l))
                maxV[c] = math.max(maxV[c], TextW(r.v))
            end
        end
        colW = {}
        for c = 1, 2 do colW[c] = (maxL[c] > 0) and (maxL[c] + LABEL_PAD + VAL_GAP + maxV[c]) or 0 end
        panelW = colW[1] + ((colW[2] > 0) and (COL_GAP + colW[2]) or 0)
        return maxL
    end
    local maxL = layout(false)
    local fw = info.frame.GetWidth and Num(info.frame:GetWidth()) or nil
    if fw and fw > 0 and panelW > fw - MARGIN then maxL = layout(true) end
    local contentW = panelW
    panelW = math.max(panelW, noteW)
    local off = (panelW - contentW) / 2
    for i, r in ipairs(rows) do
        local ln = lines[i]
        if ln then
            local c = ln.col
            local x = off + ((c == 2) and (colW[1] + COL_GAP) or 0)
            r.l:SetWidth(maxL[c] + LABEL_PAD)
            r.l:ClearAllPoints(); r.v:ClearAllPoints()
            r.l:SetPoint("TOPLEFT", panel, "TOPLEFT", x, -((ln.col == 1 and i or (i - leftN)) - 1) * ROW_H)
            r.v:SetPoint("LEFT", r.l, "RIGHT", VAL_GAP, 0)
            r.l:Show(); r.v:Show()
        else
            r.l:SetText(""); r.v:SetText("")
            r.l:Hide(); r.v:Hide()
        end
    end
    lastProfitText = rows[leftN + 1].v:GetText()
    local nrows = math.max(leftN, rightN)
    note:ClearAllPoints()
    note:SetPoint("TOP", panel, "TOP", 0, -(nrows * ROW_H + NOTE_GAP))
    panel:SetWidth(panelW)
    local blockH = nrows * ROW_H + PAD + (showNote and (NOTE_GAP + NOTE_H) or 0)
    panel:SetHeight(blockH)
    -- centre vertically between the button's bottom and the sell frame's bottom (minus the border inset)
    local bb = info.button.GetBottom and Num(info.button:GetBottom()) or nil
    local fb = info.frame.GetBottom and Num(info.frame:GetBottom()) or nil
    local free = (bb and fb) and (bb - fb - BORDER_INSET) or nil
    local off = Auction.CenterOffset(free, blockH)
    lastFree, lastOffset, lastBlockH = free, off, blockH
    panel:ClearAllPoints()
    panel:SetPoint("TOP", info.button, "BOTTOM", 0, -off)
    if showNote then note:Show() else note:Hide() end
    panel:Show()
end

function Auction.Debug(print)
    print = print or _G.print
    local kind, sf = Active()
    print("AH profit: option " .. (On() and "on" or "off") .. ", sell UI: " .. tostring(kind or "none found")
        .. (_G.AuctionHouseFrame and "" or " (AuctionHouseFrame not loaded)"))
    local rate, src = CutRate()
    print("options: net per item " .. (PerItemOn() and "on" or "off") .. ", deposit risk " .. (RiskOn() and "on" or "off"))
    print("vertical centring: free space=" .. tostring(lastFree) .. " block height=" .. tostring(lastBlockH)
        .. " offset=" .. tostring(lastOffset) .. " (min " .. MIN_OFFSET .. ", border inset " .. BORDER_INSET .. ")")
    print("cut rate " .. rate * 100 .. "% from " .. src .. "; zones: " .. table.concat(ZoneNames(), " / "))
    if kind then
        local ok, info = pcall(Auction.Read)
        if ok and info then
            print("read: total=" .. tostring(info.total) .. " deposit=" .. tostring(info.deposit) .. " qty=" .. tostring(info.qty))
            print("getters: " .. table.concat(info.names, ", "))
            if _G.GaarMerchantForeverCost then
                local cid = Auction.ResolveItem(info.kind, info.frame)
                _G.GaarMerchantForeverCost.Debug(print, cid)
                local ce = _G.GaarMerchantForeverCost.Get(cid)
                local be = ce and Auction.BreakEven(ce.paid, info.qty, (CutRate()))
                print("break-even (per item): " .. (be and (tostring(be) .. "c = " .. Money(be)) or "n/a (no recorded cost)"))
            end
            local okv, v = pcall(Auction.Vendor, info, select(3, Auction.NetProfit(info.total, info.deposit, (CutRate()))))
            if okv and v then
                print("vendor compare option " .. (VendorOn() and "on" or "off") .. ": item id=" .. tostring(v.id) .. " link=" .. tostring(v.link)
                    .. " from " .. tostring(v.source or "none") .. "; status " .. v.status)
                print("  vendor per item=" .. tostring(v.per) .. " total=" .. tostring(v.total) .. " (qty " .. tostring(info.qty) .. ") diff=" .. tostring(v.diff))
            else
                print("vendor lookup failed: " .. tostring(v))
            end
        else
            print("read failed: " .. tostring(info))
        end
    end
    local sfs = {}
    local ah = _G.AuctionHouseFrame
    if type(ah) == "table" then
        for _, k in ipairs({ "ItemSellFrame", "CommoditiesSellFrame" }) do
            local f = ah[k]
            local have = {}
            if type(f) == "table" then
                for _, n in ipairs({ "GetQuantity", "GetUnitPrice", "GetPrice", "GetTotalPrice", "GetDepositAmount",
                    "UpdateTotalPrice", "UpdatePostState", "SetItem", "OnDurationUpdated" }) do
                    if type(f[n]) == "function" then have[#have + 1] = n end
                end
            end
            sfs[#sfs + 1] = k .. ": " .. (type(f) == "table" and ("PostButton=" .. tostring(f.PostButton ~= nil) .. " methods " .. table.concat(have, ",")) or "missing")
        end
        print(table.concat(sfs, "; "))
    end
    if panel then
        local function try(f, ...) if type(f) ~= "function" then return "?" end local ok, r = pcall(f, ...) return ok and tostring(r) or "err" end
        local par = panel:GetParent()
        local pn = par and (par.GetName and par:GetName()) or nil
        local sfl = sf and sf.GetFrameLevel and sf:GetFrameLevel()
        local btn = sf and sf.PostButton
        print("our frame: parent=" .. tostring(pn or par) .. " shown=" .. try(panel.IsShown, panel) .. " visible=" .. try(panel.IsVisible, panel)
            .. " strata=" .. try(panel.GetFrameStrata, panel) .. " level=" .. try(panel.GetFrameLevel, panel)
            .. " (sell frame " .. tostring(sfl) .. ", PostButton " .. tostring(btn and btn.GetFrameLevel and btn:GetFrameLevel()) .. ")")
        print("  size=" .. try(panel.GetWidth, panel) .. "x" .. try(panel.GetHeight, panel) .. " top=" .. try(panel.GetTop, panel)
            .. " bottom=" .. try(panel.GetBottom, panel) .. " left=" .. try(panel.GetLeft, panel) .. " alpha=" .. try(panel.GetAlpha, panel)
            .. " profit line=" .. tostring(lastProfitText))
    else
        print("our frame: not created yet (Refresh never reached a positive total)")
    end
    print("classic AuctionFrame: " .. tostring(_G.AuctionFrame ~= nil))
end

-- ---- hooks and events -----------------------------------------------------------------------------
local hooked = {}
local HOOK_NAMES = { "UpdateTotalPrice", "UpdatePostState", "SetItem", "OnDurationUpdated", "UpdateDeposit", "SetQuantity" }
local function Mark() dirty = true end

local function HookAll()
    local ah = _G.AuctionHouseFrame
    if type(ah) == "table" and type(_G.hooksecurefunc) == "function" then
        for _, key in ipairs({ "ItemSellFrame", "CommoditiesSellFrame" }) do
            local sf = ah[key]
            if type(sf) == "table" and not hooked[sf] then
                hooked[sf] = true
                if type(sf.SetItem) == "function" then
                    pcall(_G.hooksecurefunc, sf, "SetItem", function(_, loc) stored[sf] = loc end)
                end
                for _, n in ipairs(HOOK_NAMES) do
                    if type(sf[n]) == "function" then pcall(_G.hooksecurefunc, sf, n, Mark) end
                end
                if type(sf.HookScript) == "function" then
                    pcall(sf.HookScript, sf, "OnShow", Mark)
                    pcall(sf.HookScript, sf, "OnHide", Mark)
                end
            end
        end
    end
    local ac = _G.AuctionFrameAuctions
    if type(ac) == "table" and not hooked[ac] and type(ac.HookScript) == "function" then
        hooked[ac] = true
        pcall(ac.HookScript, ac, "OnShow", Mark)
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("AUCTION_HOUSE_SHOW")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:RegisterEvent("ZONE_CHANGED")
ev:RegisterEvent("ZONE_CHANGED_NEW_AREA")
-- the driver: this frame is always shown, so its OnUpdate runs even while the panel is hidden
ev:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if dirty or acc >= INTERVAL then
        acc = 0; dirty = false
        local ok = pcall(Auction.Refresh)
        if not ok then Hide() end
    end
end)
ev:SetScript("OnEvent", function(_, event, arg1)
    pcall(function()
        if event == "GET_ITEM_INFO_RECEIVED" then Mark(); return end
        if event == "ADDON_LOADED" and arg1 ~= "Blizzard_AuctionHouseUI" and arg1 ~= "Blizzard_AuctionUI" then return end
        HookAll()
        Mark()
    end)
end)
pcall(HookAll)
