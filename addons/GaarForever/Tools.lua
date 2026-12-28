--[[
  GaarForever - the hub's tools (3.1): what's new, per-character profiles, settings export /
  import and the API self-test. Loaded before Core.lua, which calls these through the addon's
  private namespace (ns.Tools) and hands in its saved variables at ADDON_LOADED (Tools.Bind).

  What's new
    GaarForeverDB.seen = { [addon name] = "last version seen" }. At login every installed
    family addon's version (its API table's version, else the TOC's ## Version) is compared with
    the one seen last; a newer one gives one chat line,
      GaarForever: updated - GaarBuffsForever 1.5.1 -> 1.6.0: <note>
    with the note from CHANGES below (only when it is written for that exact version; otherwise
    just the versions). The first login with this feature only records the versions. An addon
    installed later is announced as new. /gf news reprints the last block; /gf news on|off
    switches the lines (versions are still recorded while it is off).

  Profiles, export, import
    For addons built on the library's A:InitDB (see Lib.lua, "Per-character settings"):
    /gf profile, /gf profile char|shared <addon|all>, /gf export <addon>, /gf import.

  Self-test
    /gf selftest probes, each call in pcall, the client APIs the family relies on, on player,
    target and party1, and records ok / nil / secret / error per call. It runs now and once more
    on the other side of the next combat change (entering combat after an out-of-combat run),
    then shows both side by side in a copyable text window. /gf selftest show reopens the window.
]]

local _G = _G
local _, ns = ...
ns = type(ns) == "table" and ns or {}
local Lib = _G.GaarForever

local Tools = {}
ns.Tools = Tools

local IsSecret, Str, Num = Lib.IsSecret, Lib.Str, Lib.Num
local ARROW = " \226\134\146 "  -- " → "
local EM_DASH = "\226\128\148"   -- "—"

local hub        -- { db, ADDONS, VERSION, Print, API } from Core.lua
local function Print(msg) if hub then hub.Print(msg) end end

-- ---------------------------------------------------------------------------
-- Change notes, written by hand from the git history: the newest note per addon, keyed by the
-- version it belongs to. Keyed by folder name (GaarBagsForever ...), the name the hub and the
-- saved "seen" versions use (seen versions from before the folder rename are re-keyed in Bind). A version not listed here is announced
-- without a note.
-- ---------------------------------------------------------------------------

