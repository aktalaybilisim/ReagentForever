# ReagentForever - project handoff

Written 2026-12-17 for the coding agent that takes this project over. Read this file first, then the `wow-addon`
skill (`~/.agents/skills/wow-addon/SKILL.md` and `modern-clients.md`); the skill's rules apply to this repo.

**Türkçe özet:** Bu belge projeyi devralan kod ajanı içindir. Addon'un ilk sürümü (0.1.0) yazıldı ve otomatik
testlerden geçti. Oyunda açılıyor, ama son eklenenler oyunda denenmedi. İlk iş oyun içi doğrulamadır (bölüm 6). Kullanıcıyla
Türkçe konuşun; kod, yorumlar, commit mesajları ve CHANGELOG İngilizce kalır. Commit, tag, push ve yayın
yapmayın; iş bitince `.release/COMMIT_HANDOFF.md` dosyasını güncelleyin.

## 1. What the addon is

ReagentForever answers one question for a WoW Forever player: "what is this material I hold good for?" The user's words
(2026-12-17): it is not only for levelling; the point is what the materials on you are useful for. So a recipe you know is
a use even when it is grey or the profession is at 300. Skill points are one use, and the first one named.

- **Tooltip:** a verdict on every material, from the character's professions, skill, known recipes and stock.
- **Ctrl + click:** a post hook on `HandleModifiedItemClick` (`C.hookItemClick`), so every bag addon and chat link is
  covered and the game's own click is left alone. Ctrl alone (Alt + click is Bag Forever's reserve, Shift + click the
  chat link). Left: `UI.showMaterial` opens Recipes on the best profession with the item's name searched (the page's
  choices cleared); right (`GetMouseButtonClicked`): that profession's Route; no profession of yours: the item's page.
- **Loot message:** one chat line when a material that is good for something lands in the bags.
- **Window (`/rf`):** four tabs. Materials: bags and bank, grouped by use. Route: what to craft next in each crafting
  profession, with have / need counts. Recipes: every recipe of a profession, with sources and filters. Settings. Over
  them a detail page: everything made of a material, or where a missing recipe is learned and what it takes.

The differentiator is the verdict at the moment of looting, tied to the player's own skill and stock, plus Turkish.
"Which recipes use this item" and "cheapest levelling route" already exist in other addons (PRR, CraftForge,
SkillUp Forever, Mastercraft); do not present those as new.

## 2. State on 2026-12-17

