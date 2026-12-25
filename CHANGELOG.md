# Changelog

## Unreleased

- Retail (12.1.7) as well, in the same addon: the verdict on tooltips and in the loot message, the Materials and Recipes
  tabs, your other characters, and Ctrl + click. 9,344 recipes from AllTheThings (MIT).
  - Each expansion's branch of a profession has its own skill there, and a menu on the Recipes tab chooses the branch.
  - The qualities of a reagent count as one material.
  - Where a missing recipe comes from is the game's own text. No routes and no map pins there yet.
  - The game tells your skill in each branch only with the profession window open: open each one once, the addon remembers.
- Cooldowns, on WoW Forever: Mooncloth, the transmutes and the Salt Shaker.
  - The tooltip of a material says when what it is for can be made again (*Mooncloth: 2 d 3 h left*, or *ready*), also
    for your other characters.
  - A Cooldowns tab (`/rf cd`): the ready ones first, with the time that is left and whether you hold the materials, then
    your other characters'. Transmutes that share a cooldown are one row.
  - On the screen: when you enter the game, what is ready shows at the top of the screen for some seconds, also what your
    other characters have ready, with their names; and while you play what becomes ready. A click opens the recipe, a right
    click closes it.
  - One chat line when a cooldown is over and you have the materials, also when that happened while you were away.
  - Each of the two has its box in the settings.
  - The game may tell a cooldown only with the profession window open: open it once on each character, the addon remembers.
- For levelling a profession, with prices from vendors, from Auctionator or TradeSkillMaster when one is installed, and else
  usual ones on WoW Forever:
  - The route takes the cheapest recipes (a button changes to the fewest materials), says what every step and all
    of it costs, and no longer changes recipe for next to nothing.
  - *Keep, needed later*: what you hold or make now that later ranks take, on the Route tab, the tooltip and in the loot message.
  - The Route tab has a page for each rank, a list of things to do: the step to do now, with what is missing and a button for
    it; the later ones in a line each, a click opens one; the next rank with its trainer, book or quest and a pin for the map;
    and the recipes quests give. Under a recipe you miss stands who teaches or sells it, and where.
  - *Other recipes* under each step: a table of all the others for the same points, known or not, the cheapest first, with
    what a point and the recipe cost and where it is from; a click takes one instead, *Take back* undoes it. Materials you make count with what your own auction house pays.
  - Recipes are used to the end of their yellow part, not in the green one; at low skill the ones that make materials go first.
  - *Keep, do not sell* under a step: how many of its products a later step takes.
  - Cheaper plans that have to drop are named, and used once you hold them.
  - Materials you hold count in the route, for as many crafts as they last.
  - The page of a missing recipe has its plan, to link or to search the auction house for.
  - No change of recipe for a few points. What a trainer asks counts too (est.), a recipe that drops is used when your
    own auction house has it, and vendors that are hard to get to are marked. Enchanting's rods are listed.
  - *Fewest materials* says how much more it costs than the cheapest route, and one click changes to that.
  - *Fewest materials* counts what is used up in the end: a bolt as the cloth in it, a grinding stone as its stones, and
    what vendors always have as next to nothing.
  - A shopping list for the route: what to buy from vendors and at the auction house, what to make yourself, which recipes
    to learn, after what you hold. One click makes it a list in Auctionator.
  - Right click on any recipe: its page with the skill it needs, craft cost, skill-up chance, cost of a point, best profit,
    a wide skill bar, its source and its materials with prices. The recipe's tooltip has the same.
  - The Recipes tab says what a point costs, and *Gives points* lists the cheapest point first.
  - *For your route* on a tooltip also counts what goes into materials you make yourself, such as the cloth for bolts.
  - A guide to 300, rank by rank, each with its cost and its own shopping list. *Compare professions* says what each of the eight costs to 300.
  - At the auction house a click on a material searches for it, and *Shop now* searches Auctionator for all that is missing at
    once, with how many. Shift + click on a material links it in chat or in a search box.
  - *Track*: the materials of a route on the screen, with what to craft now, like the game's list of a tracked recipe
    (`/rf track`). It is moved and set in the game's Edit Mode: a place for each layout, snapping, size, when to show.
  - On Retail the costs show only with Auctionator or TradeSkillMaster; there are no routes yet.
- A click on a recipe opens it in the profession window also while a search, a filter or the overview page hides it there.
- A click on a recipe you miss opens its page; another click there says who has it, with a button that shows it on the map: its trainer (in a city that city's own, else the nearest), its
  vendor, who gives its quest, or the creature that drops it most often. Its page lists all its trainers of your side.
- Recipes that said *Source not known* say it now: the first camp items of a profession (such as the Sharpening Wheel) and its
  first recipes are learned together with the profession, others from trainers or by a quest. From AllTheThings (MIT); 19 of
  83 are left.
- Routes no longer ask for recipes with a cooldown: Tailoring's could want a hundred Mooncloth, one every four days.
- A button at the minimap, on both clients: a click opens the window, dragging moves it, Shift + left click hides it.
  `/rf minimap` or the settings bring it back.

## 0.1.0

First playable version, WoW Forever only.

- Item tooltips say what a crafting material is good for: whether it still brings skill points, what you can make with it
  and how many, how many your route takes, whether vendors sell it, and which of your other characters it would bring
  points, and from what skill. Shift shows more recipes.
- Ctrl + click on a material in the bags (or on its link in chat) opens the Recipes tab of the profession it is best for,
  searching for it; Ctrl + right click opens that profession's route. A setting turns it off.
- One chat line when a useful material lands in your bags.
- Window (`/rf`) in the look of the Forever addons, with four tabs:
  - Materials: what is in your bags and your bank, by what it is good for. A click lists everything that is made of it.
  - Route: what to craft next in each of your crafting professions, with have / need counts; at 300, what you can make with
    what you hold. Every crafting profession reaches 300: recipes still to learn say which trainer teaches them or which
    vendor sells them, and at the skill cap the next rank's trainer, book or quest is named (Cooking and First Aid have
    books and quests). Mining has no route; its smelting is on the Recipes tab.
  - Recipes: every recipe of a profession, with where a missing one comes from (trainer, vendor, quest, drop). A
    search for names, materials, zones, creatures and vendors, and one-click buttons with counts: known, not known, each
    source, gives points, materials at hand, and what you can get in the zone you are in.
    The skills of each recipe are a bar in their colours, as in the profession window, with a mark at your skill.
    Recipes that only a specialisation learns (Armorsmith, Dragonscale Leatherworking, Goblin Engineer ...) say so.
  - Settings.
- A click on a recipe you know opens it in the profession window; on a missing one, where to learn it and what it takes.
- A click on the creature that drops a recipe, or on its vendor, trainer or quest, opens the map with the game's pin on
  the place; for someone in a dungeon, on its entrance.
- The bank is read from Bag Forever (recommended), Bagnon or Baganator.
- English and Turkish; a new install follows the game client's language.
