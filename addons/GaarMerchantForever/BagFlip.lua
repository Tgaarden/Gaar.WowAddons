--[[
  GaarMerchantForever - BagFlip.lua (since 1.8.0): the "AH flip" line on item tooltips outside the
  vendor window (bags, bank, mail ...), plus an own coloured border around the tooltip.

      AH flip: +1s 23c   (AH 18s 99c - 5% - paid 17s 50c)      or   (... - vendor 17s 50c)

  Buy price per item, first that exists:
    1. what you PAID (CostBasis.lua: GaarMerchantForeverCostDB.costs[itemID].paid), label "paid";
    2. the last vendor BUY price seen, GaarMerchantForeverCostDB.vendorBuy[itemID] = { price = per item,
       t = time }, filled on MERCHANT_SHOW / MERCHANT_UPDATE from every merchant item (extended cost and
       price 0 skipped, per item = price / stack), label "vendor";
    3. none: no line (loot you never saw at a vendor).
  The line is per item (a stack shows the single-item numbers), same maths as the merchant line.
  The merchant window's own tooltip (owner MerchantItem... / buyback) is skipped: MerchantFlip.lua
  already adds the line there. Only GameTooltip (not ItemRefTooltip). No "no auction data" line here.

  Border: ONE overlay frame (child of UIParent, never of GameTooltip), 4 edge textures of 2 px,
  anchored to GameTooltip TOPLEFT/BOTTOMRIGHT with -1/+1, green when flip > 0, red when < 0, none at 0.
  Shown when a flip line is added (merchant or bag), hidden on GameTooltip OnHide / OnTooltipCleared.
  Blizzard's tooltip border / NineSlice is never touched. Switches (GaarMerchantForeverDB): bagFlip,
  flipBorder. /gmerch flipbags|flipborder on|off, /gmerch flipdebug <itemID>.
  Taint: TooltipDataProcessor post call + HookScript only.
]]

local _G = _G
local Flip = _G.GaarMerchantForeverFlip or {}
_G.GaarMerchantForeverFlip = Flip

local GREEN, RED = { 0.3, 1, 0.3 }, { 1, 0.3, 0.3 }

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

-- ---- pure ---------------------------------------------------------------------------------------
-- Which buy price: the recorded price paid beats the cached vendor price. -> per item, "paid"|"vendor"
function Flip.ChooseSource(cost, vendor)
    if type(cost) == "table" and Num(cost.paid) and cost.paid > 0 then return cost.paid, "paid" end
    if type(vendor) == "table" and Num(vendor.price) and vendor.price > 0 then return vendor.price, "vendor" end
    return nil
end

-- Border colour for a flip difference: green > 0, red < 0, nil at 0 / no data.
function Flip.BorderColor(diff)
    if type(diff) ~= "number" or diff ~= diff then return nil end
    if diff > 0 then return GREEN end
    if diff < 0 then return RED end
    return nil
end

-- -> per-item copper of merchant item `index`, or nil (extended cost / price 0 / unreadable)
local function ReadPerItem(index)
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

local DAY = 86400
-- Reads every item of the open merchant into store (= the vendorBuy table). -> number stored/updated.
function Flip.ScanMerchant(store, now)
    if type(store) ~= "table" or type(_G.GetMerchantNumItems) ~= "function" then return 0 end
    local okN, n = pcall(_G.GetMerchantNumItems)
    n = okN and Num(n) or 0
    local count = 0
    for i = 1, n do
        local per = ReadPerItem(i)
        local link
        if per and type(_G.GetMerchantItemLink) == "function" then
            local ok, l = pcall(_G.GetMerchantItemLink, i)
            if ok then link = Plain(l) end
        end
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
        if per and id then
            local e = store[id]
            if type(e) ~= "table" or e.price ~= per or (now or 0) - (e.t or 0) > DAY then
                store[id] = { price = per, t = now }
            end
            count = count + 1
        end
    end
    return count
end

