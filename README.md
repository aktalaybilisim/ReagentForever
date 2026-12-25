<p align="center"><img src="media/ReagentForever_logo.png" width="320" alt="Reagent Forever"></p>

# Reagent Forever

Version 0.1.0 - World of Warcraft: Forever (1.60.1); Retail (12.1.7) comes with the next version

**What is this material good for?** Reagent Forever tells you what *you* can make with the crafting materials you hold,
whether they still bring skill points, and where the recipes you miss come from.

> Status: first playable version. The logic passes its automated tests; testing in the game has just begun.

## What it does

- **On every material's tooltip:** one verdict, then your professions with the recipes behind it, how many your route
  takes against how many you hold, and whether vendors sell it anyway.
  - *Keep - gives skill points*: a recipe you know still brings some (with its colour and estimated chance).
  - *Useful - you can make 3 things with what you hold*: recipes you know that bring no points, at 300 too. Each says how
    many your bags and your bank are enough for.
  - *Keep - train the next rank first*: you know the recipe, but your skill is at its maximum (225/225, say).
  - *Keep - learn the recipe first*: your skill is high enough; the tooltip says where the recipe comes from.
  - *Keep - useful at 95*: your profession, a little later.
  - *Only for recipes you have not learned*: and they would bring no points.
  - *Not used by your professions*: with the professions that do use it.
  - When it brings you no points, your other characters of the same faction it would are named, with the skill from
    which it would.
  - Hold **Shift** for more recipes.
  - **Ctrl + click** a material in your bags (or its link in chat): the *Recipes* tab of the profession it is best for,
    searching for it. **Ctrl + right click**: that profession's *Route*. It can be turned off in *Settings*.
  - A material of a recipe with a cooldown says when that can be made again: *Mooncloth (cooldown): 2 d 3 h left*, or
    *ready*. When you do not know the recipe, it says so for your other characters.
- **When you loot:** one chat line for a material that is good for something. The same verdict is not repeated, and nothing is
  printed during combat.
- **When a cooldown is over:** when you enter the game, what is ready shows at the top of the screen for some seconds: the
  recipe and whether you hold its materials. The same when one ends while you play. A click opens the recipe in the
  profession window, a right click closes it. What is ready without materials shows only until you have had them once.
  When you enter the game, what your other characters have ready shows too, with their names, if they have made it before.
  And one chat line, if you have the materials. Each can be turned off in *Settings*; in combat both wait.
