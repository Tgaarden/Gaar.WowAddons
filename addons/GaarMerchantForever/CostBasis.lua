--[[
  GaarMerchantForever - CostBasis.lua (since 1.7.0): remember what you PAID at vendors, account-wide,
  so the AH sell panel (AuctionProfit.lua) and item tooltips can tell you when you sell below cost.

  Capture. hooksecurefunc("BuyMerchantItem", fn(index, quantity)) and, when this client has it,
  C_MerchantFrame.BuyItem (same arguments). The hook runs right after the real call, before the server
  answers, so it only creates a PENDING purchase: item id (GetMerchantItemLink), price per item
  (price / stack size from C_MerchantFrame.GetItemInfo or GetMerchantItemInfo; extended-cost items and
  price 0 are skipped) and units = quantity. A second hook call with the same index and quantity within
  0.15 s is the same click arriving through both entry points and is ignored.
  Confirmation. The purchase is only RECORDED when it really happened: on BAG_UPDATE_DELAYED /
  MERCHANT_UPDATE / PLAYER_MONEY (and one check 2 s later) the bag count of the item (GetItemCount) has
  risen by the units since the hook. Without GetItemCount a money drop of about the cost (PLAYER_MONEY)
  is used. A pending purchase older than 6 s is dropped (bags full, not enough money, ...).

  Storage. GaarMerchantForeverCostDB (a SavedVariables, so account-wide: shared by every character):
      costs[itemID] = { paid = copper per item (weighted running average), n = units counted (capped at
                        200 so old prices fade), t = time of the last purchase, by = "Char-Realm" }
  Kept apart from GaarMerchantForeverDB, which strips keys it does not know.
  Switches (in GaarMerchantForeverDB): ahCost (AH sell panel rows), costTip (item tooltip line).
  Recording itself only follows the master switch. Taint: hooksecurefunc / events only.
]]

local _G = _G
local Cost = {}
_G.GaarMerchantForeverCost = Cost

local CAP = 200          -- units the running average remembers
local DUP_WINDOW = 0.15  -- s, same click through two entry points
local CHECK_AFTER = 2    -- s, one extra confirmation check
local EXPIRE = 6         -- s, unconfirmed purchases are dropped

-- ---- pure ---------------------------------------------------------------------------------------
-- Weighted running average. e = existing entry or nil. -> the entry (new table when e is nil).
function Cost.Merge(e, per, units, now, by)
    if type(per) ~= "number" or per ~= per or per <= 0 then return e end
    units = (type(units) == "number" and units >= 1) and math.floor(units) or 1
    if type(e) ~= "table" or type(e.paid) ~= "number" or type(e.n) ~= "number" or e.n < 1 then
        e = { paid = per, n = math.min(units, CAP) }
    else
        local newU = math.min(units, CAP)
        local oldU = math.min(e.n, CAP - newU)
        e.paid = (e.paid * oldU + per * newU) / (oldU + newU)
        e.n = oldU + newU
    end
    e.t, e.by = now, by
    return e
end