local CHANGES = {
    GaarForever = {
        ["3.2.190"] = "notes for GaarBarsForever 1.10.1: fix - flyouts - pressing a button's key a second time casts the flyout's first spell or item also when the key is a mouse button (middle, 4, 5 and up) or has Shift, Ctrl or Alt in it (such as SHIFT-R); before, the flyout only closed. Right-clicking the button and clicking an entry also work with Shift, Ctrl or Alt held",
        ["3.2.189"] = "notes for GaarBuffsForever 1.17.0: new - a paladin's own blessing row asks for the blessing you last put on yourself, marked (last used), instead of your class's",
        ["3.2.188"] = "notes for GaarBarsForever 1.10.0: spells on the stance / shapeshift bar (paladin auras, stances, forms) no longer show as missing from your bars; shift-click a spell in the spellbook to hide it from (or show it again in) the Missing from bars page, marked with a small dimmed cross",
        ["3.2.187"] = "notes for GaarMailForever 1.5.3: the new-mail envelope on the minimap now goes away once the mail is read (Forever did not tell Blizzard's icon to hide); /gmail mailicon on|off, /gmail icondebug",
        ["3.2.186"] = "notes for GaarBagsForever 1.36.2: the bag footer totals now count every carried bag, also a bag in the fifth bag slot that has its own window; /gbf totaldebug lists what the totals count",
        ["3.2.185"] = "notes for GaarBagsForever 1.36.1 and GaarBarsForever 1.9.1: the quest-item (red and green) and gear-set glow is a bit softer (ring alpha 0.7)",
        ["3.2.184"] = "notes for GaarBagsForever 1.36.0 and GaarBarsForever 1.9.0: the orange gear-set marker is now the same soft ring as the quest-item and mail rings, on bag items and on equipped-set action buttons",
        ["3.2.183"] = "notes for GaarBagsForever 1.35.0: the orange gear-set border on bag items now has rounded corners (shared RoundBorder helper)",
        ["3.2.182"] = "notes for GaarBarsForever 1.8.1: the orange gear-set border on action buttons now has rounded corners that follow the icon",
        ["3.2.181"] = "notes for GaarBagsForever 1.34.1: the bag footer totals redraw at once when a padlock is toggled or the gear-set lock changes",
        ["3.2.180"] = "notes for GaarBarsForever 1.8.0: the action button of the equipped Equipment Manager set gets the orange gear-set border",
        ["3.2.179"] = "notes for GaarBagsForever 1.34.0: locked items (padlock, manual or gear-set) are left out of the bag footer's vendor and auction totals",
        ["3.2.178"] = "the minimap button tooltip is a short list: one line per addon with its version and on/off, instead of long settings summaries that ran off the screen (full state still in /gf status)",
        ["3.2.177"] = "notes for GaarGroupForever 1.8.3: the Players window Auto level range follows the instance of your own listing (suggested range, union for several), else your level +-3; the source is shown next to the boxes",
        ["3.2.176"] = "notes for GaarGroupForever 1.8.2: fix the Players window class filter missing Druid on Classic-era clients (class list no longer cut at GetNumClasses)",
        ["3.2.175"] = "notes for GaarGroupForever 1.8.1: the Players window now docks to the right of the group finder's side tabs instead of overlapping them",
        ["3.2.174"] = "notes for GaarGroupForever 1.8.0: a Players window next to the group finder lists only the solo players (filters: role, level range, class, same activity as your listing; Whisper / Invite; a refresh reminder that lights up the Refresh button); Blizzard's own group finder list is no longer changed",
        ["3.2.173"] = "notes for GaarBagsForever 1.33.0: items in an Equipment Manager set are auto-locked (virtual lock) while they are in a set; option Auto-lock gear-set items, /gbf gearlock on|off",
        ["3.2.172"] = "notes for GaarBagsForever 1.32.3: gear-set marker is now a crisp solid dark-orange border (like the item quality border), no glow",
        ["3.2.171"] = "notes for GaarBagsForever 1.32.2: fix gear-set ring showing black squares (texture needs ADD blending, never BLEND)",
        ["3.2.170"] = "notes for GaarBagsForever 1.32.1: gear-set ring is a deeper burnt orange, and every item in any Equipment Manager set is marked whether or not that set is equipped",
        ["1.36.0"] = "The gear-set marker on bag items now looks like the quest-item and mail rings: a soft deep-orange ring (2 stacked additive layers of the same border texture, 1.8x the slot, static). The solid rounded border and its RoundBorder helper are gone. Colour and layer count are G.COLOR / G.LAYERS at the top of GearSets.lua",
        ["1.35.0"] = "The orange gear-set border on bag items now has rounded corners (new RoundBorder helper: 4 edges + a pixel-staircase quarter ring per corner, radius 3). The quest-item glow rings and the mail ring are soft textures and are unchanged",
        ["1.34.1"] = "Bag footer totals (Sell to vendor / Sell on auction) and their tooltip now update at once when you lock or unlock an item (Alt-click), when gear-set membership changes, or when /gbf gearlock is toggled; before, they only caught up on the next bag change",
        ["1.34.0"] = "Bag footer totals (Sell to vendor / Sell on auction) no longer count locked items (padlock: manual lock or gear-set auto-lock); per-item price text unchanged",
        ["1.33.0"] = "Gear-set auto-lock: items in any Equipment Manager set count as locked (padlock, blocked from sale/mail/auction/trade/destroy) while in a set; never saved, cannot be unlocked by hand; /gbf gearlock on|off",
        ["1.32.3"] = "Gear-set marker: glow removed, now a solid 2px deep-orange border on the slot edge (below the count text); quest ring unchanged",
        ["1.32.2"] = "Gear-set ring fix: black squares removed, both layers use ADD again (the border texture has an opaque black background); deep burnt orange via low green, static",
        ["1.32.1"] = "Gear-set rings: deeper burnt orange (BLEND + ADD layers, no gold tint); items in ANY set are marked, slot matches and item-ID matches are unioned and the tooltip lists all set names; /gbf gearsetdebug shows counts per method",
        ["3.2.169"] = "notes for GaarBagsForever 1.32.0: items that belong to an Equipment Manager gear set get a calm dark orange ring and a tooltip line 'Gear set: <names>'; option Mark gear-set items, /gbf gearsets on|off, /gbf gearsetdebug",
        ["3.2.168"] = "notes for GaarGroupForever 1.7.1: the group finder role filter removes the filtered players from the list instead of fading them, so the list closes up and you no longer scroll past empty slots; 'N hidden' still counts them",
        ["3.2.155"] = "notes for GaarMerchantForever 1.9.1: fix - the AH sell panel has room for all 11 rows (Deposit risk was dropped when Break-even was added)",
        ["3.2.167"] = "notes for GaarBagsForever 1.31.5: the red quest-item ring is clearer (two stacked layers, purer red) and hides Blizzard's yellow quest border while it is up, so it no longer looks orange; green is unchanged",
        ["1.32.0"] = "Gear-set rings: bag and bank items in an Equipment Manager set get a static dark orange ring and a tooltip line naming the set(s); matched by exact slot (GetItemLocations) with an item-ID fallback; a quest ring wins; option Mark gear-set items, /gbf gearsets on|off, /gbf gearsetdebug",
        ["1.31.5"] = "Quest-item rings: the red ring is clearer (two stacked edge-ring layers, purer red); Blizzard's yellow quest border is hidden under a red ring and restored when it goes off; green unchanged; /gbf questdebug ring: line reports the layer count",
        ["3.2.166"] = "notes for GaarBagsForever 1.31.4: fix - a quest that only REWARDS an item no longer gives it a ring (Goblin Transponder from Gnomer-gooooone! is no longer green/red); reward-only items show a neutral tooltip line",
        ["3.2.165"] = "notes for GaarBagsForever 1.31.3: fix - quest items that QuestieDB only lists as a quest reward (e.g. Goblin Transponder from Gnomer-gooooone!) get their ring; /gbf questdebug tells an item missing from QuestieDB apart from one no quest references",
        ["3.2.164"] = "notes for GaarBagsForever 1.31.2: fix - the quest-item rings are one calm static edge ring again (no pulse, halo or icon tint; 1.31.1 was too violent); red and green colours kept",
        ["3.2.163"] = "notes for GaarBagsForever 1.31.1: fix - the quest-item rings are a clear pulsing glow (edge ring, wider halo and a tint over the icon) instead of a thin ring that looked like a quality border; the keep-in-bank ring and tooltip line are green instead of blue; /gbf questdebug shows the ring's state per item",
        ["3.2.162"] = "notes for GaarBagsForever 1.31.0: new - quest items (item class Quest) get a red ring when every quest that uses them is done or can never be taken (safe to destroy) and a blue ring when a quest that uses them is not started yet (keep in bank), plus a tooltip line; needs the optional QuestieDB library; /gbf questitems on|off, /gbf questdebug",
        ["3.2.161"] = "notes for GaarBuffsForever 1.16.2: new - the missing/expiring buff box and the self-buff strip are hidden while a fishing pole is equipped (option, on by default)",
        ["3.2.160"] = "notes for GaarBarsForever 1.7.4: fix - in a druid form, a button that cannot be used right now for another reason than the form (Travel Form indoors, Aquatic Form on land, a mount indoors, a spell on cooldown or out of range) does nothing instead of dropping you out of the form",
        ["3.2.159"] = "notes for GaarBarsForever 1.7.3: Faerie Fire is one spell on this client and works in Bear / Cat Form, so it is no longer treated as caster-only (no automatic leave-form)",
        ["3.2.157"] = "notes for GaarBagsForever 1.30.0: new - auction total in the Combined Backpack footer: \"Sell to vendor: ... (AH ...)\" = Auctionator price x stack of the items you can auction (bound ones skipped; tooltip shows priced / no AH data / bound and the top 5); /gbf auctiontotal on|off",
        ["3.2.156"] = "notes for GaarBagsForever 1.29.0: new - \"Sell to vendor\" total (sum of vendor prices of everything in your bags) in the Combined Backpack footer, left of your money; /gbf vendortotal on|off",
        ["3.2.154"] = "notes for GaarMerchantForever 1.9.0: new - AH sell panel shows Break-even (lowest price per item that nets what you paid after the cut; red below, green at/above) when a cost is recorded; /gmerch ahdebug prints it",
        ["3.2.153"] = "notes for GaarMerchantForever 1.8.0: new - the AH flip line also on bag/bank/mail item tooltips (buy price = what you paid, else the last vendor price seen) and a green/red tooltip border for flips (/gmerch flipbags, flipborder, flipdebug)",
        ["3.2.152"] = "notes for GaarMerchantForever 1.7.0: new - remembers what you paid at vendors (shared by all your characters) and the Auction House sell panel shows Bought for / vs cost, warns when you sell below it; item tooltips get a Paid line (/gmerch cost, costtip, costs)",
        ["3.2.151"] = "notes for GaarMerchantForever 1.6.0: new - hover an item in the vendor window and the tooltip shows an AH flip line: Auctionator price x (1 - AH cut) - vendor buy price per item, green when buying here and selling on the AH pays, red when it loses (/gmerch flip on|off; Auctionator optional)",
        ["3.2.150"] = "notes for GaarBarsForever 1.7.1: fix - the bear form lock in combat now also holds back caster spells (Healing Touch, Rejuvenation, ...), items that need caster form and mounts, which this client casts by leaving Bear Form itself: press twice; Maul, potions and other bear-usable actions are untouched",
        ["3.2.149"] = "notes for GaarBarsForever 1.7.0: new for druids - Leave form automatically (out of combat): in a form, a bar button with a caster spell, a blocked item or a mount leaves the form and does it in one press (/gbars unshift on|off); Bear form lock in combat (press twice to leave): in combat in Bear Form, Bear Form again or another form is held back once with Press again to leave Bear Form (/gbars bearlock on|off); /gbars formdebug",
        ["3.2.148"] = "notes for GaarMerchantForever 1.5.0: new - the AH sell block is centred vertically under Create Auction; new rows Per item (net per item after the cut, when selling more than one) and Deposit risk (deposit as % of Real profit, orange 10-25%, red above 25%); options AH sell: net per item and AH sell: deposit risk %, /gmerch ahperitem and ahrisk on|off",
        ["3.2.147"] = "notes for GaarMerchantForever 1.4.2: fix - the AH sell panel labels (Deposit back, Vendor value, vs vendor) no longer wrap or overlap the note: column widths are measured from the text, compact labels on narrow frames",
        ["3.2.146"] = "notes for GaarMerchantForever 1.4.1: fix - the AH sell panel is two columns under Create Auction (half as tall), so its deposit note no longer overlaps your money display",
        ["3.2.145"] = "notes for GaarMerchantForever 1.4.0: new - AH sell panel compares with the vendor price (Vendor value, vs vendor; option AH sell: compare with vendor price, /gmerch ahvendor on|off); /gmerch ahdebug shows the item source and vendor numbers",
        ["3.2.144"] = "notes for GaarMerchantForever 1.3.1: fix - the AH net profit lines now actually show under the Create Auction button (they were never refreshed); /gmerch ahdebug also prints the frame state",
        ["3.2.143"] = "notes for GaarMerchantForever 1.3.0: new - under the Auction House Create Auction button: AH cut (5%, 15% at Booty Bay / Gadgetzan / Everlook), what you receive, deposit back and Real profit; option AH sell: show net profit, /gmerch ahprofit on|off, /gmerch ahdebug",
        ["3.2.142"] = "notes for GaarWindowsForever 1.3.1: fix - the dark background behind the red error / info text now shows (UIErrorsFrame does not expose its lines on this client: the background now follows the messages itself, from the error events and AddMessage, in the frame's font, insert order and fade); new /gwf errors debug and /gwf errors test",
        ["3.2.141"] = "notes for GaarBuffsForever 1.16.1: fix - a Well Fed buff whose tooltip says it gives experience now counts as the XP food buff (a first, incomplete tooltip read no longer hides it for the session)",
        ["3.2.140"] = "notes for GaarWindowsForever 1.3.0: a dark background behind the red error / info text (Out of range ...), only behind lines with text, 20 px padding, fades with the text; hub menu: Error text background + Background opacity; /gwf errors bg on|off, /gwf errors opacity <0-100>",
        ["3.2.139"] = "notes for GaarBuffsForever 1.16.0: fix - the Well-Rested buff (Sleeping Bag) was learned as the XP food buff and hid the food row while it was on; new self-buff row No Well-Rested (click uses a Sleeping Bag from your bags, not at max level), option Sleeping Bag reminder, /gbuff sleepingbag [on|off]",
        ["3.2.138"] = "notes for GaarBagsForever 1.28.0: new setting Auction must beat vendor by (default 20%, /gbf threshold <0-100>): in only-highest mode the auction label wins only when it beats vendor by that percent, otherwise vendor is shown",
        ["3.2.137"] = "notes for GaarBuffsForever 1.15.0: no more 'Missing Mark of the Wild' for a member with WoW Forever's Camp Benefits (Enchanted Lute) buff, which blocks it; when a cast fails with 'A more powerful spell is already active' the row is hidden until that member's buffs change and the blocking buff is learned; /gbuff blockers lists, /gbuff blockers reset clears",
        ["3.2.136"] = "notes for GaarBuffsForever 1.14.0: priests also check Divine Spirit and Shadow Protection (Prayer of Spirit / Shadow Protection count); left-click now casts the group version (Gift of the Wild, Prayer of ..., Arcane Brilliance, Greater Blessing) when you know it, are in a group and have the reagent, right-click the other one; /gbuff best off turns that off",
        ["3.2.135"] = "notes for GaarBuffsForever 1.13.0: Alt-click a Missing row hides that buff for that member, Alt-click a header hides the whole group, until it has been on and gone again (or a reload); /gbuff undismiss brings them back",
        ["3.2.134"] = "notes for GaarXPForever 1.7.0: rested XP is a thin strip along the bottom of the XP bar, above the quest blocks; the bar text shows Rested 34% (+12,450) (option /gxp restedtext on|off)",
        ["3.2.133"] = "notes for GaarPlatesForever 1.5.0: nameplates show elite/rare markers (gold/silver border, 42+ for elite; option /gpf elite on|off)",
        ["3.2.132"] = "notes for GaarWindowsForever 1.2.0: /gwf errors moves Blizzard's red error / info text (Out of range ...) out of the way of tall mobs; hub menu: Move error messages",
        ["3.2.131"] = "notes for GaarXPForever 1.6.0: quests in the log that are not yet complete get a green block on the XP bar right after the orange ready block (option /gxp progbar on|off, colour /gxp progbar color), plus a Quests in progress line in the XP panel",
        ["3.2.130"] = "notes for GaarChatForever 1.8.0: the chat feed shows your own party, raid and instance messages (option: Show my own messages, on by default)",
        ["3.2.129"] = "notes for GaarFishingForever 1.11.0: the Skill line shows the active bonus (+N, green) after the skill, with a pole/lure/buff breakdown in the tooltip and a lure countdown",
        ["3.2.128"] = "notes for GaarFishingForever 1.10.0: session value line on the panel (vendor, and auction with Auctionator), /gfish value",
        ["3.2.127"] = "notes for GaarBagsForever 1.27.0: hovering a bag item shows the value of ALL of it in your bags (price x total count, the count row too); bank buttons keep the stack value",
        ["3.2.126"] = "notes for GaarBuffsForever 1.12.0: self-buff strip sizes itself to its widest row; red fishing pole warning in combat (click re-equips your weapons, /gbuff pole); Cooking check fixed (no more 'no Cooking' with Cooking)",
        ["3.2.125"] = "notes for GaarBagsForever 1.26.3: coin-letter prices on the right side sit flush against the edge",
        ["3.2.124"] = "notes for GaarFishingForever 1.9.0: /gfish rate, catches per skill-up per zone and 25-point skill bracket",
        ["3.2.123"] = "notes for GaarBagsForever 1.26.2: the coin letters g/s/c are gold/silver/copper coloured again (only the letter; the number keeps the price colour)",
        ["3.2.122"] = "notes for GaarBagsForever 1.26.1: the price brightness setting is removed again; right-side prices sit closer to the edge (text) and the coin icon follows the digits closely",
        ["3.2.121"] = "notes for GaarBagsForever 1.26.0: Price brightness setting (50-150%, /gbf brightness), prices stay at full opacity when the item button fades, OUTLINE instead of THICKOUTLINE at font size 11 and below",
        ["3.2.120"] = "notes for GaarBagsForever 1.25.1: right-side price labels are now really right-aligned (the font set on every refresh reset the justification; coin icon offset 0 on the right)",
        ["3.2.119"] = "notes for GaarBagsForever 1.25.0: the price labels and count row can sit on the right side of the item (setting Prices on the right side, /gbf side)",
        ["3.2.118"] = "notes for GaarBagsForever 1.24.0: only the higher of the vendor and auction price is shown, in the top row (setting Only the highest price, /gbf highest; off = both)",
        ["3.2.117"] = "notes for GaarBagsForever 1.23.0: the price labels show the whole stack's value by default (setting Show stack price, /gbf stack; off = per item, the stack on hover)",
        ["3.2.116"] = "notes for GaarBagsForever 1.22.1: coin letters (g/s/c) now take the label colour (no own gold/silver/copper colours); the chosen vendor/auction price colours now show (the client reset them to white); the price font size now reaches 16 on a 37px button where the rows do not meet Blizzard's count",
        ["3.2.115"] = "notes for GaarBagsForever 1.22.0: Blizzard's own stack count is the default again (our count row is an option); with it the vendor price sits in the middle row; price font size is a setting again (the maximum, shrinks to fit)",
        ["3.2.114"] = "notes for GaarBagsForever 1.21.0: price labels in three rows (auction, stack count, vendor) over a whole-item backdrop, one automatic font size, coin letters or icons, option to hide Blizzard's count; the font-size sliders are gone",
        ["3.2.113"] = "notes for GaarBagsForever 1.20.0: hovering a stack fills the whole item with the dark background again; new settings for the price background (on/off) and the price font sizes (normal 11, hover 14 by default)",
        ["3.2.111"] = "notes for GaarFishingForever 1.8.0 and GaarMapsForever 1.9.0: the hub now knows the Fishing skill each classic zone needs (GaarForever.FishingRequirement) and learns it per zone; the map shows it next to the zone level range, and /gfish zone says if you need more skill",
        ["3.2.112"] = "notes for GaarBagsForever 1.19.0: price labels on the left of the item (auction on top, vendor at the bottom) over a half-width dark backdrop; default colours white (vendor) and orange (auction)",
        ["3.2.110"] = "notes for GaarBagsForever 1.18.6: hovering a stack no longer depends on the item button's own mouse script alone; the item tooltip switches the stack price on too, the overlay is kept mouse-free and above the button on every redraw, and /gbf hover tells what the hover did last",
        ["3.2.109"] = "notes for GaarBagsForever 1.18.5: the price overlay frame now explicitly takes neither mouse clicks nor mouse motion, so hover (tooltip and the stack price) stays on the item button; hover errors are kept for diagnosis",
        ["3.2.108"] = "notes for GaarBagsForever 1.18.4: price labels and backdrop now sit on their own overlay frame, so the hover backdrop covers the whole item and the stack count is dimmed under it",
        ["3.2.107"] = "notes for GaarBagsForever 1.18.3: hovering a stack puts a dark backdrop over the whole item and makes the price labels bigger (12px, stepping down to fit)",
        ["3.2.106"] = "notes for GaarBagsForever 1.18.2: when the vendor and auction price labels do not fit side by side (e.g. a stack value on hover), the vendor price moves to a second row instead of being hidden",
        ["3.2.105"] = "notes for GaarBagsForever 1.18.1 and GaarTooltipsForever 1.1.6: hovering a bag item shows the stack value in both price labels on the icon; the extra Sell price (N) tooltip line is gone (the game already shows the stack total)",
        ["3.2.104"] = "notes for GaarBagsForever 1.18.0: the bags scale also applies to the separate bag frames (reagent bag etc.); /gbf reset and the Reset position menu entry reset the scale to 100% too",
        ["3.2.103"] = "notes for GaarBagsForever 1.17.0: price labels are easier to read (dark strip, outlined 9px font, coin icons instead of g/s/c, vendor white and auction light blue, auction wins when both do not fit); pick the colour of each label in the bags menu or here (new colour entry in the menu library)",
        ["3.2.102"] = "notes for GaarBagsForever 1.16.0: scale for the bags window (70-150% in the bags menu and the hub settings, /gbf scale 50-200)",
        ["3.2.101"] = "notes for GaarBagsForever 1.15.0: auction price (lowest buyout per item, from the optional Auctionator addon) in the top-right of every bag item button; /gbf ah on|off or the checkbox in the bags menu",
        ["3.2.100"] = "notes for GaarBagsForever 1.14.1 and GaarTooltipsForever 1.1.5: vendor price moved to the top-left of the item button; hovering a stack now shows a Sell price (N) stack total line",
        ["3.2.99"] = "notes for GaarBagsForever 1.14.0: vendor sell price (one item, largest coin: 1g / 35s / 8c) in the corner of every bag item button; /gbf vendor on|off or the checkbox in the bags menu",
        ["3.2.98"] = "notes for GaarBuffsForever 1.11.3: right-click a self-buff row (XP food / campfire) to dismiss it until you gain that buff again; kept per character, /gbuff self rearm brings dismissed rows back",
        ["3.2.97"] = "notes for GaarGroupForever 1.7.0: role filter for the players under your group finder listing - Tank / Healer / DPS toggles on the Players header, a player stays while any of their roles is on, 'N hidden' count (/ggf lfg)",
        ["3.2.96"] = "notes for GaarBuffsForever 1.11.2: self-buff rows show only while missing or expiring soon (same window as the class buffs, /gbuff expire); both buffs up hides the strip",
        ["3.2.95"] = "notes for GaarBuffsForever 1.11.1: detects WoW Forever's 'Camp Benefits' campfire buff.",
        ["3.2.94"] = "notes for GaarBuffsForever 1.11.0: self buffs on every class - a small strip with your XP food buff and campfire buff and their time left, red when missing; click eats an XP food from your bags or casts Basic Campfire (/gbuff self); detected by keyword, learned IDs in /gbuff status",
        ["3.2.93"] = "notes for GaarGroupForever 1.6.0: threat bars at the bottom of the group bar - one bar per party member with their threat % on your target (or your target's target), highest first, in class colour, aggro marked (/ggf threat on|off)",
        ["3.2.92"] = "notes for GaarQuestsForever 1.16.0: the quest filter's dungeon & raid checkbox is now a 3-way choice - all quests, only dungeon & raid quests, or no dungeon & raid quests (/gqf filter dungeons all|only|none); your old setting carries over",
        ["3.2.91"] = "Removed the old Better...Forever settings-bridge folders from the download (rename migration period over).",
        ["3.2.90"] = "Release with CurseForge required-dependency on GaarForever and suite links in every description.",
        ["3.2.89"] = "notes for GaarQuestsForever 1.15.2: more space between the +/− button and the quest count.",
        ["3.2.88"] = "notes for GaarQuestsForever 1.15.1: the collapse/expand-all +/- button now sits inside the quest log search box at its right end (left of the clear X while typing), no longer overlapping the quest count",
        ["3.2.87"] = "notes for GaarQuestsForever 1.15.0: quest filter in the quest log's gear menu and the tracker menu - only completed or only uncompleted quests, hide dungeon & raid quests; applies to the quest log and the tracker (/gqf filter)",
        ["3.2.86"] = "notes for GaarMapsForever 1.8.0: a yellow ? on the continent and world maps for every quest ready to turn in, at its turn-in point (/gmf turnins on|off); level ranges for Riverglades, Shen'dralas and Mount Hyjal",
        ["3.2.85"] = "notes for GaarMapsForever 1.7.0: a built-in seed of NPC places for the tracked pins (empty for now, filled from our own exports) and /gmf pins export, a copyable window with your learned places",
        ["3.2.84"] = "notes for GaarMapsForever 1.6.0: NPC icons on a zone map for the types checked in the minimap tracking menu (banker, mailbox, flight master, trainers, repair and more), learned as you visit them and shared by all your characters; /gmf pins on|off|clear",
        ["3.2.83"] = "notes for GaarBarsForever 1.6.1: the flyout editor's button in the spellbook is a full-size tab like Missing from bars; while Missing from bars is open only its tab looks selected; spells on your bars through a flyout or a macro no longer get Blizzard's not-on-your-bars glow in the spellbook; the orange frames on spellbook icons (low-rank ring, rotation helper) are hidden by default (/gbars bookframe on|off)",
        ["3.2.82"] = "notes for GaarMapsForever 1.5.3: zones missing from the level table (WoW Forever's new ones) now get their level range from the client when it has one; /gmf status lists the maps that still have none",
        ["3.2.81"] = "notes for GaarBarsForever 1.6.0: Flyouts v2 - each flyout is its own object with a name, an icon and its own macro (GF <name>) that carries it on your bars; a flyout editor (/gbars flyouts, or the button next to Missing from bars in the spellbook); the button's key again while its flyout is open casts entry 1 (/gbars flyout samekey on|off); 1.5 flyouts are converted once",
        ["3.2.80"] = "notes for GaarBarsForever 1.5.2: right-clicking a button with a flyout now really casts the flyout's first entry without opening it (in and out of combat, also after the main bar pages); a /gbars status line says on how many buttons it is set",
        ["3.2.79"] = "notes for GaarBarsForever 1.5.1: spells and macros inside a flyout count as on your bars in the Missing from bars tab (same rank rules); right-click a button with a flyout casts its first entry without opening it (works in combat)",
        ["3.2.78"] = "notes for the new GaarProfessionsForever 1.0.0: a Professions row in the menu and on the Options page (/gprof)",
        ["3.2.77"] = "notes for GaarBarsForever 1.5.0: flyouts on action buttons: drop a spell, item or macro on the + a button shows and it opens a flyout of up to 12 (click or its key, then 1-9, 0, -, = cast; works in combat); right-click or drag out to remove; /gbars flyout on|off and dir up|down|left|right",
        ["3.2.76"] = "notes for GaarBarsForever 1.4.1: the Missing from bars tab moves to the spellbook's bottom-left corner as a square icon tab in Forever's tab look, with a count; the category tabs no longer vanish while its list is open; What's Training?'s tab and ours close each other",
        ["3.2.75"] = "notes for GaarBarsForever 1.4.0: a Missing from bars tab in the spellbook, left of General: one list of the spells that are on no bar or only at a lower rank, in Blizzard's look; drag to a bar, click to cast; /gbars missing on|off",
        ["3.2.74"] = "notes for GaarMapsForever 1.5.2: the zone level is one line in the same spot under Blizzard's hover name in zone view too: the hovered neighbour's range, else this map's; no zone name from us",
        ["3.2.73"] = "notes for GaarMapsForever 1.5.1: the zone level title in zone view sits lower, so Blizzard's hover label for a neighbouring zone no longer covers it",
        ["3.2.72"] = "notes for GaarMapsForever 1.5.0: the zone's level range (Level 35-45, coloured like mob difficulty) on the world map: a title in zone view, under the hover name on the continent map; /gmf levels on|off",
        ["3.2.71"] = "notes for GaarQuestsForever 1.14.0: a +/- button in the quest log header row collapses or expands every zone header at once (/gqf collapse); the tracker's Quests header shows the quest count, Quests 38/40 (/gqf questcount)",
        ["3.2.70"] = "notes for GaarChatForever 1.7.0: autoGroupChannel - the chat box switches to Party/Raid when you join a group and back to your old channel when you leave; /gchat autogroupchannel on|off",
        ["3.2.69"] = "notes for GaarXPForever 1.5.3: rested cap follows Well Rested (180%), auto-detected; /gxp restcap auto|150|180",
        ["3.2.68"] = "notes for GaarXPForever 1.5.2: the Rested line shows % of max rested and the time until rested XP is full",
        ["3.2.67"] = "notes for GaarXPForever 1.5.1: the ready-quest XP segment on the XP bar shows again (the map / quest log is no longer seen as open when it is closed)",
        ["3.2.66"] = "notes for GaarGroupForever 1.5.4: the addon has its CurseForge project id (GaarGroupForever is on CurseForge) and its README shows screenshots of the Tank, DPS and Healer modes, the right-click menu and the options",
        ["3.2.65"] = "notes for GaarGroupForever 1.5.3: the role row is one compact strip (28 px) in every mode; the Healer tank frame moved up beside Drink / OOM (\"No tank\" shows while there is none), so there is no empty space below the buttons",
        ["3.2.64"] = "notes for GaarGroupForever 1.5.2: the panel keeps the same height in Tank, DPS and Healer mode (the role row has a fixed height) and always grows and shrinks downward - the title never moves; an old centre-anchored position is converted once",
        ["3.2.63"] = "notes for GaarBagsForever 1.13.4: the do-not-sell padlock is half the size of its item slot (a quarter of the slot) and sits under the stack count, which stays readable",
        ["3.2.62"] = "notes for GaarGroupForever 1.5.1: role icons stay visible after you pick a role (the active state is now a glow overlay instead of an opaque checked texture)",
        ["3.2.61"] = "notes for GaarGroupForever 1.5.0: Blizzard-style panel - one dialog frame with a title plate, red Blizzard buttons for Ready/Roles/Pull and the tabs, square action-style role and raid-marker buttons, tidy member rows",
        ["3.2.60"] = "notes for GaarBagsForever 1.13.3: WoW Forever has no realms, so gold and item counts are one account-wide list (the bag gold tooltip showed nothing when the client gave no realm name); old realm entries, including ones saved under no realm, are merged in without losing or double counting anything",
        ["3.2.59"] = "notes for GaarGroupForever 1.4.1: fixes the \"blocked from an action only available to the Blizzard UI\" popup at login (the instance panel no longer listens to the combat log, which WoW Forever keeps from addons; bosses are ticked from the kill chat line instead); the Healer tank frame and DPS Assist button no longer sit inside the bar, so the bar can hide, move and scale in combat; /ggf status lists any action the game blocked",
        ["3.2.58"] = "notes for GaarGroupForever 1.4.0: instance info panel (/ggf info, Info button) with levels, bosses and loot for your class",
        ["3.2.57"] = "notes for GaarGroupForever 1.3.0: role modules - Tank (pull marker, lost-aggro warning, healer mana before the pull, loose mobs), Healer (Drink/OOM, dispel alert, tank frame, dead/out-of-range, PvP flag) and DPS (assist tank, wrong target, aggro, CC markers, interrupt); /ggf tank|healer|dps",
        ["3.2.56"] = "notes for GaarBagsForever 1.13.2: the gold hover in the bag window works on more layouts (coin buttons a level deeper, or no frame taking the mouse) and /gbf gold and /gbf status say what it found; a login that knows only your first name no longer folds other characters into you; characters saved before the rename come back once the BetterBagsForever bridge folder is installed",
        ["3.2.55"] = "notes for GaarGroupForever 1.2.0: a dock under the bar with a group overview list, a pre-pull check (/ggf check, local report, Announce on click), a raid marker row and a per-character dungeon run log (/ggf log); each has its own option, all on by default",
        ["3.2.54"] = "notes for GaarGpsForever 1.6.0: hover a flight path on the map to see its direct flight connections (/ggps routes)",
        ["3.2.53"] = "notes for GaarBuffsForever 1.10.0, GaarCastbarsForever 1.4.0, GaarChatForever 1.6.0, GaarFramesForever 1.8.0, GaarGroupForever 1.1.0, GaarLootForever 1.4.0, GaarFishingForever 1.7.0 and GaarXPForever 1.5.0: every addon with a test mode has a Test entry in its menu (kept just before Reset); new test modes for the fishing session panel (/gfish test) and the XP panel (/gxp test); /ggf test is also a menu entry",
        ["3.2.52"] = "notes for the new GaarGroupForever 1.0.0: a Group row in the menu and on the Options page (/ggf)",
        ["3.2.51"] = "notes for GaarBagsForever 1.13.1: the gold of your other characters (hover the bag gold, /gbf gold) is found again: records kept under another spelling of the realm or of your name (\"Dru\" vs \"Dru Tics\") are merged into one and never counted twice",
        ["3.2.50"] = "notes for GaarPlatesForever 1.4.1 and GaarFramesForever 1.7.1: both colour a mob level with the same shared classic difficulty bands, so a plate and the target frame agree",
        ["3.2.48"] = "notes for GaarFramesForever 1.7.0: PvP flag icon beside the portrait, with the flag timer on the player frame",
        ["3.2.47"] = "notes for GaarXPForever 1.4.1: the kills estimate is now (XP left to level) / (average XP per kill); ready or done quest XP no longer lowers it",
        ["3.2.46"] = "notes for GaarPlatesForever 1.4.0: the level number on a plate is coloured by difficulty against your level (option: /gpf levelcolor on|off)",
        ["3.2.45"] = "notes for GaarMailForever 1.5.0: our Open All Mail button takes the place of Blizzard's Open All button in the Inbox (option: /gmail blizzopenall on|off)",
        ["3.2.44"] = "notes for GaarMailForever 1.4.0: an option hides Blizzard's own Open All button in the Inbox (on by default; /gmail blizzopenall on|off)",
        ["3.2.43"] = "notes for GaarMailForever 1.3.1: the Open All button sits a little higher in the Inbox frame",
        ["3.2.42"] = "notes for GaarChatForever 1.5.0: /gchat test and a Show test lines (chat) button put sample chat lines in the main chat frame, to show the tweaks",
        ["3.2.41"] = "notes for GaarLootForever 1.3.1: the Options page text about the Need/Greed/Pass counts and the right-click menu reads correctly again",
        ["3.2.40"] = "notes for GaarFramesForever 1.6.0: spell cost on the player power bar while casting",
        ["3.2.39"] = "the Options > AddOns subpages are now listed A-Z (Bags, Bars, Buffs, Castbars, ...) instead of in load order",
        ["3.2.37"] = "notes for the right-click menus: GaarForever.AttachMenu(target, opts) and FindPortrait; right-click the bag, mailbox and merchant portraits, and the XP, loot, fishing, chat feed, buff and cast bar windows to open that addon's menu",
        ["3.2.36"] = "notes for GaarChatForever 1.3.0: right-click a chat tab: a GaarChat submenu at the bottom of Blizzard's tab menu with the same options as the hub menu",
        ["3.2.35"] = "notes for GaarMapsForever 1.4.1: the portrait right-click button is placed and raised more robustly (re-placed on every map show, own size, above the border) and shows menu errors; /gmf portrait for its state",
        ["3.2.34"] = "notes for GaarMapsForever 1.4.0: right-click the round portrait in the world map's top-left corner to open the GaarMaps menu",
        ["3.2.33"] = "notes for GaarGpsForever 1.5.3: client flight paths and graveyards named zzOLD..., [DNT], DEPRECATED, UNUSED or TEST (dead or test data) are no longer drawn, learned or listed",
        ["3.2.32"] = "notes for GaarGpsForever 1.5.2: learned flight paths only from real evidence; the learned list is reset once - all flight paths are grey until you next open a flight master's map",
        ["3.2.31"] = "notes for GaarGpsForever 1.5.1: learned flight paths green on the map; flight paths and graveyards from the client's own data (WoW Forever zones too)",
        ["3.2.30"] = "notes for GaarMailForever 1.2.0: once a recipient is chosen, an empty mail subject becomes \"From <your full name>\" (/gmail subject on|off); typed text is never replaced and an attached item's name wins",
        ["3.2.29"] = "notes for GaarGpsForever 1.5.0: all graveyards and flight paths on the world and zone map, grey until learned (/ggps flights, /ggps graves)",
        ["3.2.28"] = "notes for GaarXPForever 1.3.8: XP from mobs and quests are kept apart: the kills estimate uses only mob kills (average base XP of the last 20 kills, quest XP no longer inflates it), and XP/hour shows the split (mobs, quests, other)",
        ["3.2.27"] = "surname fixes: shared name helpers (PlayerFullName, NamesMatch, UnitByName); notes for GaarChatForever 1.2.2 and GaarLootForever 1.2.3",
        ["3.2.26"] = "notes for GaarFramesForever 1.5.3: HoT preview while casting now finds the target for characters with a surname",
        ["3.2.25"] = "notes for GaarFramesForever 1.5.2: /gff hotdebug is short enough for one screenshot and ends with the cast summary; new /gff hotdebug cast traces your next cast",
        ["3.2.24"] = "notes for GaarFramesForever 1.5.1: HoT preview while casting Regrowth on yourself now shows",
        ["3.2.23"] = "notes for GaarXPForever 1.3.7: hovering the XP bar changes nothing now; Blizzard's hover text is hidden and our text stays exactly where it was",
        ["3.2.22"] = "notes for GaarXPForever 1.3.6: our XP text no longer jumps right when the mouse hovers the XP bar; it keeps the position it has when Blizzard shows the short non-hover text",
        ["3.2.21"] = "notes for GaarXPForever 1.3.5: the XP bar is found again when a reputation bar is tracked too: both bar containers are scanned, bars are matched by their key or XP structure (rested fill / tick), and the visible XP bar gets the text, orange quest segment and rested shift; /gxp status shows which container and key matched",
        ["3.2.20"] = "notes for GaarFramesForever 1.5.0: overheal past the health bar, HoT shown while casting",
        ["3.2.19"] = "notes for GaarXPForever 1.3.4: the text on the XP bar is now only on the XP bar, never on the reputation bar above it; Blizzard's own XP text is kept and ours (percent, rested, ready-quest XP) is added to the right of it, dropping rested then quest if it would not fit; the orange quest segment and rested shift are locked to the XP bar too",
        ["3.2.18"] = "notes for GaarBagsForever 1.12.0",
        ["3.2.17"] = "notes for GaarXPForever 1.3.3: the rested tick on the XP bar no longer shows a striped block; it now copies the Blizzard tick atlas or tex coords, else draws a thin light line, centred on the end of the rested segment",
        ["3.2.16"] = "notes for GaarXPForever 1.3.2: with ready quests on the XP bar, the rested bar and its tick now sit after the orange quest segment instead of under it",
        ["3.2.15"] = "notes for GaarFramesForever 1.4.4: steadier yellow HoT segment",
        ["3.2.14"] = "notes for GaarQuestsForever 1.13.0: new sort mode, zone",
        ["3.2.13"] = "notes for GaarXPForever 1.3.1: ready quests, their XP and the orange bar segment now update right when a quest completes, is turned in, abandoned or accepted (more quest events, a trailing scan after the throttle, and a follow-up scan about 1 s later)",
        ["3.2.12"] = "notes for GaarBarsForever 1.3.2: spellbook low-rank ring re-evaluated on every page/tab/search change from the spell actually bound to each pooled entry, hidden on entries that are not visible",
        ["3.2.11"] = "notes for GaarBarsForever 1.3.1: the orange low-rank ring in the paged spellbook is now sized and centred on the spell icon, not the whole entry",
        ["3.2.10"] = "notes for GaarXPForever 1.3.0: the XP of ready quests as a coloured segment on the XP bar (/gxp readybar)",
        ["3.2.9"] = "notes for GaarXPForever 1.2.1",
        ["3.2.8"] = "notes for GaarGpsForever 1.4.0",
        ["3.2.7"] = "notes for GaarXPForever 1.2.0",
        ["3.2.6"] = "notes for GaarBagsForever 1.11.0",
        ["3.2.4"] = "The minimap menu lists the addons alphabetically",
        ["3.2.3"] = "GaarMerchantForever still skips locked items when an old BetterBagsForever is installed",
        ["3.2.2"] = "Renamed to GaarForever (new folders; settings move over automatically on first login; new /gf commands, old ones still work); /gf export all and /gf import move every addon's settings; an old Better...Forever addon not yet updated no longer breaks beside the new hub",
        ["3.2.1"] = "Renamed to GaarForever (new folders; settings move over automatically on first login; new /gf commands, old ones still work); /gf export all and /gf import move every addon's settings",
        ["3.2.0"] = "Renamed to GaarForever (new folders; settings move over automatically on first login; new /gf commands, old ones still work)",
        ["3.1.1"] = "notes for every addon's current version",
        ["3.1.0"] = "what's new on login, per-character settings, export / import, /gf selftest",
        ["3.0.2"] = "a Loot row for GaarLootForever",
    },
    GaarBagsForever = {
        ["1.36.2"] = "Fix: the bag footer totals (Sell to vendor / Sell on auction) skipped a bag shown in its own window (Forever's fifth bag slot, e.g. a Spidersilk Sack): they only read bags whose items sit in the Combined Backpack, so an unlocked stack there was never counted and, with everything else padlocked, the auction total read 0. The totals now read every carried bag (the same list as the tooltip counts; never the bank or keyring). New /gbf totaldebug: one line per bag item with bag/slot, item ID, count, locked (manual or gear set), vendor and auction price, and whether it is in the auction total and why not; then the bags left out and the totals",
        ["1.31.4"] = "Quest-item rings: a quest that rewards an item does not need it - reward-only items (Goblin Transponder) get no ring and the tooltip line \"Quest item: reward from <quest>\"; red/green/needed now use the quests that use the item only; /gbf questdebug lists reward quests",
        ["1.31.3"] = "Quest-item rings: quests that reward the item (QuestieDB Item.questRewards) count too, so the Goblin Transponder is green until Gnomer-gooooone! is done; /gbf questdebug says \"item not in QuestieDB\" or \"in QuestieDB, but no quest uses, starts or rewards it\" instead of a plain \"not in QuestieDB\"",
        ["1.31.2"] = "Quest-item rings: back to the single edge ring of 1.31.0 (no halo, no icon tint), but static - no pulse, constant alpha; keep in bank stays green; /gbf questdebug ring line says static",
        ["1.31.1"] = "Quest-item rings: a clear pulsing glow (edge ring, wider halo, tint over the icon) instead of a thin ring that looked like a quality border; keep in bank is now green instead of blue (ring and tooltip line); /gbf questdebug shows each ring's state (shown, visible, alpha, frame level, pulse)",
        ["1.31.0"] = "Quest items: red ring = all quests that use it done or never takeable (safe to destroy), blue ring = a quest that uses it not started yet (keep in bank), tooltip line; needs QuestieDB (optional); option \"Mark quest items (destroy / bank)\", /gbf questitems on|off, /gbf questdebug",
        ["1.13.2"] = "Gold hover in the bag window: every frame in the money frame is hooked, plus a mouse-over check that needs no frame to take the mouse; /gbf gold and /gbf status show the characters per realm, the money frames found and the last hover (or its error); a first-name login no longer folds other characters into yours; characters saved before the rename are merged in once the BetterBagsForever bridge folder is installed",
        ["1.13.0"] = "right-click bag portrait: opens the addon's menu",
        ["1.12.0"] = "Locked items cannot be destroyed, auctioned or traded either: put back in the bags with a popup (dropping on the world, the auction sell slot, a trade slot); one shared popup for every block, mail included",
        ["1.11.0"] = "Locked items cannot be mailed (taken off the Send Mail tab, with a popup); cyan ring on bag items attached to the outgoing mail (/gbf mailglow)",
        ["1.10.1"] = "API: IsItemLocked(itemID), so GaarMerchantForever can ask for locks",
        ["1.10.0"] = "Renamed to GaarBagsForever (new folders; settings move over automatically on first login; new /gbf commands, old ones still work)",
        ["1.9.3"] = "the addon's own name in its menu errors",
        ["1.9.2"] = "shared helpers from the GaarForever library",
    },
    GaarQuestsForever = {
        ["1.16.0"] = "Quest filter: the Hide dungeon & raid quests checkbox is now a 3-way choice under a divider - All quests (any type), Only dungeon & raid quests, No dungeon & raid quests - in the gear menu, the tracker menu and the hub. Combines with Only completed / uncompleted. /gqf filter dungeons all|only|none (on = none, off = all). Your old setting carries over.",
        ["1.15.0"] = "Quest filter: the quest log's gear menu (next to Show Quest Objectives) and the tracker header's right-click menu (Quest log filter) get Show all quests / Only completed / Only uncompleted and Hide dungeon & raid quests. It applies to the quest log list (no gaps, empty zone headers hidden, the count reads Quests: 37/40 (12 shown)) and the tracker's Quests section; map pins are untouched. With auto-watch on, filtered quests are not watched; with it off your watch list is never changed. Hide dungeon & raid quests pauses inside an instance while the dungeon filter is on. /gqf filter all|completed|uncompleted, /gqf filter dungeons on|off",
        ["1.14.0"] = "Collapse-all button in the quest log: a +/- button between the search box and the quests count collapses or expands every zone header (/gqf collapse); the tracker's Quests header shows the quest count (/gqf questcount)",
        ["1.13.0"] = "New sort mode: /gqf sort zone groups quests by quest-log zone, your current zone first, the others A-Z, no zone last; level order inside each zone; re-sorts when you change zone",
        ["1.11.0"] = "Renamed to GaarQuestsForever (new folders; settings move over automatically on first login; new /gqf commands, old ones still work)",
        ["1.10.3"] = "the addon's own name in its menu errors",
        ["1.10.2"] = "uses the GaarForever shared library",
    },
    GaarMapsForever = {
        ["1.9.0"] = "the Fishing skill a zone needs is shown next to the zone level range (fishing icon and number, red / yellow / green by your skill, only if you have Fishing); /gmf fishing on|off",
        ["1.8.0"] = "Quest turn-ins on the continent and world maps: Blizzard shows the yellow ? of a finished quest only on the zone map; now every quest that is ready to turn in also gets its ? on the continent (Kalimdor, Eastern Kingdoms, WoW Forever's own) and the world map, at its exact turn-in point. Hover it for the quest, the zone and the turn-in NPC (the log's Return to ... line); quests turned in at the same spot share one ?. Zone maps are unchanged (Blizzard draws them there). /gmf turnins on|off, a menu entry, and a status line in /gmf status with how many are shown and how many finished quests have no position yet. Zone levels: Riverglades 36-44, Shen'dralas 40-45 and Mount Hyjal 55-60; zone names now match regardless of case and apostrophe",
        ["1.7.0"] = "Tracked pins: a read-only built-in seed (Data/TrackedSeed.lua, our own data only, empty for now) merged with what you learn - your learned places always win. New /gmf pins export [<mapID> | here]: your learned places as text in a copyable window (Select all, Ctrl+C), in exactly the seed's format, so places walked in the capitals can be added to the seed",
        ["1.6.0"] = "Tracked NPC pins: on a map that shows one zone (never a continent or the world map), icons for the town NPCs whose types are checked in the minimap tracking menu - Auctioneer, Banker, Battlemaster, Class and Profession Trainers, Flight Master, Innkeeper, Mailbox, Repair, Stable Master, Food & Drink, Reagents, Poisons, Ammunition - with the tracking type's own icon; they follow the menu as you tick types on and off. The places are learned when you open an NPC's window (merchant, bank, auction house, flight master, trainer, mailbox, innkeeper, stable master, battlemaster) and saved account-wide, so every character shares them. Hover an icon for the name and categories. /gmf pins on|off, /gmf pins clear (asks first), a menu entry, and a status line in /gmf status",
        ["1.5.3"] = "Zone levels for zones missing from the built-in table (WoW Forever's new zones): the range is read from the client (C_Map.GetMapLevels) when it has one, guarded and cached. /gmf status lists the map ids and names that still show no level, so gaps can be reported",
        ["1.5.2"] = "Zone view: one level line, always in the same spot under Blizzard's hover name, no zone name from us; shows the hovered neighbour's range, else the shown zone's",
        ["1.5.1"] = "Zone view: the zone name and level title moved down so Blizzard's hover label for a neighbouring zone no longer draws on top of it",
        ["1.5.0"] = "Zone level range on the world map, Level 35-45, coloured like mob difficulty: a title in zone view and under the hover name on the continent map; classic zone table; /gmf levels on|off, menu entry, /gmf status shows the matched range",
        ["1.4.1"] = "Portrait right-click button fixed: fixed 60x60 size, re-placed and raised above the border every time the map opens, menu errors are shown; /gmf portrait shows its state",
        ["1.4.0"] = "Right-click the round portrait in the world map's top-left corner to open the GaarMaps menu (lock, reset, scale, fade, zone map)",
        ["1.2.0"] = "Renamed to GaarMapsForever (new folders; settings move over automatically on first login; new /gmf commands, old ones still work)",
        ["1.1.3"] = "the addon's own name in its chat lines and menu errors",
        ["1.1.2"] = "uses the GaarForever shared library",
    },
    GaarCastbarsForever = {
        ["1.4.0"] = "Test mode entry moved next to Reset positions & sizes in the menu",
        ["1.3.0"] = "right-click cast bar: opens the addon's menu",
        ["1.2.0"] = "Renamed to GaarCastbarsForever (new folders; settings move over automatically on first login; new /gcf commands, old ones still work)",
        ["1.1.6"] = "the addon's own name in its menu errors",
        ["1.1.5"] = "uses the GaarForever shared library",
    },
    GaarPlatesForever = {
        ["1.5.0"] = "Elite/rare markers: gold border and 42+ for elite, silver border for rare, silver border and + for rare elite, gold for bosses; option /gpf elite on|off (on by default)",
        ["1.4.0"] = "The level number is coloured by difficulty against your level, like Blizzard (grey, green, yellow, orange, red; skull level red); option /gpf levelcolor on|off (on by default)",
        ["1.3.0"] = "Renamed to GaarPlatesForever (new folders; settings move over automatically on first login; new /gpf commands, old ones still work)",
        ["1.2.12"] = "the addon's own name in its menu errors",
        ["1.2.11"] = "secret-safe value checks",
    },
    GaarGpsForever = {
        ["1.6.0"] = "Flight connections on hover: hover a flight path on the map to see the flight paths it connects to directly - lines on the map and a list in the tooltip, green when learned, grey when not (/ggps routes on|off, also in the menu). The network comes from the client's own flight table and is corrected from the routes the game offers at each flight master",
        ["1.5.2"] = "Fix: flight paths you had not learned could show green. Learned now needs positive evidence (a known node on an open flight master's map, Current or Reachable; the client's isUndiscovered only once it has been seen to tell the two apart), and the Alliance and Horde flight master of a town are learned apart. The learned list is reset once: every flight path is grey until you next open a flight master's map. /ggps status lists each flight path on the map with learned yes/no and where that came from",
        ["1.5.1"] = "Map places: learned flight paths are green (unlearned stay grey); flight paths rebuilt from the WoW Forever client's own data - right positions on Mulgore, Eastern Plaguelands, Redridge and Stormwind, separate Alliance and Horde flight masters where a town has both, capitals' flight paths on their zone map too, and the WoW Forever ones (Mount Hyjal, Riverglades); graveyards cross-checked against the vanilla server list (93, with names in the tooltip); the client's own flight path and graveyard lists are merged in when it has them; /ggps status shows per map what each source gave",
        ["1.5.0"] = "Graveyards and flight paths: every spirit healer and flight master of your faction (and the neutral ones) on the world and zone map, also those you have not found; flight paths you have not learned are grey (learned ones are read when you open a flight master's map); /ggps flights on|off, /ggps graves on|off",
        ["1.4.0"] = "Gathering spots: the herbs, ore and chests you gather are remembered; an alert near a known spot you track; /ggps gather (next, hover) points the arrow at the nearest, and the next one on arrival",
        ["1.3.0"] = "Renamed to GaarGpsForever (new folders; settings move over automatically on first login; new /ggps commands, old ones still work)",
        ["1.2.3"] = "the addon's own name in its menu errors",
        ["1.2.2"] = "shared helpers from the GaarForever library",
    },
    GaarFramesForever = {
        ["1.8.0"] = "Test mode entry moved next to Reset positions & scales in the menu",
        ["1.7.0"] = "PvP flag: a faction (or free-for-all) icon beside the portrait of a flagged player, target or party member, and on your own frame the m:ss left while the flag times out (/gff pvp on|off, also in the menu)",
        ["1.6.0"] = "Spell cost on your power bar: while you cast a spell with a cast time, the part of the player frame's power bar (mana, energy, rage ...) the cost will take is drawn bright and gently pulsing with a small -number, red when you do not have enough; gone the moment the cast ends, fails or is interrupted (/gff cost on|off)",
        ["1.5.3"] = "Fix: the HoT preview while casting (Regrowth) found no target for WoW Forever characters with a surname (the cast gives \"First Surname\", the client unit name only the first name); names now match with surname and realm, for you, party and raid",
        ["1.5.2"] = "/gff hotdebug now prints one short line per buff and ends with a compact summary of the HoT cast being made (spell, HoT amount, target and how it was found, which frames draw it and why the yellow or overheal part is or is not shown). New: /gff hotdebug cast arms a trace of your next cast: type it, cast Regrowth, take a screenshot",
        ["1.5.1"] = "Fix: casting a HoT spell (Regrowth) on yourself now shows its HoT preview on your own frame, also with an enemy targeted or the self-cast key held (the preview could land on the enemy instead)",
        ["1.5.0"] = "Overheal: heals past the maximum (incoming heals in red, HoTs in orange-red after them) now hang past the right edge of the health bar on every frame, up to 30% of its width (/gff overheal on|off, /gff overheal cap 0.1-1). HoT while casting: casting Regrowth (or any HoT spell with a cast time) shows its HoT in yellow on the target's frames from the start of the cast, gone on stop or interrupt, handed over to your cast and then the aura without counting twice (/gff hotcast on|off); /gff hotdebug shows the pending cast",
        ["1.4.4"] = "Steadier yellow HoT segment: each HoT keeps its amount (no more flipping between sources), a fallback amount when none is readable, your own HoTs shown in combat, ticks counted from the HoT's schedule and dropped on time, all frames of the same unit redrawn; /gff hotdebug [unit] says per HoT where each number came from and why it adds nothing",
        ["1.3.0"] = "Renamed to GaarFramesForever (new folders; settings move over automatically on first login; new /gff commands, old ones still work)",
        ["1.2.16"] = "the addon's own name in its menu errors",
        ["1.2.15"] = "the addon's own name in its chat lines and menu errors",
        ["1.2.14"] = "secret-safe value checks",
    },
    GaarWindowsForever = {
        ["1.1.0"] = "Renamed to GaarWindowsForever (new folders; settings move over automatically on first login; new /gwf commands, old ones still work)",
        ["1.0.3"] = "the addon's own name in its menu errors",
        ["1.0.2"] = "uses the GaarForever shared library",
    },
    GaarFishingForever = {
        ["1.8.0"] = "zone fishing skill: learns what each zone needs (catches and \"Skill not high enough\" failures), /gfish zone shows it, and a failed cast says how much skill you still need",
        ["1.7.0"] = "test mode: /gfish test or the Test mode menu entry shows the session stats panel with made-up numbers, to place it without fishing",
        ["1.6.0"] = "right-click session stats panel: opens the addon's menu",
        ["1.5.0"] = "Renamed to GaarFishingForever (new folders; settings move over automatically on first login; new /gfish commands, old ones still work)",
        ["1.4.1"] = "the addon's own name in its menu errors",
        ["1.4.0"] = "session stats panel, loud splash mode",
        ["1.3.0"] = "reel in with double right-click, Cast / Reel key",
        ["1.2.2"] = "uses the GaarForever shared library",
    },
    GaarBuffsForever = {
        ["1.17.0"] = "Paladin: the blessing row for yourself asks for the blessing you last put on yourself, marked '(last used)', like the No aura row; your class's assignment until you have put one on (remembered per character; shown in /gbuff status).",
        ["1.16.2"] = "Hide expired buffs while a fishing pole is equipped: with a fishing pole in your main hand (detected by item class, not name) the Missing/Expiring buff box and the self-buff strip (XP food, campfire, Sleeping Bag) are hidden, and come back right away when the pole comes off. New option 'Hide expired buffs while a fishing pole is equipped' (on by default, in the menu); in combat the change waits until combat ends.",
        ["1.16.1"] = "A Well Fed buff whose tooltip mentions experience gain counts as the XP food buff again: an incomplete first tooltip read no longer caches 'not ours' for the whole session.",
        ["1.15.0"] = "Camp Benefits (Enchanted Lute) counts as Mark of the Wild, so the row is no longer shown for a buff the game refuses; a cast that fails with 'A more powerful spell is already active' hides that row until the member's buffs change and learns the blocking buff; /gbuff blockers, /gbuff blockers reset.",
        ["1.12.0"] = "Self-buff strip sizes itself to its widest row; red fishing pole warning row in combat (click puts your weapons back, /gbuff pole on|off); Cooking check fixed: Basic Campfire, Cooking rank spells, GetProfessions and the skill list all count, so 'no Cooking' no longer shows for a character with Cooking.",
        ["1.11.2"] = "Self-buff strip: a row shows only while its buff is missing or expiring soon (time left in brackets, same window as /gbuff expire); both buffs up hides the strip.",
        ["1.11.1"] = "Detects WoW Forever's 'Camp Benefits' campfire buff (campfire keywords: camp benefit, camp bonus).",
        ["1.11.0"] = "Self buffs, every class: a strip next to the buff box shows your XP food buff and campfire buff with time left (red when missing); click eats an XP food from your bags (largest stack) or casts Basic Campfire, greyed out with no food / without Cooking. Found by keyword; learned IDs in /gbuff status. /gbuff self [on|off], /gbuff self food|fire [on|off]",
        ["1.10.0"] = "Test mode entry in the menu (was Test box); it sits just before Reset position",
        ["1.9.0"] = "right-click buff box background: opens the addon's menu",
        ["1.7.0"] = "Renamed to GaarBuffsForever (new folders; settings move over automatically on first login; new /gbuff commands, old ones still work)",
        ["1.6.0"] = "combat dispel icons, lower rank for low-level members, expiring-soon warning /gbuff expire, out-of-range sound fix",
        ["1.5.1"] = "out-of-range members left out unless /gbuff range on",
        ["1.5.0"] = "Fortitude for priests, Arcane Intellect for mages",
        ["1.4.0"] = "dispel panel for priests, paladins and mages",
        ["1.3.0"] = "Shaman support (imbue, Lightning Shield, reagents, dispel)",
    },
    GaarGroupForever = {
        ["1.8.1"] = "Players window moved right so it no longer overlaps the group finder's side tabs (docked just past the rightmost tab; a position saved with 1.8.0 is reset once; /ggf players reset uses the new dock)",
        ["1.8.0"] = "Players window: opens and closes with the group finder, docked to its right side (drag to move, Reset in the menu); lists only the solo players of the current search, closest level first. Filters: Tank/Healer/DPS, level range (auto = your level +-3, or your own min/max), class icons, same activity as your listing; 'N shown / M hidden'. Click selects, Whisper / Invite buttons, right-click whispers, tooltip with zone, roles, comment and activities. Refresh button + reminder (Off, 15, 30, 60, 120 s): the game only allows a search from a click, so when it is due the button pulses instead of searching by itself. Blizzard's group finder list is untouched again (the 1.7 header toggles and list editing are gone; the role choices carry over). /ggf players [on|off|debug|reset|...]",
        ["1.7.1"] = "Group finder role filter: filtered players are removed from the list instead of faded, so it closes up and the scroll range shrinks (no empty slots). Switching a role back on (or /ggf lfg all) brings them back at once; the selected player is never removed. If the list cannot be edited the filter falls back to fading; /ggf lfg shows the mode and how many were removed",
        ["1.7.0"] = "Group finder role filter: Tank, Healer and DPS toggles at the right end of the Players header under your own listing (left of the -). A player is shown while any of their roles is on; players listing no role are always shown; the last role cannot be switched off. 'N hidden' next to the icons. Hidden cards are faded out (not removed), so Group Invite and Send Message keep working. Saved; /ggf lfg tank|healer|dps [on|off], /ggf lfg all; /ggf status shows the viewer and how many are filtered",
        ["1.6.0"] = "Threat bars at the bottom of the bar, in a party: one bar per member (you included) with the threat % on your target, or on your target's target when you target a friend (the tank), highest first, in class colour, name and %, the member with aggro marked gold with the tank shield. Hidden (and the bar shrinks) solo or with no attackable mob. When the game hides threat in combat the bars still show, unsorted. Option Threat bars, /ggf threat on|off|toggle",
        ["1.4.0"] = "instance info: all vanilla 5-man dungeons with recommended levels vs yours and the party's, boss list ticked as bosses die, notable loot for your class (hover a boss; /ggf info [name] for any dungeon); Info button and Show instance info option",
        ["1.3.0"] = "role modules: Tank (pull marker, lost aggro, healer mana before pull, loose mobs), Healer (Drink/OOM, dispel alert, tank frame, dead/out of range, PvP flag), DPS (assist tank, wrong target, aggro, CC markers, interrupt alert); options in the menu, /ggf tank|healer|dps",
        ["1.1.0"] = "Test mode entry in the menu (shows the bar solo, this session only)",
        ["1.0.0"] = "new: a small party bar (only in a party) with Tank / DPS / Healer role buttons and leader shortcuts for ready check, role check and pull countdown (/ggf)",
    },
    GaarProfessionsForever = {
        ["1.0.0"] = "new: a +/- button beside the profession window's Filter button collapses or expands every recipe category, and the Filter menu gets \"Have Part of Materials\" (recipes where you have at least one of the reagents); /gprof collapse, /gprof partial on|off, /gprof status",
    },
    GaarMerchantForever = {
        ["1.3.0"] = "new: net profit lines under the Auction House Create Auction button (AH cut, you receive, deposit back, real profit); option AH sell: show net profit",
        ["1.2.0"] = "right-click merchant portrait: opens the addon's menu",
        ["1.1.1"] = "locked items are still skipped when an old BetterBagsForever is installed (reads its locks too)",
        ["1.1.0"] = "Renamed to GaarMerchantForever (new folders; settings move over automatically on first login; new /gmerch commands, old ones still work)",
        ["1.0.3"] = "the addon's own name in its menu errors",
        ["1.0.2"] = "shared helpers from the GaarForever library",
    },
    GaarTooltipsForever = {
        ["1.1.0"] = "Renamed to GaarTooltipsForever (new folders; settings move over automatically on first login; new /gtip commands, old ones still work)",
        ["1.0.4"] = "the addon's own name in its menu errors",
        ["1.0.3"] = "the addon's own name in its chat lines",
    },
    GaarMailForever = {
        ["1.5.3"] = "Fix: the new-mail envelope on the minimap stayed after the mail was read. Blizzard's icon only hides itself when the client sends UPDATE_PENDING_MAIL, which Forever does not reliably send again after reading, and HasNewMail() can lag. GaarMail now checks again on inbox update, mailbox closed, pending mail and entering the world (and 0.5 / 2 / 5 s later) and hides Blizzard's icon when HasNewMail() is false or the inbox was just seen with every mail read; it never shows it, Blizzard does that for new mail. Option: /gmail mailicon on|off (on). New /gmail icondebug: icon shown?, HasNewMail(), unread mail in the inbox, the last pending-mail event and our last hide",
        ["1.3.0"] = "right-click mailbox portrait: opens the addon's menu",
        ["1.1.0"] = "Renamed to GaarMailForever (new folders; settings move over automatically on first login; new /gmail commands, old ones still work)",
        ["1.0.3"] = "the addon's own name in its chat lines and menu errors",
        ["1.0.2"] = "uses the GaarForever shared library",
    },
    GaarXPForever = {
        ["1.5.0"] = "test mode: /gxp test or the Test mode menu entry shows the XP panel with made-up numbers (also at max level), to place it",
        ["1.4.0"] = "right-click XP panel: opens the addon's menu",
        ["1.2.1"] = "Ready quests: the XP is now read through several fallbacks (it was always 0 on WoW Forever); /gxp ready debug shows the source per quest",
        ["1.2.0"] = "Ready quests: the XP panel shows complete-but-not-turned-in quests with their XP, and time to level / kills count them (/gxp ready)",
        ["1.1.0"] = "Renamed to GaarXPForever (new folders; settings move over automatically on first login; new /gxp commands, old ones still work)",
        ["1.0.4"] = "the addon's own name in its menu errors",
        ["1.0.3"] = "the addon's own name in its chat lines",
    },
    GaarChatForever = {
        ["1.7.0"] = "autoGroupChannel: the chat box switches to Party/Raid when you join a group and back to your old channel when you leave (/gchat autogroupchannel on|off)",
        ["1.6.0"] = "Test: print sample chat lines is the last menu entry; /gchat test unchanged",
        ["1.5.0"] = "/gchat test and a Show test lines (chat) button: sample chat lines in the main chat frame that show the tweaks, for a screenshot",
        ["1.4.0"] = "right-click chat feed window: opens the addon's menu",
        ["1.2.2"] = "your own messages are recognised for characters with a surname",
        ["1.1.0"] = "Renamed to GaarChatForever (new folders; settings move over automatically on first login; new /gchat commands, old ones still work)",
        ["1.0.4"] = "the addon's own name in its menu errors",
        ["1.0.3"] = "the addon's own name in its chat lines",
    },
    GaarBarsForever = {
        ["1.10.1"] = "Fix: flyouts - pressing a button's key a second time casts the flyout's first spell or item also when the key is a mouse button (middle, 4, 5 and up) or has Shift, Ctrl or Alt in it (such as SHIFT-R); before, the flyout only closed. Right-clicking the button and clicking an entry also work with Shift, Ctrl or Alt held",
        ["1.9.0"] = "The orange marker on the action button of the equipped Equipment Manager set now looks like the quest-item ring in the bags: a soft deep-orange ring (2 stacked additive layers, 1.8x the button, static) instead of the solid rounded border. Colour and layers are G.COLOR / G.LAYERS at the top of GearSets.lua",
        ["1.8.1"] = "The orange equipped-set border on the action buttons now has rounded corners (radius 3 px, a pixel staircase per corner) that follow the icon's own rounded corners; same colour, 2px, crisp solid line. Radius is G.RADIUS in GearSets.lua",
        ["1.8.0"] = "Equipment Manager sets on the action bars: the button of the set you have equipped gets the same orange border as gear-set items in the bags; no border when it is not equipped. /gbars gearsets on|off (default on), /gbars gearsetdebug",
        ["1.7.4"] = "Stay in form: out of combat in a druid form, a press that cannot work right now for another reason than the form does nothing, so you stay in the form. Travel Form (and Flight Forms) gets [outdoors] and Aquatic Form [swimming] on the action bars and stance bar (form to form as before where it works; Cat Form indoors + Travel Form no longer drops you to caster form), a mount [outdoors,noswimming]; a caster spell on cooldown or out of range, and an unknown-indoors fallback action, get a no-op. Re-decided on indoor/outdoor, usability, cooldown, target and form changes (throttled) plus a light range/cooldown poll; /gbars formdebug shows the blocked reason (e.g. blocked: not usable here (indoors)). Combat and the bear lock are unchanged",
        ["1.7.3"] = "Faerie Fire is no longer on the caster-only list: it is a single spell on this client that can be cast in Bear / Cat Form, so pressing it never leaves the form. Everything else is unchanged",
        ["1.7.1"] = "Bear form lock in combat: also holds back a caster spell (Healing Touch, Rejuvenation, Mark of the Wild, ...), an item that needs caster form or a mount - this client leaves Bear Form by itself to cast them, so one press pulled you out of bear. Same Press again to leave Bear Form, the second press casts it; mouse and keybinds. Maul, potions and everything usable in bear are untouched. Decided out of combat: live while you are in bear, otherwise the caster-only names, mounts and what was seen leaving bear before; /gbars formdebug counts both kinds",
        ["1.7.0"] = "Druids: two shapeshift helpers, each with its own switch (default on). Leave form automatically (out of combat): while you are in a form, pressing a bar button whose spell, item or mount the form does not allow (Healing Touch, Rejuvenation, Mark of the Wild, a mount, ...) leaves the form and does it in the same press - mouse and keybind; completely inert in combat (/gbars unshift on|off). Bear form lock in combat (press twice to leave): in combat in Bear or Dire Bear Form, pressing Bear Form again or another form (Cat, Travel, Aquatic, Moonkin) on an action bar or the stance bar is held back once with a centred Press again to leave Bear Form; the next press of that button goes through (/gbars bearlock on|off). Right-clicking the buff off or a /cancelform macro cannot be blocked. /gbars formdebug shows the forms, bear index, overlays, keys, armed state and whether the secure code has a clock",
        ["1.6.1"] = "Spellbook: the flyout editor's button next to Missing from bars is now a tab exactly like it (same size, frame and highlight). While Missing from bars is open, only its tab looks selected: Blizzard's selected tab is covered by a plain-looking copy of itself (click it to go back), and everything is as before once you pick a Blizzard tab. A spell that is on your bars through a flyout or a macro no longer gets Blizzard's pulsing not-on-your-action-bars glow. New /gbars bookframe on|off (default off): the orange frames on spellbook icons that are not about missing spells - the low-rank ring on the book's own entries (the ring on the bar buttons stays) and Blizzard's rotation helper frame - are hidden unless it is on; a /gbars status line shows it",
        ["1.6.0"] = "Flyouts v2. A flyout is now its own object (a name, an icon, up to 12 entries) carried on the bars by its own character macro, GF <name> (an account macro when those are full; a chat line when both are). Any button holding that macro opens the flyout, wherever you move it; a plain spell on another button is a normal button. New flyout editor (/gbars flyouts, or the small button next to Missing from bars in the spellbook): list, New, Delete (asks first, deletes the macro too), rename, icon picker or entry 1's icon, entries with up/down/remove, a drop zone to add, and a drag handle to put the macro on any bar button (on N buttons). Pressing the button's key again while its flyout is open casts entry 1 and closes it (/gbars flyout samekey on|off, default on). The + still works: on a flyout button it adds, on any other button it makes a new flyout of the button's action and the dropped one and puts its macro there. A flyout is no longer removed when it drops to one entry. Your 1.5 flyouts are converted once, out of combat (bar buttons, paged form bars included, get the new macro; the old data is kept as a backup); /gbars status shows the result",
        ["1.5.2"] = "Right-click on a button with a flyout now casts the flyout's first entry without opening it: it did nothing before. Works in and out of combat and follows the main bar's page (stances, forms, stealth); an item you have none of does nothing. Left click and the button's key still open the flyout. /gbars status has a line: right-click: entry 1 set on N of M shown overlays",
        ["1.5.1"] = "Missing from bars no longer lists spells (or macros that cast them) that sit in a flyout on a bar button; a lower rank in a flyout is listed as lower rank; the list updates when flyouts change. Right-click a button with a flyout to cast its first entry without opening it (works in combat; an item you have none of does nothing)",
        ["1.5.0"] = "Flyouts: while the cursor holds a spell, item or macro, a + sits on every bar button with an action; drop on it to add it to that button's flyout (up to 12, the button's own action first). Click the button or press its key to open, then 1-9, 0, -, = or a click casts; Escape, the button again or a click elsewhere closes. Works in combat. Right-click or drag an entry out to remove it (out of combat). Saved per character, follows its ability to another button; an arrow marks the button; /gbars flyout on|off and /gbars flyout dir up|down|left|right, an options toggle, a /gbars status line; stays off while FallensFlyouts is loaded",
        ["1.4.1"] = "Missing from bars is a square icon tab in the spellbook's bottom-left corner (Forever's tab look, book icon with a green arrow, a count of the entries, glows while open; click again to go back); the category tabs no longer vanish while the list is open; What's Training?'s ? tab closes the list and opening the list closes its page",
        ["1.4.0"] = "Spellbook tab Missing from bars, left of General: one list of your known, castable, non-passive spells that are on no bar (Not on your bars) or only at a lower rank (Bar has Rank 2 · Rank 3 known), in the spellbook's own look with paging; hover for the tooltip, drag to a bar, click to cast; /gbars missing on|off, menu entry, /gbars status line",
        ["1.1.0"] = "Renamed to GaarBarsForever (new folders; settings move over automatically on first login; new /gbars commands, old ones still work)",
        ["1.0.4"] = "the addon's own name in its menu errors",
        ["1.0.3"] = "the addon's own name in its chat lines",
    },
    GaarLootForever = {
        ["1.4.0"] = "the preview button is named Test: show a preview and sits before the reset button; /glf test unchanged",
        ["1.3.0"] = "right-click recent-rolls panel: opens the addon's menu",
        ["1.2.3"] = "your own rolls are counted under your full name, so characters with a surname are no longer split in two",
        ["1.2.0"] = "Renamed to GaarLootForever (new folders; settings move over automatically on first login; new /glf commands, old ones still work)",
        ["1.1.0"] = "roll result summary panel",
        ["1.0.0"] = "Need / Greed / Pass counts on group loot rolls",
    },
}
Tools.CHANGES = CHANGES