- **The window (`/rf`, the button at the minimap, or the game's addon menu):**
  - *Materials*: what is in your bags and your bank, by what it is good for. A click on one lists everything that is made
    of it: what you can make now, what you lack materials for, and what you could learn.
  - *Route*: a guide from your current skill to 300 for each of your crafting professions, rank by rank (75, 150, 225,
    300): which recipes to craft, how many times, what each rank costs, and how many of each material you hold (bags and
    bank). It takes the cheapest recipes, or with one click the ones that use up the fewest materials whatever the prices (a bolt counts as the cloth in it, what vendors always have hardly counts). Craft counts and costs are estimates: prices change, and skill points take luck. At 300 it shows what you can make with what you hold. Mining has
    no route (its points come from the veins); its smelting is on the Recipes tab.
  - Four buttons, one for each rank: Apprentice, Journeyman, Expert and Artisan. A rank's page is a list of things to do:
    - *Do now*: the step you are at, with what is missing and a button that opens the recipe, or shows on the map who has it.
      At a skill cap it is the next rank: the level, skill and fee it asks for, and the trainers, the nearest first. For Cooking
      and First Aid the book and who sells it, or the quest, who gives it and what it asks for.
    - *Next*: each later step in one line, with how many times, the skills, the cost and where the recipe is from. A click opens
      its materials, who teaches or sells it, and the other recipes. The next rank stands there too, with whom to go to.
    - At the end the recipes of that rank that quests give, and who gives them. A click on a person marks them on the map.
  - *Keep, needed later*: what you hold, or make in this rank, that later ranks take, with how many and from which skill on.
    The item's tooltip and the loot message say it too, so you do not sell it.
  - *Other recipes* under an open step is a table of everything else that gives those points, the cheapest first: its skills, what a
    point costs, what the recipe costs, and where it is from. A click takes that one instead, and *Take back* undoes it.
    Materials you make, such as grinding stones, count with what your own auction house pays for them.
  - A recipe is used up to the end of its yellow part, never in the green one while another recipe is orange or yellow. At low
    skill, recipes that make materials (grinding stones, bolts of cloth) go first.
  - *Keep, do not sell* under a step says how many of what you make there a later step takes, and which one.
  - A plan that has to drop and would be cheaper is named with what it saves; once it is in your bags the route uses it.
  - When the fewest materials cost clearly more than the cheapest route, the page says how much, with a button to change.
  - Nothing is left out of that table because you lack the recipe or the materials. What a point costs is the materials less
    what the product brings, and the recipe's own price.
  - What you hold counts: the route prefers recipes your bags already have materials for, for as many as they last. A plan that
    drops is also named when you hold its materials.
  - The page of a recipe you miss has its plan: Shift + click links it, a click at the auction house searches for it.
  - The route does not change recipe for a few points, takes a recipe that drops only when your own auction house
    has it, and says when a vendor is hard to get to. For Enchanting it lists the rods.
  - *Compare professions*: what each of the eight crafting professions costs to 300, the cheapest first, also the ones you
    do not have.
  - *Shopping list*, for each rank or for the whole way: everything it still takes, after what you hold: what to buy from
    vendors, what at the auction house, what to make yourself on the way (bolts, bars) and which recipes to learn, with
    the prices. With Auctionator, one click turns it into a shopping list there.
  - *At the auction house* a click on a material in the window searches for it. With Auctionator, *Shop now* searches for
    everything that is missing at once, with how many; you press buy for each one yourself. **Shift + click** on a material
    links it in chat or in a search box at any time.
  - *Track*: the route's materials stay on the screen, like the game's list of a tracked recipe. See below.
  - *Recipes*: every recipe of the profession, the ones you can make now first, with its skills as a bar in their colours and a mark at your skill. A missing one says where it comes from:
    trainer, vendor, quest or drop, with the place and the estimated chance. A recipe only a specialisation learns
    (Armorsmith, Dragonscale Leatherworking, Goblin Engineer ...) says so. Search for a recipe, a material, a zone, a
    creature or a vendor. One click lists only what you know, what you miss, one kind of source, what gives points, what
    you hold the materials for, or what you can get in the zone you are in; each button says how many that is.
  - *Cooldowns*: Mooncloth, the transmutes and the Salt Shaker. The ready ones are on top, each with the time that is left
    and whether you hold its materials; below them your other characters'. Transmutes that share a cooldown are one row,
    and its tooltip names them all. Open the profession's window once on each character: the game may tell the cooldown
    only there, and Reagent Forever remembers it. Until then it does not call anything ready.
  - *Settings*.
  - A click on a recipe you know opens it in the game's profession window, whatever is searched or filtered there. A click
    on one you miss opens its page. Click it again there and a box says who has it: its trainer, else its vendor, who gives its
    quest, or the creature that drops it most often; *Show on the map* puts the pin there. In a city that is the city's own
    trainer, else the nearest one of your side on your continent. A **right click** on any recipe opens its page: the skill it needs, what a craft costs, the chance of a skill point, what a point costs, the best
    profit, its colours in a wide bar with your skill marked, where it is learned, and its materials with their prices.
  - There, a click on a creature, vendor, trainer or quest opens the map with the game's pin on the place: for a creature
    where most of them are, for someone in a dungeon at its entrance. Navigator Forever's arrow follows the pin.

## On the screen

*Track* on the Route tab, or `/rf track`, puts a profession's list on the screen: what to craft now and how many times, and
under it the materials up to your next skill cap (*12/40 Rough Stone*), the missing ones first. It counts along as you loot,
buy and craft, and each character has its own.

- A click on the first line opens that recipe in the profession window. A click on a material searches for it at the open
  auction house, and opens its page elsewhere.
- *Shop now* is there while the auction house is open, with Auctionator.
- A click on the title opens the route, a right click stops tracking.
- It is moved and set in the game's **Edit Mode** (Esc > Edit Mode): its place for each layout, with the game's grid and
  snapping, its size, and when it shows (always, out of a fight, outside dungeons and raids).

On WoW Forever only, as the routes.

## Prices

What vendors ask is in the addon. Auction prices are those of your own realm when
[Auctionator](https://www.curseforge.com/wow/addons/auctionator) or TradeSkillMaster is installed, from its last scan. For
what neither knows, and without them, it is a usual price on WoW Forever's auction houses on the day the data was made; the
Route tab says which one. A material you can make for less counts as made. All of it is an estimate, shown with "~". A price
nobody knows is called not known, never free. What a trainer asks for a recipe is
an estimate; the training of a rank and Enchanting's rods are not included.

On Retail the skill and the chance always show, and the costs only with one of those two addons.

## The minimap button

A click opens or closes the window, dragging moves the button round the minimap, and **Shift + left click** hides it; its
tooltip says so. `/rf minimap` or the box in *Settings* brings it back.

## On Retail

The next version runs on Retail (12.1.7) too. It does the same there, with what is different in Retail's professions:

- Every profession is split by expansion, and each of these branches has a skill of its own. The verdict goes by the branch
  a material belongs to: *Keep - learn Outland Tailoring first*, when you do not have that one yet. On the *Recipes* tab
  a menu chooses the branch.
- The qualities of a reagent count as one material: one verdict, and all of them together in what you hold.
- Recipes with ranks show the rank you have and the next one; recipes nobody can learn any more are left out.
- Where a missing recipe comes from is the game's own text, without a pin on the map.
- The game counts your bank and your warband bank itself, and your characters of both factions are named.
- There is no *Route* tab, and no *Cooldowns* tab yet.
- After a login the game does not tell your skill in each branch. Open each profession's window once on a character:
  Reagent Forever remembers what it showed. Until then it says which skill it is waiting for.

## Your bank

The bank is counted too. It is read from **[Bag Forever](https://github.com/aktalaybilisim/BagForever)** (recommended),
or from Bagnon or Baganator if you use one of those. They remember the bank from your last visit, so visit it once. The
game's own count is used where it gives one.

## Commands

| Command | What it does |
| --- | --- |
| `/rf` | Open or close the window |
| `/rf check <item link or id>` | Print the verdict for an item |
| `/rf cd` | Open the Cooldowns tab |
| `/rf track` | Keep the route's materials on the screen, or stop |
| `/rf loot` | Loot messages on / off |
| `/rf all` | Also announce materials that are of no use to you |
| `/rf tip` | Tooltip lines on / off |
| `/rf trainer` | Let routes use recipes you can still learn from a trainer or a vendor (on at first) |
| `/rf minimap` | Hide or show the minimap button |
| `/rf lang tr` / `/rf lang en` | Language; until you choose, it follows the game client (then `/reload`) |
| `/rf debug` | What the addon sees: client, data, professions, known recipes, cooldowns |

## Install

Put the `ReagentForever` folder into `World of Warcraft\_forever_\Interface\AddOns\` (Retail: `_retail_`) and restart the
game.

## Data

Recipes, skill colours, reagents, cooldowns, prices, and where recipes come from (trainers, vendors, quests, drops) are a slice of
[forever-db](https://github.com/foreverfraddons/forever-db), built with `tools/gen_data.py`. The addon reads nothing
from the internet while you play. Where recipes come from is partly known from Classic databases and may differ in WoW
Forever; drop chances are estimates. The skill a trainer asks for is worked out from Classic's, with thresholds from
[Skillet-Classic](https://github.com/b-morgan/Skillet-Classic) (GPL-3.0). How the recipes are learned that forever-db names
no source for, such as the first camp items that come with a profession, is from
[AllTheThings](https://github.com/ATTWoWAddon/AllTheThings) (MIT). For 19 recipes no open source knows it yet.

Retail's recipes, skill colours, reagents and their qualities come from
AllTheThings (MIT) too, built with `tools/gen_retail.py`: 9,344 recipes, 1,978
materials. Each client loads only its own data.

## Development

```
cd tools\test
npm install
npm test
npm run globals:strict
```

Rebuild the data: `python tools/gen_data.py <path to a forever-db checkout> <path to an AllTheThings checkout>`, and for
Retail `python tools/gen_retail.py <path to an AllTheThings checkout>` (each script says which folders it needs).

## Licence

GPL-3.0-or-later, because the shipped data comes from forever-db (GPL-3.0); Retail's comes from AllTheThings (MIT). See
`LICENSE`, `ReagentForever/Data/LICENSE-DATA.txt` and `LICENSE-AllTheThings.txt` next to it. The Edit Mode part uses
[LibEditMode](https://github.com/p3lim-wow/LibEditMode), under its own license (`ReagentForever/libs/LibEditMode/LICENSE.txt`). World of Warcraft is a trademark of Blizzard Entertainment; this addon is
not affiliated with Blizzard Entertainment.
