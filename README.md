<p align="center"><img src="media/ReagentForever_logo.png" width="320" alt="Reagent Forever"></p>

# Reagent Forever

Version 0.1.0 - World of Warcraft: Forever (1.60.1)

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
- **When you loot:** one chat line for a material that is good for something. The same verdict is not repeated, and nothing is
  printed during combat.
- **The window (`/rf`, or the game's addon menu):**
  - *Materials*: what is in your bags and your bank, by what it is good for. A click on one lists everything that is made
    of it: what you can make now, what you lack materials for, and what you could learn.
  - *Route*: for each of your crafting professions, the recipes to craft from your current skill to the next cap, how
    many times, and how many of each material you hold (bags and bank). Without prices it picks the route that uses the
    fewest materials, and every crafting profession reaches 300: a recipe you still have to learn says which trainer
    teaches it or which vendor sells it. At the skill cap it says where the next rank comes from, a book or a quest for
    Cooking and First Aid. Craft counts are estimates. At 300 it shows what you can make with what you hold. Mining has
    no route (its points come from the veins); its smelting is on the Recipes tab.
  - *Recipes*: every recipe of the profession, the ones you can make now first, with its skills as a bar in their colours and a mark at your skill. A missing one says where it comes from:
    trainer, vendor, quest or drop, with the place and the estimated chance. A recipe only a specialisation learns
    (Armorsmith, Dragonscale Leatherworking, Goblin Engineer ...) says so. Search for a recipe, a material, a zone, a
    creature or a vendor. One click lists only what you know, what you miss, one kind of source, what gives points, what
    you hold the materials for, or what you can get in the zone you are in; each button says how many that is.
  - *Settings*.
  - A click on a recipe you know opens it in the game's profession window. A click on a missing one shows where to learn
    it and what it takes, because the game's window opens only recipes you know.
  - There, a click on a creature, vendor, trainer or quest opens the map with the game's pin on the place: for a creature
    where most of them are, for someone in a dungeon at its entrance. Navigator Forever's arrow follows the pin.

## Your bank

The bank is counted too. It is read from **[Bag Forever](https://github.com/aktalaybilisim/BagForever)** (recommended),
or from Bagnon or Baganator if you use one of those. They remember the bank from your last visit, so visit it once. The
game's own count is used where it gives one.

## Commands

| Command | What it does |
| --- | --- |
| `/rf` | Open or close the window |
| `/rf check <item link or id>` | Print the verdict for an item |
| `/rf loot` | Loot messages on / off |
| `/rf all` | Also announce materials that are of no use to you |
| `/rf tip` | Tooltip lines on / off |
| `/rf trainer` | Let routes use recipes you can still learn from a trainer or a vendor (on at first) |
| `/rf lang tr` / `/rf lang en` | Language; until you choose, it follows the game client (then `/reload`) |
| `/rf debug` | What the addon sees: client, data, professions, known recipes |

## Install

Put the `ReagentForever` folder into `World of Warcraft\_forever_\Interface\AddOns\` and restart the game.

## Data

Recipes, skill colours, reagents, and where recipes come from (trainers, vendors, quests, drops) are a slice of
[forever-db](https://github.com/foreverfraddons/forever-db), built with `tools/gen_data.py`. The addon reads nothing
from the internet while you play. Where recipes come from is partly known from Classic databases and may differ in WoW
Forever; drop chances are estimates. The skill a trainer asks for is worked out from Classic's, with thresholds from
[Skillet-Classic](https://github.com/b-morgan/Skillet-Classic) (GPL-3.0).

## Development

```
cd tools\test
npm install
npm test
npm run globals:strict
```

Rebuild the data: `python tools/gen_data.py <path to a forever-db checkout>`.

## Licence

GPL-3.0-or-later, because the shipped data comes from forever-db (GPL-3.0). See `LICENSE` and
`ReagentForever/Data/LICENSE-DATA.txt`. World of Warcraft is a trademark of Blizzard Entertainment; this addon is
not affiliated with Blizzard Entertainment.