-- ---------------------------------------------------------------------------
-- Saved variables (Core.lua's BindSavedVariables calls Bind with its table)
-- ---------------------------------------------------------------------------

local MAX_SAVED_TEXT = 30000

function Tools.Bind(h)
    hub = h
    local db = h.db
    if type(db.news) ~= "boolean" then db.news = true end
    if type(db.seen) ~= "table" then db.seen = {} end
    -- Versions seen before the folder rename are keyed by the old folder names (BetterBagsForever):
    -- moved to the new ones, so the update is announced once rather than every addon as "new".
    local renamed = {}
    for k, v in pairs(db.seen) do
        if type(k) == "string" and k:match("^Better%w*Forever$") then renamed[k] = v end
    end
    for k, v in pairs(renamed) do
        local new = Lib.DisplayName(k)
        if db.seen[new] == nil then db.seen[new] = v end
        db.seen[k] = nil
    end
    for k, v in pairs(db.seen) do
        if type(k) ~= "string" or type(v) ~= "string" then db.seen[k] = nil end
    end
    if type(db.lastNews) ~= "table" then db.lastNews = {} end
    for i = #db.lastNews, 1, -1 do
        if type(db.lastNews[i]) ~= "string" then table.remove(db.lastNews, i) end
    end
    if db.selftest ~= nil and (type(db.selftest) ~= "string" or #db.selftest > MAX_SAVED_TEXT) then db.selftest = nil end
end

-- The keys Tools keeps in GaarForeverDB (Core.lua drops every other key except minimap).
Tools.DB_KEYS = { news = true, seen = true, lastNews = true, selftest = true }

-- ---------------------------------------------------------------------------
-- Text window: a movable frame with a multi-line edit box, for copy (export, self-test) and
-- paste (import).
-- ---------------------------------------------------------------------------

local popup

local function TryFrame(kind, name, parent, template)
    local ok, f = pcall(_G.CreateFrame, kind, name, parent, template)
    if ok and f then return f end
    ok, f = pcall(_G.CreateFrame, kind, name, parent)
    if ok then return f end
end

local function BuildPopup()
    if popup then return popup end
    local f = TryFrame("Frame", "GaarForeverTextWindow", _G.UIParent, "BackdropTemplate")
    if not f then return nil end
    f:SetSize(580, 380)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if type(f.SetBackdrop) == "function" then
        local FLAT = "Interface\\Buttons\\WHITE8x8"
        f:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 } })
        f:SetBackdropColor(0.07, 0.08, 0.10, 0.97)
        f:SetBackdropBorderColor(0.35, 0.37, 0.42, 1)
    end
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 12, -10)
    f.title:SetPoint("RIGHT", f, "RIGHT", -36, 0)
    f.title:SetJustifyH("LEFT")
    f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.hint:SetPoint("BOTTOMLEFT", 12, 14)
    f.hint:SetPoint("RIGHT", f, "RIGHT", -130, 0)
    f.hint:SetJustifyH("LEFT")

    local close = TryFrame("Button", nil, f, "UIPanelCloseButton")
    if close then
        close:SetPoint("TOPRIGHT", -2, -2)
        close:SetScript("OnClick", function() f:Hide() end)
    end

    local scroll = TryFrame("ScrollFrame", "GaarForeverTextWindowScroll", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -32)
    scroll:SetPoint("BOTTOMRIGHT", -32, 40)
    local edit = TryFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject(_G.ChatFontNormal or _G.GameFontHighlightSmall)
    edit:SetWidth(530)
    if type(edit.SetMaxLetters) == "function" then edit:SetMaxLetters(0) end
    edit:SetScript("OnEscapePressed", function() f:Hide() end)
    -- Read-only while it shows something to copy: typing puts the text back.
    edit:SetScript("OnTextChanged", function(self, userInput)
        if userInput and f.readOnly and self:GetText() ~= f.text then
            self:SetText(f.text)
            self:HighlightText()
        end
    end)
    scroll:SetScrollChild(edit)
    scroll:EnableMouse(true)
    scroll:SetScript("OnMouseDown", function() edit:SetFocus() end)
    f.edit = edit

    local action = TryFrame("Button", nil, f, "UIPanelButtonTemplate")
    if action then
        action:SetSize(110, 22)
        action:SetPoint("BOTTOMRIGHT", -12, 10)
        action:SetScript("OnClick", function()
            if type(f.onAction) == "function" then
                local ok, err = pcall(f.onAction, edit:GetText())
                if not ok then Print("error: " .. tostring(err)) end
            else
                f:Hide()
            end
        end)
        f.action = action
    end
    f:Hide()
    if type(_G.UISpecialFrames) == "table" then table.insert(_G.UISpecialFrames, "GaarForeverTextWindow") end
    popup = f
    return f
