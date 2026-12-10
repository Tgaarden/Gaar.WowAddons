--[[
  GaarBagsForever - small fixes for the native "Combined Backpack" on WoW Forever.

  Forever ships the retail-style combined bag frame (ContainerFrameCombinedBags). This addon
  changes these things about it and nothing else:

    * The frame can be moved: drag its title bar, or Alt-drag any empty part of it. The position
      is saved in GaarBagsForeverDB and put back every time Blizzard re-anchors the bags.
    * A "Clean Up Bags" button sits on the left of the search box, because on Forever the native
      one (BagItemAutoSortButton) ends up hidden under the bag slot icons on the right. A
      left-click does exactly what the native button does: the sort sound and
      C_Container.SortBags(). The sort-direction setting is never read or changed.
    * Reverse (right-click the button, or /gbf reverse; off by default): in the Combined Backpack,
      once Blizzard's sort has settled, the whole visible order is mirrored, so the slot shown
      last trades places with the slot shown first, and so on. Separate bags are never touched.
    * Item counts and gold across this account's characters (since 1.7): every character that logs
      in keeps a compact record of its bags, bank, equipped items, mail and gold in
      GaarBagsForeverDB.inventory. Item tooltips list each character that has the item, and
      hovering the gold in the bag window lists every character's gold. /gbf counts on|off,
      /gbf gold, /gbf forget <name>.
    * Auto clean-up (since 1.8, on by default): opening the bag window runs the same clean-up as
      the button. Player bags only; skipped in combat, while a clean-up runs, or with a locked
      item or an item on the cursor. /gbf autosort on|off.
    * Do-not-sell item lock (since 1.9): Alt + left-click an item in the bags locks or unlocks it
      (per item ID, per character, in GaarBagsForeverCharDB.lockedItems). A locked item shows a
      padlock in the bottom-left corner of its slot, and a merchant cannot get it: right-click,
      drag-and-drop and Blizzard's Sell Junk are blocked, and a sale that slips through anyway is
      bought back once. /gbf locked, /gbf unlockall yes.
    * Locked items and the mailbox (since 1.11): a locked item cannot be mailed. When one lands in
      a Send Mail attachment slot (drag-and-drop, right-click, anything else), it is taken off
      again and goes back to its bag slot, with a chat line and an OK popup. Always on. And while
      the Send tab has attachments, each bag slot whose item is attached gets a pulsing cyan ring
      (/gbf mailglow on|off, on by default, GaarBagsForeverDB.mailGlow).
    * Locked items cannot be destroyed, auctioned or traded either (since 1.12, always on). Dropping
      one on the world to delete it puts it back in its bag slot and closes Blizzard's delete
      popup before it can be confirmed; one that lands in the auction house sell slot (classic
      AuctionFrame or the retail-engine AuctionHouseFrame) or in a trade slot is taken off again.
      Every block, mail included, ends in one chat line and one OK popup
      (StaticPopupDialogs.GAARBAGSFOREVER_LOCKED: "<item> is locked (do-not-sell) and cannot be
      destroyed|auctioned|traded|mailed."); the popup is skipped in combat.
    * Quest-item rings (since 1.31, QuestItems.lua, needs the optional QuestieDB library): an item
      of class Quest in the bags or the bank gets a pulsing red ring when every quest that uses it
      is done or can never be taken (safe to destroy), a green one (blue up to 1.31.0) when a quest
      that uses it is not started yet (keep it in the bank); a line in its tooltip says the same. Needed now or
      unknown: no ring. /gbf questitems on|off (on by default), /gbf questdebug.
    * Gear-set rings (since 1.32, GearSets.lua): an item in the bags or bank that belongs to an Equipment
      Manager set gets a static dark orange ring and a tooltip line "Gear set: Tank, PvP". /gbf gearsets
      on|off (on by default), /gbf gearsetdebug.
    * Gear-set auto-lock (since 1.33.0): items in any Equipment Manager set count as locked (padlock, same
      protection as an Alt-click lock) for as long as they belong to a set. Virtual: never saved in the lock
      DB; Alt-click cannot unlock them ("Locked: in gear set X"). /gbf gearlock on|off (on by default).
    * /gbf for help, reset, lock, unlock, native, reverse, autosort, counts, gold, forget, locked,
      unlockall, mailglow, stop and status.
    * GaarBagsForeverAPI, a small global table for GaarForever's hub menu (version,
      StatusLine, MenuEntries, AddMenuEntries, SetMinimapHidden). The API only exposes the settings
      the slash command already changes. The small helpers (Print, InCombat, OnOff, Plain, the
      client API lookups and the menu drawing) come from GaarForever's library.

  Names come from Blizzard's retail FrameXML (Interface/AddOns/Blizzard_UIPanels_Game/Mainline/
  ContainerFrame.xml and ContainerFrame.lua): ContainerFrameCombinedBags, BagItemSearchBox,
  BagItemAutoSortButton, UpdateContainerFrameAnchors, ContainerFrameSettingsManager. Every one
  of them is checked before use; when something is missing the matching feature simply does not
  switch on.

  Taint: Blizzard code is only ever followed, never replaced. The item lock blocks a sale with
  separate guard frames of its own laid over the item button or the merchant window, never by
  replacing or wrapping a Blizzard click handler; see the item lock section. The mail block takes a
  locked attachment off with the plain ClickSendMailItemButton API, one frame after Blizzard's
  update; see the mail section. The destroy, auction and trade blocks (1.12) follow
  StaticPopup_Show and the sell frames' SetItem with hooksecurefunc and use only plain API calls;
  see their section. Hooks go through hooksecurefunc
  and HookScript, no Blizzard button is clicked, and nothing protected is touched; the reversal
  moves items only with C_Container.PickupContainerItem, outside combat. If the
  bag frame ever turns out to be protected, a move that lands in combat waits for
  PLAYER_REGEN_ENABLED instead of being attempted.
]]

local _G = _G
local ADDON_NAME, ns = ...
ADDON_NAME = ADDON_NAME or "GaarBagsForever"
if type(ns) ~= "table" then ns = {} end
local VERSION = "1.36.2"

-- How far the search box moves right to make room for the clean-up button: the button's width
-- plus a gap that clears the search box's own left border art.
local BUTTON_WIDTH, BUTTON_HEIGHT = 28, 26
local BUTTON_GAP = 6
local SEARCH_SHIFT = BUTTON_WIDTH + BUTTON_GAP
local MIN_SEARCH_WIDTH = 40

-- Blizzard's sort button art, and a stand-in for a client that lacks the atlas.
local ATLAS_UP, ATLAS_DOWN = "bags-button-autosort-up", "bags-button-autosort-down"
local FALLBACK_ICON = "Interface\\Icons\\INV_Pet_Broom"
local HIGHLIGHT = "Interface\\Buttons\\ButtonHilight-Square"

local DEFAULTS = {
    locked = false,
    hideNativeButton = false,
    reverse = false,
    showCounts = true,
    autoSort = true,
    mailGlow = true,
    vendorPrice = true,
    auctionPrice = true,
    priceBackground = true,
    countRow = false,
    stackPrice = true,
    highestOnly = true,
    vendorTotal = true,
    auctionTotal = true,
    questItems = true,
    gearSets = true,
    gearLock = true,
    ahThreshold = 20,
    priceSide = "left",
    priceFontSize = 12,
    coinText = true,
    bagScale = 1,
    vendorColor = { 1, 1, 1 },
    auctionColor = { 1, 0.6, 0.2 },
}

-- Every key GaarBagsForeverDB may hold; anything else is cleared on load.
local SAVED_KEYS = { locked = true, hideNativeButton = true, position = true, reverse = true,
                     showCounts = true, inventory = true, autoSort = true, mailGlow = true,
                     vendorPrice = true, auctionPrice = true, bagScale = true,
                     priceBackground = true, countRow = true, stackPrice = true, highestOnly = true, vendorTotal = true, auctionTotal = true, ahThreshold = true, priceSide = true, countRowMigrated = true, priceFontSize = true, coinText = true,
                     vendorColor = true, auctionColor = true, questItems = true, gearSets = true, gearLock = true }

local db                -- GaarBagsForeverDB, bound at ADDON_LOADED (never at file scope)
local bagFrame          -- ContainerFrameCombinedBags once found
local bagMenu           -- the right-click portrait menu handle (BF.AttachMenu)
local cleanupButton     -- our button left of the search box
local dragHandle        -- invisible handle over the title bar
local blizzardPoints    -- the anchor Blizzard last gave the frame, for /gbf reset
local appliedPoint      -- the anchor we last set, so it is not mistaken for Blizzard's
local searchLayout      -- the search box anchor we last set, so it is shifted only once
local needsRestore      -- /gbf reset is waiting to put Blizzard's anchor back
local pendingApply      -- a move that has to wait for combat to end
local moving            -- a drag is in progress
local nativeHidden      -- we hid BagItemAutoSortButton and should show it again on request
local frameHooked, anchorsHooked

-- ---------------------------------------------------------------------------
-- Small helpers
-- ---------------------------------------------------------------------------

-- The shared helpers come from GaarForever's library (Lib.lua; the addon depends on
-- GaarForever). The addon object is scoped to the do-block: the main chunk is close to Lua's
-- limit of 200 locals.
local BF = _G.GaarForever
local InCombat, OnOff, Plain, PlainString = BF.InCombat, BF.OnOff, BF.Plain, BF.Str

local Print
do
    local A = BF.NewAddon("GaarBagsForever", { title = "GaarBagsForever", version = VERSION })
    function Print(msg) A:Print(msg) end
end

-- True when changing this region now could trip combat protection.
local function Blocked(region)
    if not InCombat() then return false end
    if region and region.IsProtected then
        local protected = region:IsProtected()
        return protected and true or false
    end
    return true
end

local function GetBagFrame()
    local f = _G.ContainerFrameCombinedBags
    if type(f) == "table" and f.SetPoint and f.ClearAllPoints then return f end
end

local function GetSearchBox()
    local box = _G.BagItemSearchBox
    if type(box) == "table" and box.SetPoint then return box end
    if bagFrame then
        box = bagFrame.SearchBox or bagFrame.searchBox
        if type(box) == "table" and box.SetPoint then return box end
    end
end

local function GetNativeSortButton()
    local b = _G.BagItemAutoSortButton
    if type(b) == "table" and b.Hide then return b end
end

local function GetSortFunction()
    local container = _G.C_Container
    if type(container) == "table" and type(container.SortBags) == "function" then
        return container.SortBags
    end
end

-- Combined bags in use? Ask the settings manager when it is there, else trust the frame.
local function UsingCombinedBags()
    local manager = _G.ContainerFrameSettingsManager
    if type(manager) == "table" and type(manager.IsUsingCombinedBags) == "function" then
        local ok, using = pcall(manager.IsUsingCombinedBags, manager)
        if ok then return using and true or false end
    end
    return bagFrame ~= nil and bagFrame:IsShown() and true or false
end

local function HasAtlas(name)
    local tex = _G.C_Texture
    if type(tex) == "table" and type(tex.GetAtlasInfo) == "function" then
        local ok, info = pcall(tex.GetAtlasInfo, name)
        return ok and info ~= nil
    end
    return false
end

local function CapturePoints(region)
    local points = {}
    local n = region.GetNumPoints and region:GetNumPoints() or 0
    for i = 1, n do
        local point, relativeTo, relativePoint, x, y = region:GetPoint(i)
        if point then
            points[#points + 1] = { point, relativeTo, relativePoint, x or 0, y or 0 }
        end
    end
    return points
end

local function SetPoints(region, points)
    region:ClearAllPoints()
    for _, p in ipairs(points) do
        region:SetPoint(p[1], p[2], p[3], p[4], p[5])
    end
end

local function Near(a, b)
    return math.abs((a or 0) - (b or 0)) < 0.01
end

local function SamePoints(a, b)
    if not a or not b or #a ~= #b then return false end
    for i = 1, #a do
        local p, q = a[i], b[i]
        if p[1] ~= q[1] or p[2] ~= q[2] or p[3] ~= q[3] or not Near(p[4], q[4]) or not Near(p[5], q[5]) then
            return false
        end
    end
    return true
end

-- Converts between the bag frame's own coordinates and UIParent's. Saved positions are kept in
-- UIParent units, so they survive Blizzard rescaling the bags to fit the screen.
local function ScaleRatio()
    local parent = _G.UIParent
    local mine = bagFrame.GetEffectiveScale and bagFrame:GetEffectiveScale() or 1
    local theirs = parent and parent.GetEffectiveScale and parent:GetEffectiveScale() or 1
    if not mine or mine <= 0 or not theirs or theirs <= 0 then return 1 end
    return mine / theirs
end

-- ---------------------------------------------------------------------------
-- Position
-- ---------------------------------------------------------------------------

local function SavePosition()
    if not bagFrame or not db then return end
    local left, top = bagFrame:GetLeft(), bagFrame:GetTop()
    if not left or not top then return end
    local ratio = ScaleRatio()
    db.position = { x = left * ratio, y = top * ratio }
end

-- Puts the frame where the player left it, or back on Blizzard's anchor after /gbf reset.
local function ApplyPosition()
    if not bagFrame or not db or moving then return end
    if not db.position and not needsRestore then return end
    if Blocked(bagFrame) then
        pendingApply = true
        return
    end

    if db.position then
        local parent = _G.UIParent
        local ratio = ScaleRatio()
        local x, y = db.position.x, db.position.y
        -- Keep it on screen if the resolution or UI scale shrank since it was saved.
        if parent and parent.GetWidth then
            local pw, ph = parent:GetWidth() or 0, parent:GetHeight() or 0
            local w = (bagFrame:GetWidth() or 0) * ratio
            local h = (bagFrame:GetHeight() or 0) * ratio
            if pw > 0 and ph > 0 then
                x = math.max(0, math.min(x, math.max(0, pw - w)))
                y = math.min(ph, math.max(y, math.min(h, ph)))
            end
        end
        if bagFrame.SetClampedToScreen then bagFrame:SetClampedToScreen(true) end
        bagFrame:ClearAllPoints()
        bagFrame:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", x / ratio, y / ratio)
        appliedPoint = CapturePoints(bagFrame)
    elseif needsRestore then
        if blizzardPoints and #blizzardPoints > 0 then SetPoints(bagFrame, blizzardPoints) end
        appliedPoint = nil
    end
    needsRestore = false
end

-- ---------------------------------------------------------------------------
-- Dragging
-- ---------------------------------------------------------------------------

local function StartDrag()
    if not bagFrame or not db or db.locked or moving then return end
    if Blocked(bagFrame) then
        Print("the bags cannot be moved in combat.")
        return
    end
    if bagFrame.IsMovable and not bagFrame:IsMovable() and bagFrame.SetMovable then
        bagFrame:SetMovable(true)
    end
    if bagFrame.SetClampedToScreen then bagFrame:SetClampedToScreen(true) end
    bagFrame:StartMoving()
    moving = true
end

local function StopDrag()
    if not moving then return end
    moving = false
    bagFrame:StopMovingOrSizing()
    -- StartMoving marks the frame user-placed, which would make the client keep its own copy of
    -- the position in layout-local.txt. Ours lives in the saved variables instead.
    if bagFrame.SetUserPlaced then pcall(bagFrame.SetUserPlaced, bagFrame, false) end
    SavePosition()
    ApplyPosition()
end

local function UpdateDragHandle()
    if dragHandle then dragHandle:SetShown(not (db and db.locked)) end
end

-- An invisible handle over the title bar. The title is covered by Blizzard's portrait-menu
-- router button, so dragging needs its own surface on top. Locking hides the handle again,
-- which gives clicks on the title back to the bag menu.
local function CreateDragHandle()
    if dragHandle or not bagFrame then return end
    local handle = CreateFrame("Frame", nil, bagFrame)
    local title = bagFrame.TitleContainer
    if type(title) == "table" and title.GetFrameLevel then
        handle:SetPoint("TOPLEFT", title, "TOPLEFT", 0, 0)
        handle:SetPoint("BOTTOMRIGHT", title, "BOTTOMRIGHT", 0, 0)
        handle:SetFrameLevel(title:GetFrameLevel() + 1)
    else
        -- PortraitFrameBaseTemplate's title strip, relative to the frame itself.
        handle:SetPoint("TOPLEFT", bagFrame, "TOPLEFT", 58, -1)
        handle:SetPoint("TOPRIGHT", bagFrame, "TOPRIGHT", -24, -1)
        handle:SetHeight(20)
        handle:SetFrameLevel(bagFrame:GetFrameLevel() + 10)
    end
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", StartDrag)
    handle:SetScript("OnDragStop", StopDrag)
    handle:SetScript("OnEnter", function(self)
        local tip = _G.GameTooltip
        if not tip then return end
        tip:SetOwner(self, "ANCHOR_TOP")
        tip:SetText("Drag to move the bags")
        tip:AddLine("Alt-drag works anywhere on the frame. /gbf lock to lock, /gbf reset to reset position and scale.", 1, 1, 1, true)
        tip:Show()
    end)
    handle:SetScript("OnLeave", function()
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)
    dragHandle = handle
    UpdateDragHandle()
end

-- ---------------------------------------------------------------------------
-- Clean-up and Reverse
--
-- A left-click always starts with exactly what Forever's own Clean Up Bags button does: the
-- sort sound and C_Container.SortBags(). Blizzard decides where every item goes.
--
-- With Reverse on (right-click toggles it, saved in GaarBagsForeverDB.reverse) and the
-- Combined Backpack in use, the addon then mirrors the whole visible order: the slot shown last
-- trades places with the slot shown first, the second-to-last with the second, and so on. Empty
-- slots are mirrored too, so gaps end up mirrored as well. Separate bags, and Reverse off, get
-- Blizzard's sort and nothing else. The sort-direction setting is never read or changed.
--
--   wait:    poll every 0.05 s. Blizzard's sort counts as finished once no BAG_UPDATE,
--            BAG_UPDATE_DELAYED or ITEM_LOCK_CHANGED has arrived for about 0.35 s and no
--            carried slot is locked. After about 15 s it gives up and reverses nothing.
--   read:    the order comes from the screen: the visible item buttons of
--            ContainerFrameCombinedBags, sorted top to bottom, then left to right. Only the
--            backpack and bags 1-4 count; specialty bags (soul, quiver, ammo, profession) are
--            left out entirely, since most items cannot go into them.
--   burst:   the mirrored pairs never share a slot, so no move depends on another one. Every
--            pair that needs a move gets it straight away, without waiting for the server in
--            between: C_Container.PickupContainerItem on one slot, then on the other, up to
--            BURST_CHUNK pairs per frame. Both slots are re-read right before each move. Pairs
--            that are both empty or hold the same item are skipped, so two stacks can never
--            merge. The cursor has to be empty after every pair, or the burst ends there.
--   verify:  poll every 0.05 s until none of the pairs' slots is locked (about 3 s at most),
--            then re-read them. Pairs that are not mirrored yet get another burst, up to
--            MAX_RETRIES more rounds.
-- ---------------------------------------------------------------------------

local WAIT_STEP = 0.05          -- seconds between polls while Blizzard's sort runs
local QUIET_TICKS = 7           -- polls without a bag event (about 0.35 s) before the sort counts as done
local MAX_WAIT_TICKS = 300      -- give up waiting for Blizzard's sort after about 15 s
local BURST_CHUNK = 10          -- pairs moved per frame during a burst; the rest follow next frame
local VERIFY_STEP = 0.05        -- seconds between polls while the server confirms a burst
local MAX_LOCK_WAIT = 60        -- verify polls spent waiting on locked items (about 3 s)
local UNCHANGED_GRACE = 4       -- verify polls a moved pair may still look unmoved before it is retried
local MAX_RETRIES = 3           -- extra bursts for pairs that did not end up mirrored
local MAX_RUN_TICKS = 2400      -- hard cap on ticks for one reversal
local FIRST_BAG, LAST_BAG = 0, 4    -- backpack and the four bag slots; not keyring, not bank

local cleanupRun        -- the wait or reversal in progress, or nil
local runGeneration = 0

local function ContainerAPI()
    local c = _G.C_Container
    if type(c) == "table" then return c end
end

-- Modern C_Container first, then the old global of the same name.
local function ContainerFunction(name)
    return BF.API("C_Container", name) or BF.API(name)
end

local function TimerAfter()
    return BF.API("C_Timer", "After")
end

-- Everything the reversal needs to move items safely.
local function CanReverse()
    return ContainerFunction("PickupContainerItem") and ContainerFunction("GetContainerItemInfo")
        and ContainerFunction("GetContainerNumSlots") and type(_G.GetCursorInfo) == "function"
        and type(_G.ClearCursor) == "function" and TimerAfter() and true or false
end

local function ReverseOn()
    return db ~= nil and db.reverse == true
end

-- The next left-click will reverse the visible order after Blizzard's sort.
local function WillReverse()
    return ReverseOn() and UsingCombinedBags() and CanReverse()
end

local function NumSlots(bag)
    local fn = ContainerFunction("GetContainerNumSlots")
    if not fn then return 0 end
    local ok, n = pcall(fn, bag)
    return ok and tonumber(n) or 0
end

-- Bag family: 0 for an ordinary bag, anything else for a soul, quiver, ammo or profession bag.
local function BagFamily(bag)
    local free = ContainerFunction("GetContainerNumFreeSlots")
    if free then
        local ok, _, family = pcall(free, bag)
        if ok and tonumber(family) then return tonumber(family) end
    end
    return 0
end

-- The item id the cursor holds, false when it holds something that is not an item, nil when empty.
local function CursorItem()
    local kind, id = _G.GetCursorInfo()
    if kind == nil then return nil end
    if kind == "item" then return id or false end
    return false
end

local function Pickup(bag, slot)
    local fn = ContainerFunction("PickupContainerItem")
    if fn then fn(bag, slot) end
end

-- One slot's content: key (the item link, so different suffixes or enchants never count as the
-- same item), itemID, count and locked; nil for an empty slot. The second return is true while
-- the slot is busy: locked, or holding something that cannot be identified yet.
local function ReadSlot(bag, slot)
    local c = ContainerAPI()
    local itemID, link, count, locked, present
    if c and type(c.GetContainerItemInfo) == "function" then
        local ok, info = pcall(c.GetContainerItemInfo, bag, slot)
        if not ok or type(info) ~= "table" then return nil, false end
        present = true
        itemID, link, count, locked = info.itemID, info.hyperlink, info.stackCount, info.isLocked
    elseif type(_G.GetContainerItemInfo) == "function" then
        local tex, n, l, _, _, _, h, _, _, id = _G.GetContainerItemInfo(bag, slot)
        if not tex then return nil, false end
        present = true
        itemID, link, count, locked = id, h, n, l
    end
    if not present then return nil, false end
    if not itemID and type(link) == "string" then itemID = tonumber(link:match("item:(%d+)")) end
    local key = link or (itemID and ("item:" .. itemID))
    if not key then return nil, true end
    local content = { key = key, itemID = itemID, count = tonumber(count) or 1, locked = locked and true or false }
    return content, content.locked
end

local function Identical(a, b)
    if a == nil or b == nil then return a == b end
    return a.key == b.key and a.count == b.count
end

-- Same item in both slots: swapping them changes nothing visible, and dropping one on the
-- other could merge the stacks instead of swapping them.
local function SameItem(a, b)
    return a ~= nil and b ~= nil and (a.key == b.key or (a.itemID ~= nil and a.itemID == b.itemID))
end

local function AnyCarriedSlotBusy()
    for bag = FIRST_BAG, LAST_BAG do
        for slot = 1, NumSlots(bag) do
            local _, busy = ReadSlot(bag, slot)
            if busy then return true end
        end
    end
    return false
end

local function BagSizes()
    local sizes = {}
    for bag = FIRST_BAG, LAST_BAG do sizes[bag] = NumSlots(bag) end
    return sizes
end

local function SameSizes(a, b)
    for bag = FIRST_BAG, LAST_BAG do
        if a[bag] ~= b[bag] then return false end
    end
    return true
end

-- ---------------------------------------------------------------------------
-- The visual order of the Combined Backpack
-- ---------------------------------------------------------------------------

-- Bag and slot of one item button: Blizzard's ContainerFrameItemButtonMixin:GetBagID, else the
-- bagID field, else the parent's id (Blizzard's own fallback); the slot is the button's id.
local function ButtonBagAndSlot(button)
    local bag
    if type(button.GetBagID) == "function" then
        local ok, v = pcall(button.GetBagID, button)
        if ok then bag = tonumber(v) end
    end
    if bag == nil then bag = tonumber(button.bagID) end
    if bag == nil and type(button.GetParent) == "function" then
        local parent = button:GetParent()
        if type(parent) == "table" and type(parent.GetID) == "function" then bag = tonumber(parent:GetID()) end
    end
    local slot = type(button.GetID) == "function" and tonumber(button:GetID()) or nil
    return bag, slot
end