-- Full decision for an item. -> { source, buy, ah, diff, rate } or nil (no buy price / no AH price)
function Flip.Decide(cost, vendor, ah, rate)
    local buy, source = Flip.ChooseSource(cost, vendor)
    if not buy then return nil end
    local diff = Flip.Flip(ah, buy, rate)
    if not diff then return nil end
    return { source = source, buy = buy, ah = ah, diff = diff, rate = rate }
end

if type(_G.CreateFrame) ~= "function" then return end -- headless test: only the pure part

-- ---- storage ------------------------------------------------------------------------------------
local function Store()
    if type(_G.GaarMerchantForeverCostDB) ~= "table" then _G.GaarMerchantForeverCostDB = {} end
    local db = _G.GaarMerchantForeverCostDB
    if type(db.vendorBuy) ~= "table" then db.vendorBuy = {} end
    return db.vendorBuy
end
Flip.Store = Store

local function Now()
    local f = _G.time or (_G.os and _G.os.time)
    return type(f) == "function" and f() or 0
end

local function Settings() return _G.GaarMerchantForeverDB end
local function BagOn()
    local s = Settings()
    return type(s) == "table" and s.enabled ~= false and s.bagFlip ~= false
end
local function BorderOn()
    local s = Settings()
    return type(s) == "table" and s.enabled ~= false and s.flipBorder ~= false
end

-- ---- border -------------------------------------------------------------------------------------
local border
local function Border()
    if border then return border end
    local GT, UP = _G.GameTooltip, _G.UIParent
    if not GT or not UP then return nil end
    local f = _G.CreateFrame("Frame", nil, UP)
    f:EnableMouse(false)
    f.edges = {}
    for i = 1, 4 do
        local t = f:CreateTexture(nil, "OVERLAY")
        t:SetTexture("Interface\\Buttons\\WHITE8X8")
        f.edges[i] = t
    end
    local top, bottom, left, right = f.edges[1], f.edges[2], f.edges[3], f.edges[4]
    top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT"); top:SetHeight(2)
    bottom:SetPoint("BOTTOMLEFT"); bottom:SetPoint("BOTTOMRIGHT"); bottom:SetHeight(2)
    left:SetPoint("TOPLEFT", top, "BOTTOMLEFT"); left:SetPoint("BOTTOMLEFT", bottom, "TOPLEFT"); left:SetWidth(2)
    right:SetPoint("TOPRIGHT", top, "BOTTOMRIGHT"); right:SetPoint("BOTTOMRIGHT", bottom, "TOPRIGHT"); right:SetWidth(2)
    f:SetPoint("TOPLEFT", GT, "TOPLEFT", -1, 1)
    f:SetPoint("BOTTOMRIGHT", GT, "BOTTOMRIGHT", 1, -1)
    f:Hide()
    border = f
    return f
end

function Flip.HideBorder() if border then border:Hide() end end

function Flip.ShowBorder(tt, diff)
    if tt ~= _G.GameTooltip then return end
    local c = Flip.BorderColor(diff)
    if not c or not BorderOn() then return Flip.HideBorder() end
    local f = Border()
    if not f then return end
    f:SetFrameStrata(tt:GetFrameStrata())
    f:SetFrameLevel((tt:GetFrameLevel() or 1) + 5)
    for _, t in ipairs(f.edges) do t:SetColorTexture(c[1], c[2], c[3], 0.9) end
    f:Show()
end

-- ---- bag tooltip --------------------------------------------------------------------------------
local function HasFlipLine(tt)
    local name = tt.GetName and tt:GetName()
    local n = tt.NumLines and tt:NumLines()
    if not name or not n then return false end
    for i = 1, n do
        local fs = _G[name .. "TextLeft" .. i]
        local s = fs and Plain(fs.GetText and fs:GetText())
        if type(s) == "string" and s:find("AH flip:", 1, true) then return true end
    end
    return false
end

