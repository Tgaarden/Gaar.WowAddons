-- LuaJIT test: GaarBagsForever "only the highest price" (1.24.0): vendor vs auction, one label in the top row.
-- Run: luajit tools/test/bags_highest_test.lua   (from the repo root)
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end

_G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
_G.NumberFontNormalSmall = { GetFont = function() return "p" end }
_G.CreateFont = function() return { SetFont = function(self, _, size) self.size = size end } end
local function FS() local f = { shown = false }
    function f:SetDrawLayer() end function f:SetPoint(p, _, _, x, y) self.at = { p, x, y }; self.pts = self.pts or {}; self.pts[#self.pts + 1] = p end function f:ClearAllPoints() self.pts = {} end function f:SetJustifyH(j) self.justify = j end
    function f:Hide() self.shown = false end function f:Show() self.shown = true end
    function f:SetTextColor(r, g, b) self.rgb = { r, g, b } end function f:SetText(t) self.text = t end
    function f:SetWidth(w) self.width = w end function f:GetStringWidth() return 0 end function f:SetFontObject(font) self.fsize = font and font.size; self.rgb = { 1, 1, 1 }; self.justify = "CENTER" end   -- the client takes the font object's colour and justification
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
eq(shown(vl), true, "stack mode: vendor higher still shown"); eq(vl.text, "2|cffc7c7cfs|r", "stack mode: the stack total is shown (10c x 20 = 200c = 2s)")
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

-- Price side (1.25.0): left (default) or mirrored on the right, right-justified.
do
    V.GetFontSize = function() return 12 end; V.ClearSizeCache()
    eq(V.Side(), "left", "side defaults to left")
    V.HighestOnly = function() return false end; V.CountRowOn = function() return false end
    vendorPrice[10], auctionPrice[10] = 500, 100
    local vl, al = Draw(10)
    eq(vl.at[1], "LEFT", "left: vendor middle-left"); eq(vl.at[2], 2, "left: x +2"); eq(al.at[1], "TOPLEFT", "left: auction top-left"); eq(al.at[2], 2, "left: auction x +2")
    V.Side = function() return "right" end; V.ClearSizeCache()
    vl, al = Draw(10)
    eq(vl.at[1], "RIGHT", "right: vendor middle-right"); eq(vl.at[2], V.RIGHT_X_TEXT, "right, letters: x = RIGHT_X_TEXT"); eq(vl.at[3], 0, "right: vendor y 0")
    eq(al.at[1], "TOPRIGHT", "right: auction top-right"); eq(al.at[2], V.RIGHT_X_TEXT, "right, letters: auction x = RIGHT_X_TEXT"); eq(al.at[3], -2, "right: auction y -2")
    eq(vl.justify, "RIGHT", "right: right-justified")
    V.CountRowOn = function() return true end
    count[11] = 10; vendorPrice[11], auctionPrice[11] = 500, 100
    vl, al, b = Draw(11)
    eq(vl.at[1], "BOTTOMRIGHT", "right, count row: vendor bottom-right"); eq(vl.at[3], 2, "right, count row: y 2")
    eq(b.all[2].at[1], "RIGHT", "right, count row: the count row mid-right")
    V.CountRowOn = function() return false end
    -- highest only on the right: the shown label in the top row on the right
    V.HighestOnly = function() return true end
    vl, al = Draw(10)
    eq(vl.at[1], "TOPRIGHT", "highest only, right: vendor in TOPRIGHT"); eq(vl.at[3], -2, "highest only, right: y -2")
    vendorPrice[12], auctionPrice[12] = 100, 500
    vl, al = Draw(12); eq(al.at[1], "TOPRIGHT", "highest only, right: auction in TOPRIGHT")
    -- fit near Blizzard's count: a stack, two rows, 37px, wide-ish label does not meet the count on the left but shares its side on the right
    V.HighestOnly = function() return false end
    V.GetFontSize = function() return 16 end
    count[13] = 10; vendorPrice[13], auctionPrice[13] = 500, 100
    local function Blizz(b) b.Count = { GetStringHeight = function() return 14 end, GetStringWidth = function() return 14 end, SetAlpha = function() end } end
    local function DrawB(slot) local b = Button(37); Blizz(b); V.Update(b, 0, slot); A.Update(b, 0, slot); return b.all[1] end
    V.Side = function() return "left" end; V.ClearSizeCache()
    eq(DrawB(13).fsize, 16, "left: short label clear of Blizzard's count: 16 (2 rows = 33 <= 33)")
    V.Side = function() return "right" end; V.ClearSizeCache()
    eq(DrawB(13).fsize, 9, "right: rows must stay above Blizzard's count (37 - 14 - 4 = 19: 2 rows of 9 + gap = 19)")
    V.Side = function() return "left" end

    -- 1.25.1: right alignment survives the refresh (SetFontObject resets the justification), one anchor point, no fixed width,
    -- coin icon offset 0, in both coin modes; switching sides leaves no stale points.
    for _, letters in ipairs({ true, false }) do
        V.CoinText = function() return letters end
        V.Side = function() return "right" end; V.HighestOnly = function() return false end; V.CountRowOn = function() return true end; V.ClearSizeCache()
        count[14] = 10; vendorPrice[14], auctionPrice[14] = 500, 100
        local b = Button(37); V.Update(b, 0, 14); A.Update(b, 0, 14); V.Update(b, 0, 14)   -- a second refresh: the font is set again
        local mode = letters and "letters" or "icons"
        for i, l in ipairs(b.all) do
            eq(l.justify, "RIGHT", "right/" .. mode .. ": label " .. i .. " right-justified after the refresh")
            eq(#l.pts, 1, "right/" .. mode .. ": label " .. i .. " has exactly one anchor point"); eq(l.at[2], letters and V.RIGHT_X_TEXT or V.RIGHT_X_ICON, "right/" .. mode .. ": label " .. i .. " x per mode")
            eq(l.pts[1]:sub(-5), "RIGHT", "right/" .. mode .. ": label " .. i .. " anchored on the right")
            eq(l.width, 0, "right/" .. mode .. ": label " .. i .. " has no fixed width")
        end
        if not letters then eq(b.all[1].text:find(":" .. V.ICON_OFFSET_RIGHT .. ":0|t", 1, true) ~= nil, true, "right/icons: coin icon x-offset ICON_OFFSET_RIGHT")
            eq(b.all[1].text:find("%s|T") == nil, true, "right/icons: no space between the digits and the icon") end
        V.Side = function() return "left" end; V.ClearSizeCache(); V.Update(b, 0, 14); A.Update(b, 0, 14)
        for i, l in ipairs(b.all) do
            eq(l.justify, "LEFT", "back left/" .. mode .. ": label " .. i .. " left-justified"); eq(#l.pts, 1, "back left/" .. mode .. ": label " .. i .. " no stale point")
            eq(l.pts[1]:sub(-4), "LEFT", "back left/" .. mode .. ": label " .. i .. " anchored left"); eq(l.width, 33, "back left/" .. mode .. ": label " .. i .. " width bw - 4")
        end
        if not letters then eq(b.all[1].text:find(":1:0|t", 1, true) ~= nil, true, "left/icons: x-offset 1 as before"); eq(V.ICON_OFFSET_LEFT, 1, "left icon offset constant") end
        V.Side = function() return "right" end; V.Update(b, 0, 14); A.Update(b, 0, 14)
        for i, l in ipairs(b.all) do eq(#l.pts, 1, "right again/" .. mode .. ": label " .. i .. " one point") end
    end
    -- the constants: text ends nearer the edge than the icon inset, per mode
    eq(V.RIGHT_X_TEXT, 0, "RIGHT_X_TEXT"); eq(V.RIGHT_X_ICON, -1, "RIGHT_X_ICON"); eq(V.ICON_OFFSET_RIGHT, -2, "ICON_OFFSET_RIGHT")
    V.Side = function() return "left" end; V.CoinText = function() return true end
end

if fails == 0 then print("bags_highest_test: ok") else os.exit(1) end
