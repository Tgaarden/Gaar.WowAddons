# GaarBarsForever

Part of the **Gaar…Forever** suite — [see all addons](https://www.curseforge.com/wow/addons/gaarforever).

> Formerly **BetterBarsForever**. The folder is now `GaarBarsForever` as well; settings from the old Better…Forever names were migrated up to this version (the old settings-bridge folder is no longer shipped and can be deleted). The command is
> now `/gbars` (`/gaarbarsforever`); the old `/bbars` and `/betterbarsforever` still work.
> CurseForge: https://www.curseforge.com/wow/addons/gaarbarsforever

A small standalone addon for the WoW Forever client (`_forever_`, interface 16001). It makes
Blizzard's own action buttons easier to read: a red icon when the action is out of range, a blue
icon when you lack the mana, energy or rage, big cooldown numbers, short hotkey labels, and macro
names you can switch off, plus flyouts: named groups of up to 12 spells, items or macros, each
carried on your bars by a macro of its own, that open from the button and cast with 1-9, 0, -, =
(made with the + on a button or in the flyout editor, `/gbars flyouts`), and for druids: leave a
form automatically out of combat and a bear form lock in combat (see [Druid forms](#druid-forms)). Every part can be switched on or off on its own. It needs GaarForever, the family hub, and no other addon or library, and it is not part of the Gaar suite.

## What it does

| Feature | Default | What it does |
|---|---|---|
| `rangeColor` | on | The icon is tinted red (0.8, 0.1, 0.1) while the action is out of range of your target |
| `manaColor` | on | The icon is tinted blue (0.3, 0.3, 1.0) while you lack the mana, energy or rage (`IsUsableAction`: usable false, notEnoughMana true). Unusable for any other reason stays Blizzard's grey |
| `cooldownText` | on | A big, centred, outlined cooldown number on the button: `56`, `2m`, `1h` (no space, rounded up, the same format as GaarFramesForever's aura times). Nothing for the global cooldown (1.5 s or less) |
| `hotkeyShort` | on | Short hotkey labels: `Mouse Button 4` -> `M4`, `Middle Mouse` -> `M3`, `Num Pad 1` -> `N1`, `Mouse Wheel Up/Down` -> `WU`/`WD`, `Shift-` -> `s`, `Ctrl-` -> `c`, `Alt-` -> `a` (`Ctrl-Shift-4` -> `cs4`). Blizzard's own short forms (`s-`, `MwU`, ...) are shortened the same way |
| `macroText` | on | Macro names on the buttons. Off hides them (the text is made transparent, never hidden) |
| `outOfRangeHotkey` | off | Out of range tints only the hotkey text red, not the icon. While on, it overrides `rangeColor` for the icon |
| `lowRankWarn` | on | While the spellbook is open, an action button whose spell is not the highest rank you know (Claw Rank 1 on the bar, Rank 3 known) gets a pulsing orange ring. The same ring sits on the spellbook entry of the highest rank you know when a bar holds a lower rank of it (Claw Rank 3 in the book gets it when Claw Rank 1 is on the bar), so you see what to drag up (since 1.6.1 only with `bookFrame` on, see below); classic `SpellButton1..12` and the paged `PlayerSpellsFrame` are both handled, and the book rings follow page and tab changes. Rings disappear when the spellbook closes. Rank comes from the spell's `Rank N` subtext, compared with the spellbook. Not re-checked in combat |
| `bookMissingTab` | on | A square icon tab of its own in the spellbook's bottom-left corner, level with the page arrows, in the look of Forever's category icon tabs (a book with a green arrow, the number of entries on it, a glow while open; click it again to go back); tooltip **Missing from bars**. It opens one list, over the spell pages and in the same look (icon frame, name, `Rank 3`, the same grid and paging), of every known, castable, non-passive spell that is on no action bar (**Not on your bars**) or only at a lower rank than the one you know (**Bar has Rank 2 · Rank 3 known**). Hover for the spell tooltip, drag a spell onto a bar, click it to cast. Clicking any Blizzard tab, What's Training?'s **?** tab, the search box or closing the book closes the list; opening the list closes What's Training?'s page. The list never covers the category tab row. Empty: *All your spells are on your bars at their highest rank.* Auto Attack, Auto Shot and Shoot are left out. Opening it is refused in combat; an open list stays as it is in combat and updates afterwards. While the list is open only this tab looks selected: Blizzard's selected category tab is covered by a stand-in of ours (the book's own background, clipped to that tab, under a copy of the tab in its plain look with its icon; click it to go back), the way What's Training? does it; picking any Blizzard tab removes it. Blizzard's own pulsing *not on your action bars* glow on a spellbook icon is hidden for a spell the addon finds on your bars through a flyout or a macro (Blizzard's check cannot see into those), so the book and this list agree |
| `bookFrame` | off | The orange frames on spellbook icons that are not about missing spells: the low-rank ring on the book's own entries (from `lowRankWarn`; the ring on the bar buttons stays) and Blizzard's rotation helper frame (`AssistedCombatIconCover`, the spells of the assisted combat rotation). Off hides both in the spellbook; `/gbars bookframe on` shows them |
| `flyouts` | on | Flyouts on any action button, see [Flyouts](#flyouts) below. `/gbars flyout on\|off`; `/gbars flyouts` (the editor); `/gbars flyout dir up\|down\|left\|right` (default up); `/gbars flyout samekey on\|off` (default on) |
| `gearSets` | on | **Orange ring on the equipped Equipment Manager set:** an action button holding a Blizzard Equipment Manager set (drag it from the Equipment Manager) gets the same deep-orange quest-item-style ring (ADD-blended `UI-ActionButton-Border`, 1.8x, two stacked layers, static) as gear-set items in GaarBagsForever's bags, only while that set is equipped; no ring otherwise. Colour and layers: `G.COLOR` / `G.LAYERS` in GearSets.lua. Follows druid form paging and bar pages. `/gbars gearsets on\|off`, `/gbars gearsetdebug` (since 1.8.0) |
| `formUnshift` | on | Druids only. **Leave form automatically (out of combat):** in a form, a bar button whose spell, item or mount the form does not allow leaves the form and does it in the same press, mouse or key. Inert in combat. See [Druid forms](#druid-forms). `/gbars unshift on\|off` |
| `formBearLock` | on | Druids only. **Bear form lock in combat (press twice to leave):** in combat in Bear / Dire Bear Form, Bear Form again, another form, or (since 1.7.1) a caster spell, an item that needs caster form or a mount is held back once with *Press again to leave Bear Form*. See [Druid forms](#druid-forms). `/gbars bearlock on\|off` |

- **Order.** Out of range wins over no mana. When neither applies, the icon gets its normal
  colour back.
- **Which buttons.** The main bar (`ActionButton1-12`), the multi bars
  (`MultiBarBottomLeft/BottomRight/Right/Left`, `MultiBar5-7`), the bonus and override bars where
  the client has them, plus anything Blizzard's `ActionBarButtonEventsFrame` lists. The stance bar
  (`StanceButton1-10`) and the pet bar (`PetActionButton1-10`) get the cooldown numbers, short
  hotkeys and macro switch; range and mana colours are for action buttons only.
- **Master switch.** `/gbars off` hands every button back exactly as Blizzard draws it: colours,
  hotkey text and colour, macro names and the cooldown's own numbers.

Settings are saved account-wide in `GaarBarsForeverDB`: `enabled`, one key per feature above,
`flyoutDir` and `flyoutSameKeyCast`. The flyouts themselves are saved per character in
`GaarBarsForeverCharDB` (`flyouts2`).

## Flyouts

Since 1.6.0 ("Flyouts v2") a flyout is an object of its own, not something hung on a button's
spell.

- **A flyout and its macro.** A flyout has a name, an icon and an ordered list of up to 12 entries
  (spells, items, macros). It is carried on the bars by its own character macro, `GF <name>` (16
  characters at most), which the addon creates and keeps up to date out of combat: `#showtooltip`
  and a line that casts or uses entry 1 (`/cast <spell>`, `/use item:<id>`, or the body of an
  entry macro), with the flyout's icon. So the button still does something sensible with the addon
  off. When your character macros are full an account macro is used; when both are full a chat
  line says so and the flyout cannot go on a bar until you free a macro slot.
- **Where flyouts show.** Any bar button that holds a flyout's macro opens that flyout; move the
  macro and the flyout moves with it. A plain Travel Form on another button is a normal button.
  The macro is found by its name, and by the macro index -> flyout map kept in
  `GaarBarsForeverCharDB.flyoutMacros`, which is re-resolved by name whenever the macros change
  (they are re-indexed when one is created, renamed or deleted).
- **The flyout editor** (`/gbars flyouts`, or the gear tab right of the *Missing from bars* tab in
  the spellbook's bottom-left corner, the same size and look as that tab): a Gaar window with your flyouts on the left
  (icon and name, **New**, **Delete** - which asks first and deletes the macro too) and, for the
  selected one, its **name** (renames the macro), its **icon** (an icon picker of the game's macro
  icons, or *Use entry 1's icon*), its **entries** (icon, name, rank; move up, move down, remove;
  drop a spell, item or macro on the green zone to add it) and a big **drag handle**: drag it (or
  click it, then click a button) to put the macro on any bar button; *On N buttons* says how many
  hold it now. Edits are out of combat only: in combat the window says it is locked and its
  controls are off. The icon picker is the addon's own grid (Blizzard's icon selector keeps its
  list in state the macro window shares, so it is not used); the icons have no names, so there is
  no search.
- **The +, adapted.** While the cursor holds a spell, an item or a macro (out of combat), a small
  **+** sits on every action bar button that has an action. Dropped on the **+** of a flyout's
  button, the thing is added to that flyout (a duplicate is ignored). Dropped on the **+** of any
  other button, a new flyout is made: entry 1 is the button's action, entry 2 the dropped thing,
  named after entry 1 and with its icon; its macro takes the button's place. Holding a flyout's own
  macro shows no **+** (it is being placed, not added).
- **Opening and casting.** A button with a flyout has a small arrow. Clicking it, or pressing its
  key, opens the flyout and casts nothing. While it is open, `1`-`9`, `0`, `-` and `=` cast entry
  1-12, and clicking an entry casts it; then the flyout closes. **Pressing the button's own key
  again** casts entry 1 and closes it (`/gbars flyout samekey on|off`, default on; off: the key
  closes it, as before; nothing happens if entry 1 is an item you have none of). Since
  1.10.1 this also works for mouse buttons (middle, 4, 5 and up) and for keys with Shift, Ctrl or
  Alt (such as `SHIFT-R`). While a flyout is open, a mouse button that is not a flyout button's key
  only closes it. A left click on the button of an open flyout just closes it. Escape or clicking
  elsewhere closes it.
  Right-clicking the button casts the flyout's first entry directly, without opening it (in and
  out of combat, also when a stance, form or stealth pages the main bar; nothing happens if that
  entry is an item you have none of, as checked out of combat). `/gbars status` says on how many
  buttons the right-click is set. All of this works in combat.
- **Missing from bars.** Spells (and macros that cast a spell) inside a flyout whose macro is on a
  bar count as being on your bars in the spellbook's *Missing from bars* tab, with the same rank
  rules as for bar slots. Ignored while flyouts are off.
- **Look.** Like the game's own flyouts: icons with the cooldown swipe, red out of range, blue
  without mana, grey when unusable, the item count and the key that casts each entry.
- **Removing entries** (out of combat; in combat a chat line says so): right-click an entry in the
  open flyout, or drag it out (it lands on the cursor), or use the editor. **Changed in 1.6.0:** a
  flyout that drops to one entry (or none) is kept; a flyout is deleted only in the editor.
- **From 1.5 (v1) to v2, once.** On the first login with 1.6.0, out of combat, each 1.5 flyout
  (keyed by a button's action) becomes a v2 flyout: named after entry 1, with entry 1's icon, the
  same entries, and its own macro. Every bar slot (1-180, the paged main-bar slots of forms and
  stances included, e.g. the cat bar's 73-84) that holds that action and showed that flyout gets
  the macro instead, so your buttons look and work the same. A 1.5 flyout kept by slot (an action
  that is not a spell, item or macro) is converted but its button is left as it is. The old data is
  kept in `GaarBarsForeverCharDB.flyoutsV1Backup`; chat says `converted N flyouts` once and
  `/gbars status` keeps the result.
- **Saved per character** in `GaarBarsForeverCharDB.flyouts2`. Items you have none of are left out
  of the open flyout (checked out of combat) but stay saved.
- **Bars and keys.** The main bar (`ActionButton1-12`, also when a stance, form or stealth pages it)
  and `MultiBarBottomLeft/BottomRight/Right/Left`, `MultiBar5-7`. The keys are the ones bound to
  the button (`ACTIONBUTTONn`, `MULTIACTIONBARmBUTTONn`).
- **Off** (`/gbars flyout off`, `/gbars off`, or while the addon `FallensFlyouts` is loaded, which
  `/gbars status` then says): no overlay, binding or **+**; the buttons are exactly Blizzard's and
  the flyout macros work as plain macros (entry 1). The flyouts stay saved. With no flyouts at all
  nothing of this is even created.
- **How it stays secure.** A header of ours (`SecureHandlerStateTemplate`) runs restricted
  snippets that show and hide the flyout and bind `1`-`=` and Escape with `SetBindingClick` while
  it is open. Over each button with a flyout sits a `SecureActionButtonTemplate` overlay of ours
  (a child of the button); the button's keys are override-click bindings to that overlay, with
  the button name `Keybind` so the wrap can tell a key from the mouse. Its click is wrapped
  (`SecureHandlerWrapScript`): a left click or a key opens or closes the flyout and cancels the
  secure action; the key while that flyout is open (same-key on) closes it and returns
  `"RightButton"` from the wrap, so the right-click action runs; a right click closes any open
  flyout and lets the overlay's own right-click action run (`type2` with `spell2` / `item2` /
  `macro2`, the flyout's entry 1, on release). A state driver on the main bar's page conditions moves the overlays, and their
  right-click action, with the page in combat. The
  entries are `SecureActionButtonTemplate` buttons (`type1` spell / item / macro), cast on
  release. Frames, attributes, bindings, macros and bar slots are changed only out of combat;
  anything that changes in combat waits for `PLAYER_REGEN_ENABLED`. Blizzard's buttons keep their own attributes, scripts
  and bindings.

## Druid forms

Since 1.7.0, for druids only (other classes get no frames and no menu entries). Both parts are
`Forms.lua`; both work through overlays of the addon's own (`SecureActionButtonTemplate`) over
Blizzard's buttons, so Blizzard's buttons keep their own attributes, scripts and bindings, and with
no overlay shown the bars are exactly Blizzard's.

- **Leave form automatically (out of combat)** (`formUnshift`, `/gbars unshift on|off`, default
  on). While you are in Bear, Dire Bear, Cat, Travel, Aquatic or Moonkin Form and out of combat,
  pressing a bar button (mouse or its key) whose action the form does not allow leaves the form
  and does the action in the same press: the overlay runs `/cancelform` then `/cast <spell>(Rank N)`
  (the button's own rank), `/use item:<id>` or `/cast <mount>`. Which actions:
  - only spells, items and mounts; never macros (flyout macros included), never the form spells;
  - mounts: always, as `/cancelform [outdoors,noswimming]` + `/cast [outdoors,noswimming] <mount>`
    (since 1.7.4), so indoors or swimming the press does nothing and you stay in the form;
  - druid caster-only spells by name (Healing Touch, Regrowth, Rejuvenation, Tranquility, Rebirth,
    Swiftmend, Mark / Gift of the Wild, Thorns, Innervate, Remove Curse, Cure / Abolish Poison,
    Wrath, Moonfire, Starfire, Insect Swarm, Hurricane, Entangling Roots, Nature's Grasp,
    Hibernate, Soothe Animal, Teleport: Moonglade): always in Bear, Cat, Travel and
    Aquatic Form; in Moonkin Form only the healing / buff ones (Moonkin may cast Balance spells);
  - anything else only when the client says it is not usable now (and not for lack of mana) and
    the addon has seen the same action usable in caster form (remembered per character in
    `GaarBarsForeverCharDB.formCasterOK`). So a cat ability on the bear bar is left alone, and so
    is a potion you can drink in a form. Indoors (since 1.7.4) it must also have been seen usable
    in caster form indoors (`GaarBarsForeverCharDB.formCasterIndoors`), so an outdoors-only action
    is not mistaken for a form-blocked one.

  **Stay in form when the form is not the problem** (since 1.7.4). When the action cannot be used
  right now for another reason than your form, the press does nothing - you stay in the form, with
  no message:
  - a caster-only or fallback action that is on cooldown (longer than the global cooldown) or out
    of range of your target, or a fallback action indoors that was never seen usable in caster
    form indoors, gets a no-op overlay. (This client leaves the form by itself for a caster spell,
    so leaving the Blizzard button alone would not be enough.) A light poll, 4 times a second, out
    of combat and only for those few buttons, re-decides when the range answer changes or the
    cooldown ends;
  - Travel Form (and Flight / Swift Flight Form) gets `/cast [outdoors] Travel Form`, Aquatic Form
    `/cast [swimming] Aquatic Form` - on the action bars and the stance bar, no `/cancelform`.
    Outdoors (or swimming) it shifts form to form as before; indoors (or on land) nothing happens.
    Without it the game itself drops the form you are in when you cast a form that cannot be used
    there (Cat Form indoors + Travel Form = caster form plus an error); the addon never caused that.
    The form you are in and the other forms (Bear, Cat, Moonkin) are left alone.
    The addon checks out of combat that the client knows `[outdoors]` / `[swimming]`; if not, it
    decides on the spot instead (blocked: a no-op overlay; otherwise the Blizzard button).
  - Not enough mana is left as before (no overlay).

  Re-decided out of combat on form, slot, page, bar, spell, binding or bag changes, indoor /
  outdoor zone changes (`ZONE_CHANGED_INDOORS`, `ZONE_CHANGED`, `ZONE_CHANGED_NEW_AREA`), the
  breath timer (`MIRROR_TIMER_START` / `STOP`), usability and cooldown updates
  (`SPELL_UPDATE_USABLE`, `ACTIONBAR_UPDATE_USABLE`, `ACTIONBAR_UPDATE_COOLDOWN`,
  `SPELL_UPDATE_COOLDOWN`), a new target and the end of combat, throttled to one rebuild per
  0.15 s. In combat these overlays are hidden by a state driver, so the Blizzard button underneath
  works exactly as always (and the game may still drop a form there).
- **Bear form lock in combat (press twice to leave)** (`formBearLock`, `/gbars bearlock on|off`,
  default on). In combat and in Bear or Dire Bear Form, a press that would take you out of bear -
  Bear Form again, or Cat, Travel, Aquatic or Moonkin Form on any action bar or the stance bar,
  or (since 1.7.1) an action this client leaves bear for by itself - a caster spell (Healing
  Touch, Rejuvenation, ...), an item that needs caster form, a mount - mouse or key - is held back once and a centred *Press again to leave Bear Form* shows. The next
  press of the same button goes through. Pressing another such button arms that one instead;
  leaving combat or bear, or the bar paging, disarms. If the game's secure code has a clock
  (`/gbars formdebug` says), the second press must come within 1.5 seconds; without one it is
  simply the next press of that button, whenever it comes (addon code may not change secure
  state in combat, so it cannot time it out). Out of combat, or in any other form, nothing is
  held back. Which actions leave bear is decided out of combat: while you are in bear, by the
  same rule as leaving a form automatically (live usability); otherwise mounts, the caster-only
  names above and anything seen leaving bear before (per character,
  `GaarBarsForeverCharDB.formBearSeen`). Maul, potions and everything usable in bear stay
  untouched.
- **What cannot be blocked:** right-clicking the Bear Form buff off, a `/cancelform` or
  `/cancelaura` macro, your own macros that cast a form, another addon's buttons. In combat
  (overlays cannot change there) Travel Form indoors still drops Cat Form, and in bear the lock's
  second press goes through as before. Blocks the client does not report out of combat (no valid
  target for a hostile spell, an outdoors-only spell or item the client calls usable indoors, a
  range change between two polls) are not caught.
- **How.** A secure header with two state drivers: the main bar's page (the same conditions as
  the flyouts) and the mode, `[combat,form:<bear>] lock; [combat] off; [form] un; off` (the bear
  index is found out of combat from the stance bar, spell 5487 / 9634 or the name). On every
  change a restricted snippet sets each overlay up: `un` = macro text for the slot its button
  shows, `lock` = `type action` for a slot holding a form spell or an action that leaves bear (stance bar: the form's spell;
  Bear itself `/cancelform`), otherwise hidden. A shown overlay also takes the Blizzard button's
  keys as override bindings, so keys are covered. Its click is wrapped
  (`SecureHandlerWrapScript`): in `lock` the first press is cancelled and arms it. A flyout
  overlay and these never show on the same slot (flyouts are macros). Everything is built out of
  combat; changes in combat wait for the fight to end.
- `/gbars formdebug`: class, the forms and their indexes, the form now, the bear index, both
  switches, combat, the mode and page, the mode driver, the paging check, whether the secure code
  has a clock, the overlays per feature and on which buttons, the ones shown now with their key
  overrides, the armed button, why each slot does or does not leave the form, and the last error.
  Since 1.7.4 also where you are (indoors, swimming), how many buttons the range / cooldown poll
  watches, the blocked buttons (for example `Travel Form: blocked: not usable here (indoors)`,
  `blocked: on cooldown`, `blocked: out of range`) and the stance bar's decisions.

## How it works

- **A ticker of its own** (5 times a second, visible buttons only) reads `IsUsableAction`,
  `IsActionInRange` and the cooldown, and sets the colours and texts.
- **Right after Blizzard.** So that Blizzard's own update never shows its colour for a moment in
  between, the addon also runs right after it, through `hooksecurefunc` on whichever of these the
  client has: the 12.x mixin methods on each button (`UpdateUsable`, `UpdateRangeIndicator`,
  `Update`, `UpdateHotkeys`, `SetHotkeys`) and the older globals (`ActionButton_UpdateUsable`,
  `ActionButton_UpdateRangeIndicator`, `ActionButton_Update`, `ActionButton_UpdateHotkeys`,
  `PetActionButton_SetHotkeys`). `/gbars status` lists which were found. `ActionButton_OnUpdate`
  is not hooked on purpose: it runs every frame for every button, and the ticker covers it.
- **Cooldown numbers.** While the timing is plain, the addon draws its own number from
  `C_ActionBar.GetActionCooldown` (else `GetActionCooldown`; `GetShapeshiftFormCooldown` and
  `GetPetActionCooldown` for the stance and pet bars) in a frame of its own above the swipe, and
  keeps the cooldown's built-in numbers off so they never show twice. Where the client hides the
  timing (a secret), only the client can draw it: the cooldown's own countdown numbers are
  switched on (`SetHideCountdownNumbers(false)`), in the bigger font (`GetCountdownFontString`,
  else `SetCountdownFont`) and in the same `56 / 2m / 1h` format where the client has
  `C_StringUtil`'s rule formatter (`SetCountdownFormatter`). Those are hidden for the global
  cooldown only when the client says so in plain (`isOnGCD`). Whether built-in numbers show at all
  may also depend on the client's `countdownForCooldowns` setting; `/gbars status` prints it.

## Secret values

On the 12.x engine `IsUsableAction`, `IsActionInRange` and cooldown values may come back secret. A
secret is never compared or tested; it only goes into a widget setter that takes it as it is, each
one checked first:

- **Range secret, usable plain:** `Texture:SetVertexColorFromBoolean(inRange, normal, red)` on the
  icon. Without it, a red texture of the addon's own over the icon, with
  `SetAlphaFromBoolean(inRange, 0, 0.55)`.
- **Usable secret:** `SetVertexColorFromBoolean(usable, white, grey)` (blue too when the mana flag
  is plain). Two secret booleans cannot be combined, so then there is no blue. A secret range on
  top uses the red overlay.
- **No setter:** the icon is left to Blizzard.
- **Hotkey mode with a secret range:** Blizzard's own range indicator already reds the hotkey; the
  addon only takes over where the hotkey has `SetVertexColorFromBoolean`.

`/gbars status` counts every secret answer and every missing or refused setter.

## Commands

| Command | Does |
|---|---|
| `/gbars` or `/gbars help` | Help |
| `/gbars on`, `/gbars off` | Switch the addon on or off |
| `/gbars range on\|off` (or `rangeColor`) | Red icon out of range |
| `/gbars mana on\|off` (or `manaColor`) | Blue icon without mana |
| `/gbars cooldown on\|off` (or `cooldownText`) | Cooldown numbers |
| `/gbars hotkey on\|off` (or `hotkeyShort`) | Short hotkeys |
| `/gbars macro on\|off` (or `macroText`) | Macro names |
| `/gbars rangehotkey on\|off` (or `outOfRangeHotkey`) | Out of range: red hotkey instead of red icon |
| `/gbars rank on\|off` (or `lowRankWarn`) | Orange ring on low-rank spells while the spellbook is open |
| `/gbars missing on\|off` (or `bookMissingTab`) | The spellbook tab of spells missing from your bars |
| `/gbars bookframe on\|off` (or `bookFrame`) | The orange frames on spellbook icons: the low-rank ring in the book and Blizzard's rotation helper frame (default off: hidden) |
| `/gbars flyout on\|off` (or `flyouts`) | Flyouts on action buttons |
| `/gbars flyouts` | Open (or close) the flyout editor |
| `/gbars flyout dir up\|down\|left\|right` | Which way flyouts open (all of them; default up) |
| `/gbars flyout samekey on\|off` | The button's key again while its flyout is open: casts entry 1 (on, default) or closes it (off) |
| `/gbars gearsets on\|off` (or `gearSets`) | Orange ring on the action button of the equipped Equipment Manager set |
| `/gbars gearsetdebug` | Buttons holding an Equipment Manager set, whether it is equipped, whether the ring is on |
| `/gbars unshift on\|off` (or `formUnshift`) | Druids: leave form automatically (out of combat) |
| `/gbars bearlock on\|off` (or `formBearLock`) | Druids: bear form lock in combat (press twice to leave) |
| `/gbars formdebug` | Druids: forms, bear index, form overlays per feature and their buttons, keybind overrides, combat, armed state, restricted timer |
| `/gbars status` | Version, the switches, the buttons handled (action, stance, pet), the hooks found and the ones this client lacks, the secret answers counted, which secret-safe setters and cooldown APIs exist, `countdownForCooldowns`, the client countdown formatter, the missing tab (spells not on a bar, spells on a bar at a lower rank, whether the tab is anchored, the last error), the spellbook marks (whether the rotation helper frame is hidden, and on how many icons each of Blizzard's two marks is hidden now), the flyouts (saved, on bars and the slots holding their macros, buttons with an overlay and how many of them are shown now, direction, what the same key does, the 1.5 conversion's result, whether the main bar's paging matches, and on how many shown overlays right-click casts entry 1) and the last error caught |

A feature command with no `on`/`off` toggles it. `/gaarbarsforever` works as well as `/gbars`.

## With GaarForever (required)

Since 1.0.1 this addon lists `GaarForever` (the GaarForever folder) under `## Dependencies`: install the `GaarForever` folder next to it, or the client will not load this addon. GaarForever also gives it a page under **Esc > Options > AddOns > Gaar Forever**, built from the same `MenuEntries()` as the hub's menu, with a short intro at the top; that intro comes from `Intro()`, a field the API table gained in 1.0.1 (it is also the first line of the slash command's help).

Since 1.0.2 it takes its shared helpers from GaarForever's library (`GaarForever`, `Lib.lua`) instead of carrying its own copies: the chat prefix, the secret-value checks (`IsSecret`, `Num`, `Str`), `InCombat`, the cooldown text (`TimeShort`) and the drawing of its menu (`RenderMenu`). Nothing you see or set changed.

[GaarForever](../GaarForever/README.md) is the family hub with one minimap button
whose menu can hold this addon's options: **Enabled**, then one checkbox per feature (**Red icon
out of range**, **Blue icon without mana**, **Cooldown numbers**, **Short hotkeys**, **Macro
names**, **Out of range: red hotkey instead of red icon**). They go through the same functions as
the slash command. This addon has no minimap button or menu of its own, so nothing here changes
with or without the hub.

The hub talks to this addon only through `GaarBarsForeverAPI`:

| Field | What it is |
|---|---|
| `version` | This addon's version, a string |
| `StatusLine()` | One line of state, e.g. `on · 120 buttons · 5/6 features`, or `off` |
| `MenuEntries()` | The options as plain data (`{ text, func }`, `{ text, checkbox, checked, func }`, `{ text, radio, checked, func }`, `{ text, submenu }`, `{ divider }`), for a menu drawn without `MenuUtil` |
| `AddMenuEntries(root)` | Adds the same options to a `MenuUtil` root or submenu description |
| `SetMinimapHidden(hidden)` | Does nothing: there is no minimap button to hide. It is there so every addon the hub knows has the same API |

## How it stays out of the way

- Action buttons are secure. Blizzard code is only followed, never replaced: `hooksecurefunc`
  only. No Blizzard function, script or table is written, no protected function is called, and no
  button is shown, hidden, moved or given an attribute. Flyouts use secure frames of the addon's
  own (see [Flyouts](#flyouts)).
- Only visual properties of non-secure regions change: the icon's vertex colour, the hotkey's
  text and colour, the macro name's alpha and the cooldown's own countdown numbers, plus textures,
  font strings and one plain frame per button that the addon creates itself, out of combat (a
  `/reload` in combat waits for `PLAYER_REGEN_ENABLED`).
- Every client API is checked with `type(...) == "function"` before use, every handler runs in
  `pcall` (the last error is kept for `/gbars status`), and a secret value is never compared or
  tested.
- Saved variables are read at `ADDON_LOADED`, never at file scope.
- **The spellbook tab** (`BookTab.lua`) only reads Blizzard's spellbook: its tab system, categories
  and pages are never changed and its selected tab is left alone; Blizzard tab clicks are followed
  with `hooksecurefunc` (`SetTab`) and `HookScript`. The spell icons in the list are the addon's
  own `SecureActionButtonTemplate` buttons (`type1 = "spell"`), so clicking casts. They are given
  their spell, shown, hidden and moved only out of combat, and their panel sits in the spellbook
  only while the tab is open, so the book carries no secure frames of ours otherwise.
  The stand-in over Blizzard's selected tab is frames of ours only (none protected), anchored to
  that tab; nothing of the tab is set. On Blizzard's own spellbook items exactly two textures are
  hidden and shown again (`Button.ActionBarHighlight`, `Button.AssistedCombatIconCover`), from
  `hooksecurefunc` on each item's `UpdateActionBarAnim` / `UpdateAssistedCombatState` and on the
  paged frame's `DisplayViewsForCurrentPage`; Blizzard's animation is never played or stopped by
  the addon and no field of theirs is written.

## Names it relies on

From Blizzard's retail FrameXML, which Forever's UI follows
([Gethe/wow-ui-source](https://github.com/Gethe/wow-ui-source)): the action button names above,
`ActionBarButtonEventsFrame`, the button fields `action`, `icon`, `HotKey`, `Name` and `cooldown`,
`IsUsableAction`, `IsActionInRange`, `HasAction`, `C_ActionBar.GetActionCooldown`,
`GetActionCooldown`, `GetShapeshiftFormCooldown`, `GetPetActionCooldown`, `RANGE_INDICATOR`, `GetActionInfo`, `C_Spell.GetSpellSubtext`, `C_SpellBook` (or `GetSpellBookItemInfo`), `SpellBookFrame` / `PlayerSpellsFrame`,
`Texture:SetVertexColorFromBoolean`, `Region:SetAlphaFromBoolean`, `CreateColor`,
`Cooldown:SetHideCountdownNumbers`, `GetCountdownFontString`, `SetCountdownFont`,
`SetCountdownFormatter`, `C_StringUtil.CreateNumericRuleFormatter`, `issecretvalue`,
`issecrettable`, `hooksecurefunc` and `InCombatLockdown`. It ships a `_Camelot` TOC and a plain
fallback TOC, both at 16001.

## License

MIT, see [LICENSE](LICENSE).

## Support

If you enjoy this addon, you can [buy me a coffee](https://buymeacoffee.com/tgaarden) ☕

## Screenshots

**Bars**

<img src="../../docs/screenshots/GaarBarsForever/1-bars.jpg" alt="Bars" width="600">

**Bars nomana**

<img src="../../docs/screenshots/GaarBarsForever/2-bars-nomana.jpg" alt="Bars nomana" width="600">

**Bars cooldown**

<img src="../../docs/screenshots/GaarBarsForever/3-bars-cooldown.jpg" alt="Bars cooldown" width="600">

**Spellbook ring**

<img src="../../docs/screenshots/GaarBarsForever/4-spellbook-ring.jpg" alt="Spellbook ring" width="600">

**Options**

<img src="../../docs/screenshots/GaarBarsForever/5-options.jpg" alt="Options" width="600">

**Missing tab**

<img src="../../docs/screenshots/GaarBarsForever/6-missing-tab.jpg" alt="Missing tab" width="600">

**Missing list**

<img src="../../docs/screenshots/GaarBarsForever/7-missing-list.jpg" alt="Missing list" width="600">

**Flyout**

<img src="../../docs/screenshots/GaarBarsForever/8-flyout.jpg" alt="Flyout" width="600">

**Flyout 2**

<img src="../../docs/screenshots/GaarBarsForever/9-flyout-2.jpg" alt="Flyout 2" width="600">

**Spellbook ranks and flyout editor tabs**

<img src="../../docs/screenshots/GaarBarsForever/10-book-tabs.jpg" alt="Spellbook ranks and flyout editor tabs" width="600">

**Flyout editor**

<img src="../../docs/screenshots/GaarBarsForever/11-flyout-editor.jpg" alt="Flyout editor" width="600">

**Flyout macro on a bar button, opened**

<img src="../../docs/screenshots/GaarBarsForever/12-flyout-macro.jpg" alt="Flyout macro on a bar button, opened" width="120">