local function IsMerchantOwner(tt)
    local ok, owner = pcall(tt.GetOwner, tt)
    if not ok or type(owner) ~= "table" or type(owner.GetName) ~= "function" then return false end
    local n = Plain(owner:GetName())
    return type(n) == "string" and (n:find("^MerchantItem") ~= nil or n:find("^MerchantBuyBackItem") ~= nil)
end

local function Lookup(id)
    local C = _G.GaarMerchantForeverCost
    local cost = C and C.Get and C.Get(id) or nil
    return cost, Store()[id]
end

local function OnItem(tt, data)
    if tt ~= _G.GameTooltip or type(data) ~= "table" or not BagOn() then return end
    local id = Num(data.id)
    if not id or IsMerchantOwner(tt) or HasFlipLine(tt) then return end
    if not Flip.Api or not Flip.Api() then return end
    local cost, vendor = Lookup(id)
    if not Flip.ChooseSource(cost, vendor) then return end
    local link = Plain(data.hyperlink)
    if type(link) ~= "string" then link = "item:" .. id end
    local ah = Flip.AhPrice(link)
    if not ah then return end
    local d = Flip.Decide(cost, vendor, ah, Flip.Rate())
    if not d then return end
    local sign = d.diff > 0 and "+" or (d.diff < 0 and "-" or "")
    local text = "AH flip: " .. sign .. Flip.Money(math.abs(d.diff))
        .. " |cff999999(AH " .. Flip.Money(ah) .. " - " .. string.format("%g", d.rate * 100) .. "% - "
        .. d.source .. " " .. Flip.Money(math.floor(d.buy + 0.5)) .. ")|r"
    local c = d.diff > 0 and GREEN or (d.diff < 0 and RED or { 0.6, 0.6, 0.6 })
    tt:AddLine(text, c[1], c[2], c[3])
    tt:Show()
    Flip.ShowBorder(tt, d.diff)
end

function Flip.Debug(print, id)
    id = tonumber(id)
    if not id then print("flipdebug: /gmerch flipdebug <itemID>"); return end
    local cost, vendor = Lookup(id)
    local link = "item:" .. id
    local ah = Flip.Api and Flip.Api() and Flip.AhPrice(link) or nil
    local buy, source = Flip.ChooseSource(cost, vendor)
    local rate = Flip.Rate()
    local diff = Flip.Flip(ah, buy, rate)
    print("flipdebug item " .. id .. ": Auctionator " .. ((Flip.Api and Flip.Api()) and "loaded" or "missing")
        .. ", AH " .. tostring(ah) .. ", paid " .. tostring(cost and cost.paid)
        .. ", vendorBuy " .. tostring(vendor and vendor.price) .. ", source " .. tostring(source)
        .. ", rate " .. tostring(rate) .. ", diff " .. tostring(diff)
        .. ", bag line " .. (BagOn() and "on" or "off") .. ", border " .. (BorderOn() and "on" or "off"))
end

-- ---- hooks and events ---------------------------------------------------------------------------
do
    local P, E = _G.TooltipDataProcessor, _G.Enum
    if type(P) == "table" and type(P.AddTooltipPostCall) == "function" and type(E) == "table"
        and type(E.TooltipDataType) == "table" and E.TooltipDataType.Item then
        pcall(P.AddTooltipPostCall, E.TooltipDataType.Item, function(tt, data)
            pcall(OnItem, tt, data)
        end)
    end
    local GT = _G.GameTooltip
    if GT and GT.HookScript then
        pcall(GT.HookScript, GT, "OnHide", Flip.HideBorder)
        pcall(GT.HookScript, GT, "OnTooltipCleared", Flip.HideBorder)
    end
end

local ev = _G.CreateFrame("Frame")
ev:RegisterEvent("MERCHANT_SHOW")
ev:RegisterEvent("MERCHANT_UPDATE")
ev:SetScript("OnEvent", function()
    pcall(function()
        local s = Settings()
        if type(s) == "table" and s.enabled == false then return end
        Flip.ScanMerchant(Store(), Now())
    end)
end)
