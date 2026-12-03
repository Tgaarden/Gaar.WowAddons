--[[
  GaarMerchantForever - MerchantFlip.lua (since 1.6.0): an "AH flip" line in the tooltip of a
  MERCHANT item, saying whether buying it here and selling it on the Auction House pays.

      AH flip: +1s 23c   (AH 18s 99c - 5% - vendor 17s 50c)       green when > 0, red when < 0, grey at 0

  flip = AH price x (1 - cut) - vendor BUY price, per item. The cut is the one of the AH sell block
  (AuctionProfit.lua NetProfit: rounded to the nearest copper; 5%, or 15% at the neutral AHs).

  Vendor buy price: GetMerchantItemInfo(index) (price for `quantity` items per purchase, per item =
  price / quantity), or C_MerchantFrame.GetItemInfo(index) (table result, retail 11+) when that is what
  the client has. Items with an extended cost (currency / item costs) or price 0 get no line.
  AH price: Auctionator's PUBLIC API only (Auctionator.API.v1.GetAuctionPriceByItemLink / ...ByItemID,
  pcall'd). Auctionator not loaded: no line. Loaded but no price: grey "AH flip: no auction data".
  Taint: only hooksecurefunc(GameTooltip, "SetMerchantItem"); nothing replaced; secret values count
  as no value. Switch: GaarMerchantForeverDB.ahFlip (default on), /gmerch flip on|off.
]]

local _G = _G
local Auction = _G.GaarMerchantForeverAuction
local Flip = {}
_G.GaarMerchantForeverFlip = Flip

-- Pure: AH price x (1 - cut) - buy price, per item, in copper (rounded to the nearest copper).
-- ahPrice nil / <= 0 or buyPerItem missing -> nil. Returns diff, cut, receive.
function Flip.Flip(ahPrice, buyPerItem, rate)
    if type(ahPrice) ~= "number" or ahPrice ~= ahPrice or ahPrice <= 0 then return nil end
    if type(buyPerItem) ~= "number" or buyPerItem ~= buyPerItem or buyPerItem <= 0 then return nil end
    local cut, receive = Auction.NetProfit(ahPrice, 0, rate)
    if not cut then return nil end
    return math.floor(receive - buyPerItem + 0.5), cut, receive
end

if type(_G.CreateFrame) ~= "function" then return end -- headless test: only the pure part

local BF = _G.GaarForever
local CALLER = "GaarMerchantForever"
local GREEN, RED, GREY = { 0.3, 1, 0.3 }, { 1, 0.3, 0.3 }, { 0.6, 0.6, 0.6 }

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

local function On()
    local db = _G.GaarMerchantForeverDB
    return type(db) == "table" and db.enabled ~= false and db.ahFlip ~= false
end

local function Money(copper)
    copper = math.floor(Num(copper) or 0)
    if type(_G.GetCoinTextureString) == "function" then
        local ok, r = pcall(_G.GetCoinTextureString, copper)
        if ok and type(r) == "string" and r ~= "" then return r end
    end
    if BF and type(BF.Coins) == "function" then return BF.Coins(copper) end
    return copper .. "c"
end

local function Api()
    local a = _G.Auctionator
    local v1 = type(a) == "table" and type(a.API) == "table" and a.API.v1
    if type(v1) == "table" and (type(v1.GetAuctionPriceByItemLink) == "function"
        or type(v1.GetAuctionPriceByItemID) == "function") then return v1 end
    return nil
end

