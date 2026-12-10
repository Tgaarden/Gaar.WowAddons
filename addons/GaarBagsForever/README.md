# GaarBagsForever

Part of the **Gaar…Forever** suite — [see all addons](https://www.curseforge.com/wow/addons/gaarforever).

> Formerly **BetterBagsForever**. The folder is now `GaarBagsForever` as well; settings from the old Better…Forever names were migrated up to this version (the old settings-bridge folder is no longer shipped and can be deleted). The command is
> now `/gbf` (`/gaarbagsforever`); the old `/bbf` and `/betterbagsforever` still work.
> CurseForge: https://www.curseforge.com/wow/addons/gaarbagsforever

A small standalone addon for the WoW Forever client (`_classic_beta_`, interface 16001). It
improves Blizzard's own **Combined Backpack** (`ContainerFrameCombinedBags`) and, since 1.7,
shows how many of an item and how much gold your other characters on the same realm have.
Since 1.31 quest items get a red (destroy) or green (bank; blue up to 1.31.0) ring when the optional QuestieDB library is installed. Since 1.9 you can lock items so a merchant can never get them, since 1.11 they cannot be mailed either, and since 1.12 they cannot be destroyed, auctioned or traded. It needs GaarForever, the family hub, and no other addon or library.

## Right-click menu

Right-click the Combined Backpack's round bag portrait (top-left) to open this addon's menu (the same options as the GaarForever hub menu).

## What it does

- **Movable bags.** Drag the title bar, or Alt-drag any empty part of the frame (item slots keep
  their normal drag). The position is saved in `GaarBagsForeverDB` and put back every time
  Blizzard re-anchors the bags, which it does whenever a bag opens, closes or changes size. It is
  stored in UIParent units, so it holds when Blizzard rescales the bags to fit the screen, and it
  is clamped to the screen.
- **Clean Up Bags on the left.** On Forever the native button (`BagItemAutoSortButton`) ends up
  hidden under the bag slot icons right of the search box. A copy of it, with the same broom art
  and the same tooltip (Blizzard's `BAG_CLEANUP_BAGS` title and `BAG_CLEANUP_BAGS_DESCRIPTION`),
  sits left of the search box; the search box moves right and narrows by the same amount, so its
  right end stays where it was. It is greyed out in combat and refuses with a short message there.
- **What a clean-up does.** A left-click always starts with exactly what Forever's own button
  does: it plays the sort sound and calls `C_Container.SortBags()`. Blizzard decides where every
  item goes.
- **Auto clean-up (since 1.8, on by default).** When you open your bags, the same clean-up as the
  button runs by itself (including Reverse, if on). It only triggers on the bag window's `OnShow`,
  never on bag events, so it cannot loop, and it is skipped for the bank, in combat, while a
  clean-up is running, and when an item is locked or on the cursor. Turn it off with
  `/gbf autosort off`; saved in `GaarBagsForeverDB.autoSort`.
- **Reverse (optional, off by default).** Right-click the button (or `/gbf reverse`) to turn it
  on or off; it is saved in `GaarBagsForeverDB.reverse` and the tooltip shows the current
  value. With Reverse on and the Combined Backpack in use, a left-click waits for Blizzard's sort
  to settle and then mirrors the whole visible order: the last slot on screen trades places with
  the first, the second-to-last with the second, and so on. Empty slots count too, so a block of
  empty slots ends up mirrored as well. After Blizzard's Standard sort that puts the Hearthstone
  (last slot) first and whatever was first in the last slot.

  | View | Reverse | Left-click |
  |---|---|---|
  | Separate bags | either | Sound + `SortBags()`, nothing else |
  | Combined Backpack | off | Sound + `SortBags()`, nothing else |
  | Combined Backpack | on | Sound + `SortBags()`, then the whole visible order mirrored |

  How it works:
  - *Waiting:* Blizzard's sort counts as finished once no `BAG_UPDATE`, `BAG_UPDATE_DELAYED` or
    `ITEM_LOCK_CHANGED` has arrived for about 0.35 s and no carried slot is locked. After about
    15 s it gives up with a message and moves nothing.
  - *Reading the order:* from the screen. The visible item buttons of `ContainerFrameCombinedBags`
    are mapped to bag and slot (`GetBagID()`, `GetID()`) and sorted top to bottom, then left to
    right, using their effective scale. Only the backpack and bags 1-4 count; the keyring, the
    bank, hidden buttons and specialty bags (soul, quiver, ammo, profession) are left out.
  - *Mirroring:* slot i pairs with slot N+1-i. Pairs that are both empty or hold the same item are
    skipped (nothing visible would change, and stacks can never merge). Every other pair is one
    `C_Container.PickupContainerItem` on each slot: a move into an empty slot or a swap.
  - *One burst (since 1.5):* no two pairs share a slot, so the moves do not depend on each other
    and all of them go out in one burst, without waiting for the server between them: up to 10
    pairs per frame, the rest in the next frames. Both slots are re-read right before each move,
    and the cursor has to be empty after every pair or the burst ends there. Then a verify pass
    waits until none of the slots is locked (about 3 s at most), re-reads them, and gives any
    pair that did not end up mirrored another burst, up to three more rounds. It prints
    `Reversed (N swaps).` at the end, or how many pairs could not be swapped. Version 1.4 made
    one move per 0.05 s and waited for the server after each one, plus about 1 s before the
    first, so the same bags now take a fraction of the time.
  - *Stops* on combat (checked before every pair), `/gbf stop`, something on the cursor that the addon did not pick up, the
    client refusing a move repeatedly, the bags changing underneath, or a safety limit. The
    cursor is cleared only when it holds the addon's own item.
- **Item counts in tooltips (since 1.7, on by default).** Every item tooltip - bags, bank, chat
  links, vendor, auction house and so on - gets one line per character on this realm that has the
  item, the character you are playing first and the rest alphabetically, the name in its class
  colour:

      Dru: 12 (bags 10 · bank 2)
      Alt: 3 (mail 3)
      Total: 15

  Sources with nothing in them are left out. `Total` appears when more than one character has the
  item, or when the one character has it in more than one place. Turn it off with `/gbf counts off`
  or the **Item counts in tooltip** checkbox in the GaarForever hub.
- **Vendor price on the item buttons (since 1.14, on by default).** Every bag, bank and Combined
  Backpack item with a sell value shows the price of ONE item in the bottom-left corner of its
  button: the largest coin only, rounded down, followed by its coin icon (`1g`, `35s`, `8c`). Items
  without a sell price show nothing; an item that is not cached yet gets its price as soon as the
  client delivers it. Hover a stack and both price labels on that button show the value of the whole stack (per-unit price times the count) until the mouse leaves. The game's own tooltip already shows the stack total, so Bags adds no tooltip line. Turn it off with `/gbf vendor off` or the
  **Vendor price on bag items** checkbox in the bags menu. The labels and the backdrop live on a mouse-transparent overlay frame on each item button. Lives in `VendorPrice.lua`.
- **Auction price on the item buttons (since 1.15, on by default).** The top-left corner of every item
  button shows the lowest buyout per item (largest coin only, same format and colours as the vendor
  price), read from the **Auctionator** addon's public API. It is drawn dimmed when Auctionator has not seen the
  item in the auction house for more than 3 days, and nothing is shown for items without a price or for
  soulbound items. **Auctionator is an optional dependency**: without it the feature silently shows
  nothing. The display refreshes when Auctionator's data updates and when the auction house closes. Turn it
  off with `/gbf ah off` or the **Auction price on bag items (Auctionator)** checkbox in the bags menu.
  Lives in `AuctionPrice.lua`.
- **Readable price labels (since 1.17, rows and font size since 1.22).** The auction price is at the top-left of every
  item button and the vendor price below it; one dark backdrop covers the whole button (alpha 0.5, 0.65 while you hover a
  stack). By default Blizzard's own stack count stays at the bottom-right and the vendor price sits in the MIDDLE row
  (nothing at the bottom-left). **Count in the middle row (hides Blizzard's)** (`/gbf count on|off`, default OFF) switches to
  three rows: auction on top, our own count in the middle (only for a stack; Blizzard's count is set to alpha 0) and the
  vendor price at the bottom. **Show stack price** (`/gbf stack on|off`, since 1.23.0, default ON): both prices show the value of the
  whole stack (per item x count; a single item just its price) and hovering only darkens the backdrop. OFF = the price of one item,
  and hovering a stack switches the two prices to the value of the whole stack. With it ON only the stack strings are measured for
  the font size; OFF measures the longer of per-unit and stack, so the size is the same in normal and hover mode.
  **Only the highest price (vendor or auction)** (`/gbf highest on|off`, since 1.24.0, default ON): only the larger of the two
  prices is shown (as displayed: both use the same stack multiplier), in the top row, in its own colour; a tie shows the vendor price;
  an unknown auction price shows the vendor price, a missing vendor price the auction price; if a value is hidden by the client
  both are shown. The font size then counts only the rows actually shown. OFF shows both.
  **Prices on the right side** (`/gbf side left|right`, since 1.25.0, default left): all price labels and the count row are mirrored to
  the right edge, right-justified (top, middle and bottom rows as on the left). Blizzard's count is bottom-right, so on the right the
  rows must fit above it. The backdrop is unchanged.
  The price labels ignore the button's own alpha (since 1.26.0: the search filter and the like fade the icon, not the prices), and the font
  uses OUTLINE instead of THICKOUTLINE at size 11 and below so small glyphs keep their fill.
  **Hover total (since 1.27.0):** while you hover a bag item (bags and reagent bag, not the bank), its labels show the price times the TOTAL count of
  that item in your bags (`C_Item.GetItemCount(id, false)`, e.g. a stack of 20 worth 16s with 55 in the bags shows 44s), in both stack-price modes;
  with the count row on, the middle row shows the total (`55`). Bank buttons keep the stack value. The counts are cached per item until
  `BAG_UPDATE_DELAYED`, and the font size is measured on the larger hover strings so it is the same in normal and hover mode.
  **Price font size** (8-16, `/gbf font <8-16>`, default 12) is the MAXIMUM: each button uses one size for all its
  labels, the same in normal and hover mode: the largest up to your choice at which the longer of the per-unit and
  stack strings fits the button's width minus 4 and the rows fit (three rows: the height minus 4; two rows: the band from
  the top to the middle row, so the text stays clear of Blizzard's count), never below 8. The outline is always thick.
  Other settings, in the bags menu and the hub settings: **Price background** (`/gbf bg on|off`, default on) and
  **Coin letters instead of icons** (`/gbf coins text|icon`, default letters: `2s`, `69c`, `1g`, the number in the label colour
  and only the letter in the coin's colour: g gold ffd700, s silver c7c7cf, c copper eda55f; off = the coin icons). The vendor price is white and the auction price
  orange (ff9933) by default; change either with **Vendor price colour...** / **Auction price colour...** (**Reset price
  colours** puts them back; a saved light-blue 66ccff from 1.18 and older counts as the old default and moves to the
  orange). A stale auction price (older than 3 days) uses your auction colour, desaturated and dimmed.
  Since 1.18.6 the hover is switched on two ways: by the item button's own mouse-over (HookScript
  OnEnter/OnLeave) and by the item tooltip (when GameTooltip shows a bag item and its owner is that button;
  it ends when the tooltip hides and the mouse has left the button). The overlay is checked on every redraw:
  no mouse (motion and clicks pass through to the button) and above the button. `/gbf hover` tells what the
  hover saw last.
  **Vendor total in the bag footer** (`/gbf vendortotal on|off`, since 1.29.0, default on, checkbox "Show vendor total in bag footer"): "Sell to vendor: 1g 23s 45c" on the LEFT of the Combined Backpack's bottom bar, level with your money on the right, same font and coin icons (label gold, value white). It is the sum of vendor sell price x stack count over every slot of the bags shown in that window (backpack, bags 1-4, and the reagent bag only if that window holds it; bank not included; items without a sell price count 0; locked items (padlock, manual or gear-set) are left out since 1.34.0, also from the auction total; a padlock or gear-set change redraws the totals and tooltip at once since 1.34.1). Hover it for the split (junk / other items) and the top 5 items by value; the number is what a merchant pays. Updates on bag changes and when item data arrives (throttled to 0.2 s).
  **Auction total in the bag footer** (`/gbf auctiontotal on|off`, since 1.30.0, default on, checkbox "Show auction total in bag footer", needs Auctionator): the same footer shows "Sell to vendor: 1g 68s 67c (AH 5g 12s 30c)", the AH part in your auction colour; with only the auction total on it reads "Sell on auction: 5g 12s 30c". It is Auctionator's price per item x stack count over the sellable items: bound items are skipped, items without an AH price count 0 (both are counted in the tooltip, which also lists the top 5). Without Auctionator the AH part is left out. If the footer gets crowded the labels shorten ("Vendor: ... (AH ...)", "AH: ...") and the AH value drops to its largest coin.

  **Auction must beat vendor by (%)** (`/gbf threshold <0-100>`, since 1.28.0, default 20, slider in the menu, step 5): in only-highest mode the auction label wins only when auction > vendor x (1 + threshold/100), since the auction house takes a cut; otherwise the vendor label is shown. Vendor 0/unknown: auction always wins when present.

- **Bags window scale (since 1.16).** The right-click portrait menu has a **Bags window scale** submenu
  (70% to 150% in steps of 10) and the GaarForever hub settings a slider for it; `/gbf scale <50-200>`
  sets any percentage. The window's top-left corner stays where it is, and the scale is saved in
  `GaarBagsForeverDB.bagScale`. It is applied outside combat only (in combat it waits for combat to
  end). The Combined Backpack and the separate bag frames (the reagent bag, bags when the Combined Backpack is off, bank bags, which use the same frames) share the one scale; the separate frames are re-scaled after Blizzard lays them out (we never call its layout code), so their stacking may look slightly different from Blizzard's. `/gbf reset` and **Reset position & scale** put position and scale back. Lives in
  `BagScale.lua`.
- **Gold across characters (since 1.7).** Hover the gold amount in the bag window (the Combined
  Backpack, or the backpack when the bags are separate) for every character's gold on this realm
  and the total. `/gbf gold` prints the same to chat, then the other realms' characters and what
  the hover found (see below). Clicking the coins still does what it always did.
  Since 1.13.2 the hover no longer hangs on one frame layout: every frame inside the money frame
  is hooked (coin buttons a level deeper, a money frame without a global name), and a light poll
  (every 0.1 s, out of combat) shows the gold when the mouse is over the money frame even if no
  frame there takes the mouse. Characters recorded before the Better -> Gaar rename were migrated from
  `BetterBagsForeverDB` up to this version (the old bridge folder is no longer shipped).
- **What is counted, and when it is read.** Only the character you are logged in as is ever read,
  so a character shows up once it has logged in with 1.7. Each character's record is kept
  account-wide, per realm, and only the current realm is ever shown (both factions).

  | Source | What | Read |
  |---|---|---|
  | bags | Backpack and the bag slots, plus the keyring on a client that has one | At login and after bag changes (`BAG_UPDATE_DELAYED`, coalesced over 0.5 s) |
  | bank | The character bank: its bank tabs on Forever, or the bank and bank bags on an older client | Only while the bank is open (`BANKFRAME_OPENED`, `PLAYERBANKSLOTS_CHANGED`, `BAG_UPDATE`). Otherwise the last scan is kept |
  | equipped | The 19 equipment slots, ranged included | At login and on `PLAYER_EQUIPMENT_CHANGED` |
  | mail | Every attachment in the inbox, stacks counted | Only while the mailbox is open (`MAIL_SHOW`, `MAIL_INBOX_UPDATE`). Otherwise the last scan is kept |
  | gold | The character's money | At login and on `PLAYER_MONEY` |

  Not counted: the warband/account bank (it belongs to every character, not one), the bags sitting
  in the bag slots themselves, the classic ammo slot (it only points at ammo that is already in a
  bag, so counting it would count the ammo twice), the guild bank, and items on the auction house.
  So the bank and mail lines are as fresh as that character's last visit to the bank or the
  mailbox. While either is open, every change is read again. Mail sent to a character shows up in
  the counts only once that character has opened its mailbox, and letters beyond what the inbox
  shows at once (more than 50) are not seen until they are shown.

  The scans are plain reads, never in combat: one that falls in combat waits for it to end.
  Everything is stored by item id, so the saved file stays small:
  `GaarBagsForeverDB.inventory[realm][name] = { class, faction, gold, bags = { [itemID] = count },
  bank, equipped, mail, bankScanned, mailScanned }` (the two `...Scanned` values are `time()`).
- **Do-not-sell item lock (since 1.9).** **Alt + left-click** an item in your bags to lock it;
  Alt + left-click it again to unlock it. Chat says `<item> locked` or `<item> unlocked`. The lock
  is per item ID, so every copy of that item is locked, and it is kept per character in
  `GaarBagsForeverCharDB.lockedItems[itemID]`. Alt-click only toggles the lock: it never picks
  the item up or uses it. A locked item shows a small padlock in the bottom-left corner of its
  slot (the stack count stays bottom-right), in every bag window the addon covers: the Combined
  Backpack, the separate bags (`ContainerFrame1`-`13`, which includes the bank bags) and the
  bank's own slots (`BankPanel` on Forever, `BankFrameItemN` on an older client). The padlock
  follows the items when they move, a bag opens, a clean-up runs or the bags change
  (`BAG_UPDATE`, `BAG_UPDATE_DELAYED`, `ITEM_LOCK_CHANGED`, the frames' `OnShow` and
  `UpdateItems`). The art is the first of these the client has: the atlas `Padlock`, the atlas
  `AdventureMapIcon-Lock`, `Interface\PetBattles\PetBattle-LockIcon`,
  `Interface\Buttons\LockButton-Locked-Up` (`/gbf status` says which one is used).

  While a merchant is open, a locked item cannot be sold:

  | How you would sell it | What happens |
  |---|---|
  | Right-click it in the bags | A guard of the addon's own sits over the slot and takes the right-click, so Blizzard's click (which would sell) never runs. Chat: `<item> is locked - Alt-click to unlock`. Left clicks and drags still go through to the item, so you can move it, and its tooltip still shows |
  | Pick it up and drop it on the merchant | While the cursor holds a locked item, a guard covers the merchant window. Dropping or clicking there prints the same message and puts the item back in its slot (`ClearCursor()`) |
  | Blizzard's Sell Junk button | While a locked grey item sits in a bag that a junk sale would empty, a guard covers the button and says which item is in the way. Unlock it, or move it to a bag set to "Don't sell junk from this bag" |
  | Anything else (another addon, say) | Safety net: if within 3 s the item's count in the bags drops *and* a new buyback entry of that item and stack size appears, it is bought back once (`BuybackItem`) and chat says so. If that fails, chat tells you to buy it back on the Buyback tab |

  On a client that cannot let left clicks pass through a frame (`SetPassThroughButtons`), the
  slot guard takes the left button too while a merchant is open: Alt-click still unlocks, a plain
  left-click only prints the message. `/gbf locked` lists the locked items as links and
  `/gbf unlockall yes` unlocks all of them. The addon has no junk selling of its own.
- **Locked items cannot be mailed (since 1.11, always on).** While the mailbox is open, a locked
  item that lands in a Send Mail attachment slot is taken off again and goes back to its bag
  slot, however it got there: drag-and-drop, a right-click in the bags with the Send tab open,
  or another addon. Chat says `<item> is locked - it cannot be mailed. Alt-click to unlock.` and
  a popup with an OK button says the same (no popup in combat; the chat line still comes).

  How: `MAIL_SEND_INFO_UPDATE`, `hooksecurefunc("SendMailFrame_Update")` and every padlock
  refresh schedule a scan one frame later. It reads `GetSendMailItem` / `GetSendMailItemLink`
  for every slot up to `ATTACHMENTS_MAX_SEND` (12 if missing), and each attachment whose item ID
  is locked is taken off with `ClickSendMailItemButton(index, true)`. If that leaves it attached
  on this client, the slot is clicked once more (which picks the item up) and `ClearCursor()`
  puts it back in its bag slot; an item of ours is never left on the cursor. A locked attachment
  still there after three scans in a row gets one chat line asking you to take it off by hand.
  There is no check on `SendMail` itself: a post-hook runs only after the mail has gone, and the
  scan has already run by the time you can click Send.
- **Locked items cannot be destroyed, auctioned or traded (since 1.12, always on).** Each block
  ends like the mail block: one chat line, `<item> is locked - it cannot be <action>. Alt-click
  to unlock.`, and one OK popup, `<item> is locked (do-not-sell) and cannot be
  destroyed|auctioned|traded|mailed. Alt-click it in your bags to unlock.` (one shared
  `StaticPopupDialogs.GAARBAGSFOREVER_LOCKED`, mail included; no popup in combat, the chat line
  still comes). One attempt seen by two paths gives one message (same action and item within
  1.5 s).

  | Way out | What happens | Guaranteed / best effort |
  | --- | --- | --- |
  | Destroy: drop it from the bags on the world | `DELETE_ITEM_CONFIRM` and `hooksecurefunc("StaticPopup_Show")` see Blizzard's `DELETE_ITEM` / `DELETE_GOOD_ITEM` / `DELETE_QUEST_ITEM` / `DELETE_GOOD_QUEST_ITEM` popup while the item is still on the cursor (`GetCursorInfo`). A locked item goes back to its bag slot with `ClearCursor()`, and the delete popup is closed with `StaticPopup_Hide` (again one frame later, in case the popup came after the event) | Guaranteed once the cursor is empty: the popup's Delete / OK button calls `DeleteCursorItem()`, which then has nothing to delete, even if the popup could not be hidden. Not covered: a macro or addon that calls `DeleteCursorItem()` directly, with no popup. `DeleteCursorItem` cannot be stopped, and a post-hook would only run after the item is gone, so there is none |
  | Auction house sell slot | Classic `AuctionFrame`: `NEW_AUCTION_UPDATE` (and `CURSOR_CHANGED`) checks `GetAuctionSellItemInfo()` one frame later; a locked item is picked up with `ClickAuctionSellItemButton()` (only with an empty cursor) and put back with `ClearCursor()`. Retail-engine `AuctionHouseFrame`: `hooksecurefunc` on `ItemSellFrame` / `CommoditiesSellFrame` `SetItem`; one frame later the frame's `GetItem()` location is read (`C_Item.GetItemID` / `GetItemLink`), and a locked item is cleared with the frame's `ClearItem`, or `SetItem(nil)`. Whichever UI the client has is used | Best effort, one frame after the item lands, before Post / Create Auction can be clicked (an empty slot disables it). The post functions themselves are not hooked, so another addon that posts directly is not stopped |
  | Trade window | `TRADE_SHOW`, `TRADE_PLAYER_ITEM_CHANGED` and `CURSOR_CHANGED` scan `GetTradePlayerItemLink(i)` for slots 1..`MAX_TRADE_ITEMS` one frame later, except the "Will not be traded" slot (`TRADE_ENCHANT_SLOT`, 7: the item stays yours, so a locked item can still be enchanted). A locked item is picked up with `ClickTradeButton(i)` (only with an empty cursor), put back with `ClearCursor()`, and the slot is read again | Best effort, one frame after the item lands; changing a slot clears both sides' accept, and `AcceptTrade` needs your click |

  No loops: clearing an item fires the same events again, but then nothing locked is left. A
  locked item still in place after three checks in a row gets one chat line asking you to take
  it off by hand. Not blocked: guild bank deposits (no guild bank in 1-60 content), splitting,
  equipping, the bank, disenchanting and prospecting (not in 1-60).
- **Cyan ring on attached items (since 1.11, on by default).** While the Send tab has
  attachments, every bag slot whose item is attached gets a pulsing cyan ring, the same kind of
  ring as GaarBarsForever's orange low-rank ring (`Interface\Buttons\UI-ActionButton-Border`,
  additive blend, 1.8x the button, alpha pulse). It goes away when the attachment is taken off,
  the mail is sent (`MAIL_SEND_SUCCESS`) or the mailbox closes (`MAIL_CLOSED`). Turn it off with
  `/gbf mailglow off`; saved in `GaarBagsForeverDB.mailGlow`.

  Which slot: the client does not say which bag slot an attachment came from, so it is worked
  out from the bags. An attached item stays in its slot, locked (greyed), until the mail goes.
  Each attachment claims one locked slot of the carried bags with the same item ID: first one
  with the same stack size, then any. The stack on the cursor is locked too; when
  `C_Cursor.GetCursorItem` says which slot it came from, that slot is left out, otherwise one
  slot of that item is held back. So two locked stacks of the same item with only one attached
  give one ring, not two (with two identical stacks it may sit on the twin). It is worked out
  from scratch on every refresh (`MAIL_SEND_INFO_UPDATE`, `BAG_UPDATE_DELAYED`,
  `ITEM_LOCK_CHANGED`, `CURSOR_CHANGED`, a bag window opening), so it never goes stale.
- **Gear-set rings (since 1.32.0, on by default; ring look since 1.36.0).** Menu checkbox "Mark gear-set items", `/gbf gearsets on|off`,
  saved in `GaarBagsForeverDB.gearSets`. An item in the bags (or the bank while open) that belongs to an Equipment
  Manager set (`C_EquipmentSet`) gets a deep orange ring in the quest-item ring look (since 1.36.0: an own frame, ADD-blended `UI-ActionButton-Border` at 1.8x the slot, two stacked layers, static; colour/layers are `G.COLOR` / `G.LAYERS` in GearSets.lua; a quest ring wins) and a tooltip line
  "Gear set: Tank, PvP". Detection: `GetItemLocations` decoded with `EquipmentManager_UnpackLocation` (exact slot),
  plus `GetItemIDs` matched by item ID (union, every set, equipped or not). Rebuilt on `EQUIPMENT_SETS_CHANGED`, `PLAYER_EQUIPMENT_CHANGED`,
  `BAG_UPDATE_DELAYED`, `PLAYER_ENTERING_WORLD`. Without the API nothing happens; `/gbf gearsetdebug` says why.
- **Gear-set auto-lock (since 1.33.0, on by default).** Menu checkbox "Auto-lock gear-set items", `/gbf gearlock on|off`,
  saved in `GaarBagsForeverDB.gearLock`. Items in any Equipment Manager set count as locked (the same padlock and
  the same protection as an Alt-click lock: never sold, mailed, auctioned, traded or destroyed) for as long as they
  belong to a set. It is virtual: nothing is written to the saved lock list, the item unlocks by itself when it leaves
  all sets (unless it also has a manual lock), and Alt-click cannot remove it ("is locked: in gear set Tank"). The
  tooltip line reads "Gear set: Tank (locked)". Needs "Mark gear-set items" on; without `C_EquipmentSet` nothing happens.
- **Quest-item rings (since 1.31.0, on by default, needs QuestieDB).** Menu checkbox "Mark quest items
  (destroy / bank)", `/gbf questitems on|off`, saved in `GaarBagsForeverDB.questItems`. Only items of item
  class Quest (classID 12, from `C_Item.GetItemInfoInstant`) in the bags and the bank are looked at; trade
  goods and every other class are never marked.
  - **Red ring = can be destroyed:** every quest that uses the item is completed by this character,
    or can never be taken by it (its `requiredRaces` / `requiredClasses` leave your race or class out, or
    it is `exclusiveTo` a quest you have completed).
  - **Green ring = put it in the bank** (blue up to 1.31.0): at least one quest that uses it is not completed and not in
    your quest log (not started yet, or later in a chain).
  - **No ring: needed now** (an objective of a quest in your log, or it starts a quest you can still take;
    Blizzard's own yellow quest border stays as it is) or **unknown** (the item has no row in QuestieDB,
    or it has one but no quest uses, starts or rewards it; QuestieDB is not loaded; or the client has no
    completed-quest API). A red ring is never guessed.
  - **Clearer red** (since 1.31.5): the red ring is two identical stacked edge-ring layers in a purer red
    (1.00, 0.10, 0.10); green stays one layer. While the red ring is up, Blizzard's yellow quest border on
    the button (`IconQuestTexture`) is hidden, since it mixed with the red into orange; it is restored when
    the ring goes off, the item changes or the feature is turned off (re-applied on every refresh; never
    touched in combat on a protected button). Green leaves the yellow border alone. The `ring:` line in
    `/gbf questdebug` reports the layer count.
  - **Rewards are not uses** (since 1.31.4): `Item.questRewards` (quests that give the item) is kept apart.
    An item with reward links only (the Goblin Transponder, rewarded by Gnomer-gooooone!) gets no ring and
    a neutral tooltip line "Quest item: reward from <quest>"; with use links too, only those decide the
    ring, and `/gbf questdebug` lists the reward quests as a note.
  - **Tooltip line**, in the ring's colour: "Quest item: safe to destroy (all quests done)",
    "Quest item: keep in bank – <quest>[, +N more]" or "Quest item: needed now – <quest>" (yellow).

  The data comes from the optional library **QuestieDB** (`LibQuestieDB`, contract 5, `## OptionalDeps`);
  it is only read, never changed. Without it the feature does nothing. Which quests use an item:
  QuestieDB's `Item.relatedQuests` and `Item.startQuest` (incomplete on their own), plus an index built
  here over every quest's objectives (item and spell-item tuples), `sourceItemId`, `requiredSourceItems`
  and item starters. The index is built only for the quest items it has seen (bags, bank, a tooltip),
  200 quests per frame on `C_Timer` (a few dozen frames for the whole database), and kept for the
  session; until an item is indexed it has no ring. Completed quests: `C_QuestLog.IsQuestFlaggedCompleted`,
  else `IsQuestFlaggedCompleted`, else `GetQuestsCompleted`; with none of them nothing turns red, and green
  is only shown when a quest's prerequisite is in your log right now. "Needed now" also holds when an
  objective line in your log names the item, whatever QuestieDB says. The rings are redrawn on
  `QUEST_LOG_UPDATE`, `QUEST_TURNED_IN`, `QUEST_ACCEPTED`, `QUEST_REMOVED`, `BAG_UPDATE_DELAYED`,
  `PLAYERBANKSLOTS_CHANGED` and `BANKFRAME_OPENED` (coalesced over 0.5 s), with the other per-slot labels.
  The ring is one static layer (`UI-ActionButton-Border`, additive, 1.8x the button, alpha 1, no animation).
  1.31.1 tried three pulsing layers (edge ring, halo, icon tint), which was too violent; since 1.31.2 it is
  the 1.31.0 look again, but without the pulse. It lives in a frame of its own and is not created in combat.
  `/gbf questdebug` lists every quest item in the bags (and the bank while it is open) with its verdict,
  the quests behind it and their state (done / log / never: race, class, exclusive / open), whether
  QuestieDB and its contract were found, which completed-quest and quest-log API is used, and how far
  the index is. Since 1.31.1 each red or green item also gets a `ring:` line: the button it sits on,
  whether the ring frame is shown and visible, its alpha, its frame level against the button's,
  that it is static, and its size against the button's.
- **The sort direction is left alone.** The addon never calls `C_Container.SetSortBagsRightToLeft`
  and does not read it either. Version 1.2 could switch it; if you changed it there and want
  Forever's default back, run `/run C_Container.SetSortBagsRightToLeft(true)` once.

## Commands

| Command | Does |
|---|---|
| `/gbf` | Help |
| `/gbf reset` | Back to Blizzard's default position and 100% scale |
| `/gbf scale <50-200>` | Scale of the bags window in percent |
| `/gbf lock`, `/gbf unlock` | Stop or allow moving. Locking also gives clicks on the title back to the bag menu |
| `/gbf native hide`, `/gbf native show` | Hide or show Blizzard's own clean-up button (shown by default) |
| `/gbf reverse`, `/gbf reverse on`, `/gbf reverse off` | Toggle or set Reverse (same as right-clicking the button) |
| `/gbf autosort`, `/gbf autosort on`, `/gbf autosort off` | Toggle or set the automatic clean-up when the bags open (on by default) |
| `/gbf stop` | Stop a running reversal |
| `/gbf counts`, `/gbf counts on`, `/gbf counts off` | Toggle or set the item counts in tooltips (on by default) |
| `/gbf gold` | Print every character's gold on this realm, and the total; then each other realm's characters, and (since 1.13.2) the gold diagnosis: the saved variable in use with characters per realm, whether the old `BetterBagsForeverDB` is loaded and merged, the money frames hooked (by name or path), how many hooked frames take the mouse, and the last hover (when, via hook or poll, on which frame, how many characters, or the error) |
| Alt + left-click an item | Lock or unlock it (all copies of the item, this character only). A locked item shows a padlock and is never sold, mailed, auctioned, traded or destroyed |
| `/gbf locked` | List the locked items as links |
| `/gbf unlockall`, `/gbf unlockall yes` | Unlock every locked item; the plain form only says how many and asks for `yes` |
| `/gbf mailglow`, `/gbf mailglow on`, `/gbf mailglow off` | Toggle or set the cyan ring on bag items attached to the outgoing mail (on by default) |
| `/gbf questitems`, `/gbf questitems on`, `/gbf questitems off` | (since 1.31.0) Toggle or set the quest-item rings and tooltip line: red = destroy, green = bank (on by default; needs QuestieDB) |
| `/gbf gearsets`, `/gbf gearsets on`, `/gbf gearsets off` | (since 1.32.0) Toggle or set the deep orange border and tooltip line ("Gear set: Tank, PvP") on bag and bank items that belong to an Equipment Manager set (on by default; needs `C_EquipmentSet`) |
| `/gbf gearlock`, `/gbf gearlock on`, `/gbf gearlock off` | (since 1.33.0) Toggle or set the gear-set auto-lock (items in an Equipment Manager set count as locked) |
| `/gbf gearsetdebug` | (since 1.32.0) Whether the set API exists, the sets, how many bag items matched, and the method (exact slot from `GetItemLocations`, or item ID fallback) |
| `/gbf questdebug` | (since 1.31.0) Every quest item in the bags (and the bank while open): verdict, quests behind it, and the QuestieDB / completed-quest / quest-log APIs found; since 1.31.1 a `ring:` line per red / green item (shown, visible, alpha, frame level, size) |
| `/gbf forget <name>` | Remove a character from this realm's counts and gold (not the one you are playing). Say what was removed |
| `/gbf side`, `/gbf side left`, `/gbf side right` | (since 1.25.0) Toggle or set the side of the item the price labels sit on (default left) |
| `/gbf highest`, `/gbf highest on`, `/gbf highest off` | (since 1.24.0) Toggle or set showing only the higher of the vendor and auction price (default on) |
| `/gbf auctiontotal on\|off` | (since 1.30.0) Auctionator total (unbound items) in the bag footer after the vendor total (default on) |
| `/gbf vendortotal on\|off` | (since 1.29.0) "Sell to vendor" total in the Combined Backpack's bottom bar, left of your money (default on) |
| `/gbf threshold <0-100>` | (since 1.28.0) Auction must beat vendor by this many percent to count as the better price in only-highest mode (default 20) |
| `/gbf stack`, `/gbf stack on`, `/gbf stack off` | (since 1.23.0) Toggle or set showing the stack's total price on the labels (default on; off = per item, the stack on hover) |
| `/gbf hover` | (since 1.18.6) What hovering a stack did last: how many buttons are hooked and overlays made, how many enters came via the button's own mouse-over and how many via the item tooltip, leaves, redraws, whether the last hover was a stack (count above 1), and the last error in the hover redraw |
| `/gbf status` | Which of the frames and functions this client has, whether combined bags are in use, Reverse and what the next clean-up will do, how many slots it finds in the Combined Backpack, whether the bags are locked, and the saved position. Since 1.7 also one inventory line: characters on this realm, counts on/off, when the bank and the mail were last read, and how many money frames have the gold tooltip. Since 1.9 also one item lock line: how many items are locked, which padlock art is used, whether left clicks pass the merchant guard, and whether `BuybackItem` is there. Since 1.11 also one mail line: how many locked attachments were taken off this session, whether `ClickSendMailItemButton` and `GetSendMailItem` are there, whether `SendMailFrame_Update` is hooked, and mail glow on/off with how many rings are shown. Since 1.12 also one blocks line: how many destroys, auctions and trades were blocked this session, whether `StaticPopup_Show` is hooked, which auction UI this client has, and whether `ClickTradeButton` is there. Since 1.13.2 also the gold diagnosis lines of `/gbf gold` |

## With GaarForever (required)

Since 1.9.1 this addon lists `GaarForever` (the GaarForever folder) under `## Dependencies`: install the `GaarForever` folder next to it, or the client will not load this addon. GaarForever also gives it a page under **Esc > Options > AddOns > Gaar Forever**, built from the same `MenuEntries()` as the hub's menu, with a short intro at the top; that intro comes from `Intro()`, a field the API table gained in 1.9.1 (it is also the first line of the slash command's help).

Since 1.9.2 the small helpers (the chat prefix, the combat check, secret-value checks, client API
lookups and the menu drawing) come from GaarForever's shared library (`GaarForever`,
`Lib.lua`) instead of a copy in this addon. Nothing you see changed.

[GaarForever](../GaarForever/README.md) is the family hub: one minimap button whose
menu has a **Bags** submenu with **Lock position**, **Reset position**, **Reverse**, **Auto clean-up when bags open**, **Hide
Blizzard's own Clean Up button**, **Item counts in tooltip** and **Cyan ring on items attached to mail**, the same settings as
`/gbf lock|unlock`, `/gbf reset`, `/gbf reverse`, `/gbf native hide|show`, `/gbf counts on|off` and `/gbf mailglow on|off`
(both go through the same functions). This addon has
no minimap button or menu of its own, so nothing here changes with or without the hub: the
settings stay in `GaarBagsForeverDB` and `/gbf` stays as it is.

The hub talks to this addon only through `GaarBagsForeverAPI` (since 1.6):

| Field | What it is |
|---|---|
| `version` | This addon's version, a string |
| `StatusLine()` | One line of state, e.g. `Reverse off · unlocked · default position · counts on` |
| `MenuEntries()` | The options as plain data (`{ text, func }`, `{ text, checkbox, checked, func }`), for a menu drawn without `MenuUtil` |
| `AddMenuEntries(root)` | Adds the same options to a `MenuUtil` root or submenu description |
| `SetMinimapHidden(hidden)` | Does nothing: there is no minimap button to hide. It is there so every addon the hub knows has the same API |

## How it stays out of the way

- The clean-up is Blizzard's own `C_Container.SortBags()`. Items are moved by the addon only for
  Reverse, only with `C_Container.PickupContainerItem`, never in combat. No Blizzard button is
  clicked and no protected function is called.
- Blizzard code is only followed, never replaced: `hooksecurefunc("UpdateContainerFrameAnchors")`,
  `hooksecurefunc(ContainerFrameCombinedBags, "UpdateSearchBox")` and `HookScript` on the frame's
  `OnShow`, `OnHide` and drag scripts. No Blizzard function is called from addon code.
- The item counts come from `TooltipDataProcessor.AddTooltipPostCall` for item tooltips (or
  `HookScript("OnTooltipSetItem")` on a client without it), and only add lines. A tooltip gets
  them once per display: the guard is a weak table of the addon's own, released on the
  tooltip's `OnTooltipCleared`, so nothing is written into Blizzard's tooltip tables. Secret
  values are skipped, and every read is behind `pcall` and a type check.
- The stack hover on the price labels (1.18.6) follows `HookScript("OnEnter")` / `HookScript("OnLeave")` on
  each item button, `hooksecurefunc(GameTooltip, "SetBagItem")`, the item `TooltipDataProcessor` post-call
  and `GameTooltip:HookScript("OnHide")`; it only reads the tooltip's owner and redraws that button's labels.
  The price overlay is an unnamed child frame of our own; in combat a protected button's overlay is not shown,
  hidden or re-levelled.
- The gold tooltip is `HookScript("OnEnter")` / `HookScript("OnLeave")` on the bag money frame
  (`ContainerFrameCombinedBags.MoneyFrame`, `ContainerFrame1MoneyFrame` and the like) and every
  frame inside it, three levels deep (the coin buttons). Their clicks are never touched. If
  Blizzard showed a tooltip there first, the gold lines are added below it. Since 1.13.2 an
  OnUpdate of the addon's own (throttled to 0.1 s, idle in combat) also asks the money frames
  `IsMouseOver()` and shows the same tooltip; it never replaces a tooltip another frame owns.
- The item lock never replaces or wraps a Blizzard click handler, and never clicks a Blizzard
  button. A blocked sale is blocked by separate frames of the addon's own laid on top (over the
  slot, the merchant window or the Sell Junk button), so Blizzard's handlers simply do not run
  for that click and nothing tainted enters their path. Alt-click is seen through
  `HookScript("PreClick")` / `HookScript("OnClick")` on the item buttons, which runs after
  Blizzard's handler. The padlock is a texture added to the item button; everything else is kept
  in weak tables of the addon's own. A guard is never shown or hidden while it is protected in
  combat.
