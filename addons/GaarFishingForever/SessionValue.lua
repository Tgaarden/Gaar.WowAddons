--[[
  GaarFishingForever - session value (1.10): what the items fished up this session are worth, to a
  vendor and (with the optional Auctionator) at the auction house. Shown as one line on the session
  panel and per item in its tooltip; /gfish value on|off (saved account-wide as sessionValue,
  default on).

    * Vendor: count x the sell price (11th return of C_Item.GetItemInfo), cached per item ID;
      an item the client has not loaded yet is left out until GET_ITEM_INFO_RECEIVED.
    * Auction: count x Auctionator's per-unit price, public API only
      (Auctionator.API.v1.GetAuctionPriceByItemID), every call in pcall. An item without a price is
      left out and the total is marked with "~". Without Auctionator the Auction part is hidden.
  Only events; secret values are never compared (hub Num).
]]

local _, ns = ...
ns = type(ns) == "table" and ns or {}

local BF = _G.GaarForever
local Num = BF and BF.Num

local V = {}
ns.value = V

local CALLER = "GaarFishingForever"
local COLOR = { g = "ffd700", s = "c7c7cf", c = "eda55f" }
local vendorCache = {}      -- itemID -> sell price in copper (0 is a real price)

-- "1g 2s 3c", the number in white and the letter in its coin colour; zero parts left out, "0c" for 0.
function V.Coins(copper)
    copper = Num and Num(copper)
    if not copper then return "?" end
    copper = math.floor(math.abs(copper))
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local out = {}
    local function Add(n, l) out[#out + 1] = string.format("|cffffffff%d|r|cff%s%s|r", n, COLOR[l], l) end
    if g > 0 then Add(g, "g") end
    if s > 0 then Add(s, "s") end
    if c > 0 or #out == 0 then Add(c, "c") end
    return table.concat(out, " ")
end

local function ItemInfo(id)
    local c = _G.C_Item
    local f = (type(c) == "table" and type(c.GetItemInfo) == "function" and c.GetItemInfo) or _G.GetItemInfo
    if type(f) ~= "function" then return nil end
    local ok, a, b, c3, d, e, f6, g, h, i, j, sell = pcall(f, id)
    if not ok then return nil end
    return Num and Num(sell) or nil
end

-- Vendor sell price per unit in copper, or nil until the client knows the item.
function V.VendorPrice(id)
    local p = vendorCache[id]
    if p ~= nil then return p end
    p = ItemInfo(id)
    if p ~= nil then vendorCache[id] = p end
    return p
end

function V.HasAuctionator()
    local a = _G.Auctionator
    return type(a) == "table" and type(a.API) == "table" and type(a.API.v1) == "table"
        and type(a.API.v1.GetAuctionPriceByItemID) == "function"
end

-- Auctionator's price per unit in copper, or nil (no Auctionator, no price, any error).
function V.AuctionPrice(id)
    if not V.HasAuctionator() then return nil end
    local ok, p = pcall(_G.Auctionator.API.v1.GetAuctionPriceByItemID, CALLER, id)
    p = ok and Num and Num(p) or nil
    if p and p > 0 then return p end
    return nil
end

-- items: id -> { n = count }. Returns { vendor, auction, vendorMissing, auctionMissing, hasAuction }.
function V.Totals(items)
    local t = { vendor = 0, auction = 0, vendorMissing = 0, auctionMissing = 0, hasAuction = V.HasAuctionator() }
    for id, it in pairs(items or {}) do
        local n = Num and Num(it.n) or 0
        local v = V.VendorPrice(id)
        if v then t.vendor = t.vendor + n * v else t.vendorMissing = t.vendorMissing + 1 end
        if t.hasAuction then
            local a = V.AuctionPrice(id)
            if a then t.auction = t.auction + n * a else t.auctionMissing = t.auctionMissing + 1 end
        end
    end
    return t
end

-- The panel line, or nil when there is nothing fished yet.
function V.Line(items)
    if not next(items or {}) then return nil end
    local t = V.Totals(items)
    local s = "Value  Vendor " .. (t.vendorMissing > 0 and "~" or "") .. V.Coins(t.vendor)
    if t.hasAuction then
        s = s .. " \194\183 Auction " .. (t.auctionMissing > 0 and "~" or "") .. V.Coins(t.auction)
    end
    return s
end

-- One item for its tooltip line: "Vendor 1s · Auction 2s" (count x price), or nil.
function V.ItemText(id, n)
    n = Num and Num(n) or 0
    local parts = {}
    local v = V.VendorPrice(id)
    if v then parts[#parts + 1] = "Vendor " .. V.Coins(v * n) end
    if V.HasAuctionator() then
        local a = V.AuctionPrice(id)
        if a then parts[#parts + 1] = "Auction " .. V.Coins(a * n) end
    end
    return #parts > 0 and table.concat(parts, " \194\183 ") or nil
end

local db
function V.IsOn() return db ~= nil and db.sessionValue ~= false end

function V.SetOn(on, quiet)
    if not db then return end
    db.sessionValue = on and true or false
    if ns.stats and ns.stats.Refresh then ns.stats.Refresh() end
    if not quiet then
        local A = ns.addon
        if A and A.Print then A:Print("session value " .. (on and "on" or "off") .. ".") end
    end
end

function V.Slash(arg)
    local a = (arg or ""):lower()
    if a == "on" or a == "off" then V.SetOn(a == "on") else V.SetOn(not V.IsOn()) end
end

function V.HelpLine()
    return "/gfish value on | off - session value (vendor, and auction with Auctionator) on the panel (now "
        .. (V.IsOn() and "on" or "off") .. ")"
end

function V.StatusLine()
    return "session value: " .. (V.IsOn() and "on" or "off") .. "   Auctionator: " .. (V.HasAuctionator() and "yes" or "no")
end

function V.Bind(accountDb)
    db = accountDb
    if type(db.sessionValue) ~= "boolean" then db.sessionValue = true end
end

local events = CreateFrame("Frame")
pcall(events.RegisterEvent, events, "GET_ITEM_INFO_RECEIVED")
events:SetScript("OnEvent", function()
    pcall(function() if V.IsOn() and ns.stats and ns.stats.Refresh then ns.stats.Refresh() end end)
end)
