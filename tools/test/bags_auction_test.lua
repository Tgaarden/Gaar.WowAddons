-- LuaJIT test: GaarBagsForever auction price (Auctionator public API, stubbed).
-- Run: luajit tools/test/bags_auction_test.lua   (from the repo root)
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end

local registeredCb
_G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
local ns = {}
local function PinnedVendor()   -- icon format for these tests (the default is letters: tested at the end)
    local chunk = assert(loadfile("addons/GaarBagsForever/VendorPrice.lua"))
    return function(name, nsx) chunk(name, nsx); nsx.Vendor.CoinText = function() return false end; nsx.Vendor.StackPrice = function() return false end end
end
PinnedVendor()("GaarBagsForever", ns)
assert(loadfile("addons/GaarBagsForever/AuctionPrice.lua"))("GaarBagsForever", ns)
local A = ns.Auction

local function FS() local f = { shown = false }
    function f:SetDrawLayer() end function f:SetPoint(...) self.point = { ... } end function f:SetJustifyH(j) self.just = j end
    function f:Hide() self.shown = false end function f:Show() self.shown = true end
    function f:SetTextColor(r, g, b) self.rgb = { r, g, b } end function f:SetText(t) self.text = t end
    function f:SetWidth() end function f:GetStringWidth() return 0 end
    return f end
local function Button() local b = {}; function b:CreateFontString() b.fs = FS(); b.all = b.all or {}; b.all[#b.all + 1] = b.fs; return b.fs end; return b end
local ICON = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:1:0|t"
local slots = { [1] = { itemID = 10, hyperlink = "item:10" }, [2] = { itemID = 11, hyperlink = "item:11" },
                [3] = { itemID = 12, hyperlink = "item:12" }, [4] = { itemID = 13, hyperlink = "item:13", isBound = true },
                [5] = { itemID = 14, hyperlink = "item:14" } }
_G.C_Container = { GetContainerItemInfo = function(_, slot) return slots[slot] end }

-- Auctionator missing
local b = Button()
A.Update(b, 0, 1); eq(b.fs, nil, "no Auctionator: nothing")
eq(A.Available(), false, "not available")

_G.Auctionator = { API = { v1 = {
    GetAuctionPriceByItemLink = function(caller, link)
        eq(caller, "GaarBagsForever", "caller id")
        return ({ ["item:10"] = 135040, ["item:12"] = 250, ["item:13"] = 999 })[link]
    end,
    GetAuctionAgeByItemLink = function(_, link) return link == "item:12" and 7 or 1 end,
    GetAuctionPriceByItemID = function(_, id) if id == 14 then error("boom") end end,
    RegisterForDBUpdate = function(caller, cb) registeredCb = cb end,
} } }
eq(A.Available(), true, "available")
A.TryRegister(); eq(type(registeredCb), "function", "registered for DB update")

local b1, b2, b3, b4, b5 = Button(), Button(), Button(), Button(), Button()
A.Update(b1, 0, 1); eq(b1.fs.text, "13" .. ICON, "priced, coin icon"); eq(b1.fs.shown, true, "shown")
eq(b1.fs.rgb[1], 1, "default orange r"); eq(b1.fs.rgb[2], 0.6, "default orange g"); eq(b1.fs.rgb[3], 0.2, "default orange b"); eq(b1.fs.point[1], "TOPLEFT", "top-left"); eq(b1.fs.just, "LEFT", "left aligned")
eq(A.IsOldDefault({ 0.4, 0.8, 1 }), true, "old default recognised"); eq(A.IsOldDefault({ 1, 0.6, 0.2 }), false, "new default is not the old one"); eq(A.IsOldDefault({ 0.4, 0.8, 0.9 }), false, "a custom colour is kept"); eq(A.IsOldDefault(nil), false, "nil")
A.Update(b2, 0, 2); eq(b2.fs, nil, "nil price: nothing")
A.Update(b3, 0, 3); eq(b3.fs.text, "2|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:1:0|t", "old price text")
local st = A.Stale(A.DEFAULT_COLOR)
eq(b3.fs.rgb[1], st[1], "old -> derived stale colour"); eq(st[2] < 0.8 and st[3] < 1, true, "stale is darker")
A.GetColor = function() return { 1, 0, 0 } end
A.Update(b1, 0, 1); eq(b1.fs.rgb[1], 1, "custom colour"); eq(b1.fs.rgb[2], 0, "custom colour g")
A.GetColor = function() return A.DEFAULT_COLOR end
A.Update(b4, 0, 4); eq(b4.fs, nil, "soulbound: nothing")
A.Update(b5, 0, 5); eq(b5.fs, nil, "erroring API is contained")

A.IsOn = function() return false end
A.Update(b1, 0, 1); eq(b1.fs.shown, false, "off hides")
A.IsOn = function() return true end
A.Update(b1, nil, nil); eq(b1.fs.shown, false, "off-screen hides")
A.Update(b1, 0, 1); eq(b1.fs.shown, true, "back on")
-- Hover multiplier shared with the vendor label.
do
    local V = ns.Vendor
    local hb = Button(); V.hovered = hb
    slots[1].stackCount = 3
    A.Update(hb, 0, 1); eq(hb.all[1].text, "40" .. ICON, "auction stack value on hover (13.5g x 3 = 40g)")
    V.hovered = nil
    A.Update(hb, 0, 1); eq(hb.all[1].text, "13" .. ICON, "per unit when not hovered")
end

_G.Auctionator = nil
A.Update(b1, 0, 1); eq(b1.fs.shown, false, "Auctionator gone hides")

-- Text coin format (the default): number in the auction colour, the letter in the coin colour.
do
    _G.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function() return 135040 end } } }
    local nsT = {}
    assert(loadfile("addons/GaarBagsForever/VendorPrice.lua"))("GaarBagsForever", nsT)
    nsT.Vendor.StackPrice = function() return false end   -- the pre-1.23 behaviour; the stack-price default is tested below
    assert(loadfile("addons/GaarBagsForever/AuctionPrice.lua"))("GaarBagsForever", nsT)
    local bt = Button()
    nsT.Auction.Update(bt, 0, 1)
    eq(bt.all[1].text, "13|cffffd700g|r", "text format: letter in the gold colour"); eq(bt.all[1].rgb[1], 1, "text format: number keeps the auction colour (orange)")
    _G.Auctionator = nil
end

if fails == 0 then print("bags_auction_test: ok") else os.exit(1) end