end

-- Shows text to copy (onAction nil: the button closes) or an empty box to paste into (text nil,
-- onAction(text) runs on the button). Returns false where no window could be made.
function Tools.ShowText(title, text, hint, actionLabel, onAction)
    local ok, f = pcall(BuildPopup)
    if not ok or not f then return false end
    f.title:SetText(title or "GaarForever")
    f.hint:SetText(hint or "")
    f.readOnly = text ~= nil
    f.text = text or ""
    f.onAction = onAction
    if f.action then f.action:SetText(actionLabel or "Close") end
    f.edit:SetText(f.text)
    f:Show()
    f.edit:SetFocus()
    if f.readOnly then f.edit:HighlightText() end
    return true
end

function Tools.HideText()
    if popup then popup:Hide() end
end

-- ---------------------------------------------------------------------------
-- What's new
-- ---------------------------------------------------------------------------

-- The parts of "1.10.2" as numbers; a part that is not a number compares as text.
local function Parts(v)
    local list = {}
    for p in tostring(v):gmatch("[^%.%-]+") do list[#list + 1] = tonumber(p) or p end
    return list
end

-- true when version a is newer than b.
local function Newer(a, b)
    local pa, pb = Parts(a), Parts(b)
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if type(x) ~= type(y) then x, y = tostring(x), tostring(y) end
        if x ~= y then return x > y end
    end
    return false
end
Tools.Newer = Newer

local function Metadata(name)
    local f = Lib.API("C_AddOns", "GetAddOnMetadata") or Lib.API("GetAddOnMetadata")
    return Str(Lib.Call(f, name, "Version"))
end

-- An installed addon's version: its API table's, else its TOC's (an addon that is loaded but
-- has no API yet). nil when it is not loaded.
local function VersionOf(a)
    local api = hub.API(a)
    if api then
        local v = Str(api.version)
        if v then return v end
    end
    if Lib.AddOnLoaded(a.name) then return Metadata(a.name) end
    return nil
