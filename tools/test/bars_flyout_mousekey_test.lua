-- Flyout buttons whose key is a mouse button (BUTTON3-31): the first press opens the flyout, the
-- second casts entry 1, although the full-screen catcher (or the overlay / entry under the cursor)
-- takes the mouse button before the key bindings see it.
-- Run from the repository root: luajit tools/test/bars_flyout_mousekey_test.lua
local H = dofile("tools/test/bars_flyout_helper.lua")
local last

local function Setup(bind1, bindF)
    local T = H({ charDB = { flyoutsV1Done = true, flyouts2 = {
        [1] = { name = "Cat", macro = "GF Cat", entries = { { t = "spell", id = 768 }, { t = "spell", id = 5487 } } },
        [2] = { name = "Pot", macro = "GF Pot", entries = { { t = "item", id = 900 }, { t = "spell", id = 1 } } },
    } } })
    T.G.GetBindingKey = function(cmd)
        return cmd == "MULTIACTIONBAR1BUTTON1" and bindF or cmd == "ACTIONBUTTON1" and bind1 or nil
    end
    local mCat, mPot = T.AddMacro("GF Cat", "", true), T.AddMacro("GF Pot", "", true)
    T.actions = { [61] = { "macro", mCat }, [1] = { "macro", mPot } }
    T.Login()
    last = T
    return T, T.Header(), T.OverlayOf(T.G.MultiBarBottomLeftButton1), T.OverlayOf(T.G.ActionButton1)
end

-- Every mouse button, plain and with modifiers, in and out of combat.
local MODS = { { "", "" }, { "SHIFT-", "shift-" }, { "CTRL-", "ctrl-" }, { "ALT-", "alt-" },
    { "ALT-CTRL-SHIFT-", "alt-ctrl-shift-" } }
for i = 3, 31 do
    local click = i == 3 and "MiddleButton" or "Button" .. i
    for _, m in ipairs(MODS) do
        local key = m[1] .. "BUTTON" .. i
        local T, h, o = Setup("1", key)
        T.mods = m[2]
        for _, combat in ipairs({ false, true }) do
            T.SetCombat(combat)
            local w = key .. (combat and " in combat" or "")
            T.check(T.Mouse(click, o, key) == "cancelled" and h.attrs.open == 61, w .. ": first press opens")
            T.check(T.Mouse(click, o, key) == "cast spell=768" and h.attrs.open == 0, w .. ": second press casts entry 1, closed")
            T.check(not T.frames.GaarBarsForeverFlyoutCatcher.shown, w .. ": catcher hidden")
        end
        T.check(#T.casts == 2 and not T.failed, key .. ": one cast per double press")
    end
end

local T, h, o, o1 = Setup("BUTTON4", "BUTTON5")
local check = T.check
local catcher = T.frames.GaarBarsForeverFlyoutCatcher
-- The other flyout's mouse button opens that flyout, no cast.
T.Mouse("Button5", o, "BUTTON5")
check(T.Mouse("Button4", o1, "BUTTON4") == "cancelled" and h.attrs.open == 1 and catcher.shown, "BUTTON4 opens the other flyout")
check(T.Mouse("Button4", o1, "BUTTON4") == "cast item=item:900" and h.attrs.open == 0, "BUTTON4 again: its item")
-- The cursor over the flyout's own button, over another flyout's button, over an entry.
check(T.Mouse("Button5", o, "BUTTON5", o) == "cancelled" and h.attrs.open == 61, "cursor on its button: opens")
check(T.Mouse("Button5", o, "BUTTON5", o) == "cast spell=768" and h.attrs.open == 0, "cursor on its button: casts")
T.Mouse("Button5", o, "BUTTON5", o1)
check(h.attrs.open == 61, "cursor on another flyout's button: opens the key's flyout")
check(T.Mouse("Button5", o, "BUTTON5", o1) == "cast spell=768" and h.attrs.open == 0, "cursor on another flyout's button: casts")
check(T.Click(o1, "RightButton") == "cast item=item:900", "that button's right-click is still its own entry 1")
T.Mouse("Button5", o, "BUTTON5")
local e2 = T.frames.GaarBarsForeverFlyout61Entry2
check(T.Mouse("Button5", o, "BUTTON5", e2) == "cast spell=768" and h.attrs.open == 0, "cursor on entry 2: casts entry 1")
T.Mouse("Button5", o, "BUTTON5")
check(T.Click(e2, "LeftButton") == "cast spell=5487" and h.attrs.open == 0, "left click on entry 2 still casts entry 2")
-- Left, right and a mouse button that is no flyout key: close, no cast.
local n = #T.casts
for _, b in ipairs({ "LeftButton", "RightButton", "Button6" }) do
    for _, combat in ipairs({ false, true }) do
        T.SetCombat(combat)
        T.Mouse("Button5", o, "BUTTON5")
        check(h.attrs.open == 61, b .. ": open")
        T.Mouse(b, o, "none")
        check(h.attrs.open == 0 and #T.casts == n, b .. ": closes, casts nothing")
    end
end
T.SetCombat(false)
-- Shift held, only BUTTON5 bound: not this key.
T.Mouse("Button5", o, "BUTTON5")
T.mods = "shift-"
T.Mouse("Button5", o, "none")
check(h.attrs.open == 0 and #T.casts == n, "SHIFT-BUTTON5 is another key: closes, casts nothing")
T.mods = ""
-- Escape.
T.Mouse("Button5", o, "BUTTON5")
local esc = h.bindings.ESCAPE
check(esc and T.Click(T.frames[esc[1]], esc[2], true) == "cancelled" and h.attrs.open == 0, "Escape closes")
-- samekey off: the second press closes.
T.FL.SlashSameKey("samekey off")
T.Mouse("Button5", o, "BUTTON5")
T.Mouse("Button5", o, "BUTTON5")
check(h.attrs.open == 0 and #T.casts == n, "samekey off: second press closes")
T.FL.SlashSameKey("samekey on")
-- Entry 1 an item you have none of: closes, nothing used.
T.itemCount[900] = 0
T.FL.Refresh()
T.Mouse("Button4", o1, "BUTTON4")
check(h.attrs.open == 1, "item flyout opens")
T.Mouse("Button4", o1, "BUTTON4")
check(h.attrs.open == 0 and #T.casts == n, "item entry 1 with none: closes, nothing used")
check(not T.failed, "no error caught")
last.done()