| Area | State |
| --- | --- |
| Code | Version 0.1.0 written: 10 Lua files, TOC, Bindings.xml |
| Data | `Data/Forever.lua` generated: 2,255 recipes; recipe items with a vendor 848, drop 765, world drop 278, quest 117, chest or box 26; 1,536 NPCs (1,118 with a map spot), 25 dungeon entrances, 81 vendor goods, rank books and quests for Cooking, First Aid and Fishing, 16 recipes that need a specialisation (312 KB) |
| Automated tests | `npm test` passes: Lua 5.1 syntax, 77 unit cases, 211 fake-game checks. `npm run globals:strict` passes |
| In-game | Loads, the window opens and the route is right (user's screenshots, 2026-12-17). On 2026-12-18 the user says the detail page with its map pins opens and is fine. The new filter of the Recipes tab and the coloured skill bar of the recipes have **not been seen in the game yet** |
| Git | No repository yet (`git init` not done). Nothing committed or published |
| Junction | Created on 2026-12-17; the client sees the addon. `/reload` is enough until a new file is added |
| Docs | README.md, README.tr.md, CHANGELOG.md, `.release/COMMIT_HANDOFF.md` |
| Logo | `tools/make_logo.py` draws it (the family style): `media/`, `ReagentForever/Media/Logo.tga` |
| Missing | Screenshots, CurseForge page, prices, Classic Era data |

## 3. Decisions already made (change only if the user says so)

| Decision | Choice | Why |
| --- | --- | --- |
| Target client | WoW Forever only: `## Interface: 16001` | Era needs its own data and the old trade skill API |
| Data source | A slice of forever-db, embedded | One open source for recipes, vendors, trainers; no dependency for the player |
| Licence | GPL-3.0-or-later | forever-db's merged data is GPL-3.0. The user's other addons are MIT, so this one differs |
| Name | `ReagentForever` | Working name. Not checked against CurseForge for a clash |
| Installed addons | Not a data source | The user asked for open sources only. Never copy data or code from installed third-party addons |
| Wowhead | Not scraped | No public data API found; terms not confirmed. Use it only to spot-check single facts by hand |
| Language | Follows the game client (`trTR` = Turkish, else English); only `/rf lang` is saved | The skill's rule: never a saved default |
| thott.bot (MCP) | Checks only, not a data source | No data licence confirmed. Good for spot-checking thresholds, reagents, hotfixes and the player's real recipe counts |
| Prices | Not in 0.1.0 | The route minimizes reagent units per expected skill point instead |
| Filter | A search and one-click buttons, a source alone by default, live counts (2026-12-18) | With nine check boxes "only vendors" took three clicks; the user asked for something more effective |
| Every profession | Routes buy recipes too; Mining has no route; rank books and quests are named; specialisations are marked (2026-12-18) | The user asked to finish all professions before the release. Without vendor recipes Tailoring stopped at 255, Blacksmithing at 285, Cooking at 280, First Aid at 210 |
| Skills of a recipe | A bar in orange, yellow and green with its four numbers and a mark at your skill (2026-12-18) | The user asked for it as the profession window shows it. Every colour is equally wide, so the numbers never overlap |
| Bank | Read from a bag addon: Bag Forever first and named as the recommended one, then Bagnon, then Baganator | The user's request. Their tables are only read; nothing of their code is used |

## 4. Architecture

Load order (TOC): `Data.lua`, `Data\Forever.lua`, `Parser.lua`, `Verdict.lua`, `Planner.lua`, `Compat.lua`,
`State.lua`, `Core.lua`, `Tooltip.lua`, `UI.lua`.

| File | Touches the game API | Role |
| --- | --- | --- |
| `Data.lua` | No | Version, `ns.T`, `ns.L`, defaults, profession names (TR / EN), colours |
| `Data/Forever.lua` | No | Generated tables. Returns early unless `WOW_PROJECT_ID == 18` |
| `Parser.lua` | No | `stripEscapes`, `itemID(link)` |
| `Verdict.lua` | No | `color`, `chance`, `stages` and `along` (the coloured skill bar), `buildUses`, `gives` (can it still bring points), `recipeState`, `judge` |
| `Planner.lua` | No | `plan(skillLine, skill, target, recipes, opts)`; `opts.learnable(spell)` says how a recipe you miss is learned (`trainer`, `vendor`), steps carry it as `how` |
| `Compat.lua` | Yes | Every profession, item, bag and tooltip call; pcall + `issecretvalue` on every value. `savedBank`: the bag addons' bank |
| `State.lua` | Through Compat | Professions, known recipes, other characters (`altsFor`), names, stock (`held`, `crafts`; kept for 2 s or until `forgetHeld`), a recipe as it is to the character (`recipe`), where it is learned (`sources`, `sourceKinds`, `sourceText`, `rankTrainer`), the routes and what they take (`route`, `routeNeeds`; kept until `forgetRoutes`) |
| `Core.lua` | Yes | Event dispatcher, debounce (`soon`), loot messages, slash commands, action log |
| `Tooltip.lua` | Yes | `ns.Describe` (shared wording) and the tooltip hook |
| `UI.lua` | Yes | The window, built as Buff Up Forever's: portrait frame, tabs, icon rows; no secure frames. Lists make only the rows in sight (`scrollList`). `UI.materials`, `UI.recipes`, `UI.usesOf` and `UI.split` need no frame. `UI.open` / `UI.back`: the detail page |

Rules to keep:
- Pure logic stays in `Verdict.lua` and `Planner.lua` so it is unit testable. New game calls go into `Compat.lua`.
- Every displayed string goes through `ns.T(ns.L("Türkçe", "English"))`.
- The look is the family's: the game's own templates and art only (the skill's `secure-ui.md`), and the tooltip block starts
  with a blank line and the addon's name in blue, as Bag Forever's. With Bag Forever's counts on the tooltip ours are left out.
- No secure frames, no chat or addon messages sent, no network. Nothing is printed or added to tooltips in combat.

### Data format (`Data/Forever.lua`)

```lua
ns.Recipes[spellID] = { skillLine, learnAt, yellow, green, grey, madeItem, { reagentItem, count, ... },
                        trainer (1/0), { recipeItem, ... }, specialisation (a spell, 0 = none) }
                                          -- the specialisation only when every trainer asks for it and no item teaches it
ns.RecipeVendors[recipeItem] = { npcID, limitedStock (1/0), ... }   -- at most 3 for each side
ns.RecipeDrops[recipeItem] = { npcID, chance per 10000, ... }        -- at most 5, the best first; 0 = not known,
                                          -- below 0: -(100 * looted + dropped) when fewer than 30 were looted
ns.RecipeWorld[recipeItem] = { lowest, highest level }               -- dropped by 20 creatures or more
ns.RecipeQuests[recipeItem] = { questID, ... }
ns.RecipeBoxes[recipeItem] = { itemID, ... }                         -- lockboxes and bags it is found in
ns.RecipeChests[recipeItem] = { englishName, ... }
ns.RecipeTrainers[spellID] = { npcID, ... }                          -- only when 6 trainers or fewer teach it
ns.RankTrainers[skillLine][step] = { npcID, ... }                    -- the same for the next skill rank
ns.RankBooks[skillLine][step] = { bookItem, englishName, vendorNpc, ... } -- Expert (3) of Cooking, First Aid, Fishing
                                          -- Fishing's is not shown: Fishing is a gathering skill here (3 Forever
                                          -- recipes use materials, e.g. Bolt of Runecloth, but it gets no tab)
ns.RankQuests[skillLine][4] = { questID, ... }                       -- Artisan by quest; a chain's first quest first
ns.Specs[spell] = englishName                                         -- Armorsmith, Goblin Engineer ...
ns.Npcs[npcID] = { englishName, side ("A", "H", "AH" or ""), zone, lowest level, highest level, x, y }
                                                                     -- x, y: 0 to 1000 on the zone's map; none in a dungeon
ns.Quests[questID] = { englishTitle, side, level, npcID that gives it or nil }
ns.Entrances[zone below 0] = { UI map id, x, y, ... }                -- the ways into a dungeon
ns.Zones[zone] = englishName   -- zone: UI map id, minus the instance map id for a dungeon, 0 = not known
ns.VendorGoods[itemID] = true     -- reagents sold by 5 or more vendors
ns.DATA = { flavor, source, built, hash }
```

Field indexes are named in `Verdict.F`. Skill lines: 171 Alchemy, 164 Blacksmithing, 333 Enchanting,
202 Engineering, 165 Leatherworking, 197 Tailoring, 185 Cooking, 129 First Aid, 186 Mining, 182 Herbalism,
393 Skinning, 356 Fishing.

### Verdict states (`Verdict.lua`)

| State | Value | Condition |
| --- | --- | --- |
| NOW | 7 | Own profession, recipe known, still brings points |
| TRAIN | 6 | As NOW, but the skill is at its maximum below 300: the next rank has to be trained first |
| MAKE | 5 | Recipe known, no points: it is grey, or the profession is at 300 (`Verdict.CAP`). You can still make it |
| MISSING | 4 | Own profession, skill >= learnAt, recipe not known, would bring points |
| SOON | 3 | Own profession, skill < learnAt |
| LEARN | 2 | Own profession, skill >= learnAt, recipe not known, would bring no points |
| OTHER | 1 | Only professions the character lacks |

An item's state is the best state among the recipes that use it. 30 recipes are grey from the skill they are learned at:
`gives` is false for them at any skill. Skill-up chance: 1 below yellow, 0 at grey,
`(grey - skill) / (grey - yellow)` in between. That formula is community lore, not a Blizzard source: always label
it as an estimate.

### SavedVariables (`ReagentForeverDB`, account wide)

`enabled`, `lang`, `realLetters`, `tooltip`, `loot`, `lootAll`, `trainer`, `click`, `chars["realm-name"] = { profs =
{ [skillLine] = rank }, seen, class, faction }`, `show` (the Recipes page's buttons; the first test version's `filter` is dropped), `tab`, `log`. `lang` is missing until
the player chooses one. The character key holds the full name ("First Last"); the first test version saved only the first
name, and `State.init` drops that key.

### The bank (`Compat.savedBank`)

| Addon | Read from |
| --- | --- |
| Bag Forever | `BagForeverDB.realms[realm]["First Last"].bank[bag].items[slot]` = `id` or `"id:more;count"` |
| Bagnon | `BrotherBags[realm]["First Last"][6 to 14].items[slot]`, the same form |
| Baganator | `Syndicator.API.GetCharacter(Syndicator.API.GetCurrentCharacter())`: `.bankTabs[i].slots[j]` = `{ itemID, itemCount }` |

The first one that is there is used. `C.itemCount(id, true)` takes the higher one of the game's count and theirs. While the
bank is open (`BANKFRAME_OPENED`) only the game's counts, because Bagnon writes the bank down when it closes. With several
realms that hold the name, the record with the latest `updated` is this character. If Bag Forever changes its format,
change `BANKS` here too.

## 5. Working on it

```
cd "D:\AI Projelerim\ReagentForever\tools\test"
npm install
npm test
npm run globals:strict
```

Link the addon into the game (once), then fully restart the client (a new addon does not load on `/reload`):

```
New-Item -ItemType Junction -Path "D:\World of Warcraft\_forever_\Interface\AddOns\ReagentForever" -Target "D:\AI Projelerim\ReagentForever\ReagentForever"
```

Rebuild the data from a fresh forever-db checkout:

```
git clone --depth 1 https://github.com/foreverfraddons/forever-db <dir>
python tools/gen_data.py <dir>
```

The current data was built from forever-db commit `060fc23` (data build 2026-12-14, hash `3e2eec06ee214de7`).
The generator parses the `t[id]=...` rows of `ForeverDB/ForeverDB*.lua`: recipes, vendors, drops, quest rewards, chests,
trainers, NPCs with their places, and the zone maps that turn a place into a zone. Vendors that the source also lists as
creatures with a drop chance of 0 are left out of the drops. When data changes, copy the licence files from `ForeverDB/` into `ReagentForever/Data/`.

Slash commands: `/rf`, `/rf check <item>`, `/rf loot`, `/rf all`, `/rf tip`, `/rf trainer`, `/rf lang tr|en`,
`/rf harf`, `/rf debug`, `/rf log`, `/rf help`.

## 6. First job: verify in the game

Ask the user to run these and send screenshots plus the `/rf debug` and `/rf log` output. Fix what they show,
run `npm test`, then tell them to `/reload`.

| # | Do | Expected | If it fails, look at |
| --- | --- | --- | --- |
| 1 | Log in | No Lua error; nothing printed | `Core.lua` PLAYER_LOGIN, TOC load order |
| 2 | `/rf debug` | Project 18, 2255 recipes, tooltip hook `TooltipDataProcessor`, each profession with the right skill / cap | `Compat.professions` |
| 3 | Same output, "known recipes n/total" | n matches the recipes in the profession window, **before** opening that window | `Compat.recipeKnown` (see risk 1) |
| 4 | Hover Linen Cloth in the bags; press and let go Shift over it | Name in blue, verdict, professions with icons, route have / need; Shift adds recipes at once | `Tooltip.lua` `fill`, `Compat.hookItemTooltip` |
| 5 | Hover the same item at a vendor, in the loot window, in a chat link | Same lines | Which tooltips fire the post call |
| 6 | Loot or buy a material | One chat line; buy again: no second line | `Core.lookAtBags`, `announce` |
| 7 | Loot in combat | Nothing during combat; line appears after | `say`, `flushQueue` |
| 8 | `/rf` | Portrait frame with the logo, four tabs, icons, lists scroll, Esc closes, dragged by its title | `UI.lua` `build` (template names) |
| 8a | Click a material, then a missing recipe in its list, then Back twice | Everything made of it; where to learn the recipe and what it takes; back to the list | `UI.open`, `fillUses`, `fillSources` |
| 8b | Click a recipe you know | The profession window opens on it | `Compat.openRecipe` (risk 12) |
| 8b2 | On a missing recipe's page click a creature, then one in a dungeon | The map opens on the zone with the game's pin; our window makes way and is back when the map closes; the chat line has the place | `Compat.showOnMap`, `UI.lua` `stepAside` (risk 13) |
| 8c | Recipes tab: search a zone, then each button; a second source with Shift; Clear | The list and all numbers follow; the rows name what was searched for; "Other" only when chosen or searched | `UI.recipes`, `UI.choose`, `State.searchText` |
| 8d | Route and Recipes at Cooking 300 | What you can make now, with how many | `UI.split`, `State.crafts` |
| 9 | Materials tab away from the bank, with Bag Forever on; compare with its bank window | The same numbers "in the bank"; Settings says where they are read from | `Compat.savedBank` (risk 2) |
| 10 | `/console taintLog 1`, play, read `Logs\taint.log` | No ReagentForever taint | hooks |

## 7. Known risks and unverified behaviour

1. **Known recipes before the profession window is opened.** `Compat.recipeKnown` asks
   `C_TradeSkillUI.GetRecipeInfo(spell).learned`, then `C_SpellBook.IsSpellKnown`, then `IsPlayerSpell` and
   `IsSpellKnown` (those two load only with the `loadDeprecationFallbacks` CVar). Specialisations are spells, not recipes:
   `GetRecipeInfo` gives nothing for them, `C_SpellBook.IsSpellKnown` is what knows them. Unverified whether any
   of them is right at login. If not: cache known spells per character in SavedVariables when the profession
   window is shown (`TRADE_SKILL_SHOW`, `TRADE_SKILL_LIST_UPDATE`) and tell the player to open each profession once.
2. **Bank counts.** `C_Item.GetItemCount(id, true)` is documented; unverified whether it counts the bank before the
   bank was opened in the session. A bag addon's record stands in for it. If that addon was off during a bank visit, its
   record is too high or too low until the next visit; the higher count wins, so a stale one can show too many.
3. **`learnAt` of trainer recipes is worked out, not read.** What a trainer asks for is server data, and forever-db has
   Classic's. Forever moved the thresholds of tailoring, leatherworking and blacksmithing down by 25 to 40, so that number
   ended up above yellow (Black Mageweave Boots: 230, yellow at 205; the game says 190, user's screenshot of 2026-12-18).
   `learn_skill()` in the generator moves it down by as much as yellow moved; `tools/classic_yellow.txt` has Classic's
   yellow skills, from Skillet-Classic (GPL-3.0; most rows are the client's own table, some older ones may come from
   Wowhead). For recipe items that ask for different skills it takes the highest one that is not above yellow. 216 recipes
   changed. forever-db writes 1 where it does not know the learn skill: past a yellow of 60 (`UNKNOWN_LEARN`) the generator
   takes what the recipe item asks for, else yellow (52 recipes, such as Gordok Ogre Suit, 1 -> 285). Two recipes have no
   skill colours at all (The Mortar: Reloaded, Winter Boots): `V.gives` gives them no points. Checked: the two recipes in the user's screenshots, and the gap from learning to yellow is now the same as
   that of Forever's own new recipe items. A trainer window that says something else wins: correct the rule then.
4. **Trainer flag is thin.** Only 415 of 2,255 recipes carry trainers in forever-db; 1,778 have a recipe item;
   83 have neither (shown as "Source not known", under "Other" in the filter; most are the first recipes a profession
   comes with). Routes may use recipes a trainer teaches or a vendor of your side sells (`S.learnable`); with both, every
   crafting profession reaches 300 (checked in real Lua 5.1 from 1 to 300 for each, 2026-12-18). Specialisations are
   known only for trainer recipes (16); recipe items that ask for one (Dragonscale patterns) are not marked: the game's
   item tooltip says it in red. A recipe whose specialisation you lack stays in the lists as `V.LEARN` with no points, so a
   material only such recipes use (Thick Wolfhide without Tribal) reads "Only for recipes you have not learned".
5. **Source data is mixed.** Vendors, drops and their chances partly come from Classic servers and may be wrong in Forever;
   chances are estimates. What only the other side can get counts as "Other" for this character. There is no
   per-row confidence yet; the README says so in words. The report proposed a confidence field (2 = seen in
   Forever, 1 = Classic data, 0 = unknown).
6. **Secret values.** Forever runs Midnight's addon restrictions. Values are checked with `issecretvalue`, and the
   tooltip and loot paths do nothing in combat. Unverified inside dungeons and raids.
7. **Skill-up formula** and the Legacy perk "Working Overtime" (+4% per rank, how it combines is unknown) are not
   modelled beyond the linear estimate.
8. **Hotfixes** change recipes and thresholds often; the data must be regenerated per build. The Settings tab
   shows the data date.
9. **Route needs are direct only.** "For your route" counts what the steps themselves take. Cloth for bolts that a step
   takes is not added, because the data has no yield per craft. The text must not say the rest can be sold.
10. **Skill cap.** The maximum comes from `GetProfessionInfo`. When the game does not give it, `Compat.professions` takes
   300, so an unreadable maximum never looks like a cap. Unverified: what the game returns right at login.
11. **Test harness differences.** fengari is Lua 5.3: one bug of that kind was already found (`%x` with a float).
   Stubs return nothing for unknown methods, so wrap numeric reads (`tonumber(x) or 0`).
12. **The game's window opens only recipes the character knows.** For a missing one `C_TradeSkillUI.OpenRecipe` raises the
   window but it stays on the recipe it showed before: its list holds learned recipes only. Seen in the game on 2026-12-17.
   The user also has Forever Recipes installed, which adds missing recipes to that window's list but takes no request from
   other addons. So a click on a missing one opens our own detail page. Never call Blizzard's
   `ProfessionsFrame.CraftingPage:SelectRecipe` from here: it taints the crafting form.
13. **Map pins.** `Compat.showOnMap` sets the game's own waypoint (there is only one, so it replaces the player's), follows
   it with `C_SuperTrack`, and opens the map with `C_Map.OpenWorldMap`: the game opens it from its own event, so the map is
   not tainted. Never call `WorldMapFrame:SetMapID` or `ToggleWorldMap` from here. `CanSetUserWaypointOnMap` is unverified
   for WoW Forever's new zones; the chat line gives the place when a map takes no pin. The spot is the one with most of the
   creature's other spawns within 5% of the map (`Zones.spot` in the generator), from server databases and recordings;
   creatures that Forever moved may stand elsewhere.
14. **Bags and loot lines.** The bags are read from 0 to `NUM_TOTAL_EQUIPPED_BAG_SLOTS` (the reagent bag is 5). While the
   bank, a mailbox, a trade or a vendor is open, a gain in the bags is only remembered, not announced. Routes are planned
   again only when a profession's skill or cap changed (`S.refreshProfs`) or recipes may have been learned
   (`SPELLS_CHANGED`, `NEW_RECIPE_LEARNED`, `TRADE_SKILL_SHOW`): weapon skill points fire `SKILL_LINES_CHANGED` in fights.
15. **Search texts.** Names arrive one by one (`GET_ITEM_INFO_RECEIVED`); the search texts are made again at most every half
   second, and an item's data is asked for once a session. Unmeasured in the game: a first search in a big profession
   (Leatherworking, 516 recipes) may stutter.
16. **Text that may not fit** (from the review before 0.1.0, not changed): with 6 or more reagents (177 recipes) the chance
   and kind beside the skill bar get 58 px; a long kind is cut. The Route and Recipes tabs share the chosen profession.

## 8. API facts checked against Blizzard's interface code

Source: Gethe/wow-ui-source, branch `forever`, 1.60.1.71427 (commit `28a0b34`), read on 2026-12-17. These prove
the functions exist and their documented shape, not how they behave in every situation.

- Forever is in the Mainline family, flavor folder `Camelot`. `WOW_PROJECT_CAMELOT = 18`.
- `GetProfessions()` returns `prof1, prof2, faid, fish, cook` on Forever. `GetProfessionInfo(index)` returns
  `name, texture, rank, maxRank, numSpells, spellOffset, skillLine, ...`.
- `C_TradeSkillUI.GetRecipeInfo(recipeSpellID)` returns a table with `learned`, `relativeDifficulty`,
  `maxTrivialLevel`, `numSkillUps`, `canSkillUp` (nilable result). `Enum.TradeskillRelativeDifficulty`:
  Optimal 0, Medium 1, Easy 2, Trivial 3. No documented field for the yellow and green thresholds.
- `C_TradeSkillUI.GetRecipeSchematic`, `GetProfessionInfoBySkillLineID`, `GetAllProfessionTradeSkillLines` exist.
- `C_Item.GetItemCount(itemInfo, includeBank, includeUses, includeReagentBank, includeAccountBank)`.
- `C_Container.GetContainerItemInfo(bag, slot)` returns a table with `itemID`, `stackCount`, `hyperlink`.
- `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, fn)` exists.
- Events exist: `BAG_UPDATE_DELAYED`, `ITEM_PUSH`, `CHAT_MSG_LOOT`, `NEW_RECIPE_LEARNED`, `SKILL_LINES_CHANGED`,
  `SPELLS_CHANGED`, `TRADE_SKILL_SHOW`, `TRADE_SKILL_LIST_UPDATE`, `MERCHANT_SHOW`, `TRAINER_SHOW`,
  `GET_ITEM_INFO_RECEIVED`, `PLAYER_REGEN_ENABLED`.
- Templates exist: `BackdropTemplate`, `UIPanelCloseButton`, `UIPanelButtonTemplate`, `UIPanelScrollFrameTemplate`;
  fonts `GameFontNormalLarge`, `GameFontHighlightSmall`, `GameFontDisableSmall`.
- `C_Map.SetUserWaypoint(point)` returns `wasSet`; `C_Map.CanSetUserWaypointOnMap(uiMapID)`, `C_Map.OpenWorldMap(uiMapID)`
  (event `WORLD_MAP_OPEN`), `C_SuperTrack.SetSuperTrackedUserWaypoint(bool)`; atlas `Waypoint-MapPin-Untracked`.
- The auction house on Forever is the modern `C_AuctionHouse` UI.
- Classic Era (branch `classic_era`, 1.15.9) uses `GetNumTradeSkills` / `GetTradeSkillInfo` and the separate Craft
  API for Enchanting, and the old `QueryAuctionItems` auction API.

## 9. Backlog, in order

| Priority | Task | Notes |
| --- | --- | --- |
| P0 | In-game verification (section 6) and fixes | Blocks everything else |
| P0 | `git init`, first commit by the release agent | Follow the skill: do not commit yourself |
| P1 | Cache known recipes per character if risk 1 is real | SavedVariables, per character |
| P1 | Refine `learnAt` and add trainer cost from forever-db's `trainer` table | Needs teaching spell to recipe spell mapping |
| P1 | Loot message when the current route step's need is met | Route need map from the first step of the plan |
| P1 | Confidence per source row and its wording in the tooltip | See risk 5 |
| P2 | Prices: read Auctionator / TSM if loaded; cheapest / balanced / fastest routes | Unknown price must show as unknown, never as zero |
| P2 | Other characters' stock | Bag Forever keeps it already: read it there as the bank is |
| P3 | CurseForge page and gallery | Follow `store-page.md` and `curseforge.md` in the skill |
| P3 | Classic Era data and compat branch | Lower value: ProfessionTips, Reagent Radar, Reagent Scout already do the tooltip there |

## 10. Sources and licences

- Data: [forever-db](https://github.com/foreverfraddons/forever-db), GPL-3.0; it merges QuestieDB (GPL-3.0),
  AllTheThings (MIT), VMaNGOS and cMaNGOS (GPL), pfQuest (MIT), Drop Tables (CC BY-SA 4.0) and players'
  recordings. Its licence files are in `ReagentForever/Data/`.
- API reference: [Gethe/wow-ui-source](https://github.com/Gethe/wow-ui-source), [Warcraft Wiki](https://warcraft.wiki.gg).
- Research report (private to the user, in their Claude account): "WoW Forever meslek malzemesi ve ilerleme addon'u:
  araştırma ve mimari raporu". Ask the user for an export if you need the competitor table or the cost model.