end

local function Note(name, version)
    local list = CHANGES[name]
    return list and list[version] or nil
end

local function NewsLine(name, old, new)
    local note = Note(name, new)
    local text
    if old then
        text = "updated " .. EM_DASH .. " " .. Lib.DisplayName(name) .. " " .. old .. ARROW .. new
    else
        text = "new " .. EM_DASH .. " " .. Lib.DisplayName(name) .. " " .. new
    end
    if note then text = text .. ": " .. note end
    return text
end

-- Compares every installed addon (and the hub) with the versions seen last, records the new
-- ones and returns the lines (an empty list when nothing changed). Printing is left to the caller.
function Tools.CheckNews()
    local db = hub.db
    local seen = db.seen
    local firstRun = next(seen) == nil
    local lines = {}
    local list = { { name = "GaarForever", version = hub.VERSION } }
    for _, a in ipairs(hub.ADDONS) do
        local v = VersionOf(a)
        if v then list[#list + 1] = { name = a.name, version = v } end
    end
    for _, it in ipairs(list) do
        local old = seen[it.name]
        if not firstRun then
            if old == nil then
                lines[#lines + 1] = NewsLine(it.name, nil, it.version)
            elseif Newer(it.version, old) then
                lines[#lines + 1] = NewsLine(it.name, old, it.version)
            end
        end
        seen[it.name] = it.version
    end
    if #lines > 0 then db.lastNews = lines end
    return lines
end

-- At login: the check, and the lines in chat while the switch is on.
function Tools.LoginNews()
    local lines = Tools.CheckNews()
    if hub.db.news then
        for _, l in ipairs(lines) do Print(l) end
    end
end

function Tools.NewsCommand(rest)
    local db = hub.db
    if rest == "on" or rest == "off" then
        db.news = rest == "on"
        Print("what's new at login: " .. Lib.OnOff(db.news))
        return
    end
    if #db.lastNews == 0 then
        Print("nothing new recorded yet. What's new at login is " .. Lib.OnOff(db.news) .. " (/gf news on|off).")
        return
    end
    for _, l in ipairs(db.lastNews) do Print(l) end
end

-- ---------------------------------------------------------------------------
-- Profiles, export and import (addons built on the library's A:InitDB)
-- ---------------------------------------------------------------------------

-- The library addon objects with settings bound, in the hub's menu order.
local function ProfileAddons()
    local out = {}
    for _, a in ipairs(hub.ADDONS) do
        local obj = Lib.addons and Lib.addons[a.name]
        if type(obj) == "table" and obj.dbShared then out[#out + 1] = obj end
    end
    return out
end
Tools.ProfileAddons = ProfileAddons

-- The hub row for a word: key, label, name or slash command.
local function FindRow(word)
    word = tostring(word or ""):lower()
    for _, a in ipairs(hub.ADDONS) do
        if a.key == word or a.label:lower() == word or a.name:lower() == word or a.title:lower() == word
            or a.slash == "/" .. word or a.oldSlash == "/" .. word
            or (a.oldName and a.oldName:lower() == word) then return a end
    end
end

-- The library addon for a word, or nil, why.
local function FindLibAddon(word)
    local a = FindRow(word)
    if not a then return nil, "unknown addon: " .. tostring(word) end
    local obj = Lib.addons and Lib.addons[a.name]
    if type(obj) ~= "table" or not obj.dbShared then
        if Lib.AddOnLoaded(a.name) then
            return nil, a.title .. " keeps its own settings table, not the library's - profiles and export cover only: "
                .. Tools.CoveredText()
        end
        return nil, a.title .. " is not loaded"
    end
    return obj
end

function Tools.CoveredText()
    local names = {}
    for _, obj in ipairs(ProfileAddons()) do names[#names + 1] = obj.title end
    return #names > 0 and table.concat(names, ", ") or "none loaded"
end

local function ModeText(obj)
    return obj:ProfileMode() == "character" and "this character's own settings" or "shared (account-wide)"
end

function Tools.ProfileCommand(rest)
    local mode, word = rest:match("^(%S+)%s*(.-)$")
    if not mode or mode == "" then
        local list = ProfileAddons()
        if #list == 0 then
            Print("no loaded addon keeps its settings through the library, so there is nothing to switch.")
        end
        for _, obj in ipairs(list) do Print(obj.title .. ": " .. ModeText(obj)) end
        Print("/gf profile char <addon|all> - this character gets its own copy (from the shared settings);"
            .. " /gf profile shared <addon|all> - back to the shared settings (the copy is dropped).")
        return
    end
    local target
    if mode == "char" or mode == "character" then target = "character"
    elseif mode == "shared" or mode == "account" then target = "shared"
    else
        Print("/gf profile [char|shared] <addon|all>")
        return
    end
    local list
    if word == "" or word == "all" then
        list = ProfileAddons()
        if #list == 0 then
            Print("no loaded addon keeps its settings through the library.")
            return
        end
    else
        local obj, why = FindLibAddon(word)
        if not obj then
            Print(why)
            return
        end
        list = { obj }
    end
    for _, obj in ipairs(list) do
        local ok, msg = obj:SetProfileMode(target)
        if ok then
            Print(obj.title .. ": " .. ModeText(obj))
        else
            Print(obj.title .. ": " .. tostring(msg))
        end
    end
end

-- ---------------------------------------------------------------------------
-- Export / import of whole saved variables (3.2.1): /gf export all | <addon>, /gf import.
--
-- Every family addon's saved variables (hub.ADDONS rows: db, and charDb for the per-character
-- one), plus the hub's own, as one string:
--   GaarForever.EncodeBundle({ format = "GaarForever settings", v = 1, hub = <version>,
--       from = "Name - Realm", addons = { [folder] = { version = <v>, account = {...}, char = {...} } } })
-- Import parses it by hand (never as code), shows which addons and parts it holds and from which
-- character, asks, then overwrites the included saved variables in place (wiped, then a deep copy)
-- and offers a reload. The per-character part goes to the character importing it. Keys in
-- keep[...] are local data, not settings: left out of an export and left alone by an import.
-- Old single-addon strings (BF1:..., from 3.1's /gf export) are still taken.
-- ---------------------------------------------------------------------------

local BUNDLE_FORMAT, BUNDLE_V = "GaarForever settings", 1
local MAX_BUNDLE_ADDONS = 64

-- The hub's own saved variable: only the minimap button and the news switch are settings.
local HUB_SET = { name = "GaarForever", title = "GaarForever", db = "GaarForeverDB",
    keep = { account = { seen = true, lastNews = true, selftest = true } } }

-- Every set of saved variables the hub knows, hub first, then the menu order.
local function SavedSets()
    local list = { HUB_SET }
    for _, a in ipairs(hub.ADDONS) do
        if a.db then list[#list + 1] = a end
    end
    return list
end
Tools.SavedSets = SavedSets

local function SetLoaded(set)
    if set == HUB_SET then return true end
    return Lib.AddOnLoaded(set.name)
end

-- A copy of a saved variable without its keep keys; nil when it is not a table.
local function Part(set, which, globalName)
    local t = globalName and _G[globalName]
    if type(t) ~= "table" then return nil end
    local keep = set.keep and set.keep[which] or {}
    local c = {}
    for k, v in pairs(t) do
        if not keep[k] then c[k] = Lib.DeepCopy(v) end
    end
    return c
end

local function SetVersion(set)
    if set == HUB_SET then return hub.VERSION end
    return VersionOf(set)
end

-- The row for a word: "hub" / "gf" / "gaarforever" for the hub itself, else FindRow.
local function FindSet(word)
    word = tostring(word or ""):lower()
    if word == "hub" or word == "gf" or word == "gaarforever" or word == "betterforever" then return HUB_SET end
    local a = FindRow(word)
    if a and a.db then return a end
end

local function ExportText(sets)
    local payload = { format = BUNDLE_FORMAT, v = BUNDLE_V, hub = hub.VERSION, from = Lib.CharKey() or "?", addons = {} }
    local names = {}
    for _, set in ipairs(sets) do
        local entry = { version = SetVersion(set), account = Part(set, "account", set.db),
            char = set.charDb and Part(set, "char", set.charDb) or nil }
        if entry.account or entry.char then
            payload.addons[set.name] = entry
            names[#names + 1] = set.title
        end
    end
    if #names == 0 then return nil, "no settings to export (nothing loaded yet)" end
    local text, err = Lib.EncodeBundle(payload)
    if not text then return nil, err end
    return text, names
end

function Tools.ExportCommand(word)
    if word == "" then
        local names = { "all" }
        for _, set in ipairs(SavedSets()) do
            if SetLoaded(set) then names[#names + 1] = set == HUB_SET and "hub" or set.key end
        end
        Print("/gf export all - every installed Gaar...Forever addon's settings as one string;"
            .. " /gf export <addon> - one of them: " .. table.concat(names, ", ") .. ". Paste it with /gf import.")
        return
    end
    local sets
    if word == "all" then
        sets = {}
        for _, set in ipairs(SavedSets()) do
            if SetLoaded(set) then sets[#sets + 1] = set end
        end
    else
        local set = FindSet(word)
        if not set then return Print("unknown addon: " .. tostring(word) .. " (/gf export lists them)") end
        if not SetLoaded(set) then return Print(set.title .. " is not loaded.") end
        sets = { set }
    end
    local text, names = ExportText(sets)
    if not text then return Print("export failed: " .. tostring(names)) end
    local title = (word == "all" and "All settings" or (sets[1].title .. " settings")) .. " (" .. #names
        .. " addon" .. (#names == 1 and "" or "s") .. ", " .. #text .. " characters)"
    local shown = Tools.ShowText(title, text, "Ctrl+A, Ctrl+C to copy. Paste it with /gf import on any character.")
    if not shown then Print("no text window on this client.") end
end

-- The import as plain data: { from, hub, list = { { set, version, account, char } }, skipped = {...} }
-- or nil, why. Only tables are taken as parts; names are matched against the known sets (an old
-- Better... name too); anything else is listed as skipped.
local function ReadBundle(t)
    if type(t) ~= "table" or t.format ~= BUNDLE_FORMAT then return nil, "not a GaarForever settings export" end
    if type(t.v) ~= "number" or t.v > BUNDLE_V then return nil, "made by a newer GaarForever (format " .. tostring(t.v) .. "); update first" end
    if type(t.addons) ~= "table" then return nil, "no addons in it" end
    local byName = {}
    for _, set in ipairs(SavedSets()) do
        byName[set.name] = set
        if set.oldName then byName[set.oldName] = set end
    end
    byName.BetterForever = HUB_SET
    local out = { from = type(t.from) == "string" and t.from or "?", hub = type(t.hub) == "string" and t.hub or "?",
        list = {}, skipped = {} }
    local n = 0
    for name, entry in pairs(t.addons) do
        n = n + 1
        if n > MAX_BUNDLE_ADDONS then return nil, "too many entries" end
        local set = type(name) == "string" and byName[name]
        if not set or type(entry) ~= "table" then
            out.skipped[#out.skipped + 1] = tostring(name) .. " (unknown here)"
        elseif not SetLoaded(set) then
            out.skipped[#out.skipped + 1] = set.title .. " (not installed or not enabled here)"
        else
            local account = type(entry.account) == "table" and entry.account or nil
            local char = set.charDb and type(entry.char) == "table" and entry.char or nil
            if account or char then
                out.list[#out.list + 1] = { set = set, version = type(entry.version) == "string" and entry.version or "?",
                    account = account, char = char }
            end
        end
    end
    table.sort(out.list, function(a, b) return a.set.title < b.set.title end)
    table.sort(out.skipped)
    if #out.list == 0 then return nil, "nothing in it for the addons installed here" .. (#out.skipped > 0
        and (" (skipped: " .. table.concat(out.skipped, ", ") .. ")") or "") end
    return out
end
Tools.ReadBundle = ReadBundle

local function SummaryText(b)
    local lines = { "From " .. b.from .. " (GaarForever " .. b.hub .. "), to " .. (Lib.CharKey() or "this character") .. ":", "" }
    for _, it in ipairs(b.list) do
        local parts = {}
        if it.account then parts[#parts + 1] = "account-wide settings" end
        if it.char then parts[#parts + 1] = "this character's settings" end
        lines[#lines + 1] = "  " .. it.set.title .. " " .. it.version .. ": " .. table.concat(parts, " + ")
    end
    if #b.skipped > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "Left out: " .. table.concat(b.skipped, ", ")
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Apply overwrites these settings (the others stay as they are), then offers a reload."
    return table.concat(lines, "\n")
end

-- Overwrites one saved variable in place: wiped (keep keys stay), then filled with a deep copy.
local function Overwrite(set, which, globalName, data)
    local t = _G[globalName]
    if type(t) ~= "table" then
        t = {}
        _G[globalName] = t
    end
    local keep = set.keep and set.keep[which] or {}
    for k in pairs(t) do
        if not keep[k] then t[k] = nil end
    end
    for k, v in pairs(data) do
        if not keep[k] then t[k] = Lib.DeepCopy(v) end
    end
end

local function ApplyBundle(b)
    local done = {}
    for _, it in ipairs(b.list) do
        local ok, err = pcall(function()
            if it.account then Overwrite(it.set, "account", it.set.db, it.account) end
            if it.char then Overwrite(it.set, "char", it.set.charDb, it.char) end
        end)
        if ok then
            done[#done + 1] = it.set.title
        else
            Print(it.set.title .. ": import failed - " .. tostring(err))
        end
    end
    return done
end
Tools.ApplyBundle = ApplyBundle

local function OfferReload(done)
    local text = "Imported: " .. table.concat(done, ", ") .. ".\n\nThe addons pick the settings up after a reload"
        .. " (until then they may still show, and save, what they had)."
    Print("imported the settings of " .. #done .. " addon(s); reload the UI (/reload) to use them.")
    local reload = Lib.API("C_UI", "Reload") or Lib.API("ReloadUI")
    Tools.ShowText("Settings imported", text, "Reload now, or later with /reload.", "Reload UI", function()
        if reload then reload() else Tools.HideText() end
    end)
end

local CONFIRM = "GAARFOREVER_IMPORT_ALL"

local function Confirm(b)
    local function Go()
        local done = ApplyBundle(b)
        if #done > 0 then OfferReload(done) else Tools.HideText() end
    end
    local dialogs, show = _G.StaticPopupDialogs, _G.StaticPopup_Show
    if type(dialogs) ~= "table" or type(show) ~= "function" then return Go() end
    dialogs[CONFIRM] = {
        text = "GaarForever: overwrite the settings of %s addon(s) with the imported ones? This cannot be undone.",
        button1 = _G.ACCEPT or "Accept",
        button2 = _G.CANCEL or "Cancel",
        OnAccept = function()
            local ok, err = pcall(Go)
            if not ok then Print("import failed: " .. tostring(err)) end
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    if not pcall(show, CONFIRM, tostring(#b.list)) then Go() end
end

-- From the paste box: an export of whole saved variables (GFA1:), or an old one-addon string (BF1:).
local function DoImport(text)
    text = type(text) == "string" and text or ""
    if text:match("^%s*BF1:") then
        local name, t = Lib.DecodeSettings(text)
        if not name then return Print("import failed: " .. tostring(t)) end
        local obj, why = FindLibAddon(Lib.DisplayName(name))
        if not obj then return Print("import failed: " .. tostring(why)) end
        local applied, ignored = obj:ImportSettings(t)
        Print(string.format("imported %d setting(s) into %s (%s)%s.", applied, obj.title, ModeText(obj),
            ignored > 0 and (", " .. ignored .. " unknown or invalid left out") or ""))
        return Tools.HideText()
    end
    local t, err = Lib.DecodeBundle(text)
    if not t then return Print("import failed: " .. tostring(err)) end
    local b, why = ReadBundle(t)
    if not b then return Print("import failed: " .. tostring(why)) end
    Tools.ShowText("Import " .. #b.list .. " addon(s)' settings?", SummaryText(b),
        "Check the list, then Apply (you are asked once more).", "Apply", function() Confirm(b) end)
end
Tools.DoImport = DoImport

function Tools.ImportCommand()
    local shown = Tools.ShowText("Import settings", nil,
        "Paste a /gf export string (Ctrl+V), then Import. Nothing in it is run as code.", "Import", DoImport)
    if not shown then Print("no text window on this client.") end
end

-- ---------------------------------------------------------------------------
-- Self-test
-- ---------------------------------------------------------------------------

local UNITS = { "player", "target", "party1" }

-- A spell the player's class has from early on, for the range calls (Auto Attack otherwise).
local RANGE_SPELL = {
    DRUID = 1126, PALADIN = 19740, PRIEST = 1243, MAGE = 1459, SHAMAN = 331, WARLOCK = 5697,
    HUNTER = 75, ROGUE = 1752, WARRIOR = 772,
}

local function RangeSpell()
    local class = Str(select(2, Lib.Call(_G.UnitClass, "player")))
    return RANGE_SPELL[class or ""] or 6603
end

local function ColorCurve()
    local CU, E, CC = _G.C_CurveUtil, _G.Enum, _G.CreateColor
    if type(CU) ~= "table" or type(CU.CreateColorCurve) ~= "function" or type(CC) ~= "function" then return nil end
    local c = CU.CreateColorCurve()
    if type(E) == "table" and type(E.LuaCurveType) == "table" and E.LuaCurveType.Step ~= nil then
        c:SetType(E.LuaCurveType.Step)
    end
    for x = 0, 5 do c:AddPoint(x, CC(1, 1, 1, 1)) end
    return c
end

-- The first aura's instance ID on a unit (plain number), or nil.
local function FirstAuraID(unit)
    local f = Lib.API("C_UnitAuras", "GetAuraDataByIndex")
    for _, filter in ipairs({ "HARMFUL", "HELPFUL" }) do
        local d = Lib.Call(f, unit, 1, filter)
        if type(d) == "table" and not IsSecret(d) then
            local id = Num(d.auraInstanceID)
            if id then return id end
        end
    end
end

local SKIP = {} -- a probe returns SKIP, why when it could not be asked

local function Need(space, name)
    local f = Lib.API(space, name)
    if not f then error("missing", 0) end
    return f
end

-- { id, unit = true when it is asked per unit, call(unit) }
local PROBES = {
    { id = "issecretvalue", call = function() return Need("issecretvalue") and "function" end },
    { id = "C_UnitAuras.GetAuraDataByIndex", unit = true,
        call = function(u) return Need("C_UnitAuras", "GetAuraDataByIndex")(u, 1, "HELPFUL") end },
    { id = "C_UnitAuras.GetUnitAuraInstanceIDs", unit = true,
        call = function(u) return Need("C_UnitAuras", "GetUnitAuraInstanceIDs")(u, "HARMFUL", 2) end },
    { id = "C_UnitAuras.GetAuraDispelTypeColor", unit = true,
        call = function(u)
            local f = Need("C_UnitAuras", "GetAuraDispelTypeColor")
            local id = FirstAuraID(u)
            if not id then return SKIP, "no aura" end
            local crv = ColorCurve()
            if not crv then return SKIP, "no colour curve" end
            return f(u, id, crv)
        end },
    { id = "UnitAura", unit = true, call = function(u) return Need("UnitAura")(u, 1, "HELPFUL") end },
    { id = "UnitHealth", unit = true, call = function(u) return Need("UnitHealth")(u) end },
    { id = "UnitHealth predicted", unit = true, call = function(u) return Need("UnitHealth")(u, true) end },
    { id = "UnitHealthMax", unit = true, call = function(u) return Need("UnitHealthMax")(u) end },
    { id = "UnitGetIncomingHeals", unit = true, call = function(u) return Need("UnitGetIncomingHeals")(u) end },
    { id = "UnitThreatSituation", unit = true,
        call = function(u) return Need("UnitThreatSituation")("player", u) end },
    { id = "UnitDetailedThreatSituation", unit = true,
        call = function(u) return Need("UnitDetailedThreatSituation")("player", u) end },
    { id = "GetRaidTargetIndex", unit = true, call = function(u) return Need("GetRaidTargetIndex")(u) end },
    { id = "C_Spell.IsSpellInRange", unit = true,
        call = function(u) return Need("C_Spell", "IsSpellInRange")(RangeSpell(), u) end },
    { id = "IsSpellInRange", unit = true,
        call = function(u)
            local f = Need("IsSpellInRange")
            local info = Lib.API("C_Spell", "GetSpellName") or Lib.API("GetSpellInfo")
            local name = Str(Lib.Call(info, RangeSpell()))
            if not name then return SKIP, "no spell name" end
            return f(name, u)
        end },
    { id = "UnitInRange", unit = true, call = function(u) return Need("UnitInRange")(u) end },
    { id = "UnitIsConnected", unit = true, call = function(u) return Need("UnitIsConnected")(u) end },
    { id = "GetWeaponEnchantInfo", call = function() return Need("GetWeaponEnchantInfo")() end },
    { id = "C_LootHistory", call = function()
        local t = _G.C_LootHistory
        if type(t) ~= "table" then error("missing", 0) end
        local have = {}
        for _, n in ipairs({ "GetSortedInfoForDrop", "GetSortedDropsForEncounter", "GetInfoForEncounter",
            "GetNumItems", "GetItem", "GetPlayerInfo" }) do
            if type(t[n]) == "function" then have[#have + 1] = n end
        end
        return #have > 0 and table.concat(have, ",") or "no functions"
    end },
    { id = "GetBindingKey INTERACTTARGET", call = function() return Need("GetBindingKey")("INTERACTTARGET") end },
    { id = "CVar SoftTargetInteract", call = function()
        local f = Lib.API("C_CVar", "GetCVar") or Need("GetCVar")
        return f("SoftTargetInteract")
    end },
    { id = "CustomAuraContainerTemplate", call = function()
        local info = Lib.API("C_XMLUtil", "GetTemplateInfo")
        if info then
            local t = info("CustomAuraContainerTemplate")
            if t == nil then return nil end
            return "template"
        end
        local f = Need("CreateFrame")("AuraContainer", nil, _G.UIParent, "CustomAuraContainerTemplate")
        if f and type(f.Hide) == "function" then f:Hide() end
        return f and "frame made"
    end },
    { id = "CustomAuraContainerGroupDefaultOptions",
        call = function() return type(_G.CustomAuraContainerGroupDefaultOptions) == "table" and "table" or nil end },
}
Tools.PROBES = PROBES

local function Short(v)
    local s = tostring(v)
    if #s > 24 then s = s:sub(1, 22) .. ".." end
    return s
end

-- One result word from a pcall: "error: ...", "secret", "nil", "skip (why)" or "ok (...)".
local function Classify(ok, ...)
    local n = select("#", ...)
    local first = ...
    if not ok then
        if IsSecret(first) then return "error (secret message)" end
        -- Without the "file.lua:12: " prefixes, so the reason fits on the line.
        local msg = tostring(first)
        for _ = 1, 3 do msg = msg:gsub("^[^%s]-%.lua:%d+: ", "") end
        if msg == "missing" then return "missing" end
        if #msg > 50 then msg = msg:sub(1, 48) .. ".." end
        return "error: " .. msg
    end
    -- A secret is checked before anything compares it.
    if IsSecret(first) then return "secret" end
    if first == SKIP then return "skip (" .. tostring(select(2, ...)) .. ")" end
    local otherSecret = 0
    for i = 2, n do
        if IsSecret((select(i, ...))) then otherSecret = otherSecret + 1 end
    end
    local extra = otherSecret > 0 and (", " .. otherSecret .. " more secret") or ""
    if first == nil then
        return (otherSecret > 0 and "nil" .. extra) or "nil"
    end
    if type(first) == "table" then
        local secret, count = 0, 0
        for _, v in pairs(first) do
            count = count + 1
            if IsSecret(v) then secret = secret + 1 end
        end
        if secret > 0 then return "secret fields (" .. secret .. "/" .. count .. ")" .. extra end
        return "ok (table " .. count .. ")" .. extra
    end
    return "ok (" .. Short(first) .. ")" .. extra
end
Tools.Classify = Classify

-- The kind of a result for the summary: ok, nil, secret, error, skip.
local function Kind(r)
    if r:match("^secret") then return "secret" end
    return r:match("^(%a+)") or "?"
end

-- One run: { label, at, rows = { { id, unit, result } } }
local function RunProbes(label)
    local run = { label = label, at = Lib.Call(_G.date, "%H:%M:%S") or "?", rows = {} }
    for _, p in ipairs(PROBES) do
        local units = p.unit and UNITS or { "" }
        for _, u in ipairs(units) do
            run.rows[#run.rows + 1] = { id = p.id, unit = u, result = Classify(pcall(p.call, u)) }
        end
    end
    return run
end
Tools.RunProbes = RunProbes

local function Summary(run)
    local counts, order = {}, { "ok", "nil", "secret", "skip", "missing", "error" }
    for _, r in ipairs(run.rows) do
        local k = Kind(r.result)
        counts[k] = (counts[k] or 0) + 1
    end
    local parts = {}
    for _, k in ipairs(order) do
        if counts[k] then parts[#parts + 1] = counts[k] .. " " .. k end
    end
    return table.concat(parts, ", ")
end

local runs = { out = nil, ["in"] = nil }
local selftestFrame

local function Header()
    local build = { Lib.Call(_G.GetBuildInfo) }
    local class = Str(select(2, Lib.Call(_G.UnitClass, "player"))) or "?"
    local level = Num(Lib.Call(_G.UnitLevel, "player"))
    return string.format("GaarForever %s self-test (library %s) - client %s (%s, interface %s) - %s %s - %s",
        tostring(hub.VERSION), tostring(Lib.version), tostring(build[1] or "?"), tostring(build[2] or "?"),
        tostring(build[4] or "?"), class, tostring(level or "?"), tostring(Lib.Call(_G.date, "%Y-%m-%d") or "?"))
end

-- The full text: one line per probe and unit, out of combat | in combat.
function Tools.SelfTestText()
    local out, inn = runs.out, runs["in"]
    local lines = { Header(), "range spell: " .. tostring(RangeSpell()) }
    lines[#lines + 1] = "out of combat: " .. (out and (out.at .. " - " .. Summary(out)) or "not run yet")
    lines[#lines + 1] = "in combat:     " .. (inn and (inn.at .. " - " .. Summary(inn)) or "not run yet (runs at the next pull)")
    lines[#lines + 1] = ""
    local base = out or inn
    if not base then return table.concat(lines, "\n") end
    for i, r in ipairs(base.rows) do
        local o = out and out.rows[i] and out.rows[i].result or "-"
        local n = inn and inn.rows[i] and inn.rows[i].result or "-"
        local mark = (out and inn and o ~= n) and "  <<" or ""
        lines[#lines + 1] = string.format("%s%s: out %s | in %s%s", r.id, r.unit ~= "" and (" " .. r.unit) or "", o, n, mark)
    end
    return table.concat(lines, "\n")
end

local SELFTEST_HINT = "Ctrl+C to copy and send it. /gf selftest show reopens it."

-- quiet: only refresh the window when it is open, never open it or take the keyboard (the second
-- run happens as combat starts).
local function SaveAndShow(quiet)
    local text = Tools.SelfTestText()
    if #text <= MAX_SAVED_TEXT then hub.db.selftest = text end
    if not quiet then
        Tools.ShowText("GaarForever self-test", text, SELFTEST_HINT)
    elseif popup and popup:IsShown() and popup.readOnly then
        popup.text = text
        popup.edit:SetText(text)
    end
end

-- The differences between the two runs, compact: "UnitHealth target ok -> secret".
local function PrintDiff()
    local out, inn = runs.out, runs["in"]
    if not out or not inn then return end
    local diffs = {}
    for i, r in ipairs(out.rows) do
        local n = inn.rows[i] and inn.rows[i].result
        if n and Kind(n) ~= Kind(r.result) then
            diffs[#diffs + 1] = r.id .. (r.unit ~= "" and (" " .. r.unit) or "") .. " " .. Kind(r.result) .. ARROW .. Kind(n)
        end
    end
    if #diffs == 0 then
        Print("self-test: in and out of combat answer alike.")
        return
    end
    Print("self-test: " .. #diffs .. " call(s) answer differently in combat:")
    for i = 1, math.min(#diffs, 8) do Print("  " .. diffs[i]) end
    if #diffs > 8 then Print("  ... and " .. (#diffs - 8) .. " more in the window") end
end

local function Arm(event)
    if not selftestFrame then
        local ok, f = pcall(_G.CreateFrame, "Frame")
        if not ok or not f then return end
        selftestFrame = f
        f:SetScript("OnEvent", function(self, ev)
            self:UnregisterAllEvents()
            local function Second()
                local label = ev == "PLAYER_REGEN_DISABLED" and "in" or "out"
                runs[label] = RunProbes(label)
                Print("self-test " .. (label == "in" and "in combat" or "out of combat") .. ": " .. Summary(runs[label]))
                PrintDiff()
                SaveAndShow(true)
                Print("self-test done: /gf selftest show for the text to copy.")
            end
            -- A moment later, so the client is fully in (or out of) combat.
            local after = _G.C_Timer and _G.C_Timer.After
            if type(after) == "function" then after(1, function() pcall(Second) end) else pcall(Second) end
        end)
    end
    selftestFrame:UnregisterAllEvents()
    pcall(selftestFrame.RegisterEvent, selftestFrame, event)
end

function Tools.SelfTestCommand(rest)
    if rest == "show" then
        if runs.out or runs["in"] then
            SaveAndShow()
        elseif hub.db.selftest then
            Tools.ShowText("GaarForever self-test (saved)", hub.db.selftest, "Ctrl+C to copy. /gf selftest runs it again.")
        else
            Print("no self-test yet: /gf selftest")
        end
        return
    end
    local inCombat = Lib.InCombat() or Lib.Bool(Lib.Call(_G.UnitAffectingCombat, "player")) == true
    local label = inCombat and "in" or "out"
    runs = { out = nil, ["in"] = nil }
    runs[label] = RunProbes(label)
    Print("self-test " .. (inCombat and "in combat" or "out of combat") .. ": " .. Summary(runs[label])
        .. ". It runs again " .. (inCombat and "when combat ends" or "at your next pull") .. " and compares.")
    Arm(inCombat and "PLAYER_REGEN_ENABLED" or "PLAYER_REGEN_DISABLED")
    SaveAndShow()
end
