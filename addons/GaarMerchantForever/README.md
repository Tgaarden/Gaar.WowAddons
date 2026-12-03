# GaarMerchantForever

Part of the **Gaar…Forever** suite — [see all addons](https://www.curseforge.com/wow/addons/gaarforever).

> Formerly **BetterMerchantForever**. The folder is now `GaarMerchantForever` as well; settings from the old Better…Forever names were migrated up to this version (the old settings-bridge folder is no longer shipped and can be deleted). The command is
> now `/gmerch` (`/gaarmerchantforever`); the old `/bmerch` and `/bettermerchantforever` still work.
> CurseForge: https://www.curseforge.com/wow/addons/gaarmerchantforever

A small standalone addon for the WoW Forever client (`_forever_`, interface 16001). When you open a
merchant it sells your grey items and repairs your gear. Every feature has its own switch. It needs GaarForever, the family hub, and no other addon or library, and it is not part of the Gaar suite.

## Right-click menu

Right-click the merchant window's round portrait (top-left) to open this addon's menu (the same options as the GaarForever hub menu).

## What it does

- **Sell junk** (on by default). At a merchant, sells every grey (quality 0) item in your bags,
  out of combat, 3 items every 0.2 s so the server never throttles it. It stops when the merchant
  closes or combat starts. Items with no sell price are left alone.
- **GaarBagsForever locks are respected.** An item you locked in GaarBagsForever (Alt + click)
  is never sold. BBF has no API for this, so the addon reads its per-character saved table
  `GaarBagsForeverCharDB.lockedItems[itemID]`, read-only, and checks it again right before each
  sale. If BBF later gets `GaarBagsForeverAPI.IsItemLocked(itemID)`, that is used first.
- **Ask first** (`sellJunkConfirm`, off by default). A popup says how many items and roughly what
  they are worth before anything is sold.
- **Auto repair** (on by default). Repairs everything when the merchant can repair, the cost is
  above zero and you can pay it. If you cannot pay, it says what the repair would cost.
- **Guild repair** (`guildRepair`, off by default). Tries guild funds first when the client offers
  `CanGuildBankRepair` and the guild's withdraw allowance covers the cost; if the guild refuses,
  your own money is used.
- **Summary** (on by default). One chat line, e.g. `sold 12 junk items for 3s 40c; repaired for 1g 2s`, with coin icons like Blizzard's own loot lines (since 1.1.2; plain `1g 2s 3c` text if the client has no coin API).
  With it off, each part prints its own line.
- **AH sell: show net profit** (`ahProfit`, on by default, since 1.3.0; 1.3.1 fixed it not showing, `/gmerch ahdebug` prints the frame state). Under the Auction House's Create Auction button (retail-style Sell tab; the classic Auctions tab too) it shows `AH cut (5%)`, `You receive`, `Deposit back` and a gold `Real profit` line, plus a grey note that the deposit is lost if the item does not sell. The cut is 5%, or 15% at the neutral auction houses (Booty Bay, Gadgetzan, Everlook, found from the zone name); rounded to the nearest copper. Hidden when no item is placed or the price is 0.
- **AH sell: compare with vendor price** (`ahVendor`, on by default, since 1.4.0; needs `ahProfit`). Adds `Vendor value` (vendor sell price per item x quantity) and `vs vendor` (Real profit minus Vendor value: green `+` when the auction beats the vendor, red `-` when the vendor pays more, grey `same`). Items that cannot be vendored show `Vendor value: - (can't vendor)`. `/gmerch ahdebug` prints which source gave the item.
- **AH sell: net per item** (`ahPerItem`, on by default, since 1.5.0; needs `ahProfit`). When you sell more than one, adds `Per item`: what you receive after the AH cut divided by the quantity, rounded down (left column, after `You receive`).
- **AH sell: deposit risk %** (`ahRisk`, on by default, since 1.5.0; needs `ahProfit`). Adds `Deposit risk`: the deposit as a percent of Real profit (what you lose if it does not sell). White under 10%, orange 10-25%, red above 25%. Only shown when there is a deposit and a positive profit.
- Since 1.5.0 the whole AH block is centred vertically between the Create Auction button and the bottom of the sell frame (`/gmerch ahdebug` prints the free space and offset).
- **Merchant: AH flip line** (`ahFlip`, on by default, since 1.6.0; `/gmerch flip on|off`; needs the optional Auctionator addon). Hover an item in the vendor window and the tooltip gets `AH flip: +1s 23c` (green, profit) or `AH flip: -1s 96c` (red, loss), grey `(AH price - cut - vendor price)` after it: Auctionator's per-item auction price minus the AH cut (5%, 15% at neutral AHs) minus the vendor's buy price per item. Items bought with currency/items or with price 0 get no line; Auctionator loaded but no price gives grey `AH flip: no auction data`; without Auctionator nothing is added.
- **AH sell: compare with what you paid** (`ahCost`, on by default, since 1.7.0; `/gmerch cost on|off`; needs `ahProfit`). Every vendor purchase is remembered account-wide (see below). When the item you are about to auction has a recorded price, the right column gets `Bought for` (price paid per item x quantity) and `vs cost` (Real profit minus that; green +, red -, grey `same`), then `Break-even` (since 1.9.0; the lowest price per item that nets what you paid after the AH cut, rounded exactly like the panel: shown red while your current unit price is below it, green at or above; `/gmerch ahdebug` prints it). When `vs cost` is negative, Real profit turns red and the grey note becomes a red `Selling below what you paid!`.
- **Tooltip: show what you paid** (`costTip`, on by default, since 1.7.0; `/gmerch costtip on|off`). Item tooltips (bags, etc.) get a grey `Paid: 20s (vendor, Char-Realm)` line when a cost is recorded.
- **Tooltip: AH flip in bags** (`bagFlip`, on by default, since 1.8.0; `/gmerch flipbags on|off`; needs Auctionator). The same `AH flip: +1s 23c (AH x - 5% - paid y)` line on item tooltips outside the vendor window (bags, bank, mail ...), per single item. The buy price is what you paid (recorded purchases, label `paid`), else the last vendor buy price seen (label `vendor`; cached account-wide in `GaarMerchantForeverCostDB.vendorBuy[itemID] = { price, t }` whenever a merchant window is open, extended-cost and price 0 items skipped). Items no vendor you visited sells (loot) get no line. `/gmerch flipdebug <itemID>` prints AH price, paid, cached vendor price, source and difference.
- **Tooltip flip border** (`flipBorder`, on by default, since 1.8.0; `/gmerch flipborder on|off`). A tooltip with an AH flip line (vendor or bag) gets its own 2 px border, green when the flip is positive, red when negative (none at 0). It is a separate overlay frame; Blizzard's tooltip border is not touched.
- **How purchases are recorded.** `BuyMerchantItem` (and `C_MerchantFrame.BuyItem` when the client has it) is hooked with `hooksecurefunc`; the price per item (price / stack size) is read from the merchant, and the purchase is only stored once the bag count of the item has really risen (or, without `GetItemCount`, your money dropped by about the cost) within 6 seconds. Items with an extended cost (currency/items) or price 0 are skipped. The price is a weighted running average over the last 200 units, so old prices fade.
- **Master switch.** `/gmerch off` turns all of the above off (`/gmerch sell` still works).

Settings are saved account-wide in `GaarMerchantForeverDB`: `enabled`, `sellJunk`,
`sellJunkConfirm`, `autoRepair`, `guildRepair`, `summary`, `ahProfit`, `ahFlip`, `ahCost`, `costTip`, `bagFlip`, `flipBorder`.

Recorded vendor prices are saved account-wide, shared by all characters, in a separate SavedVariables table `GaarMerchantForeverCostDB` (`costs[itemID] = { paid, n, t, by }`, and `vendorBuy[itemID] = { price, t }`).

## Commands

`/gmerch` or `/gaarmerchantforever`:

| Command | Does |
|---|---|
| `/gmerch` or `/gmerch help` | list the commands |
| `/gmerch on` / `off` | master switch |
| `/gmerch junk on\|off` | sell junk (`sellJunk`) |
| `/gmerch confirm on\|off` | ask before selling (`sellJunkConfirm`) |
| `/gmerch repair on\|off` | auto repair (`autoRepair`) |
| `/gmerch guild on\|off` | guild funds first (`guildRepair`) |
| `/gmerch summary on\|off` | one-line summary |
| `/gmerch ahprofit on\|off` | AH net profit lines (`ahProfit`) |
| `/gmerch ahvendor on\|off` | Vendor comparison under the AH net profit (`ahVendor`) |
| `/gmerch cost on\|off` | AH sell panel: Bought for / vs cost (`ahCost`) |
| `/gmerch costtip on\|off` | item tooltip Paid line (`costTip`) |
| `/gmerch flipbags on\|off` | AH flip line on bag/bank/mail tooltips (`bagFlip`) |
| `/gmerch flipborder on\|off` | green/red tooltip border (`flipBorder`) |
| `/gmerch flipdebug <itemID>` | AH price, paid, vendor cache, source, diff |
| `/gmerch costs` | the 20 latest recorded vendor prices, with who bought |
| `/gmerch costs reset` | clear all recorded prices |
| `/gmerch costs forget <itemID>` | forget one item's price |
| `/gmerch ahperitem on\|off` | Net per item under the AH net profit (`ahPerItem`) |
| `/gmerch ahrisk on\|off` | Deposit risk % under the AH net profit (`ahRisk`) |
| `/gmerch ahdebug` | AH sell frame, getters, values, cut rate and zone |
| `/gmerch sell` | sell the junk now, while a merchant is open |
| `/gmerch status` | settings, BBF lock count and the last result |

## With GaarForever (required)

Since 1.0.1 this addon lists `GaarForever` (the GaarForever folder) under `## Dependencies`: install the `GaarForever` folder next to it, or the client will not load this addon. GaarForever also gives it a page under **Esc > Options > AddOns > Gaar Forever**, built from the same `MenuEntries()` as the hub's menu, with a short intro at the top; that intro comes from `Intro()`, a field the API table gained in 1.0.1 (it is also the first line of the slash command's help).

