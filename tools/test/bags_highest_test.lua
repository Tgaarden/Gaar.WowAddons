-- LuaJIT test: GaarBagsForever "only the highest price" (1.24.0): vendor vs auction, one label in the top row.
-- Run: luajit tools/test/bags_highest_test.lua   (from the repo root)
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end

_G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
_G.NumberFontNormalSmall = { GetFont = function() return "p" end }
_G.CreateFont = function() return { SetFont = function(self, _, size) self.size = size end } end
local function FS() local f = { shown = false }
    function f:SetDrawLayer() end function f:SetPoint(p, _, _, x, y) self.at = { p, x, y } end function f:ClearAllPoints() end function f:SetJustifyH() end
    function f:Hide() self.shown = false end function f:Show() self.shown = true end
    function f:SetTextColor(r, g, b) self.rgb = { r, g, b } end function f:SetText(t) self.text = t end
    function f:SetWidth() end function f:GetStringWidth() return 0 end function f:SetFontObject(font) self.fsize = font and font.size; self.rgb = { 1, 1, 1 } end
    return f end
local function Button(w) local b = { w = w }
    function b:CreateFontString() local f = FS(); b.all = b.all or {}; b.all[#b.all + 1] = f; return f end
    function b:GetWidth() return self.w or 0 end
    function b:GetHeight() return self.w or 0 end
    function b:CreateTexture() local t = { shown = false }
        function t:SetColorTexture() end function t:SetAllPoints() end function t:Show() self.shown = true end function t:Hide() self.shown = false end
        b.strip = t; return t end
    return b end

local vendorPrice, auctionPrice, count = {}, {}, {}
_G.C_Container = { GetContainerItemInfo = function(_, slot) return { itemID = slot, hyperlink = "item:" .. slot, stackCount = count[slot] or 1 } end }
_G.C_Item = { GetItemInfo = function(link) local id = tonumber(tostring(link):match("(%d+)$")); return "n", "l", 1, 1, 1, "t", "s", 20, "", 0, vendorPrice[id] or 0 end }
_G.Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function(_, link) return auctionPrice[tonumber(link:match("(%d+)$"))] end } } }

local ns = {}
assert(loadfile("addons/GaarBagsForever/VendorPrice.lua"))("GaarBagsForever", ns)
assert(loadfile("addons/GaarBagsForever/AuctionPrice.lua"))("GaarBagsForever", ns)
local V, A = ns.Vendor, ns.Auction
V.CoinText = function() return true end
V.StackPrice = function() return false end
V.HighestOnly = function() return true end

-- Draws one button for slot; returns vendor label, auction label, button.
local function Draw(slot, w)
    local b = Button(w or 37)
    V.Update(b, 0, slot); A.Update(b, 0, slot)
    local vl = b.all and b.all[1]
    local al = V.auctionFS[b]
    if vl == al then vl = nil end
    return vl, al, b
end
local function shown(l) return l and l.shown and true or false end

vendorPrice[1], auctionPrice[1] = 500, 100          -- vendor higher
local vl, al = Draw(1)
eq(shown(vl), true, "vendor higher: vendor shown"); eq(shown(al), false, "vendor higher: auction hidden"); eq(vl.at[1], "TOPLEFT", "vendor moved to the top row"); eq(vl.at[3], -2, "top row y -2")
eq(vl.rgb[1], 1, "vendor keeps its colour (white)")
vendorPrice[2], auctionPrice[2] = 100, 500          -- auction higher
vl, al = Draw(2)
eq(shown(al), true, "auction higher: auction shown"); eq(shown(vl), false, "auction higher: vendor hidden"); eq(al.at[1], "TOPLEFT", "auction in the top row"); eq(al.rgb[2], 0.6, "auction keeps its colour (orange)")
vendorPrice[3], auctionPrice[3] = 300, 300          -- tie
vl, al = Draw(3)
eq(shown(vl), true, "tie: vendor shown"); eq(shown(al), false, "tie: auction hidden")
vendorPrice[4], auctionPrice[4] = 300, nil          -- auction unknown
vl, al = Draw(4)
eq(shown(vl), true, "auction nil: vendor shown"); eq(vl.at[1], "TOPLEFT", "auction nil: vendor in the top row"); eq(al, nil, "auction nil: no auction label")
vendorPrice[5], auctionPrice[5] = 0, 700            -- vendor 0
vl, al = Draw(5)
eq(shown(al), true, "vendor 0: auction shown"); eq(vl, nil, "vendor 0: no vendor label")
vendorPrice[6], auctionPrice[6], count[6] = 10, 5, 20   -- stack mode: both multiplied alike
V.StackPrice = function() return true end
vl, al = Draw(6)
eq(shown(vl), true, "stack mode: vendor higher still shown"); eq(vl.text, "2s", "stack mode: the stack total is shown (10c x 20 = 200c = 2s)")
eq(shown(al), false, "stack mode: auction hidden")
auctionPrice[6] = 50
vl, al = Draw(6); eq(shown(al), true, "stack mode: auction higher shown"); eq(shown(vl), false, "stack mode: vendor hidden")
V.StackPrice = function() return false end

-- a secret/unknown number: no comparison, both shown (the staged price is nil)
do
    local b = Button(37); vendorPrice[7], auctionPrice[7] = 100, 200
    V.Update(b, 0, 7); A.Update(b, 0, 7)
    local v, a = b.all[1], V.auctionFS[b]
    v.price = nil; V.Finish(b)
    eq(shown(v), true, "unknown price: vendor shown"); eq(shown(a), true, "unknown price: both shown"); eq(v.at[1], "LEFT", "both shown: vendor stays in the middle row")
end

-- toggle off: both labels, old positions
V.HighestOnly = function() return false end
vendorPrice[1], auctionPrice[1] = 500, 100
vl, al = Draw(1)
eq(shown(vl), true, "off: vendor shown"); eq(shown(al), true, "off: auction shown too"); eq(vl.at[1], "LEFT", "off: vendor in the middle row"); eq(al.at[1], "TOPLEFT", "off: auction on top")
V.HighestOnly = function() return true end

-- size: only the rows shown count. 30px button, count row on: three rows only fit at 8, one label + count row = 2 rows
V.CountRowOn = function() return true end
count[8] = 10; vendorPrice[8], auctionPrice[8] = 100, 50
V.HighestOnly = function() return false end
vl = Draw(8, 30); eq(vl.fsize, 8, "off, count row, 30px: three rows -> 8")
V.HighestOnly = function() return true end
vl = Draw(8, 30); eq(vl.fsize > 8, true, "highest only: one label + count row fit a bigger size (" .. tostring(vl.fsize) .. ")")
V.CountRowOn = function() return false end
count[9] = nil; vendorPrice[9], auctionPrice[9] = 100, 50
vl = Draw(9, 37); eq(vl.fsize, 12, "highest only, two-row layout: one row, the chosen 12")
V.GetFontSize = function() return 16 end; V.ClearSizeCache()
vl = Draw(9, 20); eq(vl.fsize, 16, "highest only: one row of 16 fits a 20px button (16 <= 16)")

if fails == 0 then print("bags_highest_test: ok") else os.exit(1) end