-- The frame's item buttons: its Items list when it has one, else children that look like item
-- buttons (so our own clean-up button and the drag handle are never counted).
local function ItemButtons(frame)
    local list, seen = {}, {}
    local function add(b)
        if type(b) == "table" and not seen[b] and type(b.GetID) == "function" then
            seen[b] = true
            list[#list + 1] = b
        end
    end
    if type(frame.Items) == "table" then
        for _, b in ipairs(frame.Items) do add(b) end
    end
    if #list == 0 and type(frame.GetChildren) == "function" then
        for _, child in ipairs({ frame:GetChildren() }) do
            if type(child) == "table" and (type(child.GetBagID) == "function" or child.bagID ~= nil) then add(child) end
        end
    end
    return list
end

local function IsOnScreen(button)
    if type(button.IsShown) == "function" and not button:IsShown() then return false end
    if type(button.IsVisible) == "function" and not button:IsVisible() then return false end
    return true
end

-- Every visible slot of the backpack and bags 1-4 in the Combined Backpack, in the order the
-- player reads it: top row first, each row left to right. Positions use the effective scale,
-- and buttons whose tops are within half a button height of each other share a row. Returns
-- the list, or nil and the reason it could not be read.
local function BuildVisualSlots()
    local frame = GetBagFrame()
    if not frame then return nil, "the Combined Backpack frame was not found." end
    if type(frame.IsShown) == "function" and not frame:IsShown() then
        return nil, "the Combined Backpack is not open."
    end
    local entries, seen, families = {}, {}, {}
    for _, button in ipairs(ItemButtons(frame)) do
        if IsOnScreen(button) then
            local bag, slot = ButtonBagAndSlot(button)
            if bag and slot and bag >= FIRST_BAG and bag <= LAST_BAG and slot >= 1 and slot <= NumSlots(bag) then
                if families[bag] == nil then families[bag] = BagFamily(bag) end
                local key = bag .. ":" .. slot
                if families[bag] == 0 and not seen[key] then
                    local scale = type(button.GetEffectiveScale) == "function" and button:GetEffectiveScale() or 1
                    local left, top = button:GetLeft(), button:GetTop()
                    if left and top then
                        seen[key] = true
                        local height = (type(button.GetHeight) == "function" and button:GetHeight() or 0) * scale
                        entries[#entries + 1] = { bag = bag, slot = slot, x = left * scale, y = top * scale, h = height }
                    end
                end
            end
        end
    end
    if #entries == 0 then return nil, "no bag slots were found in the Combined Backpack." end

    table.sort(entries, function(a, b)
        if a.y ~= b.y then return a.y > b.y end
        return a.x < b.x
    end)
    local slots, row = {}, {}
    local function flush()
        table.sort(row, function(a, b) return a.x < b.x end)
        for _, e in ipairs(row) do slots[#slots + 1] = { bag = e.bag, slot = e.slot } end
        row = {}
    end
    for _, e in ipairs(entries) do
        local first = row[1]
        if first and first.y - e.y > math.max(1, first.h / 2) then flush() end
        row[#row + 1] = e
    end
    flush()
    return slots
end

-- ---------------------------------------------------------------------------
-- Running a reversal
-- ---------------------------------------------------------------------------

-- Where one mirrored pair stands: "busy" (a slot is locked), "done" (the two slots have traded
-- places), "todo" (still as planned) or "changed" (they hold something else).
local function PairState(pair)
    local a, busyA = ReadSlot(pair.A.bag, pair.A.slot)
    local b, busyB = ReadSlot(pair.B.bag, pair.B.slot)
    if busyA or busyB then return "busy" end
    if Identical(a, pair.b) and Identical(b, pair.a) then return "done" end
    if Identical(a, pair.a) and Identical(b, pair.b) then return "todo" end
    return "changed"
end

-- Pairs that show the mirrored state right now.
local function CountSwaps(run)
    if not run.pairs then return run.swaps end
    local n = 0
    for _, pair in ipairs(run.pairs) do
        if pair.done or PairState(pair) == "done" then n = n + 1 end
    end
    return n
end

-- Why a run stopped, worded for the phase it was in.
local function StopMessage(run, reason)
    if run.phase == "wait" then return "order not reversed: " .. reason end
    -- Also reached from the error path, so counting must not raise.
    local ok, swaps = pcall(CountSwaps, run)
    return string.format("reverse stopped after %d swaps: %s", ok and swaps or run.swaps, reason)
end

-- Stops the running clean-up. The cursor is cleared only when it holds the item this addon
-- picked up; anything else on it belongs to the player.
local function StopRun(message)
    local run = cleanupRun
    if not run then return false end
    cleanupRun = nil
    if run.holding ~= nil then
        -- Also reached from the error path, so the cursor check itself must not raise.
        local ok, held = pcall(CursorItem)
        if ok and held == run.holding then pcall(_G.ClearCursor) end
    end
    if message then Print(message) end
    return true
end

-- One pair's move: pick the item up from one slot and put it on the other, which is a move
-- into an empty slot or a swap with a different item. Nothing waits for the server here.
-- Returns "issued", "skipped" (locked, or already mirrored), "refused" (nothing was picked up),
-- "changed" (the slots no longer hold what the move is for), "cursor" (something that is not
-- an item came up) or "stuck" (the cursor is not empty afterwards).
local function IssuePair(run, pair)
    local state = PairState(pair)
    if state == "busy" or state == "done" then return "skipped" end
    if state == "changed" then return "changed" end
    local from, to = pair.A, pair.B
    if pair.a == nil then from, to = pair.B, pair.A end
    Pickup(from.bag, from.slot)
    local held = CursorItem()
    if held == nil then return "refused" end
    if held == false then return "cursor" end
    run.holding = held
    Pickup(to.bag, to.slot)
    -- Anything of ours still on the cursor goes back where it came from.
    if CursorItem() == held then Pickup(from.bag, from.slot) end
    if CursorItem() == held then _G.ClearCursor() end
    if CursorItem() == held then return "stuck" end      -- still ours: StopRun clears it
    run.holding = nil
    run.moves = run.moves + 1
    pair.issued = true
    pair.unchanged = 0
    if CursorItem() ~= nil then return "stuck" end
    return "issued"
end

local function StartVerify(run)
    run.phase = "verify"
    run.lockWait = 0
end

-- Moves the queued pairs, BURST_CHUNK per frame, then hands over to the verify pass.
local function BurstStep(run)
    if CursorItem() ~= nil then
        StopRun(StopMessage(run, "the cursor is holding something."))
        return
    end
    if not SameSizes(run.sizes, BagSizes()) then
        StopRun(StopMessage(run, "the bags changed."))
        return
    end
    local tried = 0
    while tried < BURST_CHUNK and run.queue[run.qi] do
        if InCombat() then
            StopRun(StopMessage(run, "combat."))
            return
        end
        if run.moves >= run.maxMoves then
            StopRun(StopMessage(run, "safety limit."))
            return
        end
        local pair = run.queue[run.qi]
        run.qi = run.qi + 1
        local result = IssuePair(run, pair)
        if result == "changed" then
            StopRun(StopMessage(run, "the bags changed."))
            return
        elseif result == "cursor" then
            StopRun(StopMessage(run, "the cursor picked up something unexpected."))
            return
        elseif result == "stuck" then
            -- Nothing more this burst; the verify pass stops the run unless the cursor empties.
            StartVerify(run)
            return
        elseif result ~= "skipped" then
            tried = tried + 1
        end
    end
    if not run.queue[run.qi] then StartVerify(run) end
end

-- Waits for the server to settle the moves, then retries the pairs that did not end up
-- mirrored, or finishes.
local function VerifyStep(run)
    if CursorItem() ~= nil then
        StopRun(StopMessage(run, "the cursor is holding something."))
        return
    end
    if not SameSizes(run.sizes, BagSizes()) then
        StopRun(StopMessage(run, "the bags changed."))
        return
    end
    local todo, waiting, swaps = {}, false, 0
    for _, pair in ipairs(run.pairs) do
        if not pair.done then
            local state = PairState(pair)
            if state == "changed" then
                StopRun(StopMessage(run, "the bags changed."))
                return
            elseif state == "busy" then
                waiting = true
            elseif state == "done" then
                pair.done = true
            else
                -- Give the client a moment to show a move before trying it again; retrying a
                -- move that is merely slow to appear would undo it.
                if pair.issued and pair.unchanged < UNCHANGED_GRACE then
                    pair.unchanged = pair.unchanged + 1
                    waiting = true
                end
                todo[#todo + 1] = pair
            end
        end
        if pair.done then swaps = swaps + 1 end
    end
    run.swaps = swaps
    if waiting then
        run.lockWait = run.lockWait + 1
        if run.lockWait > MAX_LOCK_WAIT then StopRun(StopMessage(run, "items stayed locked.")) end
        return
    end
    if #todo == 0 then
        StopRun(string.format("Reversed (%d swaps).", swaps))
        return
    end
    if run.round >= MAX_RETRIES then
        StopRun(string.format("Reversed (%d swaps); %d could not be swapped: the client keeps refusing a move.",
            swaps, #todo))
        return
    end
    run.round = run.round + 1
    for _, pair in ipairs(todo) do pair.issued = false end
    run.queue, run.qi, run.phase = todo, 1, "burst"
    BurstStep(run)
end

-- Blizzard's sort has settled: read the visible order, note every mirrored pair that needs a
-- move, and start the first burst.
local function StartReverse(run)
    if CursorItem() ~= nil then
        StopRun(StopMessage(run, "the cursor is holding something."))
        return
    end
    local slots, reason = BuildVisualSlots()
    if not slots then
        StopRun("order not reversed: " .. reason)
        return
    end
    local n = #slots
    run.pairs, run.queue = {}, {}
    for i = 1, math.floor(n / 2) do
        local A, B = slots[i], slots[n + 1 - i]
        local a, b = ReadSlot(A.bag, A.slot), ReadSlot(B.bag, B.slot)
        if (a or b) and not SameItem(a, b) then
            local pair = { A = A, B = B, a = a, b = b, unchanged = 0 }
            run.pairs[#run.pairs + 1] = pair
            run.queue[#run.queue + 1] = pair
        end
    end
    run.phase = "burst"
    run.slotCount = n
    run.sizes = BagSizes()
    run.ticks, run.qi, run.round = 0, 1, 0
    run.maxMoves = (MAX_RETRIES + 1) * #run.pairs + 20     -- one move per pair and round
    BurstStep(run)
end

local function WaitStep(run)
    run.ticks = run.ticks + 1
    if run.activity then
        run.activity = false
        run.quiet = 0
    else
        run.quiet = run.quiet + 1
    end
    if run.quiet >= QUIET_TICKS and not AnyCarriedSlotBusy() then
        StartReverse(run)
    elseif run.ticks >= MAX_WAIT_TICKS then
        StopRun("Blizzard's clean-up did not finish within 15 s, so the order was not reversed.")
    end
end

local function MoveStep(run)
    run.ticks = run.ticks + 1
    if run.ticks > MAX_RUN_TICKS then
        StopRun(StopMessage(run, "safety limit."))
    elseif run.phase == "burst" then
        BurstStep(run)
    else
        VerifyStep(run)
    end
end

local RunTick
local function ScheduleTick(run)
    local generation = run.generation
    local delay = run.phase == "wait" and WAIT_STEP or run.phase == "burst" and 0 or VERIFY_STEP
    TimerAfter()(delay, function() RunTick(generation) end)
end

RunTick = function(generation)
    local run = cleanupRun
    if not run or run.generation ~= generation then return end
    if InCombat() then
        StopRun(StopMessage(run, "combat."))
        return
    end
    local ok, err = pcall(run.phase == "wait" and WaitStep or MoveStep, run)
    if not ok then
        StopRun(StopMessage(run, "an error: " .. tostring(err)))
        return
    end
    if cleanupRun == run then ScheduleTick(run) end
end

local function PlaySortSound()
    local soundkit = _G.SOUNDKIT
    if type(_G.PlaySound) == "function" and type(soundkit) == "table" and soundkit.UI_BAG_SORTING_01 then
        _G.PlaySound(soundkit.UI_BAG_SORTING_01)
    end
end

-- Left-click: Blizzard's sort, then the reversal when Reverse is on and the Combined Backpack
-- is in use. Anything else gets Blizzard's sort and nothing more.
local function CleanUpBags()
    if cleanupRun then
        Print("a clean-up is still running; /gbf stop stops it.")
        return false
    end
    if InCombat() then
        Print("bags cannot be cleaned up in combat.")
        return false
    end
    local sort = GetSortFunction()
    if not sort then
        Print("this client has no C_Container.SortBags.")
        return false
    end
    local reverse = WillReverse()
    PlaySortSound()
    sort()
    if reverse then
        runGeneration = runGeneration + 1
        cleanupRun = { generation = runGeneration, phase = "wait", ticks = 0, quiet = 0, activity = false,
                       swaps = 0, moves = 0, lockWait = 0 }
        ScheduleTick(cleanupRun)
    end
    return true
end

-- A bag event while Blizzard's sort runs: it is not finished yet.
local function OnBagActivity()
    if cleanupRun and cleanupRun.phase == "wait" then cleanupRun.activity = true end
end

-- ---------------------------------------------------------------------------
-- Clean-up button and search row
-- ---------------------------------------------------------------------------

local function SetCombatLook(inCombat)
    if not cleanupButton then return end
    local tex = cleanupButton:GetNormalTexture()
    if tex and tex.SetDesaturated then tex:SetDesaturated(inCombat) end
end


-- Blizzard's own title and description, then what each mouse button does here.
local function ShowCleanupTooltip(self)
    local tip = _G.GameTooltip
    if not tip then return end
    local title = _G.BAG_CLEANUP_BAGS or "Clean Up Bags"
    tip:SetOwner(self, "ANCHOR_RIGHT")
    if type(_G.GameTooltip_SetTitle) == "function" then
        _G.GameTooltip_SetTitle(tip, title, _G.HIGHLIGHT_FONT_COLOR)
    else
        tip:SetText(title, 1, 1, 1)
    end
    if type(_G.BAG_CLEANUP_BAGS_DESCRIPTION) == "string" then
        tip:AddLine(_G.BAG_CLEANUP_BAGS_DESCRIPTION, nil, nil, nil, true)
    end
    tip:AddLine("Left-click: clean up bags", 0, 1, 0)
    tip:AddLine("Right-click: reverse order (now: " .. OnOff(ReverseOn()) .. ")", 0, 1, 0)
    if ReverseOn() then
        tip:AddLine("In the Combined Backpack the whole order is mirrored after Blizzard's clean-up.", 1, 1, 1, true)
    end
    tip:Show()
end

-- Redraws the clean-up tooltip if it is showing, so it follows the Reverse setting.
local function RefreshCleanupTooltip()
    local tip = _G.GameTooltip
    if cleanupButton and tip and tip.IsShown and tip:IsShown() and tip.GetOwner and tip:GetOwner() == cleanupButton then
        ShowCleanupTooltip(cleanupButton)
    end
end

-- Turns Reverse on or off, or flips it when on is nil. It is the addon's own saved setting and
-- moves nothing, so it is allowed in combat.
local function SetReverse(on)
    if not db then return end
    if on == nil then on = not db.reverse end
    db.reverse = on and true or false
    Print("Reverse: " .. OnOff(db.reverse))
    RefreshCleanupTooltip()
end

-- Left-click cleans up; right-click toggles Reverse. Only those two are registered.
local function OnCleanupClick(self, button)
    if button == "RightButton" then
        SetReverse(nil)
    elseif button == nil or button == "LeftButton" then
        CleanUpBags()
    end
end


local function CreateCleanupButton()
    if cleanupButton or not bagFrame or not GetSearchBox() then return end
    if not GetSortFunction() then return end
    local b = CreateFrame("Button", "GaarBagsForeverCleanUpButton", bagFrame)
    b:SetSize(BUTTON_WIDTH, BUTTON_HEIGHT)
    if b.SetNormalAtlas and HasAtlas(ATLAS_UP) then
        b:SetNormalAtlas(ATLAS_UP)
        b:SetPushedAtlas(HasAtlas(ATLAS_DOWN) and ATLAS_DOWN or ATLAS_UP)
    else
        b:SetNormalTexture(FALLBACK_ICON)
        b:SetPushedTexture(FALLBACK_ICON)
    end
    b:SetHighlightTexture(HIGHLIGHT, "ADD")
    local highlight = b:GetHighlightTexture()
    if highlight then
        highlight:ClearAllPoints()
        highlight:SetSize(24, 23)
        highlight:SetPoint("CENTER", b, "CENTER", 0, 0)
    end
    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    b:SetScript("OnClick", OnCleanupClick)
    b:SetScript("OnEnter", ShowCleanupTooltip)
    b:SetScript("OnLeave", function()
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)
    b:Hide()
    cleanupButton = b
    SetCombatLook(InCombat())
end

-- The native button on the right is left alone unless the player asked for it to go.
local function UpdateNativeButton(owned)
    local native = GetNativeSortButton()
    if not native or not db or native:GetParent() ~= bagFrame then return end
    if db.hideNativeButton then
        if native:IsShown() then
            native:Hide()
            nativeHidden = true
        end
    elseif nativeHidden then
        nativeHidden = false
        if owned then native:Show() end
    end
end

-- Moves the search box right by the button's width and narrows it by the same amount, so its
-- right end stays put, then hangs the button off its left edge. Everything is relative to the
-- anchor Blizzard just gave the box, so a different client layout shifts the same way.
local function ShiftSearchBox(box)
    local points = CapturePoints(box)
    if #points == 0 then return end
    local width = box:GetWidth() or 0
    box:ClearAllPoints()
    if #points == 1 then
        local p = points[1]
        local dx
        if p[1]:find("LEFT") then
            dx = SEARCH_SHIFT
        elseif p[1]:find("RIGHT") then
            dx = 0
        else
            dx = SEARCH_SHIFT / 2
        end
        box:SetPoint(p[1], p[2], p[3], p[4] + dx, p[5])
        box:SetWidth(math.max(MIN_SEARCH_WIDTH, width - SEARCH_SHIFT))
    else
        for _, p in ipairs(points) do
            local dx = p[1]:find("LEFT") and SEARCH_SHIFT or 0
            box:SetPoint(p[1], p[2], p[3], p[4] + dx, p[5])
        end
    end
    searchLayout = { points = CapturePoints(box), width = box:GetWidth() }
end

local function LayoutSearchRow()
    if not bagFrame then return end
    local box = GetSearchBox()
    if not box then return end
    local owned = box:GetParent() == bagFrame
    UpdateNativeButton(owned)
    if not cleanupButton then return end
    if not owned then
        cleanupButton:Hide()
        searchLayout = nil
        return
    end
    if Blocked(box) then
        pendingApply = true
        return
    end
    -- Only shift once per placement by Blizzard; a second pass would push it further right.
    local current = CapturePoints(box)
    if not (searchLayout and SamePoints(current, searchLayout.points) and Near(box:GetWidth(), searchLayout.width)) then
        ShiftSearchBox(box)
    end
    cleanupButton:ClearAllPoints()
    cleanupButton:SetPoint("RIGHT", box, "LEFT", -BUTTON_GAP, 0)
    cleanupButton:SetShown(box:IsShown())
end

-- ---------------------------------------------------------------------------
-- Inventory: item counts and gold across this account's characters (since 1.7)
--
-- Every character that logs in with 1.7 keeps a compact record in the account-wide
-- GaarBagsForeverDB.inventory[realm][name]:
--
--   { class, faction, gold, bags = { [itemID] = count }, bank = {...}, equipped = {...},
--     mail = {...}, bankScanned = time(), mailScanned = time() }
--
-- Only the logged-in character's record is ever written, and only from what the client shows:
--   bags      backpack, bag slots and the keyring where the client has one; BAG_UPDATE_DELAYED
--             (coalesced) and login
--   bank      the character bank (bank tabs, or the bank container and bank bags) while the bank
--             is open; BANKFRAME_OPENED, PLAYERBANKSLOTS_CHANGED, BAG_UPDATE while open. The
--             warband/account bank is never counted. Otherwise the last scan is kept.
--   equipped  inventory slots 1-19, ranged included; PLAYER_EQUIPMENT_CHANGED and login. The
--             classic ammo slot is skipped: it only points at ammo that already sits in a bag.
--   mail      inbox attachments while the mailbox is open; MAIL_SHOW, MAIL_INBOX_UPDATE.
--             Otherwise the last scan is kept.
--   gold      PLAYER_MONEY and login
--
-- Scans are plain reads, each one behind pcall and type checks, and never run in combat: a scan
-- that falls in combat waits for PLAYER_REGEN_ENABLED. Item tooltips get their lines from
-- TooltipDataProcessor.AddTooltipPostCall (OnTooltipSetItem on a client without it); the gold
-- tooltip hooks OnEnter/OnLeave of the bag money frames with HookScript. No Blizzard table is
-- written: the "already added" guard lives in a weak table of our own.
-- ---------------------------------------------------------------------------

local SCAN_DELAY = 0.5          -- seconds that bag, bank and equipment events are coalesced over
local LOGIN_SCAN_DELAY = 1.5    -- the first scan after login, once the bags have arrived
local DOT = " \194\183 "        -- " · "

-- A value the client hides comes back secret; it can be neither compared nor counted. Plain (the
-- value, or nil when secret) and PlainString (a plain, non-empty string) are the library's Plain
-- and Str. PlainNumber stays here: it also reads a number from a string.
local function PlainNumber(v)
    v = Plain(v)
    if type(v) == "number" then return v end
    if type(v) == "string" then return tonumber(v) end
    return nil
end


local playerName                -- known from PLAYER_LOGIN on
-- WoW Forever has no realms, only layers: the whole account is one pool, kept under one fixed key
-- of GaarBagsForeverDB.inventory (1.13.3). Older realm keys are merged into it (Keys.Consolidate).
local playerRealm = "Forever"
local bankOpen, mailOpen = false, false
local pendingScan = {}          -- sources waiting for the next scan: bags, bank, equipped
local scanScheduled = false
local moneyHooked = setmetatable({}, { __mode = "k" })    -- money frames already hooked
local tooltipGuard = setmetatable({}, { __mode = "k" })   -- tooltip -> itemID it already has lines for
local clearHooked = setmetatable({}, { __mode = "k" })    -- tooltips whose OnTooltipCleared we follow
local tooltipsHooked = false

local function CountsOn()
    return db ~= nil and db.showCounts ~= false
end

-- ---- where things are -----------------------------------------------------

local function BagIndexEnum()
    local enum = _G.Enum
    local bi = type(enum) == "table" and enum.BagIndex
    if type(bi) == "table" then return bi end
end

local function AddID(list, seen, id)
    id = PlainNumber(id)
    if id and not seen[id] then
        seen[id] = true
        list[#list + 1] = id
    end
end

-- The character bank: bank tabs where the client has them (Forever and current retail), else the
-- classic bank container plus bank bags. The warband (account) bank is shared by every
-- character, so it is left out.
local function BankContainers()
    local list, seen = {}, {}
    local bi = BagIndexEnum()
    if bi and bi.CharacterBankTab_1 ~= nil then
        for i = 1, 20 do
            local id = bi["CharacterBankTab_" .. i]
            if id == nil then break end
            AddID(list, seen, id)
        end
        return list
    end
    AddID(list, seen, (bi and bi.Bank) or _G.BANK_CONTAINER or -1)
    if bi and bi.BankBag_1 ~= nil then
        for i = 1, 20 do
            local id = bi["BankBag_" .. i]
            if id == nil then break end
            AddID(list, seen, id)
        end
    else
        local first = (PlainNumber(_G.NUM_BAG_SLOTS) or 4) + 1
        local n = PlainNumber(_G.NUM_BANKBAGSLOTS) or 7
        for i = 0, n - 1 do AddID(list, seen, first + i) end
    end
    return list
end

-- Everything the character carries: backpack, the four bag slots, a reagent bag and the keyring
-- where the client has them. No id that belongs to any kind of bank is ever counted here.
local function CarriedContainers()
    local banked = {}
    for _, id in ipairs(BankContainers()) do banked[id] = true end
    local bi = BagIndexEnum()
    if bi then
        for _, key in ipairs({ "Bank", "Bankbag", "Reagentbank", "Characterbanktab", "Accountbanktab" }) do
            local id = PlainNumber(bi[key])
            if id then banked[id] = true end
        end
        for i = 1, 20 do
            local id = PlainNumber(bi["AccountBankTab_" .. i])
            if not id then break end
            banked[id] = true
        end
    end

    local list, seen = {}, {}
    if bi and bi.Backpack ~= nil then
        AddID(list, seen, bi.Backpack)
        for i = 1, 4 do AddID(list, seen, bi["Bag_" .. i]) end
        AddID(list, seen, bi.ReagentBag)
    else
        for i = 0, PlainNumber(_G.NUM_BAG_SLOTS) or 4 do AddID(list, seen, i) end
    end
    AddID(list, seen, (bi and bi.Keyring) or _G.KEYRING_CONTAINER)

    local out = {}
    for _, id in ipairs(list) do
        if not banked[id] then out[#out + 1] = id end
    end
    return out
end

local function ContainerSize(bag)
    local fn = ContainerFunction("GetContainerNumSlots")
    if not fn then return 0 end
    local ok, n = pcall(fn, bag)
    return ok and PlainNumber(n) or 0
end

-- The item id and stack size in one slot, or nil.
local function SlotItem(bag, slot)
    local c = ContainerAPI()
    if c and type(c.GetContainerItemInfo) == "function" then
        local ok, info = pcall(c.GetContainerItemInfo, bag, slot)
        if not ok or type(info) ~= "table" then return nil end
        local id = PlainNumber(info.itemID)
        if not id then
            local link = PlainString(info.hyperlink)
            id = link and tonumber(link:match("item:(%d+)"))
        end
        if id then return id, PlainNumber(info.stackCount) or 1 end
    elseif type(_G.GetContainerItemInfo) == "function" then
        local ok, tex, count, _, _, _, _, link, _, _, id = pcall(_G.GetContainerItemInfo, bag, slot)
        if not ok or not Plain(tex) then return nil end
        id = PlainNumber(id)
        if not id then
            link = PlainString(link)
            id = link and tonumber(link:match("item:(%d+)"))
        end
        if id then return id, PlainNumber(count) or 1 end
    end
    return nil
end

-- Counts by itemID over the given containers, and how many slots they have in all.
local function ReadContainers(list)
    local counts, slots = {}, 0
    for _, bag in ipairs(list) do
        local n = ContainerSize(bag)
        slots = slots + n
        for slot = 1, n do
            local id, count = SlotItem(bag, slot)
            if id then counts[id] = (counts[id] or 0) + count end
        end
    end
    return counts, slots
end

local function ReadEquipped()
    local getID = _G.GetInventoryItemID
    if type(getID) ~= "function" then return nil end
    local getCount = _G.GetInventoryItemCount
    local ranged = PlainNumber(_G.INVSLOT_RANGED) or 18
    local last = PlainNumber(_G.INVSLOT_LAST_EQUIPPED) or 19
    local counts = {}
    -- From slot 1: slot 0 is the classic ammo slot, which only points at ammo in a bag.
    for slot = 1, last do
        local ok, id = pcall(getID, "player", slot)
        id = ok and PlainNumber(id) or nil
        if id then
            local n = 1
            -- A thrown-weapon stack sits in the ranged slot itself, not in a bag.
            if slot == ranged and type(getCount) == "function" then
                local okCount, c = pcall(getCount, "player", slot)
                c = okCount and PlainNumber(c) or nil
                if c and c > 1 then n = c end
            end
            counts[id] = (counts[id] or 0) + n
        end
    end
    return counts
end

local function ReadMail()
    local numItems, getItem = _G.GetInboxNumItems, _G.GetInboxItem
    if type(numItems) ~= "function" or type(getItem) ~= "function" then return nil end
    local getLink = _G.GetInboxItemLink
    local ok, n = pcall(numItems)
    n = ok and PlainNumber(n) or 0
    local attachments = PlainNumber(_G.ATTACHMENTS_MAX_RECEIVE) or 16
    local counts = {}
    for i = 1, n do
        for a = 1, attachments do
            local okItem, name, id, _, count = pcall(getItem, i, a)
            if okItem and Plain(name) then
                id = PlainNumber(id)
                if not id and type(getLink) == "function" then
                    local okLink, link = pcall(getLink, i, a)
                    link = okLink and PlainString(link) or nil
                    id = link and tonumber(link:match("item:(%d+)"))
                end
                if id then counts[id] = (counts[id] or 0) + (PlainNumber(count) or 1) end
            end
        end
    end
    return counts
end

-- ---- the saved records ----------------------------------------------------

local function RealmData(create)
    if not db or not playerRealm then return nil end
    if type(db.inventory) ~= "table" then
        if not create then return nil end
        db.inventory = {}
    end
    local realm = db.inventory[playerRealm]
    if type(realm) ~= "table" then
        if not create then return nil end
        realm = {}
        db.inventory[playerRealm] = realm
    end
    return realm
end

local function PlayerRecord()
    if not playerName then return nil end
    local realm = RealmData(true)
    if not realm then return nil end
    local rec = realm[playerName]
    if type(rec) ~= "table" then
        rec = {}
        realm[playerName] = rec
    end
    return rec
end

-- Same character? NamesMatch handles "Dru" vs "Dru Tics" and realm suffixes (hub 3.2.27).
local Keys = {}   -- one table: the main chunk is near Lua's 200-locals limit
function Keys.SameChar(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    if a == b then return true end
    if type(BF.NamesMatch) == "function" then return BF.NamesMatch(a, b) and true or false end
    return false
end

-- ---- one key per character and realm ------------------------------------

-- A realm spelled differently ("Some Realm", "SomeRealm", other case) is one realm.
function Keys.RealmKey(name)
    return (tostring(name):lower():gsub("[^%w]", ""))
end

-- Adds from's data to into without losing any: scalar fields only where into has none (gold and
-- class from the newer scan are kept as is), item tables merged by the larger count per item, the
-- scan times the later of the two.
function Keys.MergeRecord(into, from)
    for k, v in pairs(from) do
        local cur = into[k]
        if type(v) == "table" then
            if type(cur) ~= "table" then
                into[k] = v
            else
                for id, n in pairs(v) do
                    if type(n) == "number" and (type(cur[id]) ~= "number" or n > cur[id]) then cur[id] = n end
                end
            end
        elseif type(v) == "number" and (k == "bankScanned" or k == "mailScanned") then
            if type(cur) ~= "number" or v > cur then into[k] = v end
        elseif cur == nil then
            into[k] = v
        end
    end
end

-- A name without its realm suffix, lower case: the part two keys of one character share.
function Keys.Bare(name)
    if type(name) ~= "string" then return nil end
    local strip = type(BF.StripRealm) == "function" and BF.StripRealm(name) or name:gsub("%-[^%- ]+$", "")
    return type(strip) == "string" and strip:lower() or nil
end

-- The one key in realm that is a longer spelling of short ("Dru Tics" for "Dru") and not of
-- another class; nil when there is none, or more than one full name it could be.
function Keys.UniqueLonger(short, realm, class)
    local a = Keys.Bare(short)
    if not a or type(realm) ~= "table" then return nil end
    local found, foundBare
    for other, orec in pairs(realm) do
        if type(other) == "string" and type(orec) == "table" then
            local o = Keys.Bare(other)
            if o and #o > #a and Keys.SameChar(other, short)
                and not (type(class) == "string" and type(orec.class) == "string" and orec.class ~= class) then
                if foundBare and foundBare ~= o then return nil end
                if not found or other == playerName then found, foundBare = other, o end
            end
        end
    end
    return found
end

-- Is the record under name the logged-in character's? The same name in another case or with a
-- realm suffix; its first name only, when no other full name here has that first name; or, when
-- playerName itself is only a first name, the one full name it can be. Never one of another class.
function Keys.IsMine(name, rec, realm, myClass)
    if type(name) ~= "string" or not playerName then return false end
    if name == playerName then return true end
    if not Keys.SameChar(name, playerName) then return false end
    if type(rec) == "table" and type(rec.class) == "string" and type(myClass) == "string" and rec.class ~= myClass then
        return false
    end
    local a, b = Keys.Bare(name), Keys.Bare(playerName)
    if not a or not b then return false end
    if #a == #b then return true end
    if #a < #b then return Keys.UniqueLonger(name, realm, type(rec) == "table" and rec.class or myClass) == playerName end
    return Keys.UniqueLonger(playerName, realm, myClass) == name
end

-- A second key of one character that is listed under the other: a first name whose full name is
-- known ("Dru" beside "Dru Tics"), or another spelling of the same name. The logged-in key never is.
function Keys.Shadowed(name, rec, realm)
    if name == playerName then return false end
    local a = Keys.Bare(name)
    if not a then return false end
    for other, orec in pairs(realm) do
        if other ~= name and type(other) == "string" and type(orec) == "table" and Keys.Bare(other) == a
            and (other == playerName or (playerName == nil or Keys.Bare(playerName) ~= a) and other < name) then
            return true
        end
    end
    return Keys.UniqueLonger(name, realm, type(rec) == "table" and rec.class or nil) ~= nil
end

local function DeepCopy(v, depth)
    if type(v) ~= "table" or (depth or 0) > 8 then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = DeepCopy(x, (depth or 0) + 1) end
    return t
end

-- Merges every other key of db.inventory (a realm, "nil", "", "Unknown", any spelling) into the
-- one bucket, record by record: no record is lost, a character under two keys becomes one record
-- (scalars of the record already there win, item counts the larger, scan times the later), so
-- nothing is counted twice. Safe to run again; the current character's live gold is read after.
function Keys.Consolidate()
    local inv = db and db.inventory
    if type(inv) ~= "table" then return 0 end
    local target = inv[playerRealm]
    if type(target) ~= "table" then target = {}; inv[playerRealm] = target end
    local others = {}
    for k in pairs(inv) do
        if k ~= playerRealm then others[#others + 1] = k end
    end
    table.sort(others, function(a, b) return tostring(a) < tostring(b) end)
    local moved = 0
    for _, k in ipairs(others) do
        local chars = inv[k]
        if type(chars) == "table" then
            for name, rec in pairs(chars) do
                if type(name) == "string" and type(rec) == "table" then
                    if type(target[name]) == "table" then Keys.MergeRecord(target[name], rec) else target[name] = rec end
                    moved = moved + 1
                end
            end
        end
        inv[k] = nil
    end
    Keys.buckets = #others
    Keys.moved = (Keys.moved or 0) + moved
    return moved
end

-- Finds the logged-in character's records under any older key and folds them into one record
-- under playerName / playerRealm: realm spelling variants, and first-name-only vs full-name keys.
-- Since 1.13.2 a key is folded only when it is surely this character (Keys.IsMine): a longer name
-- is never folded into a first-name playerName, a record of another class never, and a first name
-- that two full names share stays where it is. 1.13.1 folded every NamesMatch hit, so a login that
-- knew only "Dru" swallowed "Dru Tics" and "Dru Other" alike.
function Keys.Migrate(myClass)
    if not db or not playerName then return end
    if type(db.inventory) ~= "table" then db.inventory = {} end
    local inv = db.inventory
    local target = inv[playerRealm]
    if type(target) ~= "table" then
        target = {}
        inv[playerRealm] = target
    end
    Keys.Consolidate()
    target = inv[playerRealm]
    -- Your own record exists before the lookup, so a first-name record ("Dru") can see its full
    -- name ("Dru Tics") and be folded into it.
    if type(target[playerName]) ~= "table" then target[playerName] = { class = myClass } end
    local mineBare = Keys.Bare(playerName)
    local old = {}
    for name, rec in pairs(target) do
        if type(name) == "string" and name ~= playerName and type(rec) == "table"
            and #(Keys.Bare(name) or "") <= #(mineBare or "") and Keys.IsMine(name, rec, target, myClass) then
            old[#old + 1] = name
        end
    end
    if #old == 0 then return end
    local mine = target[playerName]
    if type(mine) ~= "table" then
        mine = {}
        target[playerName] = mine
    end
    table.sort(old)
    for _, name in ipairs(old) do
        local rec = target[name]
        -- The older record's gold is only a fallback; the live gold is read right after.
        Keys.MergeRecord(mine, rec)
        target[name] = nil
    end
end

-- Characters recorded before the Better -> Gaar rename (2026-11-15) are in BetterBagsForeverDB,
-- which the client loads only while the BetterBagsForever bridge folder is installed. BF.Migrate
-- copies the old settings only into an EMPTY GaarBagsForeverDB, so once this addon had run a
-- single time without the bridge, those characters were never brought over. They are merged here
-- record by record (a record already here keeps its gold), once; the old table is marked.
function Keys.MergeOld()
    local old = _G.BetterBagsForeverDB
    if type(old) ~= "table" then
        Keys.oldState = "BetterBagsForeverDB not loaded (BetterBagsForever bridge folder not installed)"
        return 0
    end
    if type(old.inventory) ~= "table" then
        Keys.oldState = "BetterBagsForeverDB loaded, no characters in it"
        return 0
    end
    if old.__gbfInventoryMerged then
        Keys.oldState = "BetterBagsForeverDB loaded, its characters merged earlier"
        return 0
    end
    if type(db.inventory) ~= "table" then db.inventory = {} end
    local n = 0
    for realmKey, chars in pairs(old.inventory) do
        if type(realmKey) == "string" and type(chars) == "table" then
            local into = db.inventory[playerRealm]
            if type(into) ~= "table" then
                into = {}
                db.inventory[playerRealm] = into
            end
            for name, rec in pairs(chars) do
                if type(name) == "string" and type(rec) == "table" then
                    local copy = DeepCopy(rec)
                    local key = name
                    if type(into[key]) ~= "table" then key = Keys.UniqueLonger(name, into, rec.class) or name end
                    if type(into[key]) == "table" then Keys.MergeRecord(into[key], copy) else into[key] = copy end
                    n = n + 1
                end
            end
        end
    end
    old.__gbfInventoryMerged = true
    Keys.oldState = string.format("BetterBagsForeverDB loaded, %d character record%s merged in now", n, n == 1 and "" or "s")
    return n
end

local function UpdateGold()
    local rec = PlayerRecord()
    if not rec or type(_G.GetMoney) ~= "function" then return end
    local ok, money = pcall(_G.GetMoney)
    money = ok and PlainNumber(money) or nil
    if money then rec.gold = money end
end

local function ScanBags(rec)
    local counts, slots = ReadContainers(CarriedContainers())
    if slots > 0 then rec.bags = counts end      -- no slots at all: the bags have not arrived yet
end

local function ScanBank(rec)
    if not bankOpen then return end
    local counts, slots = ReadContainers(BankContainers())
    if slots > 0 then
        rec.bank = counts
        rec.bankScanned = time()
    end
end

local function ScanEquipped(rec)
    local counts = ReadEquipped()
    if counts then rec.equipped = counts end
end

local function ScanMail()
    if not mailOpen or InCombat() then return end
    local rec = PlayerRecord()
    if not rec then return end
    local counts = ReadMail()
    if counts then
        rec.mail = counts
        rec.mailScanned = time()
    end
end

local SCANNERS = { bags = ScanBags, bank = ScanBank, equipped = ScanEquipped }

-- Runs every source that is waiting. In combat they keep waiting for PLAYER_REGEN_ENABLED.
local function RunScans()
    scanScheduled = false
    if InCombat() then return end
    local rec = PlayerRecord()
    if not rec then return end
    for source, scan in pairs(SCANNERS) do
        if pendingScan[source] then
            pendingScan[source] = nil
            pcall(scan, rec)
        end
    end
end

local function ScheduleScans(delay)
    if scanScheduled or not next(pendingScan) then return end
    local after = TimerAfter()
    if not after then
        RunScans()
        return
    end
    scanScheduled = true
    after(delay or SCAN_DELAY, function()
        local ok = pcall(RunScans)
        if not ok then scanScheduled = false end
    end)
end

local function QueueScan(source, delay)
    pendingScan[source] = true
    ScheduleScans(delay)
end

-- PLAYER_LOGIN: who and where this is, then the first scans.
local function InitInventory()
    local okName, name = pcall(_G.UnitName, "player")
    playerName = okName and PlainString(name) or nil
    -- The whole name ("Dru Tics" where UnitName says "Dru"), like the rest of the suite.
    local okFull, full = pcall(function() return type(BF.PlayerFullName) == "function" and BF.PlayerFullName() or nil end)
    full = okFull and PlainString(full) or nil
    if full and (not playerName or #full > #playerName) then playerName = full end
    local okClass, _, class = pcall(_G.UnitClass, "player")
    class = okClass and PlainString(class) or nil
    pcall(Keys.Migrate, class)
    local rec = PlayerRecord()
    if not rec then return end
    if class then rec.class = class end
    local okFaction, faction = pcall(_G.UnitFactionGroup, "player")
    faction = okFaction and PlainString(faction) or nil
    if faction then rec.faction = faction end
    UpdateGold()
    pendingScan.bags, pendingScan.equipped = true, true
    ScheduleScans(LOGIN_SCAN_DELAY)
end

-- ---- reading the records --------------------------------------------------

local function ClassColored(name, class)
    local colors = _G.RAID_CLASS_COLORS
    local c = type(class) == "string" and type(colors) == "table" and colors[class]
    if type(c) == "table" then
        if type(c.colorStr) == "string" then return "|c" .. c.colorStr .. name .. "|r" end
        if type(c.r) == "number" and type(c.g) == "number" and type(c.b) == "number" then
            return string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, name)
        end
    end
    return name
end

-- The account's records, the logged-in character first, then by name. A second key of one
-- character ("Dru" beside "Dru Tics", another spelling) is listed once, never counted twice; a
-- first name two full names share is kept, never folded into either (Keys.IsMine, Keys.Shadowed).
local function RealmCharacters()
    local realm = RealmData(false)
    local list = {}
    if not realm then return list end
    local mineRec = playerName and realm[playerName]
    local myClass = type(mineRec) == "table" and mineRec.class or nil
    for name, rec in pairs(realm) do
        if type(name) == "string" and type(rec) == "table" and not Keys.Shadowed(name, rec, realm) then
            list[#list + 1] = { name = name, rec = rec, me = Keys.IsMine(name, rec, realm, myClass) }
        end
    end
    table.sort(list, function(a, b)
        if a.me ~= b.me then return a.me end
        if (a.name == playerName) ~= (b.name == playerName) then return a.name == playerName end
        return a.name < b.name
    end)
    local out, mine = {}, false
    for _, ch in ipairs(list) do
        if ch.me then
            if not mine then mine = true; out[#out + 1] = ch end
        else
            out[#out + 1] = ch
        end
    end
    return out
end

local function CountIn(t, itemID)
    local n = type(t) == "table" and t[itemID]
    return type(n) == "number" and n or 0
end

local SOURCES = { "bags", "bank", "equipped", "mail" }

local function CoinText(copper)
    local text = BF.Call(BF.API("C_CurrencyInfo", "GetCoinTextureString") or BF.API("GetCoinTextureString"), copper)
    if type(text) == "string" then return text end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    return string.format("%dg %ds %dc", g, s, copper % 100)
end

-- ---- item tooltip -----------------------------------------------------------

local function FollowClears(tooltip)
    if clearHooked[tooltip] then return true end
    if type(tooltip.HookScript) ~= "function" then return false end
    if type(tooltip.HasScript) == "function" and not tooltip:HasScript("OnTooltipCleared") then return false end
    local ok = pcall(tooltip.HookScript, tooltip, "OnTooltipCleared", function(tt) tooltipGuard[tt] = nil end)
    if ok then clearHooked[tooltip] = true end
    return ok
end

local function AddCountLines(tooltip, itemID)
    if not CountsOn() or type(tooltip) ~= "table" or type(tooltip.AddLine) ~= "function" then return end
    itemID = PlainNumber(itemID)
    if not itemID then return end
    -- Once per display: the guard is released when the tooltip is cleared for the next one.
    if tooltipGuard[tooltip] == itemID then return end
    if FollowClears(tooltip) then tooltipGuard[tooltip] = itemID end

    local rows, total, sourceCount = {}, 0, 0
    for _, ch in ipairs(RealmCharacters()) do
        local parts, sum = {}, 0
        for _, source in ipairs(SOURCES) do
            local n = CountIn(ch.rec[source], itemID)
            if n > 0 then
                parts[#parts + 1] = source .. " " .. n
                sum = sum + n
            end
        end
        if sum > 0 then
            rows[#rows + 1] = ClassColored(ch.name, ch.rec.class) .. ": " .. sum .. " (" .. table.concat(parts, DOT) .. ")"
            total = total + sum
            sourceCount = #parts
        end
    end
    if #rows == 0 then return end
    for _, line in ipairs(rows) do tooltip:AddLine(line, 1, 1, 1) end
    if #rows > 1 or sourceCount > 1 then
        tooltip:AddLine("Total: " .. total, 1, 0.82, 0)
    end
    -- An older tooltip does not grow to fit lines added after it was sized.
    if type(tooltip.IsShown) == "function" and tooltip:IsShown() and type(tooltip.Show) == "function" then
        tooltip:Show()
    end
end

local function OnTooltipItemData(tooltip, data)
    if type(data) ~= "table" then return end
    pcall(AddCountLines, tooltip, data.id)
    if ns.QuestItems then pcall(ns.QuestItems.AddTooltip, tooltip, data.id) end
    if ns.GearSets then pcall(ns.GearSets.AddTooltip, tooltip, data.id) end
end

-- Fallback for a client without TooltipDataProcessor.
local function OnTooltipSetItem(tooltip)
    if type(tooltip.GetItem) ~= "function" then return end
    local ok, _, link = pcall(tooltip.GetItem, tooltip)
    link = ok and PlainString(link) or nil
    local id = link and tonumber(link:match("item:(%d+)"))
    if id then
        pcall(AddCountLines, tooltip, id)
        if ns.QuestItems then pcall(ns.QuestItems.AddTooltip, tooltip, id) end
        if ns.GearSets then pcall(ns.GearSets.AddTooltip, tooltip, id) end
    end
end

local function HookTooltips()
    if tooltipsHooked then return end
    tooltipsHooked = true
    local tdp, enum = _G.TooltipDataProcessor, _G.Enum
    local item = type(enum) == "table" and type(enum.TooltipDataType) == "table" and enum.TooltipDataType.Item
    if type(tdp) == "table" and type(tdp.AddTooltipPostCall) == "function" and item ~= nil then
        tdp.AddTooltipPostCall(item, OnTooltipItemData)
        return
    end
    for _, tip in ipairs({ _G.GameTooltip, _G.ItemRefTooltip }) do
        if type(tip) == "table" and type(tip.HookScript) == "function"
            and (type(tip.HasScript) ~= "function" or tip:HasScript("OnTooltipSetItem")) then
            tip:HookScript("OnTooltipSetItem", OnTooltipSetItem)
        end
    end
end

-- ---- gold -------------------------------------------------------------------
--
-- The gold tooltip (since 1.7) is shown two ways, so it does not hang on one frame layout:
--   hook  HookScript OnEnter/OnLeave on every money frame found and every frame inside it (the
--         coin buttons take the mouse; on the retail-engine client they can sit a level deeper,
--         under a money frame that has no global name, where 1.7-1.13.1 never looked).
--   poll  a small OnUpdate of our own (every 0.1 s, out of combat) asks each money frame
--         IsMouseOver(); a frame that takes no mouse, or one covered by another frame, still
--         gets the tooltip. A tooltip of someone else (an item) is never replaced.
-- Gold.diag keeps what happened last (/gbf gold, /gbf status), errors included: 1.7-1.13.1
-- swallowed every error in pcall, so a failing hover showed nothing and said nothing.

local Gold = {
    frames = {},                                     -- { frame, path } per money frame found
    targets = setmetatable({}, { __mode = "k" }),    -- every frame whose OnEnter is hooked -> path
    diag = { enters = 0 },
    COINS = { "GoldButton", "SilverButton", "CopperButton" },
    POLL = 0.1,
}

-- The account's gold: rows of { name, class, gold } in the usual order, and the total.
local function GoldRows()
    UpdateGold()
    local rows, total = {}, 0
    for _, ch in ipairs(RealmCharacters()) do
        local gold = ch.rec.gold
        if type(gold) == "number" then
            rows[#rows + 1] = { name = ch.name, class = ch.rec.class, gold = gold }
            total = total + gold
        end
    end
    return rows, total
end

function Gold.Children(frame)
    if type(frame) ~= "table" or type(frame.GetChildren) ~= "function" then return {} end
    local ok, kids = pcall(function() return { frame:GetChildren() } end)
    return ok and kids or {}
end

function Gold.Name(frame)
    if type(frame) ~= "table" or type(frame.GetName) ~= "function" then return nil end
    local ok, n = pcall(frame.GetName, frame)
    return ok and PlainString(n) or nil
end

-- A readable path for the status line: the child's global name, else parent path + its key.
function Gold.ChildPath(parent, parentPath, kid)
    local n = Gold.Name(kid)
    if n then return n end
    for k, v in pairs(parent) do
        if v == kid and type(k) == "string" then return parentPath .. "." .. k end
    end
    return parentPath .. ".?"
end

function Gold.LooksLikeMoney(frame, path)
    if type(frame) ~= "table" then return false end
    for _, coin in ipairs(Gold.COINS) do
        if type(frame[coin]) == "table" then return true end
    end
    local n = Gold.Name(frame)
    if n and n:find("Money", 1, true) then return true end
    return type(path) == "string" and (path:match("%.([^%.]+)$") or ""):find("Money", 1, true) ~= nil
end

-- Every money frame of the bag windows: the known names first, then any descendant of the
-- Combined Backpack or the backpack, three levels deep, that has coin buttons or "Money" in its
-- name or key (until one is found, at most three walks: the bags hold many item buttons).
function Gold.Find()
    local found, seen = {}, {}
    local function add(f, path)
        if type(f) == "table" and not seen[f] and type(f.HookScript) == "function" then
            seen[f] = true
            found[#found + 1] = { frame = f, path = path }
        end
    end
    local combined = GetBagFrame()
    if combined then add(combined.MoneyFrame, "ContainerFrameCombinedBags.MoneyFrame") end
    add(_G.ContainerFrameCombinedBagsMoneyFrame, "ContainerFrameCombinedBagsMoneyFrame")
    local backpack = _G.ContainerFrame1
    if type(backpack) == "table" then add(backpack.MoneyFrame, "ContainerFrame1.MoneyFrame") end
    add(_G.ContainerFrame1MoneyFrame, "ContainerFrame1MoneyFrame")
    if not Gold.walked and (Gold.walks or 0) < 3 then
        Gold.walks = (Gold.walks or 0) + 1
        local function walk(f, path, depth)
            if depth > 3 then return end
            for _, kid in ipairs(Gold.Children(f)) do
                local kp = Gold.ChildPath(f, path, kid)
                if Gold.LooksLikeMoney(kid, kp) then add(kid, kp) else walk(kid, kp, depth + 1) end
            end
        end
        if combined then walk(combined, "ContainerFrameCombinedBags", 1) end
        if type(backpack) == "table" then walk(backpack, "ContainerFrame1", 1) end
        Gold.walked = (combined ~= nil or type(backpack) == "table") and #found > 0
    end
    return found
end

function Gold.HookOne(t, path)
    if type(t) ~= "table" or Gold.targets[t] or type(t.HookScript) ~= "function" then return end
    if type(t.HasScript) == "function" then
        local ok, has = pcall(t.HasScript, t, "OnEnter")
        if not ok or not has then return end
    end
    Gold.targets[t] = path
    -- Only OnEnter and OnLeave: the clicks (coin pickup) stay Blizzard's.
    pcall(t.HookScript, t, "OnEnter", function(self) Gold.Enter(self, "hook") end)
    pcall(t.HookScript, t, "OnLeave", function(self) Gold.Leave(self) end)
end

-- The money frame and everything inside it, three levels deep, plus the coin buttons by key or
-- global name (Blizzard's classic MoneyFrame names them <frame>GoldButton).
function Gold.Hook(entry)
    local f = entry.frame
    Gold.HookOne(f, entry.path)
    local name = Gold.Name(f)
    for _, coin in ipairs(Gold.COINS) do
        local b = f[coin]
        if type(b) ~= "table" and name then b = _G[name .. coin] end
        Gold.HookOne(b, entry.path .. "." .. coin)
    end
    local function walk(p, path, depth)
        if depth > 3 then return end
        for _, kid in ipairs(Gold.Children(p)) do
            local kp = Gold.ChildPath(p, path, kid)
            Gold.HookOne(kid, kp)
            walk(kid, kp, depth + 1)
        end
    end
    walk(f, entry.path, 1)
end

function Gold.Show(owner)
    local tip = _G.GameTooltip
    if type(tip) ~= "table" then return "no GameTooltip" end
    if not db then return "not loaded" end
    local rows, total = GoldRows()
    if #rows == 0 then return "no gold recorded (name " .. tostring(playerName) .. ")" end
    local shown = tip:IsShown() and true or false
    local cur = tip:GetOwner()
    if shown and Gold.owner and cur == Gold.owner then return #rows end   -- ours is up already
    -- Blizzard's own tooltip, if it showed one for this money frame, keeps its lines; ours follow.
    if shown and cur ~= nil and (cur == owner or Gold.targets[cur]) then
        tip:AddLine(" ")
    else
        tip:SetOwner(owner, "ANCHOR_TOPLEFT")
    end
    tip:AddLine("Gold on this account")
    for _, r in ipairs(rows) do
        tip:AddDoubleLine(ClassColored(r.name, r.class), CoinText(r.gold), 1, 1, 1, 1, 1, 1)
    end
    tip:AddDoubleLine("Total", CoinText(total), 1, 0.82, 0, 1, 1, 1)
    tip:Show()
    Gold.owner = tip:GetOwner() or owner
    return #rows
end

function Gold.Enter(owner, source)
    local d = Gold.diag
    d.enters = d.enters + 1
    d.at = time()
    d.source = source
    d.path = Gold.targets[owner] or Gold.Name(owner) or "?"
    local ok, res = pcall(Gold.Show, owner)
    if ok then
        d.result = res
    else
        d.result = nil
        d.err = tostring(res)
    end
end

function Gold.Leave(owner)
    local tip = _G.GameTooltip
    if type(tip) ~= "table" then return end
    local ok, cur = pcall(tip.GetOwner, tip)
    if ok and cur == owner then
        pcall(tip.Hide, tip)
        Gold.owner = nil
    end
end

function Gold.Poll()
    if not db then return end
    local tip = _G.GameTooltip
    if type(tip) ~= "table" then return end
    local over
    -- In combat nothing new is shown (a tooltip the poll showed is taken down).
    for _, e in ipairs(InCombat() and {} or Gold.frames) do
        local f = e.frame
        local okV, vis = pcall(f.IsVisible, f)
        if okV and vis == true then
            local okM, mo = pcall(f.IsMouseOver, f)
            if okM and mo == true then over = f; break end
        end
    end
    if over then
        if Gold.pollOver == over then return end
        Gold.pollOver = over
        local cur = tip:GetOwner()
        if tip:IsShown() then
            if Gold.owner and cur == Gold.owner then return end                  -- a hook showed it
            if cur ~= nil and cur ~= over and not Gold.targets[cur] then return end -- someone else's
        end
        Gold.Enter(over, "poll")
        Gold.pollShown = Gold.owner
    elseif Gold.pollOver then
        Gold.pollOver = nil
        if Gold.pollShown and Gold.owner == Gold.pollShown and tip:GetOwner() == Gold.pollShown then
            tip:Hide()
            Gold.owner = nil
        end
        Gold.pollShown = nil
    end
end

-- The Combined Backpack's money frame and the separate backpack's, under whichever name or key
-- this client gives them; safe to call again (each bag show): new frames are hooked, old ones
-- are not hooked twice.
local function HookMoneyFrames()
    local tip = _G.GameTooltip
    if not Gold.tipHooked and type(tip) == "table" and type(tip.HookScript) == "function" then
        Gold.tipHooked = true
        pcall(tip.HookScript, tip, "OnHide", function() Gold.owner = nil end)
    end
    for _, e in ipairs(Gold.Find()) do
        if not moneyHooked[e.frame] then
            moneyHooked[e.frame] = true
            Gold.frames[#Gold.frames + 1] = e
        end
        pcall(Gold.Hook, e)
    end
    if not Gold.poller and type(CreateFrame) == "function" then
        local ok, f = pcall(CreateFrame, "Frame")
        if ok and type(f) == "table" then
            Gold.poller = f
            local acc = 0
            f:SetScript("OnUpdate", function(_, elapsed)
                acc = acc + (type(elapsed) == "number" and elapsed or 0)
                if acc < Gold.POLL then return end
                acc = 0
                local okP, err = pcall(Gold.Poll)
                if not okP then Gold.diag.err = tostring(err) end
            end)
        end
    end
end

local function CountMoneyHooks()
    local n = 0
    for _ in pairs(moneyHooked) do n = n + 1 end
    return n
end

-- What the gold feature sees, for /gbf gold and /gbf status: where the data is, who is in it per
-- realm, the money frames hooked, and the last hover.
function Gold.StatusLines()
    local out = {}
    local inv = db and db.inventory
    local n = 0
    local bucket = type(inv) == "table" and inv[playerRealm]
    if type(bucket) == "table" then
        for name, rec in pairs(bucket) do
            if type(name) == "string" and type(rec) == "table" then n = n + 1 end
        end
    end
    local other = 0
    if type(inv) == "table" then for k in pairs(inv) do if k ~= playerRealm then other = other + 1 end end end
    out[#out + 1] = string.format("gold data: GaarBagsForeverDB.inventory.%s%syou: %s%s%d characters, whole account%smerged in from older realm keys: %d records (%d old keys left)",
        playerRealm, DOT, tostring(playerName), DOT, n, DOT, Keys.moved or 0, other)
    out[#out + 1] = "old data: " .. (Keys.oldState or "not checked yet")
    local paths, mouse, targets = {}, 0, 0
    for _, e in ipairs(Gold.frames) do paths[#paths + 1] = e.path end
    for t in pairs(Gold.targets) do
        targets = targets + 1
        if type(t.IsMouseEnabled) == "function" then
            local ok, on = pcall(t.IsMouseEnabled, t)
            if ok and on == true then mouse = mouse + 1 end
        end
    end
    out[#out + 1] = string.format("gold hover: %d money frame%s (%s)%s%d hooked frame%s, %d take the mouse%spoll fallback %s",
        #paths, #paths == 1 and "" or "s", #paths > 0 and table.concat(paths, ", ") or "none found", DOT,
        targets, targets == 1 and "" or "s", mouse, DOT, Gold.poller and "on" or "off")
    if #paths == 0 then
        local combined = GetBagFrame()
        local kids = {}
        for _, kid in ipairs(Gold.Children(combined)) do
            kids[#kids + 1] = Gold.ChildPath(combined, "", kid)
            if #kids >= 15 then break end
        end
        out[#out + 1] = "bag window children: " .. (#kids > 0 and table.concat(kids, ", ") or "none (open the bags once)")
    end
    local d = Gold.diag
    if d.enters == 0 then
        out[#out + 1] = "last gold hover: none this session"
    else
        local result = type(d.result) == "number" and string.format("%d character%s shown", d.result, d.result == 1 and "" or "s")
            or tostring(d.result or "failed")
        out[#out + 1] = string.format("last gold hover: %d s ago via %s on %s, %s (%d this session)",
            math.max(0, time() - (d.at or time())), tostring(d.source), tostring(d.path), result, d.enters)
    end
    if d.err then out[#out + 1] = "last gold error: " .. d.err end
    return out
end

-- ---- commands and settings ------------------------------------------------

local function SetCounts(on)
    if not db then return end
    if on == nil then on = not CountsOn() end
    db.showCounts = on and true or false
    Print("item counts in tooltip: " .. OnOff(db.showCounts))
end

function ns.VendorOn()
    return db ~= nil and db.vendorPrice ~= false
end

function ns.SetVendor(on)
    if not db then return end
    if on == nil then on = not ns.VendorOn() end
    db.vendorPrice = on and true or false
    Print("vendor price on bag items: " .. OnOff(db.vendorPrice))
    if ns.Vendor then pcall(ns.Vendor.QueueRefresh) end
end

function ns.AuctionOn()
    return db ~= nil and db.auctionPrice ~= false
end

function ns.SetAuction(on)
    if not db then return end
    if on == nil then on = not ns.AuctionOn() end
    db.auctionPrice = on and true or false
    Print("auction price on bag items: " .. OnOff(db.auctionPrice)
        .. (ns.Auction and not ns.Auction.Available() and " (Auctionator not detected)" or ""))
    if ns.Auction then pcall(ns.Auction.QueueRefresh) end
end

-- Price label background and font sizes (since 1.20).
function ns.BackgroundOn()
    return db ~= nil and db.priceBackground ~= false
end

function ns.SetBackground(on)
    if not db then return end
    if on == nil then on = not ns.BackgroundOn() end
    db.priceBackground = on and true or false
    Print("price background on bag items: " .. OnOff(db.priceBackground))
    if ns.Vendor then pcall(ns.Vendor.QueueRefresh) end
end

function ns.CountRowOn()
    return db ~= nil and db.countRow == true
end

function ns.SetCountRow(on)
    if not db then return end
    if on == nil then on = not ns.CountRowOn() end
    db.countRow = on and true or false
    Print("count in the middle row of the price labels: " .. OnOff(db.countRow)
        .. (db.countRow and " (Blizzard's own count is hidden on those buttons)" or " (Blizzard's own count is shown)"))
    if ns.Vendor then pcall(ns.Vendor.QueueRefresh) end
end

function ns.StackPriceOn()
    return db == nil or db.stackPrice ~= false
end

function ns.SetStackPrice(on)
    if not db then return end
    if on == nil then on = not ns.StackPriceOn() end
    db.stackPrice = on and true or false
    Print("stack price on the labels: " .. OnOff(db.stackPrice)
        .. (db.stackPrice and " (the whole stack's value; hover only darkens)" or " (per item, the stack's value on hover)"))
    if ns.Vendor then pcall(ns.Vendor.ClearSizeCache); pcall(ns.Vendor.QueueRefresh) end
end

function ns.VendorTotalOn()
    return db == nil or db.vendorTotal ~= false
end

function ns.SetVendorTotal(on)
    if not db then return end
    if on == nil then on = not ns.VendorTotalOn() end
    db.vendorTotal = on and true or false
    Print("vendor total in the bag footer: " .. OnOff(db.vendorTotal)
        .. (db.vendorTotal and " (left of your money in the Combined Backpack)" or ""))
    if ns.VendorTotal then pcall(ns.VendorTotal.Refresh) end
end

function ns.AuctionTotalOn()
    return db == nil or db.auctionTotal ~= false
end

function ns.SetAuctionTotal(on)
    if not db then return end
    if on == nil then on = not ns.AuctionTotalOn() end
    db.auctionTotal = on and true or false
    Print("auction total in the bag footer: " .. OnOff(db.auctionTotal)
        .. (db.auctionTotal and " (needs Auctionator; after the vendor total in the Combined Backpack)" or ""))
    if ns.VendorTotal then pcall(ns.VendorTotal.Refresh) end
end

-- Quest-item rings and tooltip line (since 1.31, QuestItems.lua).
function ns.QuestItemsOn()
    return db == nil or db.questItems ~= false
end

function ns.SetQuestItems(on)
    if not db then return end
    if on == nil then on = not ns.QuestItemsOn() end
    db.questItems = on and true or false
    Print("quest items marked (red = destroy, green = bank): " .. OnOff(db.questItems)
        .. (db.questItems and ns.QuestItems and not ns.QuestItems.Lib() and " (QuestieDB not loaded: nothing is marked)" or ""))
    if ns.QuestItems then pcall(ns.QuestItems.Invalidate) end
end

-- Gear-set rings and tooltip line (since 1.32, GearSets.lua).
function ns.GearSetsOn()
    return db == nil or db.gearSets ~= false
end

function ns.SetGearSets(on)
    if not db then return end
    if on == nil then on = not ns.GearSetsOn() end
    db.gearSets = on and true or false
    Print("gear-set items marked (dark orange ring): " .. OnOff(db.gearSets))
    if ns.GearSets then pcall(ns.GearSets.Toggled) end
end

-- Auto-lock gear-set items (since 1.33.0): items in an Equipment Manager set count as locked
-- (virtual lock, never saved) while they belong to a set. Needs the gear-set feature to be on too.
function ns.GearLockOn()
    return db == nil or db.gearLock ~= false
end

function ns.SetGearLock(on)
    if not db then return end
    if on == nil then on = not ns.GearLockOn() end
    db.gearLock = on and true or false
    Print("auto-lock gear-set items: " .. OnOff(db.gearLock))
    if ns.GearSets then pcall(ns.GearSets.Toggled) end
end

function ns.HighestOnlyOn()
    return db == nil or db.highestOnly ~= false
end

function ns.SetHighestOnly(on)
    if not db then return end
    if on == nil then on = not ns.HighestOnlyOn() end
    db.highestOnly = on and true or false
    Print("only the highest price (vendor or auction): " .. OnOff(db.highestOnly)
        .. (db.highestOnly and " (the lower one is hidden)" or " (both are shown)"))
    if ns.Vendor then pcall(ns.Vendor.ClearSizeCache); pcall(ns.Vendor.QueueRefresh) end
end

function ns.Threshold()
    local n = db and tonumber(db.ahThreshold)
    if not n then return 20 end
    return math.max(0, math.min(100, math.floor(n + 0.5)))
end

function ns.SetThreshold(value)
    if not db then return end
    local n = tonumber(type(value) == "string" and value:match("^%s*(%d+)%s*$") or value)
    if not n or n < 0 or n > 100 then Print("threshold must be between 0 and 100."); return end
    db.ahThreshold = math.floor(n + 0.5)
    Print("auction must beat vendor by " .. db.ahThreshold .. "% to count as the better price")
    if ns.Vendor then pcall(ns.Vendor.ClearSizeCache); pcall(ns.Vendor.QueueRefresh) end
end

function ns.PriceSide()
    return (db and db.priceSide == "right") and "right" or "left"
end

function ns.SetPriceSide(side)
    if not db then return end
    if side == nil then side = ns.PriceSide() == "right" and "left" or "right" end
    db.priceSide = side == "right" and "right" or "left"
    Print("price labels on the " .. db.priceSide .. " side")
    if ns.Vendor then pcall(ns.Vendor.ClearSizeCache); pcall(ns.Vendor.QueueRefresh) end
end

function ns.FontSize()
    local V = ns.Vendor
    if not V then return 12 end
    return V.ClampSize(db and db.priceFontSize)
end

function ns.SetFontSize(value)
    local V = ns.Vendor
    if not db or not V then return end
    local n = tonumber(type(value) == "string" and value:match("^%s*(%d+)%s*$") or value)
    if not n or n < V.FONT_MIN or n > V.FONT_MAX then
        Print(string.format("font must be between %d and %d.", V.FONT_MIN, V.FONT_MAX))
        return
    end
    db.priceFontSize = math.floor(n + 0.5)
    Print("price font size: up to " .. db.priceFontSize .. " (smaller where the rows need it)")
    pcall(V.ClearSizeCache)
    pcall(V.QueueRefresh)
end

function ns.CoinTextOn()
    return db ~= nil and db.coinText ~= false
end

function ns.SetCoinText(on)
    if not db then return end
    if on == nil then on = not ns.CoinTextOn() end
    db.coinText = on and true or false
    Print("coins on the price labels: " .. (db.coinText and "letters (g/s/c)" or "icons"))
    if ns.Vendor then pcall(ns.Vendor.QueueRefresh) end
end

local function SetAutoSort(on)
    if not db then return end
    if on == nil then on = not db.autoSort end
    db.autoSort = on and true or false
    Print("auto clean-up when the bags open: " .. OnOff(db.autoSort))
end

-- The account's gold (all characters in one list), then where the data comes from and what the hover did last (since 1.13.2).
local function PrintGold()
    local rows, total = GoldRows()
    if #rows == 0 then
        Print("no gold recorded yet.")
    else
        Print("gold, all characters on this account:")
        for _, r in ipairs(rows) do
            Print("  " .. ClassColored(r.name, r.class) .. ": " .. CoinText(r.gold))
        end
        Print("  Total: " .. CoinText(total))
    end
    for _, line in ipairs(Gold.StatusLines()) do Print(line) end
end

local function ForgetCharacter(who)
    local realm = RealmData(false)
    who = who and who:gsub("^%s+", ""):gsub("%s+$", "") or ""
    if who == "" then
        Print("/gbf forget <name> - remove a character from this account's item counts and gold.")
        return
    end
    local key
    if realm then
        for name in pairs(realm) do
            if type(name) == "string" and name:lower() == who:lower() then key = name end
        end
    end
    if not key then
        Print("no character named " .. who .. " is recorded.")
    elseif key == playerName then
        Print("you are logged in as " .. key .. "; that character cannot be forgotten here.")
    else
        realm[key] = nil
        Print("removed " .. key .. ": its bags, bank, equipped, mail and gold.")
    end
end

local function Ago(t)
    if type(t) ~= "number" then return "never" end
    local s = math.max(0, time() - t)
    if s < 3600 then return string.format("%d min ago", math.floor(s / 60)) end
    if s < 86400 then return string.format("%d h ago", math.floor(s / 3600)) end
    return string.format("%d d ago", math.floor(s / 86400))
end

local function InventoryStatus()
    local rec = playerName and RealmData(false) and RealmData(false)[playerName]
    rec = type(rec) == "table" and rec or {}
    local chars, frames = #RealmCharacters(), CountMoneyHooks()
    return string.format("inventory: %d character%s%scounts %s%sbank scanned %s%smail scanned %s%sgold hover on %d money frame%s",
        chars, chars == 1 and "" or "s", DOT, OnOff(CountsOn()), DOT, Ago(rec.bankScanned), DOT,
        Ago(rec.mailScanned), DOT, frames, frames == 1 and "" or "s")
end

-- ---------------------------------------------------------------------------
-- Do-not-sell item lock (since 1.9)
--
-- Alt + left-click an item in any bag window BBF covers (the Combined Backpack, the separate
-- bags ContainerFrame1-13, which include the bank bags, and the bank's own slots: BankPanel on
-- Forever, BankFrameItemN on an older client) toggles a lock on that item ID, so every copy of
-- it is locked. Locks are kept per character in GaarBagsForeverCharDB.lockedItems[itemID]
-- (the value is the item link last seen, or true). A locked item shows a small padlock in the
-- bottom-left corner of its slot (the stack count sits bottom-right) and is kept from a merchant:
--
--   right-click  while a merchant is open, each locked slot gets an invisible guard button of
--                our own on top of Blizzard's item button. The guard takes the right-click, so
--                Blizzard's OnClick (C_Container.UseContainerItem, which sells at a merchant)
--                never runs for it, and prints "<link> is locked - Alt-click to unlock". Left
--                clicks and drags pass through to Blizzard's button (SetPassThroughButtons), so
--                the item can still be moved; mouse motion propagates too, so its tooltip still
--                shows. On a client that cannot pass the left button through, the guard takes
--                it as well: Alt-click still unlocks, a plain left-click just prints the message.
--   drag/drop    while a merchant is open and the cursor holds a locked item (polled every
--                0.05 s, plus CURSOR_CHANGED), a guard of our own covers MerchantFrame. Dropping
--                or clicking on it prints the same message and calls ClearCursor(), which puts
--                the item back in its slot. Blizzard's merchant code never sees the drop.
--   Sell Junk    the same kind of guard covers Blizzard's MerchantSellAllJunkButton while a
--                locked grey item sits in a bag that a junk sale would empty.
--   safety net   if a locked item is sold anyway (another addon, a path not covered here), and
--                within 3 s both its bag count drops and a new buyback entry of that item and
--                that stack size shows up, it is bought back once with BuybackItem.
--
-- Taint: no Blizzard function or script is replaced and no Blizzard button is clicked. The
-- guards are separate frames of our own that sit on top and take the mouse, so for a blocked
-- click Blizzard's handlers simply do not run; nothing of ours ever runs inside Blizzard's click
-- path. Alt-click is seen through HookScript (PreClick and OnClick), which only adds a handler
-- after Blizzard's. The padlock is a texture added to the item button; everything else lives in
-- weak tables of our own, so no field is written into a Blizzard frame. A guard is never shown
-- or hidden while it is protected in combat.
-- ---------------------------------------------------------------------------

local charDB                    -- GaarBagsForeverCharDB, bound at ADDON_LOADED
-- The entry points the slash command, the hooks and the event handler need; everything else of
-- the item lock is scoped to the function below, since the main chunk is close to Lua's limit
-- of 200 locals and a do-block would still count against it.
local Lock = {}

local function BuildItemLock()
    local merchantOpen = false
    local lockOverlay = setmetatable({}, { __mode = "k" })    -- item button -> padlock texture
    local lockGuard = setmetatable({}, { __mode = "k" })      -- item button -> our guard button
    local lockHooked = setmetatable({}, { __mode = "k" })     -- item buttons whose clicks we follow
    local lockFrameHooked = setmetatable({}, { __mode = "k" })
    local legacyBankButtons = setmetatable({}, { __mode = "k" })
    local lockRefreshPending = false
    local lockVisuals = false       -- a padlock or guard exists, so refreshes are needed even with no locks
    local padlockSource             -- which texture the padlock ended up with, for /gbf status
    local guardPassThrough          -- nil until a guard exists; then whether left clicks pass through
    local clickCursorBefore         -- what the cursor held right before an item button click
    local merchantGuard, junkGuard, cursorWatcher

    local PADLOCK_SCALE = 0.5       -- padlock width and height = half the slot button (a quarter of its area)
    local PADLOCK_FALLBACK = 37     -- slot size when the client gives none
    local PADLOCK_ATLASES = { "Padlock", "AdventureMapIcon-Lock" }
    local PADLOCK_FILES = { "Interface\\PetBattles\\PetBattle-LockIcon", "Interface\\Buttons\\LockButton-Locked-Up" }
    local CURSOR_POLL = 0.05        -- seconds between cursor checks while a merchant is open
    local SOLD_CHECK_DELAY = 0.4    -- bag and buyback events are coalesced over this long
    local SOLD_WINDOW = 3           -- seconds a bag drop and a new buyback entry may lie apart

    local function LockedItems()
        return charDB and charDB.lockedItems
    end

    -- Manual lock only (the saved DB).
    local function IsManualLocked(id)
        local items = LockedItems()
        return items ~= nil and id ~= nil and items[id] ~= nil
    end

    -- The gear-set names that virtually lock this item, or nil. Never written to the DB.
    local function GearLockNames(id)
        local g = ns.GearSets
        if not g or type(g.LockNames) ~= "function" then return nil end
        local ok, names = pcall(g.LockNames, id)
        if ok and type(names) == "table" and #names > 0 then return names end
        return nil
    end

    -- THE lock predicate: manual lock OR gear-set member. Every block (sale, mail, destroy,
    -- auction, trade, padlock) goes through this.
    local function IsItemLocked(id)
        return IsManualLocked(id) or GearLockNames(id) ~= nil
    end

    local function LockCount()
        local n = 0
        for _ in pairs(LockedItems() or {}) do n = n + 1 end
        return n
    end

    local function AltClickOnly()
        local alt = type(_G.IsAltKeyDown) == "function" and _G.IsAltKeyDown()
        local shift = type(_G.IsShiftKeyDown) == "function" and _G.IsShiftKeyDown()
        local ctrl = type(_G.IsControlKeyDown) == "function" and _G.IsControlKeyDown()
        return alt and not shift and not ctrl
    end

    -- The item link to show for an item id: the one given, the one saved with the lock, the
    -- client's, or a plain stand-in when the item is not cached yet.
    local function ItemLabel(id, link)
        if link then return link end
        local stored = LockedItems() and LockedItems()[id]
        if type(stored) == "string" then return stored end
        local ci = _G.C_Item
        local getInfo = (type(ci) == "table" and type(ci.GetItemInfo) == "function" and ci.GetItemInfo)
            or (type(_G.GetItemInfo) == "function" and _G.GetItemInfo)
        if getInfo then
            local ok, _, l = pcall(getInfo, id)
            l = ok and PlainString(l) or nil
            if l then return l end
        end
        return "item " .. tostring(id)
    end

    -- One slot: itemID, link, quality and whether it has no sell value; nil for an empty slot.
    local function SlotDetails(bag, slot)
        if bag == nil or slot == nil then return nil end
        local c = ContainerAPI()
        if c and type(c.GetContainerItemInfo) == "function" then
            local ok, info = pcall(c.GetContainerItemInfo, bag, slot)
            if not ok or type(info) ~= "table" then return nil end
            local link = PlainString(info.hyperlink)
            local id = PlainNumber(info.itemID) or (link and tonumber(link:match("item:(%d+)")))
            if not id then return nil end
            return id, link, PlainNumber(info.quality), Plain(info.hasNoValue) == true
        elseif type(_G.GetContainerItemInfo) == "function" then
            local ok, tex, _, _, quality, _, _, link, _, noValue, id = pcall(_G.GetContainerItemInfo, bag, slot)
            if not ok or not Plain(tex) then return nil end
            link = PlainString(link)
            id = PlainNumber(id) or (link and tonumber(link:match("item:(%d+)")))
            if not id then return nil end
            return id, link, PlainNumber(quality), Plain(noValue) == true
        end
        return nil
    end

    -- Bag and slot of an item button: a bank tab button of Forever's BankPanel, a classic bank slot,
    -- or an ordinary container button.
    local function LockButtonSlot(button)
        if type(button.GetBankTabID) == "function" and type(button.GetContainerSlotID) == "function" then
            local okBag, bag = pcall(button.GetBankTabID, button)
            local okSlot, slot = pcall(button.GetContainerSlotID, button)
            return okBag and PlainNumber(bag) or nil, okSlot and PlainNumber(slot) or nil
        end
        if legacyBankButtons[button] then
            return PlainNumber(_G.BANK_CONTAINER) or -1, PlainNumber(button:GetID())
        end
        local bag, slot = ButtonBagAndSlot(button)
        return PlainNumber(bag), PlainNumber(slot)
    end

    local function LockedMessage(label, id)
        local names = GearLockNames(id)
        if names and not IsManualLocked(id) then
            Print(label .. " is locked: in gear set " .. table.concat(names, ", "))
        else
            Print(label .. " is locked - Alt-click to unlock")
        end
    end

    -- ---- the snapshot the safety net compares against -------------------------

    local lockSnapshot              -- itemID -> count of locked items in the carried bags
    local buybackSnapshot           -- the buyback list as last seen
    local pendingDrops = {}         -- itemID -> { n, t }: locked items that left the bags
    local pendingSales = {}         -- new buyback entries of locked items, { id, link, qty, t }
    local soldCheckToken = 0

    local function LockedCarriedCounts()
        local counts = {}
        for _, bag in ipairs(CarriedContainers()) do
            for slot = 1, ContainerSize(bag) do
                local id, n = SlotItem(bag, slot)
                if id and IsItemLocked(id) then counts[id] = (counts[id] or 0) + n end
            end
        end
        return counts
    end

    local function BuybackList()
        local list = {}
        if type(_G.GetNumBuybackItems) ~= "function" or type(_G.GetBuybackItemLink) ~= "function" then return list end
        local ok, n = pcall(_G.GetNumBuybackItems)
        n = ok and PlainNumber(n) or 0
        for i = 1, n do
            local okLink, link = pcall(_G.GetBuybackItemLink, i)
            link = okLink and PlainString(link) or nil
            local qty = 1
            if type(_G.GetBuybackItemInfo) == "function" then
                local okInfo, _, _, _, q = pcall(_G.GetBuybackItemInfo, i)
                qty = okInfo and PlainNumber(q) or 1
            end
            list[i] = { link = link, id = link and tonumber(link:match("item:(%d+)")), qty = qty }
        end
        return list
    end

    local function BuybackKey(e) return (e.link or "?") .. "#" .. tostring(e.qty) end

    -- The entries of after that were not in before. A sale appends at the end, and a full list
    -- drops its oldest entry first, so before shifted left by some s must match the start of after.
    -- A shorter list means something was bought back, never sold: no new entries.
    local function NewBuybackEntries(before, after)
        local nb, na = #before, #after
        if na < nb then return {} end
        for s = 0, nb do
            local keep = nb - s
            if keep <= na then
                local match = true
                for j = 1, keep do
                    if BuybackKey(after[j]) ~= BuybackKey(before[j + s]) then
                        match = false
                        break
                    end
                end
                if match then
                    local out = {}
                    for j = keep + 1, na do out[#out + 1] = after[j] end
                    return out
                end
            end
        end
        return {}
    end

    local function TakeLockSnapshot()
        lockSnapshot = LockedCarriedCounts()
        buybackSnapshot = BuybackList()
        pendingDrops, pendingSales = {}, {}
    end

    local function Now()
        return type(_G.GetTime) == "function" and _G.GetTime() or time()
    end

    -- The safety net. Runs only while a merchant is open, after bag or buyback changes have settled.
    -- An item is bought back only when both halves are seen within SOLD_WINDOW: its count in the
    -- bags dropped, and a new buyback entry of the same item with no more than the dropped amount
    -- appeared. Each sale is bought back at most once: both halves are used up by the attempt.
    local function CheckSoldLocked()
        if not merchantOpen or not lockSnapshot or not buybackSnapshot then return end
        local now, t = LockedCarriedCounts(), Now()
        for id, before in pairs(lockSnapshot) do
            local diff = before - (now[id] or 0)
            if diff > 0 then
                local d = pendingDrops[id]
                pendingDrops[id] = { n = (d and d.n or 0) + diff, t = t }
            end
        end
        lockSnapshot = now
        local list = BuybackList()
        for _, e in ipairs(NewBuybackEntries(buybackSnapshot, list)) do
            if e.id and IsItemLocked(e.id) then
                pendingSales[#pendingSales + 1] = { id = e.id, link = e.link, qty = e.qty, t = t }
            end
        end
        buybackSnapshot = list
        for id, d in pairs(pendingDrops) do
            if t - d.t > SOLD_WINDOW then pendingDrops[id] = nil end
        end
        for i = #pendingSales, 1, -1 do
            if t - pendingSales[i].t > SOLD_WINDOW then table.remove(pendingSales, i) end
        end

        for i = #pendingSales, 1, -1 do
            local sale = pendingSales[i]
            local drop = pendingDrops[sale.id]
            if drop and sale.qty <= drop.n then
                table.remove(pendingSales, i)
                drop.n = drop.n - sale.qty
                if drop.n <= 0 then pendingDrops[sale.id] = nil end
                -- Its place in the list now: the newest entry with the same link and stack size.
                local index
                for j = #list, 1, -1 do
                    if list[j].link == sale.link and list[j].qty == sale.qty then
                        index = j
                        break
                    end
                end
                local label = ItemLabel(sale.id, sale.link)
                local ok = index and type(_G.BuybackItem) == "function" and pcall(_G.BuybackItem, index)
                if ok then
                    table.remove(list, index)
                    Print(label .. " is locked but was sold; bought it back.")
                else
                    Print(label .. " is locked but was sold; buy it back on the merchant's Buyback tab.")
                end
            end
        end
        buybackSnapshot = list
    end

    local function QueueSoldCheck()
        if not merchantOpen then return end
        local after = TimerAfter()
        if not after then
            pcall(CheckSoldLocked)
            return
        end
        soldCheckToken = soldCheckToken + 1
        local token = soldCheckToken
        after(SOLD_CHECK_DELAY, function()
            if token == soldCheckToken then pcall(CheckSoldLocked) end
        end)
    end

    -- ---- padlock and guards on the item buttons --------------------------------

    -- The first padlock art this client has: an atlas when it exists, else a file. The choice made
    -- for the first texture is reused for every later one.
    local function ApplyPadlockArt(tex)
        if padlockSource and padlockSource.atlas then
            tex:SetAtlas(padlockSource.atlas)
            return
        elseif padlockSource and padlockSource.file then
            tex:SetTexture(padlockSource.file)
            return
        end
        if type(tex.SetAtlas) == "function" then
            for _, atlas in ipairs(PADLOCK_ATLASES) do
                if HasAtlas(atlas) then
                    local ok, result = pcall(tex.SetAtlas, tex, atlas)
                    if ok and result ~= false then
                        padlockSource = { atlas = atlas }
                        return
                    end
                end
            end
        end
        for _, file in ipairs(PADLOCK_FILES) do
            local ok, result = pcall(tex.SetTexture, tex, file)
            if ok and result ~= false then
                padlockSource = { file = file }
                return
            end
        end
    end

    -- Sizes the padlock from the slot button, so it follows the slot when the bags are resized.
    local function SizePadlock(tex, button)
        local w = type(button.GetWidth) == "function" and PlainNumber(button:GetWidth()) or nil
        local h = type(button.GetHeight) == "function" and PlainNumber(button:GetHeight()) or nil
        tex:SetSize((w or PADLOCK_FALLBACK) * PADLOCK_SCALE, (h or PADLOCK_FALLBACK) * PADLOCK_SCALE)
    end

    local function CreatePadlock(button)
        -- OVERLAY 6: above the icon, below the stack count, which is raised to OVERLAY 7 so the
        -- bigger padlock never covers it.
        local tex = button:CreateTexture(nil, "OVERLAY", nil, 6)
        SizePadlock(tex, button)
        tex:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 1, 1)
        ApplyPadlockArt(tex)
        local count = button.Count
        if type(count) == "table" and type(count.SetDrawLayer) == "function" then
            pcall(count.SetDrawLayer, count, "OVERLAY", 7)
        end
        tex:Hide()
        lockOverlay[button] = tex
        lockVisuals = true
        return tex
    end

    local QueueLockRefresh

    -- Locks or unlocks the item in one slot.
    local function ToggleLockAt(bag, slot)
        local items = LockedItems()
        if not items then return end
        local id, link = SlotDetails(bag, slot)
        if not id then return end
        local label = ItemLabel(id, link)
        local gear = GearLockNames(id)
        if gear and items[id] == nil then
            -- In a gear set: the protection cannot be removed by hand; it ends when the item leaves all sets.
            Print(label .. " is locked: in gear set " .. table.concat(gear, ", "))
            return
        end
        if items[id] ~= nil then
            items[id] = nil
            Print(label .. (gear and " manual lock removed, still locked: in gear set " .. table.concat(gear, ", ") or " unlocked"))
        else
            items[id] = link or true
            Print(label .. " locked")
        end
        if merchantOpen then lockSnapshot = LockedCarriedCounts() end
        QueueLockRefresh()
    end

    local function OnGuardClick(guard, mouse)
        local button = guard:GetParent()
        local bag, slot = LockButtonSlot(button)
        if mouse == "LeftButton" and AltClickOnly() then
            ToggleLockAt(bag, slot)
            return
        end
        local id, link = SlotDetails(bag, slot)
        if id then LockedMessage(ItemLabel(id, link), id) end
    end

    -- Only used where mouse motion cannot reach the item button underneath.
    local function OnGuardEnter(guard)
        local tip = _G.GameTooltip
        if not tip or type(tip.SetBagItem) ~= "function" then return end
        local bag, slot = LockButtonSlot(guard:GetParent())
        if not bag or not slot then return end
        tip:SetOwner(guard, "ANCHOR_RIGHT")
        pcall(tip.SetBagItem, tip, bag, slot)
        tip:Show()
    end

    local function CreateGuard(button)
        local guard = CreateFrame("Button", nil, button)
        guard:SetAllPoints(button)
        guard:SetFrameLevel((button:GetFrameLevel() or 0) + 5)
        guard:EnableMouse(true)
        guard:RegisterForClicks("AnyUp")
        local passes = false
        if type(guard.SetPassThroughButtons) == "function" then
            passes = pcall(guard.SetPassThroughButtons, guard, "LeftButton") and true or false
        end
        guardPassThrough = passes
        local propagates = false
        if type(guard.SetPropagateMouseMotion) == "function" then
            propagates = pcall(guard.SetPropagateMouseMotion, guard, true) and true or false
        end
        if not propagates then
            guard:SetScript("OnEnter", function(self) pcall(OnGuardEnter, self) end)
            guard:SetScript("OnLeave", function(self)
                local tip = _G.GameTooltip
                if tip and tip.GetOwner and tip:GetOwner() == self then tip:Hide() end
            end)
        end
        guard:SetScript("OnClick", function(self, mouse) pcall(OnGuardClick, self, mouse) end)
        guard:Hide()
        lockGuard[button] = guard
        lockVisuals = true
        return guard
    end

    local function CursorHoldsItem()
        if type(_G.GetCursorInfo) ~= "function" then return false end
        return _G.GetCursorInfo() == "item"
    end

    local function OnItemPreClick()
        clickCursorBefore = CursorHoldsItem()
    end

    -- Runs after Blizzard's own OnClick. Alt + left-click toggles the lock; if that click put the
    -- item on the cursor (Blizzard does not by default, but a client could), it goes straight back.
    local function OnItemClick(button, mouse)
        if mouse ~= "LeftButton" or not AltClickOnly() then return end
        if clickCursorBefore == false and CursorHoldsItem() and type(_G.ClearCursor) == "function" then
            _G.ClearCursor()
        end
        clickCursorBefore = nil
        ToggleLockAt(LockButtonSlot(button))
    end

    local function HookLockButton(button)
        if lockHooked[button] or type(button.HookScript) ~= "function" then return end
        lockHooked[button] = true
        if type(button.HasScript) ~= "function" or button:HasScript("PreClick") then
            pcall(button.HookScript, button, "PreClick", function() pcall(OnItemPreClick) end)
        end
        pcall(button.HookScript, button, "OnClick", function(self, mouse) pcall(OnItemClick, self, mouse) end)
    end

    local function UpdateLockButton(button)
        HookLockButton(button)
        local bag, slot
        if IsOnScreen(button) then bag, slot = LockButtonSlot(button) end
        local id, link = SlotDetails(bag, slot)
        local locked = IsItemLocked(id)
        -- Keep the saved link current, so /gbf locked can show it while the item is not cached.
        if locked and link and LockedItems() and LockedItems()[id] == true then LockedItems()[id] = link end
        local tex = lockOverlay[button]
        if locked and not tex then tex = CreatePadlock(button) end
        if tex then SizePadlock(tex, button); tex:SetShown(locked) end
        local wantGuard = locked and merchantOpen
        local guard = lockGuard[button]
        if wantGuard and not guard and not InCombat() then guard = CreateGuard(button) end
        if guard and guard:IsShown() ~= wantGuard and not Blocked(guard) then guard:SetShown(wantGuard) end
    end

    -- Every frame that holds item buttons: the Combined Backpack, the separate bags (bank bags
    -- included) and Forever's BankPanel.
    local function LockItemFrames()
        local list = {}
        local function add(f)
            if type(f) == "table" and type(f.GetChildren) == "function" then list[#list + 1] = f end
        end
        add(GetBagFrame())
        local n = math.max(PlainNumber(_G.NUM_CONTAINER_FRAMES) or 0, 13)
        for i = 1, n do add(_G["ContainerFrame" .. i]) end
        add(_G.BankPanel)
        return list
    end

    local function LockButtons()
        local out, seen = {}, {}
        local function add(b)
            if type(b) == "table" and not seen[b] and type(b.GetID) == "function" and type(b.CreateTexture) == "function" then
                seen[b] = true
                out[#out + 1] = b
            end
        end
        for _, frame in ipairs(LockItemFrames()) do
            if type(frame.EnumerateValidItems) == "function" then
                -- A frame's Items list gives (index, button); a pool gives (button, true).
                pcall(function()
                    for a, b in frame:EnumerateValidItems() do add(type(a) == "table" and a or b) end
                end)
            end
            for _, b in ipairs(ItemButtons(frame)) do add(b) end
        end
        -- The classic bank window's own slots.
        local slots = PlainNumber(_G.NUM_BANKGENERIC_SLOTS) or 28
        for i = 1, slots do
            local b = _G["BankFrameItem" .. i]
            if type(b) ~= "table" then break end
            legacyBankButtons[b] = true
            add(b)
        end
        return out
    end

    -- A locked grey item that Blizzard's Sell Junk would sell: its link, or nil.
    local function LockedJunkLabel()
        if LockCount() == 0 then return nil end
        local c = ContainerAPI()
        local flags = type(_G.Enum) == "table" and _G.Enum.BagSlotFlags
        local exclude = type(flags) == "table" and flags.ExcludeJunkSell or nil
        for _, bag in ipairs(CarriedContainers()) do
            local skip = false
            if exclude ~= nil and c and type(c.GetBagSlotFlag) == "function" then
                local ok, v = pcall(c.GetBagSlotFlag, bag, exclude)
                skip = ok and Plain(v) == true
            end
            if not skip then
                for slot = 1, ContainerSize(bag) do
                    local id, link, quality, noValue = SlotDetails(bag, slot)
                    if id and quality == 0 and not noValue and IsItemLocked(id) then return ItemLabel(id, link) end
                end
            end
        end
        return nil
    end

    local function UpdateJunkGuard()
        local button = _G.MerchantSellAllJunkButton
        if type(button) ~= "table" or type(button.GetFrameLevel) ~= "function" then return end
        local label = merchantOpen and LockedJunkLabel() or nil
        if label and not junkGuard then
            junkGuard = CreateFrame("Button", nil, button)
            junkGuard:SetAllPoints(button)
            junkGuard:SetFrameLevel((button:GetFrameLevel() or 0) + 5)
            junkGuard:EnableMouse(true)
            junkGuard:RegisterForClicks("AnyUp")
            junkGuard:SetScript("OnClick", function(self)
                Print("Sell Junk blocked: " .. (self.label or "a locked item") .. " is locked junk. Alt-click it in your bags to unlock it, or move it to a bag set not to sell junk.")
            end)
            junkGuard:SetScript("OnEnter", function(self)
                local tip = _G.GameTooltip
                if not tip then return end
                tip:SetOwner(self, "ANCHOR_RIGHT")
                tip:SetText("Sell Junk blocked by GaarBagsForever")
                tip:AddLine((self.label or "A locked item") .. " is locked and would be sold.", 1, 1, 1, true)
                tip:Show()
            end)
            junkGuard:SetScript("OnLeave", function(self)
                local tip = _G.GameTooltip
                if tip and tip.GetOwner and tip:GetOwner() == self then tip:Hide() end
            end)
            lockVisuals = true
        end
        if junkGuard then
            junkGuard.label = label
            if junkGuard:IsShown() ~= (label ~= nil) and not Blocked(junkGuard) then junkGuard:SetShown(label ~= nil) end
        end
    end

    local function RefreshLocks()
        lockRefreshPending = false
        if not charDB then return end
        -- Nothing locked and nothing drawn yet: only make sure every button follows Alt-click.
        local idle = LockCount() == 0 and not lockVisuals
        local vendor, quest, gear = ns.Vendor, ns.QuestItems, ns.GearSets
        for _, button in ipairs(LockButtons()) do
            pcall(idle and HookLockButton or UpdateLockButton, button)
            if vendor or quest or gear then
                local bag, slot
                if IsOnScreen(button) then bag, slot = LockButtonSlot(button) end
                if vendor then
                    pcall(vendor.Update, button, bag, slot)
                    if ns.Auction then pcall(ns.Auction.Update, button, bag, slot) end
                end
                -- Quest-item rings (since 1.31): red = destroy, green = bank (blue up to 1.31.0).
                if quest then pcall(quest.Update, button, bag, slot) end
                -- Gear-set rings (since 1.32): dark orange; the quest ring wins.
                if gear then pcall(gear.Update, button, bag, slot) end
            end
        end
        if not idle then pcall(UpdateJunkGuard) end
        -- The mail section (since 1.11) follows every refresh: a bag opening, items moving, a lock
        -- toggled while an item sits in an outgoing attachment.
        if Lock.OnRefresh then pcall(Lock.OnRefresh) end
        -- The footer totals skip locked items (1.34.0), so every lock change (padlock toggle,
        -- gear-set membership, gear-lock option) must redraw them too (throttled in VendorTotal).
        if ns.VendorTotal then pcall(ns.VendorTotal.Queue) end
    end

    QueueLockRefresh = function()
        if lockRefreshPending then return end
        lockRefreshPending = true
        local after = TimerAfter()
        if not after then
            pcall(RefreshLocks)
            lockRefreshPending = false
            return
        end
        after(0, function()
            local ok = pcall(RefreshLocks)
            if not ok then lockRefreshPending = false end
        end)
    end

    -- ---- the block message (since 1.12) ---------------------------------------------

    -- One popup for every blocked action (mail, destroy, auction, trade): an entry of our own in
    -- StaticPopupDialogs with an OK button only. Never shown in combat; the chat line always is.
    local POPUP_KEY = "GAARBAGSFOREVER_LOCKED"
    local BLOCK_DEDUPE = 1.5        -- seconds one attempt may take to arrive by more than one path
    local lastBlocked = {}          -- dedupe key -> Now() of its last message

    local function ShowLockedPopup(text)
        local dialogs = _G.StaticPopupDialogs
        if type(dialogs) ~= "table" or type(_G.StaticPopup_Show) ~= "function" then return end
        if not dialogs[POPUP_KEY] then
            dialogs[POPUP_KEY] = {
                text = "%s",
                button1 = _G.OKAY or "OK",
                timeout = 0,
                whileDead = true,
                hideOnEscape = true,
                preferredIndex = 3,
            }
        end
        pcall(_G.StaticPopup_Show, POPUP_KEY, text)
    end

    -- Says that labels (an item link or label, or a list of them) cannot be <action> ("mailed",
    -- "destroyed", "auctioned", "traded"): one chat line, and the popup out of combat. key names
    -- the attempt; the same key again within BLOCK_DEDUPE seconds says nothing, so an attempt seen
    -- by an event and a hook gives one message. Returns true when it said something.
    local function BlockLocked(labels, action, key)
        if type(labels) ~= "table" then labels = { labels } end
        if #labels == 0 then return false end
        local items = table.concat(labels, ", ")
        key = key or (action .. ":" .. items)
        local now = Now()
        local last = lastBlocked[key]
        if last and now - last < BLOCK_DEDUPE then return false end
        lastBlocked[key] = now
        local verb = #labels == 1 and " is" or " are"
        Print(items .. verb .. " locked - it cannot be " .. action .. ". Alt-click to unlock.")
        if not InCombat() then
            ShowLockedPopup(items .. verb .. " locked (do-not-sell) and cannot be " .. action
                .. ".\n\nAlt-click it in your bags to unlock.")
        end
        return true
    end

    -- ---- the merchant drop guard -----------------------------------------------

    -- The locked item on the cursor: its id and link, or nil.
    local function CursorLockedItem()
        if type(_G.GetCursorInfo) ~= "function" then return nil end
        local ok, kind, id, link = pcall(_G.GetCursorInfo)
        if not ok or Plain(kind) ~= "item" then return nil end
        id = PlainNumber(id)
        if id and IsItemLocked(id) then return id, PlainString(link) end
        return nil
    end

    local function BlockCursorDrop()
        local id, link = CursorLockedItem()
        if not id then return end
        LockedMessage(ItemLabel(id, link), id)
        if type(_G.ClearCursor) == "function" then _G.ClearCursor() end
    end

    local function UpdateMerchantGuard()
        local merchant = _G.MerchantFrame
        if type(merchant) ~= "table" or type(merchant.GetFrameLevel) ~= "function" then return end
        local want = merchantOpen and CursorLockedItem() ~= nil
        if want and not merchantGuard then
            merchantGuard = CreateFrame("Button", nil, merchant)
            merchantGuard:SetAllPoints(merchant)
            merchantGuard:SetFrameStrata("DIALOG")
            merchantGuard:EnableMouse(true)
            merchantGuard:RegisterForClicks("AnyUp", "AnyDown")
            merchantGuard:SetScript("OnClick", function() pcall(BlockCursorDrop) end)
            merchantGuard:SetScript("OnReceiveDrag", function() pcall(BlockCursorDrop) end)
            merchantGuard:Hide()
        end
        if merchantGuard and merchantGuard:IsShown() ~= want and not Blocked(merchantGuard) then
            merchantGuard:SetShown(want)
        end
    end

    local function SetMerchantOpen(open)
        merchantOpen = open and true or false
        if merchantOpen then
            TakeLockSnapshot()
            if not cursorWatcher then
                cursorWatcher = CreateFrame("Frame")
                local elapsedSince = 0
                cursorWatcher:SetScript("OnUpdate", function(_, elapsed)
                    elapsedSince = elapsedSince + (elapsed or 0)
                    if elapsedSince < CURSOR_POLL then return end
                    elapsedSince = 0
                    pcall(UpdateMerchantGuard)
                end)
            end
            cursorWatcher:Show()
        else
            lockSnapshot, buybackSnapshot = nil, nil
            pendingDrops, pendingSales = {}, {}
            if cursorWatcher then cursorWatcher:Hide() end
        end
        pcall(UpdateMerchantGuard)
        QueueLockRefresh()
    end

    -- Follows every bag frame's OnShow and item updates, once per frame.
    local function HookLockFrames()
        for _, frame in ipairs(LockItemFrames()) do
            if not lockFrameHooked[frame] then
                lockFrameHooked[frame] = true
                if type(frame.HookScript) == "function" then
                    pcall(frame.HookScript, frame, "OnShow", function() QueueLockRefresh() end)
                end
                for _, method in ipairs({ "UpdateItems", "GenerateItemSlotsForSelectedTab", "RefreshAllItemsForSelectedTab" }) do
                    if type(frame[method]) == "function" then
                        pcall(hooksecurefunc, frame, method, function() QueueLockRefresh() end)
                    end
                end
            end
        end
    end

    -- ---- commands -----------------------------------------------------------------

    local function PrintLockedItems()
        local items = LockedItems()
        local ids = {}
        for id in pairs(items or {}) do ids[#ids + 1] = id end
        if #ids == 0 then
            Print("no items are locked. Alt-click an item in your bags to lock it.")
            return
        end
        table.sort(ids)
        Print(#ids .. " locked item" .. (#ids == 1 and "" or "s") .. " (never sold, mailed, auctioned, traded or destroyed; Alt-click to unlock):")
        for _, id in ipairs(ids) do Print("  " .. ItemLabel(id)) end
    end

    local function UnlockAll(confirmed)
        local n = LockCount()
        if n == 0 then
            Print("no items are locked.")
            return
        end
        if not confirmed then
            Print("this unlocks all " .. n .. " locked item" .. (n == 1 and "" or "s") .. ". Type /gbf unlockall yes to confirm.")
            return
        end
        charDB.lockedItems = {}
        if merchantOpen then lockSnapshot = LockedCarriedCounts() end
        Print("unlocked all " .. n .. " item" .. (n == 1 and "" or "s") .. ".")
        QueueLockRefresh()
    end

    function Lock.Status()
        local art = padlockSource and (padlockSource.atlas and ("atlas " .. padlockSource.atlas) or padlockSource.file)
            or "not drawn yet"
        local pass = guardPassThrough == nil and "not used yet" or (guardPassThrough and "yes" or "no")
        return string.format("item locks: %d locked item%s%spadlock %s%sleft clicks pass the merchant guard: %s%sbuyback: %s",
            LockCount(), LockCount() == 1 and "" or "s", DOT, art, DOT, pass, DOT,
            type(_G.BuybackItem) == "function" and "yes" or "MISSING")
    end

    Lock.Count = LockCount
    Lock.IsLocked = IsItemLocked
    Lock.IsManualLocked = IsManualLocked
    Lock.ToggleAt = ToggleLockAt
    Lock.GearLockNames = GearLockNames
    Lock.PrintLocked = PrintLockedItems
    Lock.UnlockAll = UnlockAll
    Lock.HookFrames = HookLockFrames
    Lock.Refresh = QueueLockRefresh
    if ns.Vendor then ns.Vendor.QueueRefresh = QueueLockRefresh end
    if ns.Auction then ns.Auction.QueueRefresh = QueueLockRefresh end
    if ns.QuestItems then ns.QuestItems.QueueRefresh = QueueLockRefresh end
    if ns.GearSets then ns.GearSets.QueueRefresh = QueueLockRefresh end
    Lock.SetMerchantOpen = SetMerchantOpen
    Lock.QueueSoldCheck = QueueSoldCheck
    Lock.UpdateMerchantGuard = UpdateMerchantGuard
    Lock.MerchantOpen = function() return merchantOpen end
    -- For the mail section (since 1.11).
    Lock.ItemLabel = ItemLabel
    Lock.Buttons = LockButtons
    Lock.ButtonSlot = LockButtonSlot
    -- For the mail section and the destroy / auction / trade blocks (since 1.12).
    Lock.Block = BlockLocked
    Lock.CursorLocked = CursorLockedItem
    Lock.PopupKey = POPUP_KEY
end
BuildItemLock()

-- ---------------------------------------------------------------------------
-- Locked items and the mailbox (since 1.11)
--
-- Two things, both only while the mailbox is open (MAIL_SHOW until MAIL_CLOSED):
--
--   no mailing   a locked item (see the item lock above) cannot stay in a Send Mail attachment
--                slot, however it got there: drag-and-drop, a right-click in the bags with the
--                Send tab open, another addon. MAIL_SEND_INFO_UPDATE, Blizzard's
--                SendMailFrame_Update (followed with hooksecurefunc) and every item lock refresh
--                schedule a scan one frame later, so nothing of ours runs inside Blizzard's
--                update. The scan reads GetSendMailItem / GetSendMailItemLink for every slot up
--                to ATTACHMENTS_MAX_SEND (12 when the constant is missing), and each attachment
--                whose item ID is locked is taken off with ClickSendMailItemButton(index, true),
--                which sends it back to its bag slot. Chat prints "<link> is locked - it cannot
--                be mailed. Alt-click to unlock." and a StaticPopup with an OK button
--                (StaticPopupDialogs.GAARBAGSFOREVER_LOCKED since 1.12, shared with the destroy,
--                auction and trade blocks; GAARBAGSFOREVER_MAIL_LOCKED before) says the same; the popup is
--                skipped in combat, the chat line is not. Always on, like the merchant block.
--   mail glow    every bag slot whose item sits in an outgoing attachment gets a pulsing cyan
--                ring: GaarBarsForever's low-rank ring (UI-ActionButton-Border, ADD blend, 1.8x
--                the button, alpha pulse) in cyan, so the two never look alike. /gbf mailglow,
--                on by default, saved in GaarBagsForeverDB.mailGlow.
--
-- Which bag slot an attachment came from: the client does not say, so it is worked out from what
-- the bags show. An attached item stays in its bag slot, locked (greyed), until the mail goes or
-- the attachment is taken off. So the candidates are the locked slots of the carried bags, and
-- each attachment claims one with the same item ID: first one with the same stack size, then any.
-- The cursor's own stack is also locked; when C_Cursor.GetCursorItem names its bag and slot,
-- that slot is left out, and when only the item ID is known, one slot of that item is held back
-- in the second pass. Two equal stacks of one item with only one attached still give one ring,
-- though it can sit on the twin. This is recomputed from scratch on every refresh, so it never
-- goes stale; hooks on the pickup functions were the alternative and would miss whatever does
-- not go through them.
--
-- Uncertain on this client, and handled either way:
--   * ClickSendMailItemButton(index, true): the second argument (clearItem) returns the item to
--     the bags on retail. Should it leave the item attached, the slot is clicked once more without
--     it (that picks the item up) and ClearCursor() puts it back in its bag slot. Whatever way it
--     goes, an item of ours left on the cursor is cleared. A locked attachment still there after
--     3 scans in a row gets one chat line asking to take it off by hand, and no more tries.
--   * GetSendMailItem returns name, itemID, texture, count on retail; the item ID is taken from
--     the link first, so an older return order only loses the stack size (then 1).
--   * There is no hook that could stop SendMail itself (a post-hook runs after the send), so none
--     is added: the scan runs one frame after an attachment lands, before Send can be clicked.
--
-- Taint: no Blizzard function or script is replaced. SendMailFrame_Update is followed with
-- hooksecurefunc, the events come to our own frame, ClickSendMailItemButton and ClearCursor are
-- plain (unprotected) API calls from our own code, and the popup is an entry of our own in
-- StaticPopupDialogs (preferredIndex 3, never shown in combat). The rings are frames of our own,
-- children of the item buttons, created and shown out of combat only; in combat a ring can only
-- be dimmed (animation stopped, alpha 0), and that is all that happens to it there.
-- ---------------------------------------------------------------------------

local Mail = {}

-- Pure parts, kept on Mail so tools/test can run them without the client.

-- The indexes (1..max, ascending) of the attachments whose item ID isLocked(id) says is locked.
-- attachments: index -> { id = itemID, count = n }, with holes for empty slots.
function Mail.LockedAttachments(attachments, max, isLocked)
    local out = {}
    for i = 1, max do
        local a = attachments[i]
        if a and a.id and isLocked(a.id) then out[#out + 1] = i end
    end
    return out
end

-- The bag slots that hold the attached items, as a set of "bag:slot" keys.
--   attachments  list of { id, count }
--   slots        list of { bag, slot, id, count, locked }, in bag order
--   cursor       nil, or { id, bag, slot } for the item on the cursor (bag and slot may be nil)
function Mail.MatchAttachedSlots(attachments, slots, cursor)
    local byID = {}
    for _, s in ipairs(slots) do
        local isCursor = cursor and cursor.bag ~= nil and s.bag == cursor.bag and s.slot == cursor.slot
        if s.locked and s.id and not isCursor then
            local list = byID[s.id]
            if not list then
                list = {}
                byID[s.id] = list
            end
            list[#list + 1] = s
        end
    end
    local used, out, pending = {}, {}, {}
    -- Same item, same stack size.
    for _, a in ipairs(attachments) do
        local hit
        for _, s in ipairs(byID[a.id] or {}) do
            if not used[s] and s.count == a.count then
                hit = s
                break
            end
        end
        if hit then
            used[hit] = true
            out[hit.bag .. ":" .. hit.slot] = true
        else
            pending[#pending + 1] = a
        end
    end
    -- Same item, any stack size; one slot is held back for the cursor's stack when its slot is unknown.
    for _, a in ipairs(pending) do
        local free = {}
        for _, s in ipairs(byID[a.id] or {}) do
            if not used[s] then free[#free + 1] = s end
        end
        local reserve = (cursor and cursor.bag == nil and cursor.id == a.id) and 1 or 0
        if #free > reserve then
            used[free[1]] = true
            out[free[1].bag .. ":" .. free[1].slot] = true
        end
    end
    return out
end

function Mail.Build()
    local mailShown = false
    local hooked = false
    local scanPending, ringsPending = false, false
    local tries = 0                 -- scans in a row that found a locked attachment
    local takenOff = 0              -- locked attachments taken off this session, for /gbf status
    local ringFrame = setmetatable({}, { __mode = "k" })   -- item button -> our ring frame
    local ringOn = setmetatable({}, { __mode = "k" })      -- item button -> true while it pulses
    local ringsShown = 0

    local RING_RGB = { 0.25, 0.85, 1.0 }    -- cyan; GaarBarsForever's low-rank ring is orange
    local RING_TEXTURE = "Interface\\Buttons\\UI-ActionButton-Border"
    local RING_SCALE = 1.8
    local RING_PULSE = 0.8          -- seconds from bright to dim; it bounces back
    local RING_LOW_ALPHA = 0.35
    local MAX_TRIES = 3

    local function GlowOn()
        return db ~= nil and db.mailGlow ~= false
    end

    local function MaxAttachments()
        return PlainNumber(_G.ATTACHMENTS_MAX_SEND) or 12
    end

    -- One outgoing attachment: { id, count, link }, or nil for an empty slot.
    local function ReadAttachment(i)
        local link, id, count, present
        if type(_G.GetSendMailItemLink) == "function" then
            local ok, l = pcall(_G.GetSendMailItemLink, i)
            link = ok and PlainString(l) or nil
            id = link and tonumber(link:match("item:(%d+)"))
            present = link ~= nil
        end
        if type(_G.GetSendMailItem) == "function" then
            local ok, name, itemID, _, n = pcall(_G.GetSendMailItem, i)
            if ok and Plain(name) then
                present = true
                id = id or PlainNumber(itemID)
                count = PlainNumber(n)
            end
        end
        if not present or not id then return nil end
        return { id = id, count = count or 1, link = link }
    end

    -- The attachments as a list, and by slot index.
    local function ReadAttachments()
        local list, byIndex = {}, {}
        for i = 1, MaxAttachments() do
            local a = ReadAttachment(i)
            if a then
                list[#list + 1] = a
                byIndex[i] = a
            end
        end
        return list, byIndex
    end

    local function CursorInfo()
        if type(_G.GetCursorInfo) ~= "function" then return nil end
        local kind, id = _G.GetCursorInfo()
        return kind, PlainNumber(id)
    end

    -- ---- no mailing ---------------------------------------------------------------

    -- Takes attachment i (item id) off the mail and makes sure it ends up in its bag slot.
    local function TakeOff(i, id)
        local click = _G.ClickSendMailItemButton
        if type(click) ~= "function" then return end
        local beforeKind, beforeID = CursorInfo()
        pcall(click, i, true)
        local still = ReadAttachment(i)
        if still and still.id == id and beforeKind == nil then
            -- clearItem left it attached: pick it up instead; ClearCursor below puts it back.
            pcall(click, i)
        end
        local kind, cid = CursorInfo()
        if kind == "item" and cid == id and not (beforeKind == "item" and beforeID == id)
            and type(_G.ClearCursor) == "function" then
            _G.ClearCursor()
        end
        takenOff = takenOff + 1
    end

    -- The chat line and the popup come from the item lock's shared block message (since 1.12).
    local function Announce(labels)
        Lock.Block(labels, "mailed")
    end

    local function ScanAttachments()
        scanPending = false
        if not mailShown or not charDB then return end
        local _, byIndex = ReadAttachments()
        local hits = Mail.LockedAttachments(byIndex, MaxAttachments(), Lock.IsLocked)
        if #hits == 0 then
            tries = 0
            return
        end
        tries = tries + 1
        if tries > MAX_TRIES then
            if tries == MAX_TRIES + 1 then
                Print("could not take " .. Lock.ItemLabel(byIndex[hits[1]].id, byIndex[hits[1]].link)
                    .. " off the mail. Take it off by hand before you send.")
            end
            return
        end
        -- Last slot first, in case the client closes the gaps.
        for k = #hits, 1, -1 do
            local i = hits[k]
            TakeOff(i, byIndex[i].id)
        end
        if tries > 1 then return end    -- said once already for this attachment
        local labels, seen = {}, {}
        for _, i in ipairs(hits) do
            local a = byIndex[i]
            if not seen[a.id] then
                seen[a.id] = true
                labels[#labels + 1] = Lock.ItemLabel(a.id, a.link)
            end
        end
        Announce(labels)
    end

    local function QueueScan()
        if scanPending or not mailShown then return end
        scanPending = true
        local after = TimerAfter()
        if not after then
            local ok = pcall(ScanAttachments)
            if not ok then scanPending = false end
            return
        end
        after(0, function()
            local ok = pcall(ScanAttachments)
            if not ok then scanPending = false end
        end)
    end

    -- ---- mail glow ------------------------------------------------------------------

    -- Item ID, stack size and locked flag of one slot; nil for an empty slot.
    local function SlotState(bag, slot)
        local c = ContainerAPI()
        if c and type(c.GetContainerItemInfo) == "function" then
            local ok, info = pcall(c.GetContainerItemInfo, bag, slot)
            if not ok or type(info) ~= "table" then return nil end
            local id = PlainNumber(info.itemID)
            if not id then
                local link = PlainString(info.hyperlink)
                id = link and tonumber(link:match("item:(%d+)"))
            end
            return id, PlainNumber(info.stackCount) or 1, Plain(info.isLocked) == true
        elseif type(_G.GetContainerItemInfo) == "function" then
            local ok, tex, count, locked, _, _, _, link, _, _, id = pcall(_G.GetContainerItemInfo, bag, slot)
            if not ok or not Plain(tex) then return nil end
            id = PlainNumber(id)
            if not id then
                link = PlainString(link)
                id = link and tonumber(link:match("item:(%d+)"))
            end
            return id, PlainNumber(count) or 1, Plain(locked) and true or false
        end
        return nil
    end

    local function LockedCarriedSlots()
        local list = {}
        for _, bag in ipairs(CarriedContainers()) do
            for slot = 1, ContainerSize(bag) do
                local id, count, locked = SlotState(bag, slot)
                if id and locked then
                    list[#list + 1] = { bag = bag, slot = slot, id = id, count = count, locked = true }
                end
            end
        end
        return list
    end

    -- The item on the cursor: { id, bag, slot } (bag and slot when the client says), or nil.
    local function CursorSource()
        local kind, id = CursorInfo()
        if kind ~= "item" then return nil end
        local cur = { id = id }
        local cc = _G.C_Cursor
        if type(cc) == "table" and type(cc.GetCursorItem) == "function" then
            local ok, loc = pcall(cc.GetCursorItem)
            if ok and type(loc) == "table" and type(loc.GetBagAndSlot) == "function" then
                local okSlot, bag, slot = pcall(loc.GetBagAndSlot, loc)
                if okSlot and PlainNumber(bag) and PlainNumber(slot) then
                    cur.bag, cur.slot = PlainNumber(bag), PlainNumber(slot)
                end
            end
        end
        return cur
    end

    -- Our pulsing ring, a child of the item button; created out of combat only.
    local function BuildRing(button)
        local w = type(button.GetWidth) == "function" and PlainNumber(button:GetWidth()) or nil
        w = (w and w > 0) and w or 37
        local f = CreateFrame("Frame", nil, button)
        f:SetSize(w * RING_SCALE, w * RING_SCALE)
        f:SetPoint("CENTER", button, "CENTER", 0, 0)
        f:SetFrameLevel((PlainNumber(button:GetFrameLevel()) or 0) + 3)
        local tex = f:CreateTexture(nil, "OVERLAY")
        tex:SetAllPoints(f)
        tex:SetTexture(RING_TEXTURE)
        tex:SetBlendMode("ADD")
        tex:SetVertexColor(RING_RGB[1], RING_RGB[2], RING_RGB[3])
        local ag = f:CreateAnimationGroup()
        ag:SetLooping("BOUNCE")
        local a = ag:CreateAnimation("Alpha")
        a:SetFromAlpha(1)
        a:SetToAlpha(RING_LOW_ALPHA)
        a:SetDuration(RING_PULSE)
        f.pulse = ag
        f:SetAlpha(0)
        f:Hide()
        ringFrame[button] = f
        return f
    end

    local function SetRing(button, on)
        if on then
            if ringOn[button] then return end
            local f = ringFrame[button]
            if not f then
                if InCombat() then return end
                f = BuildRing(button)
            end
            if Blocked(f) then return end
            f:SetAlpha(1)
            f:Show()
            f.pulse:Play()
            ringOn[button] = true
        elseif ringOn[button] then
            local f = ringFrame[button]
            f.pulse:Stop()
            f:SetAlpha(0)
            if not Blocked(f) then f:Hide() end
            ringOn[button] = nil
        end
    end

    local function RefreshRings()
        ringsPending = false
        local keys
        if mailShown and GlowOn() then
            local list = ReadAttachments()
            if #list > 0 then keys = Mail.MatchAttachedSlots(list, LockedCarriedSlots(), CursorSource()) end
        end
        if not keys and ringsShown == 0 then return end
        local n = 0
        for _, button in ipairs(Lock.Buttons()) do
            local want = false
            if keys and IsOnScreen(button) then
                local bag, slot = Lock.ButtonSlot(button)
                want = bag ~= nil and slot ~= nil and keys[bag .. ":" .. slot] == true
            end
            pcall(SetRing, button, want)
            if ringOn[button] then n = n + 1 end
        end
        ringsShown = n
    end

    local function QueueRings()
        if ringsPending then return end
        if not mailShown and ringsShown == 0 then return end
        ringsPending = true
        local after = TimerAfter()
        if not after then
            local ok = pcall(RefreshRings)
            if not ok then ringsPending = false end
            return
        end
        after(0, function()
            local ok = pcall(RefreshRings)
            if not ok then ringsPending = false end
        end)
    end

    -- ---- events and commands ----------------------------------------------------------

    local function HookSendMail()
        if hooked or type(_G.SendMailFrame_Update) ~= "function" then return end
        hooked = true
        pcall(hooksecurefunc, "SendMailFrame_Update", function()
            QueueScan()
            QueueRings()
        end)
    end

    local REFRESH_EVENTS = { BAG_UPDATE_DELAYED = true, ITEM_LOCK_CHANGED = true, CURSOR_CHANGED = true,
                             MAIL_SEND_SUCCESS = true, MAIL_FAILED = true }

    function Mail.OnEvent(event)
        if event == "MAIL_SHOW" then
            mailShown = true
            tries = 0
            HookSendMail()
            QueueScan()
            QueueRings()
        elseif event == "MAIL_CLOSED" then
            mailShown = false
            tries = 0
            QueueRings()
        elseif event == "MAIL_SEND_INFO_UPDATE" then
            QueueScan()
            QueueRings()
        elseif REFRESH_EVENTS[event] then
            QueueRings()
        end
    end

    Lock.OnRefresh = function()
        QueueScan()
        QueueRings()
    end

    function Mail.SetGlow(on)
        if not db then return end
        if on == nil then on = not GlowOn() end
        db.mailGlow = on and true or false
        Print("cyan ring on bag items attached to the outgoing mail: " .. OnOff(db.mailGlow))
        QueueRings()
    end

    Mail.GlowOn = GlowOn

    function Mail.Status()
        local api = type(_G.ClickSendMailItemButton) == "function" and type(_G.GetSendMailItem) == "function"
        return string.format("mail: locked items kept off outgoing mail (%d taken off this session)%sClickSendMailItemButton + GetSendMailItem: %s%sSendMailFrame_Update hooked: %s%smail glow %s, %d ring%s shown",
            takenOff, DOT, api and "yes" or "MISSING", DOT, hooked and "yes" or "no", DOT,
            OnOff(GlowOn()), ringsShown, ringsShown == 1 and "" or "s")
    end
end
Mail.Build()

-- ---------------------------------------------------------------------------
-- Locked items kept from destroy, the auction house and trade (since 1.12)
--
-- Like the mail block, always on, and every block ends in the same message: the item lock's
-- Lock.Block(label, action) prints "<link> is locked - it cannot be <action>. Alt-click to
-- unlock." and, out of combat, shows the one OK popup StaticPopupDialogs.GAARBAGSFOREVER_LOCKED
-- ("<link> is locked (do-not-sell) and cannot be destroyed|auctioned|traded|mailed."). One
-- attempt that reaches us by two paths (an event and a hook) gives one message: the same action
-- and item within 1.5 s is said once.
--
--   destroy    Dropping an item from the bags onto the world makes the client fire
--              DELETE_ITEM_CONFIRM, and Blizzard's UIParent answers with the StaticPopup
--              DELETE_ITEM, DELETE_GOOD_ITEM, DELETE_QUEST_ITEM or DELETE_GOOD_QUEST_ITEM, whose
--              Delete / OK button calls DeleteCursorItem(). The item stays on the cursor while
--              the popup is up. Both DELETE_ITEM_CONFIRM (on our own frame) and
--              hooksecurefunc("StaticPopup_Show") look at the cursor (GetCursorInfo: "item",
--              itemID, link); a locked item is put back with ClearCursor() and the delete popup
--              is closed with StaticPopup_Hide(which) (all four names when only the event saw it,
--              again one frame later in case the popup came after the event).
--              What is guaranteed: once the cursor is empty, DeleteCursorItem() has nothing to
--              delete, so the Delete / OK button can no longer destroy the locked item, even if
--              the popup could not be hidden (Blizzard's delete popups also hide themselves when
--              the cursor is empty). Not covered: code that calls DeleteCursorItem() directly
--              with no popup (a macro, another addon). DeleteCursorItem itself cannot be stopped,
--              and a post-hook runs after the item is gone with the cursor already empty, so it
--              could not even say which item it was; none is added.
--   auction    Classic AuctionFrame: NEW_AUCTION_UPDATE (and CURSOR_CHANGED while the auction
--              house is open) schedules a check one frame later. GetAuctionSellItemInfo() names
--              the item in the sell slot (its itemID, or else its name matched against the locked
--              items' links); a locked one is picked up with ClickAuctionSellItemButton() - only
--              with an empty cursor, else it waits for the next CURSOR_CHANGED - and put back in
--              its bag slot with ClearCursor().
--              Retail-engine AuctionHouseFrame: each sell frame (ItemSellFrame,
--              CommoditiesSellFrame) has its SetItem followed with hooksecurefunc; one frame
--              later the frame's GetItem() location is read with C_Item.GetItemID /
--              C_Item.GetItemLink, and a locked item is cleared with the frame's own ClearItem,
--              or SetItem(nil) when there is none. The bag item never left its slot there.
--              Both UIs are supported; whichever this client has is used, and the hooks are made
--              at AUCTION_HOUSE_SHOW and when Blizzard_AuctionHouseUI / Blizzard_AuctionUI load.
--              Post: the check runs one frame after the item lands, before the Create Auction /
--              Post button can be clicked, and with the slot empty the button is disabled. The
--              post functions themselves (PostAuction, C_AuctionHouse.PostItem/PostCommodity)
--              cannot be stopped without replacing them, so another addon that posts directly is
--              not blocked.
--   trade      TRADE_SHOW, TRADE_PLAYER_ITEM_CHANGED and CURSOR_CHANGED (while trading) schedule
--              a scan one frame later of GetTradePlayerItemLink(i) for slots 1..MAX_TRADE_ITEMS,
--              except TRADE_ENCHANT_SLOT (7, "Will not be traded": an item there stays yours, so
--              an enchanter can still enchant a locked item). A locked item is picked up with
--              ClickTradeButton(i) - only with an empty cursor - and put back with ClearCursor();
--              the slot is read again to see that it is empty. AcceptTrade needs a click on the
--              Trade button, and changing a slot clears both sides' accept, so the item is off
--              before a trade with it can be agreed.
--   no loops   Our own clearing fires the same events again, but then there is nothing locked
--              to find. A locked item still in place after 3 checks in a row gets one chat line
--              asking to take it off by hand, and no more tries, until the window closes.
--
-- Not blocked (not cheap or not needed): guild bank deposits (no guild bank in 1-60 content),
-- splitting, equipping, the bank, disenchanting or prospecting (not in 1-60), and anything that
-- calls the destroy / post / trade functions directly.
--
-- Taint: no Blizzard function or script is replaced. StaticPopup_Show and the sell frames'
-- SetItem are followed with hooksecurefunc, and our work runs after Blizzard's (the popup
-- check at once, so the item never stays deletable; the rest one frame later). ClearCursor,
-- StaticPopup_Hide, ClickAuctionSellItemButton and ClickTradeButton are plain (unprotected) API
-- calls; the retail sell frame is not a protected frame. Every call is pcall-guarded, values
-- the client hides (secret values) are read through Plain / PlainString and never compared.
-- ---------------------------------------------------------------------------

local Block = {}

-- Pure parts, kept on Block so tools/test can run them without the client.

Block.DELETE_POPUPS = { DELETE_ITEM = true, DELETE_GOOD_ITEM = true, DELETE_QUEST_ITEM = true,
                        DELETE_GOOD_QUEST_ITEM = true }

function Block.IsDeletePopup(which)
    return type(which) == "string" and Block.DELETE_POPUPS[which] == true
end

-- The trade slots (1..max, ascending, skip left out) whose item ID isLocked(id) says is locked.
-- ids: slot -> itemID, with holes for empty slots.
function Block.LockedTradeSlots(ids, max, skip, isLocked)
    local out = {}
    for i = 1, max do
        local id = ids[i]
        if i ~= skip and id and isLocked(id) then out[#out + 1] = i end
    end
    return out
end

-- The item name inside a link's brackets, or nil.
function Block.LinkName(link)
    return type(link) == "string" and link:match("%[(.-)%]") or nil
end

function Block.Build()
    local popupHooked = false
    local sellHooked = setmetatable({}, { __mode = "k" })   -- retail sell frames whose SetItem we follow
    local tradeOpen, auctionOpen = false, false
    local tradePending, auctionPending = false, false
    local tradeTries, auctionTries = 0, 0
    local destroyClearedAt          -- Now() of the last locked delete we cleared
    local counts = { destroy = 0, auction = 0, trade = 0 }   -- blocked this session, for /gbf status

    local MAX_TRIES = 3
    local LATE_POPUP = 1            -- seconds a delete popup may arrive after we cleared its item

    local function Now()
        return type(_G.GetTime) == "function" and _G.GetTime() or time()
    end

    -- fn one frame later (pcall-guarded), or now when there is no C_Timer.
    local function Later(fn)
        local after = TimerAfter()
        if not after then
            pcall(fn)
            return
        end
        after(0, function() pcall(fn) end)
    end

    local function CursorEmpty()
        if type(_G.GetCursorInfo) ~= "function" then return false end
        local ok, kind = pcall(_G.GetCursorInfo)
        return ok and kind == nil
    end

    local function CursorItemID()
        if type(_G.GetCursorInfo) ~= "function" then return nil end
        local ok, kind, id = pcall(_G.GetCursorInfo)
        if not ok or Plain(kind) ~= "item" then return nil end
        return PlainNumber(id)
    end

    local function ClearCursorNow()
        if type(_G.ClearCursor) == "function" then pcall(_G.ClearCursor) end
    end

    -- Gives up after MAX_TRIES checks in a row that found the same locked item still in place.
    local function GiveUp(tries, label, where)
        if tries == MAX_TRIES + 1 then
            Print("could not take " .. label .. " off the " .. where .. ". Take it off by hand.")
        end
    end

    -- ---- destroy ---------------------------------------------------------------------

    local function HideDeletePopups(which)
        if type(_G.StaticPopup_Hide) ~= "function" then return end
        if which then
            pcall(_G.StaticPopup_Hide, which)
            return
        end
        for name in pairs(Block.DELETE_POPUPS) do pcall(_G.StaticPopup_Hide, name) end
    end

    -- A delete confirmation is up (which), or about to be (DELETE_ITEM_CONFIRM, which nil), for
    -- the item on the cursor. A locked one goes back to its bag slot and the popup is closed.
    local function CheckDelete(which)
        local id, link = Lock.CursorLocked()
        if not id then
            -- The event got here first and cleared the cursor; the popup came anyway.
            if which and destroyClearedAt and Now() - destroyClearedAt < LATE_POPUP then
                HideDeletePopups(which)
            end
            return
        end
        ClearCursorNow()
        destroyClearedAt = Now()
        HideDeletePopups(which)
        counts.destroy = counts.destroy + 1
        local label = Lock.ItemLabel(id, link)
        -- The rest one frame later, not from inside Blizzard's StaticPopup_Show: a popup that
        -- arrives after the event is closed, and our own popup is shown.
        Later(function()
            HideDeletePopups(nil)
            Lock.Block(label, "destroyed", "destroy:" .. id)
        end)
    end

    local function HookDeletePopup()
        if popupHooked or type(_G.StaticPopup_Show) ~= "function" then return end
        popupHooked = true
        pcall(hooksecurefunc, "StaticPopup_Show", function(which)
            if Block.IsDeletePopup(which) then pcall(CheckDelete, which) end
        end)
    end

    -- ---- auction house -------------------------------------------------------------------

    -- The locked item ID whose link carries this name, or nil.
    local function LockedIDByName(name)
        local items = charDB and charDB.lockedItems
        if not name then return nil end
        for id in pairs(type(items) == "table" and items or {}) do
            if Block.LinkName(Lock.ItemLabel(id)) == name then return id end
        end
        local g = ns.GearSets
        if g and type(g.LockIDs) == "function" then
            for _, id in ipairs(g.LockIDs()) do
                if Block.LinkName(Lock.ItemLabel(id)) == name then return id end
            end
        end
        return nil
    end

    -- Classic AuctionFrame: the item in the sell slot, as its id and name, or nil.
    local function ClassicSellItem()
        local f = _G.GetAuctionSellItemInfo
        if type(f) ~= "function" then return nil end
        local ok, name, _, _, _, _, _, _, _, _, itemID = pcall(f)
        if not ok then return nil end
        name = PlainString(name)
        if not name then return nil end
        return PlainNumber(itemID) or LockedIDByName(name), name
    end

    -- Retail-engine AuctionHouseFrame: the sell frames that can hold an item.
    local function RetailSellFrames()
        local ah = _G.AuctionHouseFrame
        local out = {}
        if type(ah) ~= "table" then return out end
        for _, key in ipairs({ "ItemSellFrame", "CommoditiesSellFrame" }) do
            local f = ah[key]
            if type(f) == "table" and type(f.SetItem) == "function" and type(f.GetItem) == "function" then
                out[#out + 1] = f
            end
        end
        return out
    end

    -- The item a retail sell frame holds: its id and link, or nil.
    local function RetailSellItem(frame)
        local ok, loc = pcall(frame.GetItem, frame)
        if not ok or type(loc) ~= "table" then return nil end
        local ci = _G.C_Item
        if type(ci) ~= "table" then return nil end
        if type(ci.DoesItemExist) == "function" then
            local okE, exists = pcall(ci.DoesItemExist, loc)
            if not okE or Plain(exists) ~= true then return nil end
        end
        local id, link
        if type(ci.GetItemLink) == "function" then
            local okL, l = pcall(ci.GetItemLink, loc)
            link = okL and PlainString(l) or nil
        end
        if type(ci.GetItemID) == "function" then
            local okI, v = pcall(ci.GetItemID, loc)
            id = okI and PlainNumber(v) or nil
        end
        id = id or (link and tonumber(link:match("item:(%d+)")))
        if not id then return nil end
        return id, link
    end

    local function ClearRetailSellFrame(frame)
        if type(frame.ClearItem) == "function" then
            pcall(frame.ClearItem, frame)
        else
            pcall(frame.SetItem, frame, nil)
        end
        -- An item of ours left on the cursor goes back too.
        local cid = CursorItemID()
        if cid and Lock.IsLocked(cid) then ClearCursorNow() end
    end

    local function CheckAuction()
        auctionPending = false
        if not charDB then return end
        local found, label, cleared
        -- Classic sell slot.
        local id, name = ClassicSellItem()
        if id and Lock.IsLocked(id) then
            found, label = id, Lock.ItemLabel(id)
            if label == "item " .. tostring(id) then label = "[" .. name .. "]" end
            if CursorEmpty() and type(_G.ClickAuctionSellItemButton) == "function" then
                pcall(_G.ClickAuctionSellItemButton)
                if CursorItemID() == id then ClearCursorNow() end
                cleared = ClassicSellItem() ~= id
            end
        end
        -- Retail sell frames.
        for _, frame in ipairs(RetailSellFrames()) do
            local rid, link = RetailSellItem(frame)
            if rid and Lock.IsLocked(rid) then
                found, label = rid, Lock.ItemLabel(rid, link)
                ClearRetailSellFrame(frame)
                cleared = RetailSellItem(frame) ~= rid
            end
        end
        if not found then
            auctionTries = 0
            return
        end
        auctionTries = auctionTries + 1
        if auctionTries > MAX_TRIES then
            GiveUp(auctionTries, label, "auction house")
            return
        end
        if cleared then counts.auction = counts.auction + 1 end
        Lock.Block(label, "auctioned", "auction:" .. found)
    end

    local function QueueAuction()
        if auctionPending then return end
        auctionPending = true
        Later(CheckAuction)
    end

    local function HookSellFrames()
        for _, frame in ipairs(RetailSellFrames()) do
            if not sellHooked[frame] then
                sellHooked[frame] = true
                pcall(hooksecurefunc, frame, "SetItem", function() QueueAuction() end)
            end
        end
    end

    -- ---- trade -------------------------------------------------------------------------------

    local function TradeLink(i)
        if type(_G.GetTradePlayerItemLink) ~= "function" then return nil end
        local ok, l = pcall(_G.GetTradePlayerItemLink, i)
        return ok and PlainString(l) or nil
    end

    local function TradeID(i)
        local link = TradeLink(i)
        return link and tonumber(link:match("item:(%d+)")), link
    end

    local function CheckTrade()
        tradePending = false
        if not tradeOpen or not charDB then return end
        local max = PlainNumber(_G.MAX_TRADE_ITEMS) or 7
        local skip = PlainNumber(_G.TRADE_ENCHANT_SLOT) or max
        local ids, links = {}, {}
        for i = 1, max do ids[i], links[i] = TradeID(i) end
        local hits = Block.LockedTradeSlots(ids, max, skip, Lock.IsLocked)
        if #hits == 0 then
            tradeTries = 0
            return
        end
        tradeTries = tradeTries + 1
        local first = Lock.ItemLabel(ids[hits[1]], links[hits[1]])
        if tradeTries > MAX_TRIES then
            GiveUp(tradeTries, first, "trade")
            return
        end
        local labels, seen = {}, {}
        for _, i in ipairs(hits) do
            local id = ids[i]
            -- Only with an empty cursor: a click would otherwise swap in what the cursor holds.
            if CursorEmpty() and type(_G.ClickTradeButton) == "function" then
                pcall(_G.ClickTradeButton, i)
                if CursorItemID() == id then ClearCursorNow() end
                if TradeID(i) ~= id then counts.trade = counts.trade + 1 end
            end
            if not seen[id] then
                seen[id] = true
                labels[#labels + 1] = Lock.ItemLabel(id, links[i])
            end
        end
        Lock.Block(labels, "traded", "trade:" .. table.concat(labels, ","))
    end

    local function QueueTrade()
        if tradePending or not tradeOpen then return end
        tradePending = true
        Later(CheckTrade)
    end

    -- ---- events --------------------------------------------------------------------------------

    function Block.OnEvent(event, arg1)
        if event == "DELETE_ITEM_CONFIRM" then
            CheckDelete(nil)
        elseif event == "TRADE_SHOW" then
            tradeOpen, tradeTries = true, 0
            QueueTrade()
        elseif event == "TRADE_CLOSED" then
            tradeOpen, tradeTries = false, 0
        elseif event == "TRADE_PLAYER_ITEM_CHANGED" then
            tradeOpen = true
            QueueTrade()
        elseif event == "AUCTION_HOUSE_SHOW" then
            auctionOpen, auctionTries = true, 0
            HookSellFrames()
            QueueAuction()
        elseif event == "AUCTION_HOUSE_CLOSED" then
            auctionOpen, auctionTries = false, 0
        elseif event == "NEW_AUCTION_UPDATE" then
            QueueAuction()
        elseif event == "CURSOR_CHANGED" then
            if tradeOpen and tradeTries > 0 then QueueTrade() end
            if auctionOpen and auctionTries > 0 then QueueAuction() end
        elseif event == "ADDON_LOADED" then
            HookDeletePopup()
            if arg1 == "Blizzard_AuctionHouseUI" or arg1 == "Blizzard_AuctionUI" then HookSellFrames() end
        elseif event == "PLAYER_LOGIN" then
            HookDeletePopup()
        end
    end

    function Block.Status()
        local classic = type(_G.GetAuctionSellItemInfo) == "function" and type(_G.ClickAuctionSellItemButton) == "function"
        local retail = #RetailSellFrames() > 0
        return string.format("blocks: %d destroy, %d auction, %d trade this session%sStaticPopup_Show hooked: %s%sauction UI: %s%sClickTradeButton: %s",
            counts.destroy, counts.auction, counts.trade, DOT, popupHooked and "yes" or "no", DOT,
            (classic and retail) and "classic + retail" or classic and "classic AuctionFrame"
                or retail and "retail AuctionHouseFrame" or "not loaded yet", DOT,
            type(_G.ClickTradeButton) == "function" and "yes" or "MISSING")
    end

    HookDeletePopup()
end
Block.Build()

-- ---------------------------------------------------------------------------
-- Following Blizzard
-- ---------------------------------------------------------------------------

-- Runs after UpdateContainerFrameAnchors. Blizzard has just put every open bag at its default
-- spot; remember where the combined frame went (for /gbf reset), then put it back where the
-- player wants it. Separate bags are never touched.
local function OnBlizzardAnchored()
    if ns.ApplyExtraScales then pcall(ns.ApplyExtraScales) end
    if not bagFrame or not bagFrame:IsShown() or not UsingCombinedBags() then return end
    local points = CapturePoints(bagFrame)
    if #points > 0 and not SamePoints(points, appliedPoint) then
        blizzardPoints = points
        appliedPoint = nil
        needsRestore = false
    end
    ApplyPosition()
    LayoutSearchRow()
end

local function OnBagFrameShown()
    ns.ApplyBagScale()
    ApplyPosition()
    LayoutSearchRow()
    HookMoneyFrames()
end

local function OnBagFrameHidden()
    if moving then StopDrag() end
end

-- Alt-drag anywhere on the frame's own surface. Item buttons keep their own drag (picking up the
-- item), so this only fires on the border, the background and the empty strips.
-- Auto clean-up (since 1.8): when the bag window is opened, run the same clean-up as the button.
-- Called only from the frame's OnShow, never from a bag event, so a sort that fires BAG_UPDATE
-- cannot start another one. It stays silent when it cannot run: combat, a clean-up already
-- running, an item on the cursor or a locked item (a sort or a move is in progress).
local function AnyBagItemLocked()
    local numSlots = ContainerFunction("GetContainerNumSlots")
    if not numSlots then return false end
    for bag = 0, (tonumber(_G.NUM_BAG_SLOTS) or 4) do
        local n = tonumber(numSlots(bag)) or 0
        for slot = 1, n do
            local _, busy = ReadSlot(bag, slot)
            if busy then return true end
        end
    end
    return false
end

local function AutoCleanUp()
    if not (db and db.autoSort) then return end
    if cleanupRun or InCombat() or not GetSortFunction() then return end
    if type(_G.GetCursorInfo) == "function" and _G.GetCursorInfo() then return end
    if AnyBagItemLocked() then return end
    CleanUpBags()
end

local function OnBagFrameDragStart()
    local alt = type(_G.IsAltKeyDown) == "function" and _G.IsAltKeyDown()
    if alt then StartDrag() end
end

local function HookBlizzard()
    pcall(Lock.HookFrames)
    Lock.Refresh()
    if not anchorsHooked and type(_G.UpdateContainerFrameAnchors) == "function" then
        hooksecurefunc("UpdateContainerFrameAnchors", OnBlizzardAnchored)
        anchorsHooked = true
    end

    if frameHooked then return true end
    bagFrame = GetBagFrame()
    if not bagFrame then return false end
    frameHooked = true

    bagFrame:HookScript("OnShow", function()
        OnBagFrameShown()
        AutoCleanUp()
    end)
    bagFrame:HookScript("OnHide", OnBagFrameHidden)
    if ns.VendorTotal then pcall(ns.VendorTotal.Attach, bagFrame) end
    -- Right-click the round bag portrait: the addon's menu (hub helper; own overlay button, the
    -- left-click still reaches Blizzard's portrait menu).
    if type(BF.AttachMenu) == "function" then
        bagMenu = BF.AttachMenu(bagFrame, { title = "GaarBagsForever", api = "GaarBagsForeverAPI",
            portrait = true, propagate = true, name = "GaarBagsForeverPortraitButton" })
    end
    if bagFrame.RegisterForDrag then
        bagFrame:RegisterForDrag("LeftButton")
        bagFrame:HookScript("OnDragStart", OnBagFrameDragStart)
        bagFrame:HookScript("OnDragStop", StopDrag)
    end
    -- UpdateSearchBox is where Blizzard re-parents and re-anchors the search box and the native
    -- sort button; following it keeps our shift and button in step.
    if type(bagFrame.UpdateSearchBox) == "function" then
        hooksecurefunc(bagFrame, "UpdateSearchBox", LayoutSearchRow)
    end

    -- Blizzard re-scales the bags to fit the screen: follow it and put our scale back (out of combat).
    hooksecurefunc(bagFrame, "SetScale", function()
        if ns.BagScale and not ns.BagScale.applying and ns.BagScale.IsScaled(bagFrame) then
            if type(_G.C_Timer) == "table" and _G.C_Timer.After then _G.C_Timer.After(0, ns.ApplyBagScale)
            else ns.ApplyBagScale() end
        end
    end)
    ns.ApplyBagScale()
    CreateDragHandle()
    CreateCleanupButton()
    HookMoneyFrames()
    if bagFrame:IsShown() then OnBagFrameShown() end
    return true
end

-- ---------------------------------------------------------------------------
-- Settings, shared by the slash command and the menu entries of the API
-- ---------------------------------------------------------------------------

local function ResetPosition()
    if not db then return end
    db.bagScale = 1
    ns.ApplyBagScale()
    db.position = nil
    needsRestore = true
    ApplyPosition()
    Print((pendingApply or (ns.BagScale and ns.BagScale.pending))
        and "position and scale reset; they apply once combat ends."
        or "position and scale reset to Blizzard's default (100%).")
end

-- Scale of the bags window (since 1.16). The frame's top-left corner stays where it is: the saved
-- position is in UIParent units, so it is saved before the scale changes and put back after.
-- The separate bag frames (ContainerFrame1..N: the reagent bag, bags when the Combined Backpack is
-- off, bank bags): the same scale, set out of combat only. Blizzard anchors them in
-- UpdateContainerFrameAnchors (hooked below, never called by us), so it is re-applied after that.
local extraHooked = {}
function ns.ApplyExtraScales()
    if not db or not ns.BagScale then return end
    local want = ns.BagScale.Sanitize(db.bagScale)
    local n = math.max(PlainNumber(_G.NUM_CONTAINER_FRAMES) or 0, 13)
    for i = 1, n do
        local f = _G["ContainerFrame" .. i]
        if type(f) == "table" and type(f.SetScale) == "function" and type(f.GetScale) == "function" then
            if not extraHooked[f] and type(f.HookScript) == "function" then
                extraHooked[f] = true
                f:HookScript("OnShow", function() ns.ApplyExtraScales() end)
                hooksecurefunc(f, "SetScale", function()
                    if not ns.BagScale.applying and ns.BagScale.IsScaled(f) then
                        if type(_G.C_Timer) == "table" and _G.C_Timer.After then _G.C_Timer.After(0, ns.ApplyExtraScales)
                        else ns.ApplyExtraScales() end
                    end
                end)
            end
            if ns.BagScale.Needs(f, want) then
                if Blocked(f) then ns.BagScale.pending = true
                else pcall(ns.BagScale.Apply, f, want) end
            end
        end
    end
end

function ns.ApplyBagScale()
    if ns.ApplyExtraScales then pcall(ns.ApplyExtraScales) end
    if not bagFrame or not db or not ns.BagScale then return end
    local want = ns.BagScale.Sanitize(db.bagScale)
    if not ns.BagScale.Needs(bagFrame, want) then return end
    if Blocked(bagFrame) then
        ns.BagScale.pending = true
        return
    end
    ns.BagScale.pending = false
    if db.position and not moving then SavePosition() end
    ns.BagScale.Apply(bagFrame, want)
    ApplyPosition()
end

function ns.SetBagScale(value)
    if not db or not ns.BagScale then return end
    local scale = ns.BagScale.FromPercent(value)
    if not scale then
        Print(string.format("scale must be between %d and %d.", ns.BagScale.MIN * 100, ns.BagScale.MAX * 100))
        return
    end
    db.bagScale = scale
    ns.ApplyBagScale()
    Print(ns.BagScale.pending and string.format("bag scale set to %d%%; it applies once combat ends.", ns.BagScale.ToPercent(scale))
        or string.format("bag scale set to %d%%.", ns.BagScale.ToPercent(scale)))
end

-- Colours of the two price labels (since 1.17): saved as {r, g, b}; 'which' is "vendor" or "auction".
function ns.LabelColor(which)
    local mod = which == "vendor" and ns.Vendor or ns.Auction
    if not mod or not ns.Vendor then return 1, 1, 1 end
    local c = ns.Vendor.SanitizeColor(db and db[which .. "Color"], mod.DEFAULT_COLOR)
    return c[1], c[2], c[3]
end

function ns.SetLabelColor(which, r, g, b)
    if not db or not ns.Vendor or type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return end
    db[which .. "Color"] = ns.Vendor.SanitizeColor({ r, g, b }, { 1, 1, 1 })
    if ns.Vendor then pcall(ns.Vendor.QueueRefresh) end
end

function ns.ResetLabelColors()
    if not db or not ns.Vendor or not ns.Auction then return end
    db.vendorColor = ns.Vendor.SanitizeColor(nil, ns.Vendor.DEFAULT_COLOR)
    db.auctionColor = ns.Vendor.SanitizeColor(nil, ns.Auction.DEFAULT_COLOR)
    Print("price colours reset (vendor white, auction orange).")
    if ns.Vendor then pcall(ns.Vendor.QueueRefresh) end
end

local function SetLocked(on)
    if not db then return end
    db.locked = on and true or false
    UpdateDragHandle()
    Print(db.locked and "bags locked." or "bags unlocked: drag the title bar to move them.")
end

local function SetNativeHidden(hide)
    if not db then return end
    db.hideNativeButton = hide and true or false
    LayoutSearchRow()
    Print("Blizzard's own clean-up button is " .. (db.hideNativeButton and "hidden." or "shown."))
end

-- ---------------------------------------------------------------------------
-- Slash command
-- ---------------------------------------------------------------------------

local function Yes(v) return v and "yes" or "MISSING" end

-- The intro GaarForever shows at the top of this addon's Options page, and the first line of
-- the help.
local INTRO = "Makes Blizzard's Combined Backpack movable and adds a Clean Up button left of the search box, with an optional Reverse order and auto clean-up when the bags open. Tooltips count an item across this account's characters; hover the bag gold for everyone's gold. Nice to know: drag the title bar (or Alt-drag an empty spot) to move; right-click Clean Up toggles Reverse; Alt-click an item to lock it so no merchant can buy it and it cannot be mailed, auctioned, traded or destroyed. Clean-up does not run in combat."

local function PrintHelp()
    Print("Right-click the Combined Backpack's round bag portrait (top-left): this addon's menu (the same options as the hub menu).")
    Print(INTRO)
    Print("the Combined Backpack is movable: drag its title bar, or Alt-drag an empty part of it.")
    Print("/gbf reset - put the bags back at Blizzard's default position and 100% scale")
    Print("/gbf lock | /gbf unlock - stop or allow moving (now: " .. ((db and db.locked) and "locked" or "unlocked") .. ")")
    Print("/gbf native hide | /gbf native show - hide or show Blizzard's own clean-up button (now: " .. ((db and db.hideNativeButton) and "hidden" or "shown") .. ")")
    Print("Clean Up button (left of the search box): left-click = Blizzard's own clean-up, the same as Forever's own button; right-click = toggle Reverse.")
    Print("/gbf reverse - toggle Reverse; /gbf reverse on | off to set it (now: " .. OnOff(ReverseOn()) .. "). With Reverse on, the whole Combined Backpack order is mirrored after Blizzard's clean-up.")
    Print("/gbf autosort on | off - clean up the bags automatically when they open (now: " .. OnOff(db and db.autoSort) .. ")")
    Print("/gbf vendor on | off - vendor sell price (one item, largest coin) on bag item buttons (now: " .. OnOff(ns.VendorOn()) .. ")")
    Print("/gbf ah on | off - auction price (Auctionator, lowest buyout per item, dimmed when older than 3 days) on bag item buttons, top-left (now: " .. OnOff(ns.AuctionOn()) .. ")")
    Print("/gbf hover - what hovering a stack did last (hooked buttons, enters via the button or the tooltip, last error)")
    Print("/gbf scale <50-200> - scale of the bags window in percent (now: " .. (ns.BagScale and ns.BagScale.ToPercent(db and db.bagScale) or 100) .. "%)")
    Print("/gbf bg on | off - dark background behind the price labels: left half normally, the whole item on hover (now: " .. OnOff(ns.BackgroundOn()) .. ")")
    Print("/gbf count on | off - the stack count in a middle row between the prices; Blizzard's own count is hidden meanwhile (now: " .. OnOff(ns.CountRowOn()) .. ")")
    Print("/gbf stack on | off - show the stack's total price (off = per item, the stack's value on hover; /gbf stack toggles) (now: " .. OnOff(ns.StackPriceOn()) .. ")")
    Print("/gbf vendortotal on | off - \"Sell to vendor\" total of everything in the bags, left of your money in the Combined Backpack; /gbf vendortotal toggles (now: " .. OnOff(ns.VendorTotalOn()) .. ")")
    Print("/gbf auctiontotal on | off - Auctionator total of the sellable (unbound) bag items, after the vendor total in the Combined Backpack footer; /gbf auctiontotal toggles (now: " .. OnOff(ns.AuctionTotalOn()) .. ")")
    Print("/gbf highest on | off - show only the higher of the vendor and auction price, in the top row; /gbf highest toggles (now: " .. OnOff(ns.HighestOnlyOn()) .. ")")
    Print("/gbf threshold <0-100> - auction must beat vendor by this many percent to count as the better price in only-highest mode (now: " .. ns.Threshold() .. "%)")
    Print("/gbf side left | right - the price labels (and the count row) on the left or the right side of the item; /gbf side toggles (now: " .. ns.PriceSide() .. ")")
    Print("/gbf font <8-16> - price font size, the maximum: smaller where the rows need it, the same in normal and hover (now: " .. ns.FontSize() .. ")")
    Print("/gbf coins text | icon - coins as coloured letters (2s) or as coin icons; /gbf coins toggles (now: " .. (ns.CoinTextOn() and "letters" or "icons") .. ")")
    Print("/gbf stop - stop a running reversal")
    Print("/gbf counts on | off - item counts of this account's characters in item tooltips (now: " .. OnOff(CountsOn()) .. ")")
    Print("/gbf gold - gold of this account's characters (also: hover the gold in the bag window), and what the gold hover found and did last")
    Print("/gbf forget <name> - remove a character from this account's counts and gold")
    Print("Alt-click an item in your bags: lock or unlock it (all copies). A locked item shows a padlock and cannot be sold to a merchant.")
    Print("/gbf locked - list the locked items (now: " .. Lock.Count() .. ")")
    Print("/gbf unlockall yes - unlock every locked item")
    Print("A locked item cannot be mailed either: put on the Send Mail tab, it goes straight back to your bags.")
    Print("Nor destroyed, auctioned or traded: dropped on the world, put in the auction sell slot or in a trade slot, it goes back to your bags with a popup.")
    Print("/gbf mailglow on | off - cyan ring on bag items attached to the outgoing mail (now: " .. OnOff(Mail.GlowOn()) .. ")")
    Print("/gbf questitems on | off - quest items (needs QuestieDB): red ring = all quests done, safe to destroy; green ring = a quest not started yet, keep it in the bank; plus a tooltip line (now: " .. OnOff(ns.QuestItemsOn()) .. ")")
    Print("/gbf gearsets on | off - items in an Equipment Manager set get a dark orange ring and a tooltip line naming the set(s) (now: " .. OnOff(ns.GearSetsOn()) .. ")")
    Print("/gbf gearlock on | off - items in an Equipment Manager set count as locked (padlock, never sold/mailed/auctioned/traded/destroyed) while they are in a set (now: " .. OnOff(ns.GearLockOn()) .. ")")
    Print("/gbf gearsetdebug - whether the set API exists, the sets, how many bag items matched and the method used (locations or item IDs)")
    Print("/gbf questdebug - every quest item in the bags (and the bank while it is open): its verdict, the quests behind it and which APIs were found")
    Print("/gbf totaldebug - every bag item the footer totals see: bag/slot, item, count, locked?, vendor and auction price, and whether (and why not) it is in the auction total")
    Print("/gbf status - what this client offers and what the next clean-up will do")
end

local function PrintStatus()
    Print("ContainerFrameCombinedBags: " .. Yes(GetBagFrame()))
    Print("BagItemSearchBox: " .. Yes(_G.BagItemSearchBox))
    Print("BagItemAutoSortButton: " .. Yes(GetNativeSortButton()))
    Print("C_Container.SortBags: " .. Yes(GetSortFunction()))
    Print("UpdateContainerFrameAnchors: " .. Yes(type(_G.UpdateContainerFrameAnchors) == "function"))
    Print("reverse (PickupContainerItem, GetCursorInfo, C_Timer): " .. Yes(CanReverse()))
    Print("combined bags in use: " .. (UsingCombinedBags() and "yes" or "no"))
    Print("Reverse: " .. OnOff(ReverseOn()))
    Print("auto clean-up on open: " .. OnOff(db and db.autoSort))
    Print("next clean-up: " .. (WillReverse() and "Blizzard's sort, then the whole Combined Backpack order mirrored"
        or "Blizzard's sort only"))
    local slots, reason = BuildVisualSlots()
    Print("slots found in the Combined Backpack: " .. (slots and tostring(#slots) or ("none (" .. reason .. ")")))
    if cleanupRun then
        Print(cleanupRun.phase == "wait" and "running: waiting for Blizzard's sort to finish"
            or string.format("running: reversing, %d swaps so far", cleanupRun.swaps))
    end
    Print("locked: " .. ((db and db.locked) and "yes" or "no"))
    if bagMenu then Print("portrait menu: " .. bagMenu.Status()) end
    local pos = db and db.position
    Print("saved position: " .. (pos and string.format("%.0f, %.0f", pos.x, pos.y) or "none (Blizzard default)"))
    Print(InventoryStatus())
    for _, line in ipairs(Gold.StatusLines()) do Print(line) end
    Print(Lock.Status())
    Print(Mail.Status())
    Print(Block.Status())
end

local function OnSlash(msg)
    local raw = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    msg = raw:lower():gsub("%s+", " ")
    if not db then
        Print("not loaded yet.")
        return
    end
    if msg == "reset" then
        ResetPosition()
    elseif msg == "lock" then
        SetLocked(true)
    elseif msg == "unlock" then
        SetLocked(false)
    elseif msg == "native hide" or msg == "native show" then
        SetNativeHidden(msg == "native hide")
    elseif msg == "reverse" then
        SetReverse(nil)
    elseif msg == "reverse on" or msg == "reverse off" then
        SetReverse(msg == "reverse on")
    elseif msg == "autosort" then
        SetAutoSort(nil)
    elseif msg == "autosort on" or msg == "autosort off" then
        SetAutoSort(msg == "autosort on")
    elseif msg == "stop" then
        if not (cleanupRun and StopRun(StopMessage(cleanupRun, "stopped."))) then
            Print("nothing is running.")
        end
    elseif msg == "counts" then
        SetCounts(nil)
    elseif msg == "counts on" or msg == "counts off" then
        SetCounts(msg == "counts on")
    elseif msg == "vendor" then
        ns.SetVendor(nil)
    elseif msg == "vendor on" or msg == "vendor off" then
        ns.SetVendor(msg == "vendor on")
    elseif msg:match("^scale%s") then
        ns.SetBagScale(msg:match("^scale%s+(.-)$"))
    elseif msg == "bg" then
        ns.SetBackground(nil)
    elseif msg == "bg on" or msg == "bg off" then
        ns.SetBackground(msg == "bg on")
    elseif msg == "count" then
        ns.SetCountRow(nil)
    elseif msg == "count on" or msg == "count off" then
        ns.SetCountRow(msg == "count on")
    elseif msg == "side" then
        ns.SetPriceSide(nil)
    elseif msg == "side left" or msg == "side right" then
        ns.SetPriceSide(msg == "side right" and "right" or "left")
    elseif msg == "highest" then
        ns.SetHighestOnly(nil)
    elseif msg == "highest on" or msg == "highest off" then
        ns.SetHighestOnly(msg == "highest on")
    elseif msg == "vendortotal" then
        ns.SetVendorTotal(nil)
    elseif msg == "auctiontotal" then
        ns.SetAuctionTotal(nil)
    elseif msg == "auctiontotal on" or msg == "auctiontotal off" then
        ns.SetAuctionTotal(msg == "auctiontotal on")
    elseif msg == "vendortotal on" or msg == "vendortotal off" then
        ns.SetVendorTotal(msg == "vendortotal on")
    elseif msg == "stack" then
        ns.SetStackPrice(nil)
    elseif msg == "stack on" or msg == "stack off" then
        ns.SetStackPrice(msg == "stack on")
    elseif msg:match("^threshold%s") then
        ns.SetThreshold(msg:match("^threshold%s+(.-)$"))
    elseif msg:match("^font%s") then
        ns.SetFontSize(msg:match("^font%s+(.-)$"))
    elseif msg == "coins" then
        ns.SetCoinText(nil)
    elseif msg == "coins text" or msg == "coins icon" or msg == "coins icons" then
        ns.SetCoinText(msg == "coins text")
    elseif msg == "ah" then
        ns.SetAuction(nil)
    elseif msg == "ah on" or msg == "ah off" then
        ns.SetAuction(msg == "ah on")
    elseif msg == "gold" then
        PrintGold()
    elseif msg == "forget" or msg:find("^forget ") then
        ForgetCharacter(raw:match("^%S+%s+(.+)$"))
    elseif msg == "locked" then
        Lock.PrintLocked()
    elseif msg == "unlockall" or msg == "unlockall yes" then
        Lock.UnlockAll(msg == "unlockall yes")
    elseif msg == "mailglow" then
        Mail.SetGlow(nil)
    elseif msg == "mailglow on" or msg == "mailglow off" then
        Mail.SetGlow(msg == "mailglow on")
    elseif msg == "questitems" then
        ns.SetQuestItems(nil)
    elseif msg == "questitems on" or msg == "questitems off" then
        ns.SetQuestItems(msg == "questitems on")
    elseif msg == "gearsets" then
        ns.SetGearSets(nil)
    elseif msg == "gearsets on" or msg == "gearsets off" then
        ns.SetGearSets(msg == "gearsets on")
    elseif msg == "gearlock" then
        ns.SetGearLock(nil)
    elseif msg == "gearlock on" or msg == "gearlock off" then
        ns.SetGearLock(msg == "gearlock on")
    elseif msg == "gearsetdebug" then
        if ns.GearSets then
            for _, line in ipairs(ns.GearSets.DebugLines()) do Print(line) end
        else
            Print("gearsetdebug: GearSets.lua is not loaded")
        end
    elseif msg == "questdebug" then
        if ns.QuestItems then
            for _, line in ipairs(ns.QuestItems.DebugLines()) do Print(line) end
        else
            Print("questdebug: QuestItems.lua is not loaded")
        end
    elseif msg == "totaldebug" then
        if ns.VendorTotal and ns.VendorTotal.DebugLines then
            local ok, lines = pcall(ns.VendorTotal.DebugLines)
            if ok then
                for _, line in ipairs(lines) do Print(line) end
            else
                Print("totaldebug failed: " .. tostring(lines))
            end
        else
            Print("totaldebug: VendorTotal.lua is not loaded")
        end
    elseif msg == "status" then
        PrintStatus()
    elseif msg == "hover" then
        Print(ns.Vendor and ns.Vendor.HoverReport() or "hover: the price labels are not loaded")
    else
        PrintHelp()
    end
end

-- ---------------------------------------------------------------------------
-- Public API: GaarBagsForeverAPI
--
-- For GaarForever, the family hub that puts this addon's options in its own minimap menu.
-- Everything stays here: the settings live in GaarBagsForeverDB and change only through the
-- same functions /gbf uses, so the addon behaves the same with or without the hub.
--
--   version              this addon's version, a string
--   StatusLine()         one short line of state, e.g. "Reverse off · unlocked · moved"
--   MenuEntries()        the options as plain data, for a menu drawn without MenuUtil:
--                        { text, func }, { text, checkbox = true, checked, func } and { divider = true }
--   AddMenuEntries(root) adds the same options to a MenuUtil root or submenu description
--   SetMinimapHidden(b)  runtime only; this addon has no minimap button, so it does nothing
--   IsItemLocked(id)     whether item ID id is locked on this character (GaarMerchantForever uses it)
-- ---------------------------------------------------------------------------

local function StatusLine()
    if not db then return "not loaded yet" end
    return "Reverse " .. OnOff(ReverseOn()) .. " \194\183 " .. (db.locked and "locked" or "unlocked")
        .. " \194\183 " .. (db.position and "moved" or "default position")
        .. " \194\183 counts " .. OnOff(CountsOn())
        .. " \194\183 vendor price " .. OnOff(ns.VendorOn())
        .. " \194\183 scale " .. (ns.BagScale and ns.BagScale.ToPercent(db.bagScale) or 100) .. "%"
        .. " \194\183 price background " .. OnOff(ns.BackgroundOn())
        .. " \194\183 count row " .. OnOff(ns.CountRowOn())
        .. " \194\183 stack price " .. OnOff(ns.StackPriceOn())
        .. " \194\183 vendor total " .. OnOff(ns.VendorTotalOn())
        .. " \194\183 auction total " .. OnOff(ns.AuctionTotalOn())
        .. " \194\183 quest items " .. OnOff(ns.QuestItemsOn())
        .. " \194\183 gear sets " .. OnOff(ns.GearSetsOn())
        .. " \194\183 gear-set auto-lock " .. OnOff(ns.GearLockOn())
        .. " \194\183 only highest price " .. OnOff(ns.HighestOnlyOn())
        .. " \194\183 auction must beat vendor by " .. ns.Threshold() .. "%"
        .. " \194\183 price side " .. ns.PriceSide()
        .. " \194\183 price font " .. ns.FontSize()
        .. " \194\183 coins " .. (ns.CoinTextOn() and "letters" or "icons")
        .. " \194\183 auction price " .. OnOff(ns.AuctionOn())
        .. (ns.Auction and ns.Auction.Available() and " (Auctionator found)" or " (Auctionator not found)")
        .. " \194\183 auto-sort " .. OnOff(db.autoSort)
end

local function MenuEntries()
    if not db then return {} end
    return {
        { text = "Lock position", checkbox = true, checked = function() return db.locked end,
          func = function() SetLocked(not db.locked) end },
        { text = "Reset position & scale", func = ResetPosition },
        { text = "Reverse", checkbox = true, checked = ReverseOn,
          func = function() SetReverse(not ReverseOn()) end },
        { text = "Auto clean-up when bags open", checkbox = true,
          checked = function() return db.autoSort end,
          func = function() SetAutoSort(not db.autoSort) end },
        { text = "Hide Blizzard's own Clean Up button", checkbox = true,
          checked = function() return db.hideNativeButton end,
          func = function() SetNativeHidden(not db.hideNativeButton) end },
        { text = "Item counts in tooltip", checkbox = true, checked = CountsOn,
          func = function() SetCounts(not CountsOn()) end },
        { text = "Bags window scale", slider = true, min = 70, max = 150, step = 10,
          value = function() return ns.BagScale and ns.BagScale.ToPercent(db.bagScale) or 100 end,
          set = function(v) ns.SetBagScale(v) end,
          format = function(v) return v .. "%" end },
        { text = "Vendor price on bag items", checkbox = true, checked = ns.VendorOn,
          func = function() ns.SetVendor(not ns.VendorOn()) end },
        { text = "Auction price on bag items (Auctionator)", checkbox = true, checked = ns.AuctionOn,
          func = function() ns.SetAuction(not ns.AuctionOn()) end },
        { text = "Price background", checkbox = true, checked = ns.BackgroundOn,
          func = function() ns.SetBackground(not ns.BackgroundOn()) end },
        { text = "Count in the middle row (hides Blizzard's)", checkbox = true, checked = ns.CountRowOn,
          func = function() ns.SetCountRow(not ns.CountRowOn()) end },
        { text = "Prices on the right side", checkbox = true, checked = function() return ns.PriceSide() == "right" end,
          func = function() ns.SetPriceSide(ns.PriceSide() == "right" and "left" or "right") end },
        { text = "Show vendor total in bag footer", checkbox = true, checked = ns.VendorTotalOn,
          func = function() ns.SetVendorTotal(not ns.VendorTotalOn()) end },
        { text = "Show auction total in bag footer", checkbox = true, checked = ns.AuctionTotalOn,
          func = function() ns.SetAuctionTotal(not ns.AuctionTotalOn()) end },
        { text = "Only the highest price (vendor or auction)", checkbox = true, checked = ns.HighestOnlyOn,
          func = function() ns.SetHighestOnly(not ns.HighestOnlyOn()) end },
        { text = "Auction must beat vendor by (%)", slider = true, min = 0, max = 100, step = 5,
          value = function() return ns.Threshold() end,
          set = function(v) ns.SetThreshold(v) end,
          format = function(v) return v .. "%" end },
        { text = "Show stack price (off = per item, stack on hover)", checkbox = true, checked = ns.StackPriceOn,
          func = function() ns.SetStackPrice(not ns.StackPriceOn()) end },
        { text = "Price font size", slider = true, min = 8, max = 16, step = 1,
          value = function() return ns.FontSize() end,
          set = function(v) ns.SetFontSize(v) end,
          format = function(v) return tostring(v) end },
        { text = "Coin letters instead of icons", checkbox = true, checked = ns.CoinTextOn,
          func = function() ns.SetCoinText(not ns.CoinTextOn()) end },
        BF.ColorEntry and BF.ColorEntry(BF.ColoredText("Vendor price colour...", ns.LabelColor("vendor")),
            function() return ns.LabelColor("vendor") end,
            function(r, g, b) ns.SetLabelColor("vendor", r, g, b) end) or false,
        BF.ColorEntry and BF.ColorEntry(BF.ColoredText("Auction price colour...", ns.LabelColor("auction")),
            function() return ns.LabelColor("auction") end,
            function(r, g, b) ns.SetLabelColor("auction", r, g, b) end) or false,
        { text = "Reset price colours", func = ns.ResetLabelColors },
        { text = "Cyan ring on items attached to mail", checkbox = true, checked = Mail.GlowOn,
          func = function() Mail.SetGlow(not Mail.GlowOn()) end },
        { text = "Mark quest items (destroy / bank)", checkbox = true, checked = ns.QuestItemsOn,
          func = function() ns.SetQuestItems(not ns.QuestItemsOn()) end },
        { text = "Mark gear-set items", checkbox = true, checked = ns.GearSetsOn,
          func = function() ns.SetGearSets(not ns.GearSetsOn()) end },
        { text = "Auto-lock gear-set items", checkbox = true, checked = ns.GearLockOn,
          func = function() ns.SetGearLock(not ns.GearLockOn()) end },
    }
end

_G.GaarBagsForeverAPI = {
    version = VERSION,
    Intro = function() return INTRO end,
    StatusLine = StatusLine,
    MenuEntries = MenuEntries,
    AddMenuEntries = function(root) BF.RenderMenu(root, MenuEntries(), "GaarBagsForever") end,
    SetMinimapHidden = function() end,
    IsItemLocked = function(id)
        local f = Lock.IsLocked
        return f ~= nil and f(id) and true or false
    end,
}
_G.BetterBagsForeverAPI = _G.GaarBagsForeverAPI -- the name before the folder rename

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

local function BindSavedVariables()
    BF.Migrate("GaarBagsForeverDB", "BetterBagsForeverDB") -- the old folder's settings, once (see Lib.lua)
    if type(GaarBagsForeverDB) ~= "table" then GaarBagsForeverDB = {} end
    db = GaarBagsForeverDB
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = v end
    end
    -- Drop anything older versions saved that this one no longer uses (1.1's "mode", for one).
    for k in pairs(db) do
        if not SAVED_KEYS[k] then db[k] = nil end
    end
    if type(db.reverse) ~= "boolean" then db.reverse = false end
    if type(db.showCounts) ~= "boolean" then db.showCounts = true end
    if type(db.autoSort) ~= "boolean" then db.autoSort = true end
    if type(db.vendorPrice) ~= "boolean" then db.vendorPrice = true end
    if type(db.auctionPrice) ~= "boolean" then db.auctionPrice = true end
    if type(db.priceBackground) ~= "boolean" then db.priceBackground = true end
    -- 1.21.0 (count row on by default) was never released: Blizzard's own count is the default, set once.
    if not db.countRowMigrated then db.countRow = false; db.countRowMigrated = true end
    if type(db.countRow) ~= "boolean" then db.countRow = false end
    if ns.Vendor then db.priceFontSize = ns.Vendor.ClampSize(db.priceFontSize) end
    if type(db.coinText) ~= "boolean" then db.coinText = true end
    if type(db.stackPrice) ~= "boolean" then db.stackPrice = true end
    if type(db.highestOnly) ~= "boolean" then db.highestOnly = true end
    if type(db.vendorTotal) ~= "boolean" then db.vendorTotal = true end
    if type(db.auctionTotal) ~= "boolean" then db.auctionTotal = true end
    if type(db.questItems) ~= "boolean" then db.questItems = true end
    if type(db.gearSets) ~= "boolean" then db.gearSets = true end
    if type(db.gearLock) ~= "boolean" then db.gearLock = true end
    db.ahThreshold = ns.Threshold()
    if db.priceSide ~= "left" and db.priceSide ~= "right" then db.priceSide = "left" end
    if ns.Vendor and ns.Auction then
        db.vendorColor = ns.Vendor.SanitizeColor(db.vendorColor, ns.Vendor.DEFAULT_COLOR)
        if ns.Auction.IsOldDefault(db.auctionColor) then db.auctionColor = nil end   -- the pre-1.19 default (light blue)
        db.auctionColor = ns.Vendor.SanitizeColor(db.auctionColor, ns.Auction.DEFAULT_COLOR)
    end
    db.bagScale = ns.BagScale and ns.BagScale.Sanitize(db.bagScale) or 1
    if type(db.mailGlow) ~= "boolean" then db.mailGlow = true end
    if db.inventory ~= nil and type(db.inventory) ~= "table" then db.inventory = nil end
    -- Characters recorded before the rename, when the bridge folder is installed (since 1.13.2).
    pcall(Keys.Consolidate)   -- the saved realm keys first, so the newer data wins over the old DB
    pcall(Keys.MergeOld)
    pcall(Keys.Consolidate)
    local pos = db.position
    if pos ~= nil and (type(pos) ~= "table" or type(pos.x) ~= "number" or type(pos.y) ~= "number") then
        db.position = nil
    end
end

-- Per character: the item locks (since 1.9).
local function BindCharacterVariables()
    BF.Migrate("GaarBagsForeverCharDB", "BetterBagsForeverCharDB") -- the old folder's settings, once (see Lib.lua)
    if type(GaarBagsForeverCharDB) ~= "table" then GaarBagsForeverCharDB = {} end
    charDB = GaarBagsForeverCharDB
    local clean = {}
    if type(charDB.lockedItems) == "table" then
        for id, v in pairs(charDB.lockedItems) do
            if type(id) == "number" and id > 0 and (v == true or type(v) == "string") then clean[id] = v end
        end
    end
    charDB.lockedItems = clean
    for k in pairs(charDB) do
        if k ~= "lockedItems" then charDB[k] = nil end
    end
end

local events = CreateFrame("Frame")
if ns.Vendor then ns.Vendor.IsOn = ns.VendorOn end
if ns.Auction then ns.Auction.IsOn = ns.AuctionOn end
if ns.Vendor then
    ns.Vendor.BackgroundOn = ns.BackgroundOn
    ns.Vendor.CountRowOn = ns.CountRowOn
    ns.Vendor.StackPrice = ns.StackPriceOn
    ns.Vendor.HighestOnly = ns.HighestOnlyOn
    ns.Vendor.Threshold = ns.Threshold
    ns.Vendor.Side = ns.PriceSide
    ns.Vendor.CoinText = ns.CoinTextOn
    ns.Vendor.GetFontSize = function() return ns.FontSize() end
end
if ns.VendorTotal then ns.VendorTotal.IsOn = ns.VendorTotalOn; ns.VendorTotal.AuctionIsOn = ns.AuctionTotalOn; ns.VendorTotal.IsLocked = Lock.IsLocked end
-- The footer totals read every carried bag (also Forever's fifth bag slot, which has its own window).
if ns.VendorTotal then ns.VendorTotal.Containers = CarriedContainers end
if ns.Vendor then ns.Vendor.GetColor = function() return { ns.LabelColor("vendor") } end end
if ns.Auction then ns.Auction.GetColor = function() return { ns.LabelColor("auction") } end end
if ns.QuestItems then
    ns.QuestItems.IsOn = ns.QuestItemsOn
    ns.QuestItems.InCombat = InCombat
    ns.QuestItems.Blocked = Blocked
    ns.QuestItems.Containers = function()
        local list = CarriedContainers()
        if bankOpen then
            for _, id in ipairs(BankContainers()) do list[#list + 1] = id end
        end
        return list
    end
end
if ns.GearSets then
    ns.GearSets.IsOn = ns.GearSetsOn
    ns.GearSets.LockOn = ns.GearLockOn
    ns.GearSets.InCombat = InCombat
    ns.GearSets.Blocked = Blocked
    if ns.QuestItems then ns.GearSets.Containers = ns.QuestItems.Containers end
end
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("BAG_UPDATE")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("ITEM_LOCK_CHANGED")
-- The inventory events, each checked: a name this client does not know is skipped, not raised.
for _, name in ipairs({ "PLAYER_MONEY", "PLAYER_EQUIPMENT_CHANGED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
                        "PLAYERBANKSLOTS_CHANGED", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED",
                        "MERCHANT_SHOW", "MERCHANT_CLOSED", "MERCHANT_UPDATE", "CURSOR_CHANGED",
                        "MAIL_SEND_INFO_UPDATE", "MAIL_SEND_SUCCESS", "MAIL_FAILED",
                        -- the destroy / auction / trade blocks (since 1.12)
                        "DELETE_ITEM_CONFIRM", "TRADE_SHOW", "TRADE_CLOSED", "TRADE_PLAYER_ITEM_CHANGED",
                        "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "NEW_AUCTION_UPDATE" }) do
    pcall(events.RegisterEvent, events, name)
end

-- Inventory events. Every one only marks a source and schedules a read; nothing here can raise.
local function OnInventoryEvent(event)
    if event == "BAG_UPDATE_DELAYED" then
        QueueScan("bags")
        if bankOpen then QueueScan("bank") end
    elseif event == "BAG_UPDATE" or event == "PLAYERBANKSLOTS_CHANGED" then
        if bankOpen then QueueScan("bank") end
    elseif event == "PLAYER_MONEY" then
        UpdateGold()
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        QueueScan("equipped")
    elseif event == "BANKFRAME_OPENED" then
        bankOpen = true
        QueueScan("bank")
    elseif event == "BANKFRAME_CLOSED" then
        -- One last read of whatever is still waiting, while the bank is still readable.
        if pendingScan.bank and not InCombat() then
            pendingScan.bank = nil
            local rec = PlayerRecord()
            if rec then pcall(ScanBank, rec) end
        end
        bankOpen = false
        pendingScan.bank = nil
    elseif event == "MAIL_SHOW" then
        mailOpen = true
        ScanMail()
    elseif event == "MAIL_INBOX_UPDATE" then
        ScanMail()
    elseif event == "MAIL_CLOSED" then
        mailOpen = false
    end
end

local INVENTORY_EVENTS = {
    BAG_UPDATE = true, BAG_UPDATE_DELAYED = true, PLAYERBANKSLOTS_CHANGED = true, PLAYER_MONEY = true,
    PLAYER_EQUIPMENT_CHANGED = true, BANKFRAME_OPENED = true, BANKFRAME_CLOSED = true,
    MAIL_SHOW = true, MAIL_INBOX_UPDATE = true, MAIL_CLOSED = true,
}

-- Item lock events: the padlocks follow the bags, the guards follow the merchant and the cursor.
local LOCK_REFRESH_EVENTS = {
    BAG_UPDATE = true, BAG_UPDATE_DELAYED = true, ITEM_LOCK_CHANGED = true, PLAYERBANKSLOTS_CHANGED = true,
    BANKFRAME_OPENED = true,
}

local function OnLockEvent(event)
    if event == "MERCHANT_SHOW" then
        pcall(Lock.HookFrames)
        Lock.SetMerchantOpen(true)
    elseif event == "MERCHANT_CLOSED" then
        if Lock.MerchantOpen() then Lock.SetMerchantOpen(false) end
    elseif event == "MERCHANT_UPDATE" then
        Lock.QueueSoldCheck()
    elseif event == "CURSOR_CHANGED" then
        if Lock.MerchantOpen() then Lock.UpdateMerchantGuard() end
    elseif LOCK_REFRESH_EVENTS[event] then
        if event == "BANKFRAME_OPENED" then pcall(Lock.HookFrames) end
        if event == "BAG_UPDATE_DELAYED" then Lock.QueueSoldCheck() end
        Lock.Refresh()
    end
end

events:SetScript("OnEvent", function(_, event, arg1)
    if INVENTORY_EVENTS[event] and db and playerName then
        pcall(OnInventoryEvent, event)
    end
    if charDB then
        pcall(OnLockEvent, event)
        pcall(Mail.OnEvent, event)
        pcall(Block.OnEvent, event, arg1)
    end
    if event == "BAG_UPDATE" or event == "BAG_UPDATE_DELAYED" or event == "ITEM_LOCK_CHANGED" then
        OnBagActivity()
    elseif event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
            BindSavedVariables()
            BindCharacterVariables()
            HookTooltips()
            HookBlizzard()
        elseif db and not frameHooked then
            -- In case the bag frames arrive with a Blizzard addon loaded after us.
            HookBlizzard()
        elseif db then
            pcall(Lock.HookFrames)
        end
    elseif event == "PLAYER_LOGIN" then
        if db then
            -- Each on its own: one failing must not keep the others (the gold above all) from running.
            pcall(HookBlizzard)
            pcall(HookMoneyFrames)
            pcall(InitInventory)
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        SetCombatLook(true)
        if cleanupRun then StopRun(StopMessage(cleanupRun, "combat.")) end
    elseif event == "PLAYER_REGEN_ENABLED" then
        SetCombatLook(false)
        ScheduleScans()
        if pendingApply then
            pendingApply = false
            ApplyPosition()
            LayoutSearchRow()
        end
        ns.ApplyBagScale()
    end
end)

SLASH_GAARBAGSFOREVER1 = "/gbf"
SLASH_GAARBAGSFOREVER2 = "/gaarbagsforever"
SLASH_GAARBAGSFOREVER3 = "/bbf" -- the command before the Gaar rename
SLASH_GAARBAGSFOREVER4 = "/betterbagsforever"
SlashCmdList.GAARBAGSFOREVER = OnSlash