- The mail block (1.11) replaces nothing either: `SendMailFrame_Update` is followed with
  `hooksecurefunc`, the scan runs one frame after Blizzard's update from the addon's own event
  frame, and `ClickSendMailItemButton` and `ClearCursor` are plain, unprotected API calls. The
  popup is an entry of the addon's own in `StaticPopupDialogs` (`GAARBAGSFOREVER_LOCKED` since 1.12, `GAARBAGSFOREVER_MAIL_LOCKED` before,
  `preferredIndex` 3) and is never shown in combat. The cyan rings are frames of the addon's own
  on the item buttons, created and shown out of combat only; in combat a ring can only be dimmed.
- The destroy, auction and trade blocks (1.12) replace nothing either: `StaticPopup_Show` and the
  retail sell frames' `SetItem` are followed with `hooksecurefunc`, and `ClearCursor`,
  `StaticPopup_Hide`, `ClickAuctionSellItemButton` and `ClickTradeButton` are plain, unprotected
  API calls, each behind `pcall`. Values the client hides are never compared.
- Every name is checked before use. A missing frame or function switches the matching feature
  off instead of raising an error.
- If the bag frame is protected and a move falls in combat, it waits for `PLAYER_REGEN_ENABLED`.
- Saved variables are read at `ADDON_LOADED`, never at file scope. Only `locked`,
  `hideNativeButton`, `position`, `reverse`, `showCounts`, `autoSort`, `mailGlow` and `inventory` are kept; anything older
  versions saved is cleared on load. The item locks (1.9) are per character, in
  `GaarBagsForeverCharDB.lockedItems`.

