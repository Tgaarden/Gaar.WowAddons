-- LuaJIT test: GaarBagsForever 1.27.0 - hovering a bag button shows the value of ALL the item's count in the bags.
-- Run: luajit tools/test/bags_hovertotal_test.lua   (from the repo root)
local fails = 0
local function eq(a, b, msg) if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end end

_G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
_G.NumberFontNormalSmall = { GetFont = function() return "p" end }
_G.CreateFont = function() return { SetFont = function(self, _, size) self.size = size end } end
local function FS() local f = { shown = false }
    function f:SetDrawLayer() end function f:SetPoint() end function f:ClearAllPoints() end function f:SetJustifyH() end
    function f:Hide() self.shown = false end function f:Show() self.shown = true end
    function f:SetTextColor() end function f:SetText(t) self.text = t end
    function f:SetWidth() end function f:GetStringWidth() if self.wfn then return self.wfn(self.fsize or 9, self.text) end return 0 end
    function f:SetFontObject(font) self.fsize = font and font.size end
    return f end
local function Button(w) local b = { w = w }
    function b:CreateFontString() local f = FS(); b.all = b.all or {}; b.all[#b.all + 1] = f; return f end
    function b:GetWidth() return self.w or 0 end function b:GetHeight() return self.w or 0 end
    function b:HookScript() end
    function b:CreateTexture() local t = {}; function t:SetColorTexture(_, _, _, a) self.alpha = a end function t:SetAllPoints() end function t:Show() end function t:Hide() end b.strip = t; return t end
    return b end

local bagTotal, bankTotal, calls = 55, 70, {}
_G.C_Container = { GetContainerItemInfo = function() return { itemID = 20, hyperlink = "item:20", stackCount = 20 } end }
_G.C_Item = {
    GetItemInfo = function() return "n", "l", 1, 1, 1, "t", "s", 20, "", 0, 80 end,      -- 80c per unit
    GetItemCount = function(id, bank) calls[#calls + 1] = bank and "bank" or "bags"; return bank and bankTotal or bagTotal end,
}
local ns = {}
assert(loadfile("addons/GaarBagsForever/VendorPrice.lua"))("GaarBagsForever", ns)
local V = ns.Vendor
V.CoinText = function() return true end
local function Fresh(w, bag) local b = Button(w or 37); V.Update(b, bag or 0, 1); return b end
local function Plain(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

for _, stackOn in ipairs({ true, false }) do
    V.StackPrice = function() return stackOn end
    V.ClearTotals()
    local b = Fresh(); local l = b.all[1]
    eq(Plain(l.text), stackOn and "16s" or "80c", "normal, stack price " .. tostring(stackOn))
    V.SetHover(b, true); eq(Plain(l.text), "44s", "hover: 55 in the bags x 80c, stack price " .. tostring(stackOn))
    V.SetHover(b, false); eq(Plain(l.text), stackOn and "16s" or "80c", "leave: back, stack price " .. tostring(stackOn))
end
eq(calls[1], "bags", "bags only (no bank)")
for _, c in ipairs(calls) do eq(c, "bags", "never asks for the bank for a bag button") end

-- a single stack: all in one stack, hover unchanged
bagTotal = 20; V.StackPrice = function() return true end; V.ClearTotals()
local one = Fresh(); V.SetHover(one, true); eq(Plain(one.all[1].text), "16s", "total == stack count: unchanged"); V.SetHover(one, false)
-- a count-1 item with more elsewhere: the total on hover
_G.C_Container.GetContainerItemInfo = function() return { itemID = 20, hyperlink = "item:20", stackCount = 1 } end
bagTotal = 5; V.ClearTotals()
local single = Fresh(); eq(Plain(single.all[1].text), "80c", "count 1: per unit"); V.SetHover(single, true); eq(Plain(single.all[1].text), "4s", "count 1 with 5 in the bags: total 400c"); V.SetHover(single, false)
_G.C_Container.GetContainerItemInfo = function() return { itemID = 20, hyperlink = "item:20", stackCount = 20 } end

-- bank buttons keep the stack multiplier (bank bag -1 and 6+), and never ask for the bank
bagTotal = 55; calls = {}; V.ClearTotals()
for _, bag in ipairs({ -1, 6 }) do
    local bb = Fresh(37, bag); V.SetHover(bb, true)
    eq(Plain(bb.all[1].text), "16s", "bank bag " .. bag .. ": stack multiplier only"); V.SetHover(bb, false)
end
eq(#calls, 0, "no item count asked for bank buttons")

-- cache: one GetItemCount per item until the cache is cleared (BAG_UPDATE_DELAYED)
calls = {}; V.ClearTotals(); bagTotal = 55
local c1, c2 = Fresh(), Fresh(); eq(#calls, 1, "counted once per item per refresh")
bagTotal = 60; Fresh(); eq(#calls, 1, "cached"); V.ClearTotals(); local c3 = Fresh(); V.SetHover(c3, true); eq(Plain(c3.all[1].text), "48s", "after the cache is cleared the new total (60 x 80c)"); V.SetHover(c3, false)
bagTotal = 55; V.ClearTotals()

-- a secret count is never compared: nothing changes
_G.issecretvalue = function(v) return v == "secret" end
_G.C_Item.GetItemCount = function() return "secret" end
V.ClearTotals(); local sb = Fresh(); V.SetHover(sb, true); eq(Plain(sb.all[1].text), "16s", "secret count: the stack value"); V.SetHover(sb, false)
_G.issecretvalue = nil
_G.C_Item.GetItemCount = function(id, bank) return bank and bankTotal or bagTotal end

-- the count row shows the total while hovered; the size is the same in normal and hover mode
V.CountRowOn = function() return true end; V.StackPrice = function() return true end; V.ClearTotals(); V.ClearSizeCache()
local rb = Button(37); V.Update(rb, 0, 1)
local vl, cl = rb.all[1], rb.all[2]
eq(cl.text, "20", "count row: the stack count normally"); eq(cl.shown, true, "count row shown")
local TW = function(sz, text) return #Plain(text) * sz * 0.9 end
vl.wfn, cl.wfn = TW, TW; V.ClearSizeCache(); V.Update(rb, 0, 1)
local normalSize = vl.fsize
V.SetHover(rb, true)
eq(cl.text, "55", "count row on hover: the total bag count"); eq(vl.fsize, normalSize, "hover: the same font size as normal")
eq(rb.strip.alpha, 0.65, "hover: darker backdrop")
V.SetHover(rb, false); eq(cl.text, "20", "leave: the stack count again"); eq(vl.fsize, normalSize, "leave: same size")
-- size measures the longest string: a 4-digit total decides it
bagTotal = 1234; V.ClearTotals(); V.ClearSizeCache()
local wb = Button(37); V.Update(wb, 0, 1); wb.all[1].wfn, wb.all[2].wfn = TW, TW; V.ClearSizeCache(); V.Update(wb, 0, 1)
eq(wb.all[1].fsize < normalSize, true, "size measured on the larger hover strings ('1234') even when not hovered")

if fails == 0 then print("bags_hovertotal_test: ok") else os.exit(1) end