-- Buy price per item in copper, or nil (no price / extended cost / nothing readable).
local function BuyPerItem(index)
    local price, qty, ext
    local c = _G.C_MerchantFrame
    if type(c) == "table" and type(c.GetItemInfo) == "function" then
        local ok, t = pcall(c.GetItemInfo, index)
        if ok and type(t) == "table" then
            price, qty = Num(t.price), Num(t.stackCount) or Num(t.quantity)
            ext = Plain(t.hasExtendedCost)
        end
    end
    if price == nil and type(_G.GetMerchantItemInfo) == "function" then
        -- name, texture, price, quantity, numAvailable, isUsable, extendedCost
        local ok, _, _, p, q, _, _, e = pcall(_G.GetMerchantItemInfo, index)
        if ok then price, qty, ext = Num(p), Num(q), Plain(e) end
    end
    if ext == true then return nil end
    if type(_G.GetMerchantItemCostInfo) == "function" then
        local ok, n = pcall(_G.GetMerchantItemCostInfo, index)
        if ok and (Num(n) or 0) > 0 then return nil end
    end
    if not price or price <= 0 then return nil end
    if not qty or qty < 1 then qty = 1 end
    return price / qty
end

-- Auctionator's per-item price in copper, or nil.
local function AhPrice(link)
    local api = Api()
    if not api then return nil end
    local p
    if type(link) == "string" and type(api.GetAuctionPriceByItemLink) == "function" then
        local ok, r = pcall(api.GetAuctionPriceByItemLink, CALLER, link)
        if ok then p = Num(r) end
    end
    if p == nil and type(link) == "string" and type(api.GetAuctionPriceByItemID) == "function" then
        local id = tonumber(link:match("item:(%d+)"))
        if id then
            local ok, r = pcall(api.GetAuctionPriceByItemID, CALLER, id)
            if ok then p = Num(r) end
        end
    end
    if p and p > 0 then return p end
    return nil
end

local function LastLineText(tt)
    local name = tt.GetName and tt:GetName()
    local n = tt.NumLines and tt:NumLines()
    if not name or not n or n < 1 then return nil end
    local fs = _G[name .. "TextLeft" .. n]
    return fs and Plain(fs.GetText and fs:GetText()) or nil
end

local function Rate()
    if type(Auction.CutRate) == "function" then
        local ok, r = pcall(Auction.CutRate)
        if ok and type(r) == "number" then return r end
    end
    return 0.05
end

local function AddLine(tt, text, c)
    if LastLineText(tt) == text then return end -- already added for this tooltip fill
    tt:AddLine(text, c[1], c[2], c[3])
    tt:Show() -- resize
    return true
end

local function OnMerchantItem(tt, index)
    if not On() or Plain(index) == nil then return end
    if not Api() then return end
    local buy = BuyPerItem(index)
    if not buy then return end
    local link
    if type(_G.GetMerchantItemLink) == "function" then
        local ok, l = pcall(_G.GetMerchantItemLink, index)
        if ok then link = Plain(l) end
    end
    if type(link) ~= "string" then return end
    local ah = AhPrice(link)
    if not ah then return AddLine(tt, "AH flip: no auction data", GREY) end
    local rate = Rate()
    local diff = Flip.Flip(ah, buy, rate)
    if not diff then return end
    local sign = diff > 0 and "+" or (diff < 0 and "-" or "")
    local text = "AH flip: " .. sign .. Money(math.abs(diff))
        .. " |cff999999(AH " .. Money(ah) .. " - " .. string.format("%g", rate * 100) .. "% - vendor "
        .. Money(math.floor(buy + 0.5)) .. ")|r"
    if AddLine(tt, text, diff > 0 and GREEN or (diff < 0 and RED or GREY)) and Flip.ShowBorder then
        Flip.ShowBorder(tt, diff) -- BagFlip.lua: own coloured border
    end
end

-- Shared with BagFlip.lua (item tooltips outside the vendor window)
Flip.Api, Flip.AhPrice, Flip.Rate, Flip.Money = Api, AhPrice, Rate, Money

if type(_G.hooksecurefunc) == "function" and _G.GameTooltip and _G.GameTooltip.SetMerchantItem then
    _G.hooksecurefunc(_G.GameTooltip, "SetMerchantItem", function(tt, index)
        pcall(OnMerchantItem, tt, index)
    end)
end