## Names it relies on

From Blizzard's retail FrameXML, which Forever's UI follows
([Gethe/wow-ui-source](https://github.com/Gethe/wow-ui-source),
`Interface/AddOns/Blizzard_UIPanels_Game/Mainline/ContainerFrame.xml` and `ContainerFrame.lua`):
`ContainerFrameCombinedBags` (and its `TitleContainer`, `UpdateSearchBox`), `BagItemSearchBox`,
`BagItemAutoSortButton`, `UpdateContainerFrameAnchors`, `ContainerFrameSettingsManager:IsUsingCombinedBags`,
`C_Container.SortBags`, `C_Container.PickupContainerItem`, `C_Container.GetContainerItemInfo`,
`C_Container.GetContainerNumSlots`, `C_Container.GetContainerNumFreeSlots` (bag family), the item
buttons' `GetBagID` / `GetID` (`ContainerFrameItemButtonMixin`), the atlases `bags-button-autosort-up` / `-down`, `BAG_CLEANUP_BAGS`,
`BAG_CLEANUP_BAGS_DESCRIPTION` and `SOUNDKIT.UI_BAG_SORTING_01`.

For the item counts and gold (1.7): `Enum.BagIndex` (`Backpack`, `Bag_1`-`Bag_4`,
`CharacterBankTab_1`-`_9` on Forever, read off the client binary; `Bank`, `BankBag_n`,
`Keyring`, `ReagentBag` where a client has them, else `BANK_CONTAINER`, `NUM_BAG_SLOTS`,
`NUM_BANKBAGSLOTS`, `KEYRING_CONTAINER`), `GetInventoryItemID`, `GetInventoryItemCount`,
`GetInboxNumItems`, `GetInboxItem`, `GetInboxItemLink`, `GetMoney`, `GetRealmName`,
`RAID_CLASS_COLORS`, `C_CurrencyInfo.GetCoinTextureString`, `TooltipDataProcessor`,
`Enum.TooltipDataType.Item` and the money frames' `GoldButton` / `SilverButton` / `CopperButton`.

For the item lock (1.9): `ContainerFrame1`-`13` and their `UpdateItems` / `EnumerateValidItems`,
`BankPanel` and its buttons' `GetBankTabID` / `GetContainerSlotID`, `BankFrameItemN`,
`MerchantFrame`, `MerchantSellAllJunkButton`, `Enum.BagSlotFlags.ExcludeJunkSell` with
`C_Container.GetBagSlotFlag`, `GetCursorInfo`, `ClearCursor`, `GetNumBuybackItems`,
`GetBuybackItemLink`, `GetBuybackItemInfo`, `BuybackItem`, the events `MERCHANT_SHOW`,
`MERCHANT_CLOSED`, `MERCHANT_UPDATE` and `CURSOR_CHANGED`, and the frame methods
`SetPassThroughButtons` and `SetPropagateMouseMotion`.

For the mail block and ring (1.11): `GetSendMailItem`, `GetSendMailItemLink`,
`ClickSendMailItemButton`, `ATTACHMENTS_MAX_SEND`, `SendMailFrame_Update`, `StaticPopupDialogs`,
`StaticPopup_Show`, `OKAY`, `C_Cursor.GetCursorItem` (with `GetBagAndSlot`), the texture
`Interface\Buttons\UI-ActionButton-Border`, and the events `MAIL_SHOW`, `MAIL_CLOSED`,
`MAIL_SEND_INFO_UPDATE`, `MAIL_SEND_SUCCESS` and `MAIL_FAILED`.

For the quest-item rings (1.31): `LibQuestieDB` (`RequireContract`, `Quest.GetAllIds`, the Quest fields
`name`, `objectives`, `sourceItemId`, `requiredSourceItems`, `startedBy`, `requiredRaces`,
`requiredClasses`, `exclusiveTo`, `preQuestSingle`, `preQuestGroup`, the Item fields `relatedQuests`,
`startQuest`, `name`, and `Enum.raceMaskById`, `Enum.classKeys`, `Enum.factionRaceMasks`),
`C_Item.GetItemInfoInstant`, `C_Item.GetItemNameByID`, `C_Container.GetContainerItemQuestInfo`,
`C_QuestLog.IsQuestFlaggedCompleted` / `IsQuestFlaggedCompleted` / `GetQuestsCompleted`,
`C_QuestLog.GetNumQuestLogEntries`, `C_QuestLog.GetInfo`, `C_QuestLog.GetQuestObjectives` (else
`GetQuestLogTitle`, `GetNumQuestLeaderBoards`, `GetQuestLogLeaderBoard`), `UnitRace`, `UnitClass` and
`C_Timer.After`.

For the destroy, auction and trade blocks (1.12): `StaticPopup_Show`, `StaticPopup_Hide`, the
popups `DELETE_ITEM`, `DELETE_GOOD_ITEM`, `DELETE_QUEST_ITEM`, `DELETE_GOOD_QUEST_ITEM`,
`GetAuctionSellItemInfo`, `ClickAuctionSellItemButton`, `AuctionHouseFrame.ItemSellFrame` /
`CommoditiesSellFrame` (`SetItem`, `GetItem`, `ClearItem`), `C_Item.DoesItemExist`,
`C_Item.GetItemID`, `C_Item.GetItemLink`, `GetTradePlayerItemLink`, `ClickTradeButton`,
`MAX_TRADE_ITEMS`, `TRADE_ENCHANT_SLOT`, and the events `DELETE_ITEM_CONFIRM`, `TRADE_SHOW`,
`TRADE_CLOSED`, `TRADE_PLAYER_ITEM_CHANGED`, `AUCTION_HOUSE_SHOW`, `AUCTION_HOUSE_CLOSED` and
`NEW_AUCTION_UPDATE`.

## Support

If you enjoy this addon, you can [buy me a coffee](https://buymeacoffee.com/tgaarden) ☕

## Screenshots

**Combined backpack**

<img src="../../docs/screenshots/GaarBagsForever/1-combined-backpack.jpg" alt="Combined backpack" width="600">

**Tooltip alts**

<img src="../../docs/screenshots/GaarBagsForever/2-tooltip-alts.jpg" alt="Tooltip alts" width="600">

**Gold alts**

<img src="../../docs/screenshots/GaarBagsForever/3-gold-alts.jpg" alt="Gold alts" width="600">

**Portrait menu**

<img src="../../docs/screenshots/GaarBagsForever/4-portrait-menu.jpg" alt="Portrait menu" width="600">

**Options**

<img src="../../docs/screenshots/GaarBagsForever/5-options.jpg" alt="Options" width="600">

**Locked mail popup**

<img src="../../docs/screenshots/GaarBagsForever/6-locked-mail-popup.jpg" alt="Locked mail popup" width="600">