-- Plain-text money: "1g 2s 3c", zero units omitted ("20s"), "0c" for nothing.
function Cost.Text(copper)
    copper = math.floor((type(copper) == "number" and copper == copper and copper or 0) + 0.5)
    if copper < 0 then copper = 0 end
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local out = {}
    if g > 0 then out[#out + 1] = g .. "g" end
    if s > 0 then out[#out + 1] = s .. "s" end
    if c > 0 or #out == 0 then out[#out + 1] = c .. "c" end
    return table.concat(out, " ")
end

-- Pure: panel numbers. -> total cost for qty items, diff = profit - total (nil when no entry).
function Cost.Compare(entry, qty, profit)
    if type(entry) ~= "table" or type(entry.paid) ~= "number" or entry.paid <= 0 then return nil end
    if type(profit) ~= "number" or profit ~= profit then return nil end
    qty = (type(qty) == "number" and qty >= 1) and math.floor(qty) or 1
    local total = math.floor(entry.paid * qty + 0.5)
    return total, math.floor(profit) - total
end

if type(_G.CreateFrame) ~= "function" then return end -- headless test: only the pure part

-- ---- helpers ------------------------------------------------------------------------------------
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

local db -- GaarMerchantForeverCostDB, bound at ADDON_LOADED (or by Cost.Bind)

function Cost.Bind()
    if type(_G.GaarMerchantForeverCostDB) ~= "table" then _G.GaarMerchantForeverCostDB = {} end
    db = _G.GaarMerchantForeverCostDB
    if type(db.costs) ~= "table" then db.costs = {} end
    return db
end

local function Now()
    local f = _G.time or (_G.os and _G.os.time)
    return type(f) == "function" and f() or 0
end

local function Clock()
    local f = _G.GetTime
    return type(f) == "function" and Num(f()) or 0
end

local function Who()
    local name = type(_G.UnitName) == "function" and Plain(_G.UnitName("player")) or nil
    local realm = (type(_G.GetNormalizedRealmName) == "function" and Plain(_G.GetNormalizedRealmName()))
        or (type(_G.GetRealmName) == "function" and Plain(_G.GetRealmName())) or nil
    if type(name) ~= "string" then return "?" end
    if type(realm) == "string" and realm ~= "" then return name .. "-" .. realm end
    return name
end

local function MasterOn()
    local s = _G.GaarMerchantForeverDB
    return type(s) ~= "table" or s.enabled ~= false
end
function Cost.PanelOn()
    local s = _G.GaarMerchantForeverDB
    return type(s) == "table" and s.enabled ~= false and s.ahProfit ~= false and s.ahCost ~= false
end
function Cost.TipOn()
    local s = _G.GaarMerchantForeverDB
    return type(s) == "table" and s.enabled ~= false and s.costTip ~= false
end

-- ---- storage API --------------------------------------------------------------------------------
function Cost.Get(id)
    id = Num(id)
    if not id or not db then return nil end
    local e = db.costs[id]
    if type(e) == "table" and type(e.paid) == "number" and e.paid > 0 then return e end
    return nil
end

function Cost.Record(id, per, units)
    id = Num(id)
    if not id or not db then return nil end
    local e = Cost.Merge(db.costs[id], per, units, Now(), Who())
    if e then db.costs[id] = e end
    return e
end

function Cost.Reset() if db then db.costs = {} end end
function Cost.Forget(id)
    id = Num(id)
    if not id or not db or db.costs[id] == nil then return false end
    db.costs[id] = nil
    return true
end

function Cost.List(limit)
    local out = {}
    if db then
        for id, e in pairs(db.costs) do
            if type(e) == "table" and type(e.paid) == "number" then out[#out + 1] = { id = id, e = e } end
        end
    end
    table.sort(out, function(a, b)
        local ta, tb = a.e.t or 0, b.e.t or 0
        if ta ~= tb then return ta > tb end
        return a.id < b.id
    end)
    while limit and #out > limit do out[#out] = nil end
    return out
end

-- ---- reading the merchant -----------------------------------------------------------------------
-- -> link, per-item copper, or nil (extended cost, price 0, unreadable)
local function ReadOffer(index)
    if Plain(index) == nil then return nil end
    local price, stack, ext
    local c = _G.C_MerchantFrame
    if type(c) == "table" and type(c.GetItemInfo) == "function" then
        local ok, t = pcall(c.GetItemInfo, index)
        if ok and type(t) == "table" then
            price, stack = Num(t.price), Num(t.stackCount) or Num(t.quantity)
            ext = Plain(t.hasExtendedCost)
        end
    end
    if price == nil and type(_G.GetMerchantItemInfo) == "function" then
        local ok, _, _, p, q, _, _, e = pcall(_G.GetMerchantItemInfo, index)
        if ok then price, stack, ext = Num(p), Num(q), Plain(e) end
    end
    if ext == true then return nil end
    if type(_G.GetMerchantItemCostInfo) == "function" then
        local ok, n = pcall(_G.GetMerchantItemCostInfo, index)
        if ok and (Num(n) or 0) > 0 then return nil end
    end
    if not price or price <= 0 then return nil end
    if not stack or stack < 1 then stack = 1 end
    local link
    if type(_G.GetMerchantItemLink) == "function" then
        local ok, l = pcall(_G.GetMerchantItemLink, index)
        if ok then link = Plain(l) end
    end
    if type(link) ~= "string" then return nil end
    return link, price / stack
end

-- ---- capture + confirmation ---------------------------------------------------------------------
local pending = {} -- { id, per, units, cost, t, money, base, index }

local function Count(id)
    local f = _G.GetItemCount
    if type(f) ~= "function" then return nil end
    local ok, n = pcall(f, id)
    return ok and Num(n) or nil
end
local function Money()
    return type(_G.GetMoney) == "function" and Num(_G.GetMoney()) or nil
end
local lastMoney

function Cost.OnBuy(index, quantity)
    if not db or not MasterOn() then return end
    local link, per = ReadOffer(index)
    if not link then return end
    local id = tonumber(link:match("item:(%d+)"))
    if not id then return end
    local units = Num(quantity)
    units = (units and units >= 1) and math.floor(units) or 1
    local now = Clock()
    for _, p in ipairs(pending) do
        if p.index == index and p.units == units and now - p.t <= DUP_WINDOW then return end
    end
    local base = Count(id)
    if base then
        for _, p in ipairs(pending) do if p.id == id then base = base + p.units end end
    end
    pending[#pending + 1] = { id = id, per = per, units = units, cost = per * units, t = now,
        money = Money(), base = base, index = index }
    if type(_G.C_Timer) == "table" and type(_G.C_Timer.After) == "function" then
        pcall(_G.C_Timer.After, CHECK_AFTER, function() pcall(Cost.Check) end)
    end
end

-- Records what the bags / purse show has really happened; drops what never did.
function Cost.Check(event)
    if not db then return end
    local now = Clock()
    local money = Money()
    local delta = (event == "PLAYER_MONEY" and money and lastMoney) and (lastMoney - money) or 0
    if event == "PLAYER_MONEY" then lastMoney = money end
    local i = 1
    while i <= #pending do
        local p = pending[i]
        local done = false
        if p.base then
            local n = Count(p.id)
            done = n ~= nil and n >= p.base + p.units
        elseif event == "PLAYER_MONEY" and delta >= p.cost - 1 and delta > 0 then
            done = true; delta = delta - p.cost
        end
        if done then
            Cost.Record(p.id, p.per, p.units)
            table.remove(pending, i)
        elseif now - p.t > EXPIRE then
            table.remove(pending, i)
        else
            i = i + 1
        end
    end
end
function Cost.Pending() return pending end

-- ---- slash: /gmerch costs [reset | forget <itemID>] ---------------------------------------------
function Cost.Slash(arg, Print)
    arg = (arg or ""):lower()
    if arg == "reset" then
        Cost.Reset(); Print("all recorded costs cleared (account-wide).")
        return
    end
    local id = arg:match("^forget%s+(%d+)$")
    if id then
        Print(Cost.Forget(tonumber(id)) and ("forgot the cost of item " .. id .. ".") or ("no cost recorded for item " .. id .. "."))
        return
    end
    if arg ~= "" then Print("/gmerch costs | costs reset | costs forget <itemID>"); return end
    local list = Cost.List(20)
    if #list == 0 then Print("no costs recorded yet; buy something from a vendor."); return end
    Print("last " .. #list .. " recorded vendor purchases (account-wide), newest first:")
    for _, r in ipairs(list) do
        local name
        local f = (type(_G.C_Item) == "table" and _G.C_Item.GetItemNameByID) or nil
        if type(f) == "function" then local ok, n = pcall(f, r.id); name = ok and Plain(n) or nil end
        if type(name) ~= "string" and type(_G.GetItemInfo) == "function" then
            local ok, n = pcall(_G.GetItemInfo, r.id); name = ok and Plain(n) or nil
        end
        local when = (r.e.t and r.e.t > 0 and type(_G.date) == "function") and _G.date("%Y-%m-%d", r.e.t) or "?"
        Print(string.format("%s (%d): %s each, %d unit%s, by %s, %s", type(name) == "string" and name or "item",
            r.id, Cost.Text(r.e.paid), r.e.n or 0, (r.e.n or 0) == 1 and "" or "s", tostring(r.e.by or "?"), when))
    end
end

function Cost.Debug(print, id)
    local e = Cost.Get(id)
    if e then
        print("cost: item " .. tostring(id) .. " paid " .. Cost.Text(e.paid) .. " each over " .. tostring(e.n)
            .. " units, last by " .. tostring(e.by) .. "; option " .. (Cost.PanelOn() and "on" or "off"))
    else
        print("cost: none recorded for item " .. tostring(id) .. "; option " .. (Cost.PanelOn() and "on" or "off")
            .. "; pending " .. #pending)
    end
end

-- ---- item tooltip -------------------------------------------------------------------------------
local stamp = setmetatable({}, { __mode = "k" })

local function AddPaid(tt, id, key)
    if not Cost.TipOn() or type(tt) ~= "table" or type(tt.AddLine) ~= "function" then return end
    local e = Cost.Get(id)
    if not e then return end
    if key ~= nil and stamp[tt] == key then return end -- same fill of this tooltip
    local text = "Paid: " .. Cost.Text(e.paid) .. " (vendor, " .. tostring(e.by or "?") .. ")"
    local name = tt.GetName and tt:GetName()
    local n = tt.NumLines and tt:NumLines()
    if name and n and n > 0 then
        local fs = _G[name .. "TextLeft" .. n]
        local last = fs and Plain(fs.GetText and fs:GetText())
        if last == text then return end
    end
    stamp[tt] = key
    tt:AddLine(text, 0.6, 0.6, 0.6)
    if tt.Show then tt:Show() end
end

local function HookTooltips()
    local P, E = _G.TooltipDataProcessor, _G.Enum
    if type(P) == "table" and type(P.AddTooltipPostCall) == "function" and type(E) == "table"
        and type(E.TooltipDataType) == "table" and E.TooltipDataType.Item then
        pcall(P.AddTooltipPostCall, E.TooltipDataType.Item, function(tt, data)
            pcall(function()
                if type(data) ~= "table" then return end
                AddPaid(tt, data.id, data)
            end)
        end)
        return
    end
    local GT = _G.GameTooltip
    if type(_G.hooksecurefunc) == "function" and type(GT) == "table" and GT.SetBagItem then
        _G.hooksecurefunc(GT, "SetBagItem", function(tt, bag, slot)
            pcall(function()
                local c = _G.C_Container
                local id = type(c) == "table" and type(c.GetContainerItemID) == "function" and c.GetContainerItemID(bag, slot)
                if id then AddPaid(tt, id, nil) end
            end)
        end)
    end
end

-- ---- hooks and events ---------------------------------------------------------------------------
local function Hook()
    if type(_G.hooksecurefunc) ~= "function" then return end
    local function buy(index, quantity) pcall(Cost.OnBuy, index, quantity) end
    if type(_G.BuyMerchantItem) == "function" then pcall(_G.hooksecurefunc, "BuyMerchantItem", buy) end
    local c = _G.C_MerchantFrame
    if type(c) == "table" and type(c.BuyItem) == "function" then pcall(_G.hooksecurefunc, c, "BuyItem", buy) end
end
Cost.Hook = Hook
pcall(Hook)
pcall(HookTooltips)

local ev = _G.CreateFrame("Frame")
Cost.OnEvent = function(event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == "GaarMerchantForever" then Cost.Bind() end
    elseif event == "PLAYER_LOGIN" then
        lastMoney = Money()
    else
        Cost.Check(event)
    end
end
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "MERCHANT_UPDATE", "PLAYER_MONEY" }) do
    ev:RegisterEvent(e)
end
ev:SetScript("OnEvent", function(_, event, arg1) pcall(Cost.OnEvent, event, arg1) end)