`GaarMerchantForeverAPI` (`version`, `StatusLine`, `MenuEntries`, `AddMenuEntries`,
`SetMinimapHidden`) lets the GaarForever hub list these switches in its menu.

Since 1.0.2 the small helpers (the chat prefix, secret-value and number checks, client API
lookups, the combat check and the menu drawing) come from GaarForever's shared library
(`GaarForever`, `Lib.lua`) instead of a copy in this addon. Nothing you see changed.

## How it is built

No Blizzard function or frame is replaced or hooked. Selling is `C_Container.UseContainerItem`
(which sells at a merchant), repairing is `RepairAllItems`. Every handler runs in `pcall`, every
client API is checked with `type(...) == "function"` first, and a secret value is never compared
or tested. It ships a `_Camelot` TOC and a plain fallback TOC, both at 16001.

## License

MIT, see [LICENSE](LICENSE).

## Support

If you enjoy this addon, you can [buy me a coffee](https://buymeacoffee.com/tgaarden) ☕

## Screenshots

**Ask sell junk**

<img src="../../docs/screenshots/GaarMerchantForever/1-ask-sell-junk.jpg" alt="Ask sell junk" width="600">

**Menu**

<img src="../../docs/screenshots/GaarMerchantForever/2-menu.jpg" alt="Menu" width="600">

**Options**

<img src="../../docs/screenshots/GaarMerchantForever/3-options.jpg" alt="Options" width="600">

**Summary**

<img src="../../docs/screenshots/GaarMerchantForever/4-summary.jpg" alt="Summary" width="600">
