"""Reagent Forever's picture cards (CurseForge page and gallery): see gallery.py here and store-page.md in the skill.

    python tools/gallery/cards.py [02 05]   -> media/gallery

They show version 0.1.0, the released one. The windows are crops of the author's own screenshots of it, kept in src/, with no
character name in any of them. The drawn cards say so in their corner: their lines are what 0.1.0 writes for its real data
(Tooltip.lua, UI.lua, run in the fake game of tools/test), their icons and marks the game's own (game_art.py).
"""
import math
import os
import sys

sys.dont_write_bytecode = True
from PIL import Image

import game_art
from gallery import NOTE, SHOTS, SRC, Film, card, crop, icon, mouse, part, path, render, scene

# ---- the game's own icons, by spell and item ID ------------------------------------------------------------------
SPELLS = dict(alchemy=2259, blacksmithing=2018, enchanting=7411, engineering=4036, leatherworking=2108, tailoring=3908,
              cooking=2550, firstaid=3273, mining=2575)
ITEMS = dict(rugged=8170, mageweave=4338, runecloth=14047, runebag=14046, runebolt=14048, bandage=8544, firefin=6359,
             gloves=13863, belt=13856, moonberry=1645, feather=17056, sunnytea=249869, smoothie=249875,
             lesserdefense=3389, shadowprot=6048, manapotion=3827, fireprot=6049, steelbloom=3355, vial=3372,
             stranglekelp=3820, kingsblood=3356, gravemoss=3369, flamesac=4402, fireoil=6371,
             turtlehelm=8191, cables=7148, shadowmask=10025, frostsaber=15069)
game_art.save(SPELLS, ITEMS, {})

# The little marks in the addon's lines: file names from its UI.lua and Tooltip.lua
MARKS = dict(m_yes="RaidFrame\\ReadyCheck-Ready", m_wait="RaidFrame\\ReadyCheck-Waiting", m_no="RaidFrame\\ReadyCheck-NotReady",
             m_trainer="Icons\\INV_Misc_Book_09", m_vendor="MoneyFrame\\UI-GoldIcon", m_quest="GossipFrame\\AvailableQuestIcon",
             m_drop="TargetingFrame\\UI-TargetingFrame-Skull", star="Cooldown\\star4")
missing = [n for n in MARKS if not os.path.exists(os.path.join(SRC, n + ".png"))]
if missing:
    game = game_art.Casc("wowf")
    for n in missing:
        game_art.picture(game.get("Interface\\" + MARKS[n] + ".blp")).save(os.path.join(SRC, n + ".png"))

GOLD, WHITE, GREEN, YELLOW, GREY, ORANGE, BLUE, RED = "#ffd100", "#ffffff", "#40ff40", "#ffff00", "#a8a8a8", "#ff8040", "#7fb8ea", "#ff6060"
DRUID, WARRIOR = "#ff7c0a", "#c69b6d"  # the other characters are named by their class here, not by name

# ---- crops of the screenshots -------------------------------------------------------------------------------------
scene("122426_020515", (688, 345, 1193, 715), "scene_camp")
scene("122326_222812", (688, 345, 1193, 715), "scene_barrens")
crop("121826_084150", (373, 262, 707, 664), "bag")                # Bag Forever, without its title (the character's name)
crop("121826_084150", (817, 235, 1469, 740), "win_click")         # the Recipes tab as Ctrl + click opens it
crop("121826_084150", (822, 511, 1122, 733), "rows_skill")        # three recipes with their colours
crop("121826_084150", (817, 294, 1469, 476), "win_search")
crop("121826_082110", (222, 182, 872, 460), "win_recipe")         # a recipe you miss (its tooltip apart)
crop("121826_082110", (840, 222, 1081, 315), "tip_creature")
crop("121826_081949", (386, 214, 1064, 740), "map")
crop("121826_082625", (222, 238, 862, 670), "win_route300")
crop("121826_082625", (906, 148, 1652, 730), "win_cooking")


def own(source, box, name):
    """A piece of a crop that is already in src/"""
    Image.open(os.path.join(SRC, source + ".png")).convert("RGB").crop(box).save(os.path.join(SRC, name + ".png"))


own("shot_materials", (32, 110, 372, 310), "mat_points")
own("shot_materials2", (32, 418, 372, 618), "mat_other")
own("win_recipe", (0, 0, 612, 278), "win_recipe_clean")            # (up to where the tooltip stood)
for n, x in enumerate((885, 940, 990)):                           # the three colours of a recipe's skill bar
    crop("121826_084150", (x, 437, x + 8, 447), "bar%d" % n)


# ---- parts --------------------------------------------------------------------------------------------------------
def at(x, y, inner, w=0, style=""):
    return '<div class=abs style="left:%.1fpx;top:%.1fpx;%s%s">%s</div>' % (x, y, "width:%dpx;" % w if w else "", style, inner)


def shot(name, x, y, w, style=""):
    """A crop in the bronze frame, w pixels wide with it"""
    a, b = Image.open(os.path.join(SRC, name + ".png")).size
    return '<img class="shot abs" src=%s.png style="left:%.1fpx;top:%.1fpx;width:%dpx;height:%dpx;%s">' % (name, x, y, w, round((w - 32) * b / a) + 32, style)


def mark(name, z):
    return '<img src=%s.png style="width:%dpx;height:%dpx;object-fit:contain;object-position:left top;flex:none">' % (name, z, z)


def line(left, right="", color=WHITE, rcolor="", ind=0, pic="", size=20):
    """One line of the addon's block in a tooltip"""
    return ('<div class=row style="justify-content:space-between;gap:16px;font-size:%dpx;line-height:1.42;padding-left:%dpx;white-space:nowrap">'
            '<span class=row style="gap:7px;color:%s">%s%s</span><span style="color:%s">%s</span></div>'
            % (size, ind * 16, color, icon(pic, size + 1, "", "bare") if pic and not pic.startswith("m_") else mark(pic, size) if pic else "", left, rcolor or color, right))


def tip(name, kind, sign, verdict, color, lines, size=20):
    """A tooltip in the game's look with the addon's block, as Tooltip.lua writes it"""
    return ('<div class=plate style="padding:16px 14px 14px 20px;background:#0c0a0cd9;border-radius:8px"><div style="font-size:%dpx">%s</div>%s'
            '<div style="font-size:%dpx;color:#69ccf0;margin-top:8px">Reagent Forever</div>'
            '<div class=row style="gap:6px;align-items:flex-start;font-size:%dpx;line-height:1.25;color:%s;margin:2px 0 4px">%s<span>%s</span></div>%s</div>'
            % (size + 5, name, '<div style="font-size:%dpx;color:%s">%s</div>' % (size - 1, BLUE, kind) if kind else "", size, size + 1, color,
               mark(sign, size + 2), verdict, "".join(line(*a, size=size) for a in lines)))


BOLT = ("Bolt of Runecloth", "Crafting Reagent", "m_yes", "Keep - gives skill points", GREEN, [
    ("Tailoring", "233/300", GOLD, "", 0, "tailoring"),
    ("Runecloth Gloves x4", "orange ~100%", ORANGE, "", 1, "gloves"),
    ("Runecloth Bag x5", "yellow ~90%", YELLOW, "", 1, "runebag"),
    ("Runecloth Belt x3", "yellow ~73%", YELLOW, "", 1, "belt"),
    ("Shift: 145 more recipes", "", GREY)])
BERRY = ("Moonberry Juice", "", "m_wait", "Only for recipes you have not learned (2)", GREY, [
    ("Cooking", "300/300", GOLD, "", 0, "cooking"),
    ("Sunny Tea", "recipe missing", GREY, "", 1, "sunnytea"),
    ("Spicy Smoothie", "recipe missing", GREY, "", 1, "smoothie"),
    ("Vendors sell it: no need to save it up", "", GREY, "", 0, "m_vendor")])
FEATHER = ("Light Feather", "Crafting Reagent", "m_no", "Not used by your professions: Engineering", GREY, [])


def there(t, a, b):
    """There from a to b, at once as in the game (and a slow end would leave a pale shadow in the GIF)"""
    return 1 if a <= t < b else 0



def swap(t, a, b, old, new):
    """From a to b the second picture instead of the first, unrolled from the top in four frames: when most of a frame changes
    at once, save_gif() leaves out the fine mixing of colours and the dark ground gets blotches"""
    k = 0 if t < a - .01 or t >= b + .29 else min(1, .25 * (1 + round((t - a) * 10)), .25 * (3 - round((t - b) * 10)))
    piece = '<div class=abs style="inset:0;clip-path:inset(%.0fpx 0 %.0fpx 0)">%s</div>'
    return (piece % (560 * k, 0, old) if k < 1 else "") + (piece % (0, 560 * (1 - k), new) if k > 0 else "")


C = {}

# ---- 01: the promise, and the thing itself
LOGO = '<img src=../../../media/ReagentForever_logo.png style="display:block;width:250px;height:250px;object-fit:contain;margin:0 0 6px 20px;mix-blend-mode:screen;mask-image:linear-gradient(90deg,#0000 3%,#000 16%,#000 84%,#0000 97%),linear-gradient(#0000 2%,#000 10%,#000 92%,#0000);mask-composite:intersect">'
C["01_hero"] = card("What is it good for?", "Every crafting material tells you.", "For your professions, your skill and your recipes.",
                    scene="scene_camp.jpg", light=1.25, note=NOTE,
                    art=at(520, 118, icon("runebolt", 104)) + at(640, 118, tip(*BOLT, size=23), 420)).replace("<h1>", LOGO + '<h1 style="font-size:46px">')

# ---- 02: from one material to the next
BX, BY, BW = 682, 40, 386
BK = (BW - 32) / 334.0


def slot(x, y):
    """A slot of the bag (in the screenshot's pixels) on the card"""
    return BX + 16 + (x - 373) * BK, BY + 16 + (y - 262) * BK


def point(t):
    a, b, c = slot(684, 437), slot(588, 342), slot(541, 639)
    x, y = path(t, [(0, 640, 505), (.3, 640, 505), (1.0,) + a, (2.9,) + a, (3.4,) + b, (5.0,) + b, (5.6,) + c, (7.0,) + c, (7.5, 640, 505)])
    art = shot("bag", BX, BY, BW)
    for what, (sx, sy), t0, t1, top in ((BOLT, a, .95, 2.95, 150), (BERRY, b, 3.35, 5.05, 100), (FEATHER, c, 5.55, 7.05, 300)):
        k = there(t, t0, t1)
        if k > 0:
            art += at(sx - 26 - 384, top, tip(*what), 372, "opacity:%.2f" % k)
    return card("Point at it", "Its tooltip says if it is worth keeping.", "With the recipes behind it. Hold Shift for more of them.", art=art + mouse(x, y, 52), note=NOTE)


C["02_tooltip"] = Film(point, 7.6, 1.8, fps=10, colours=160)

# ---- 10: four answers
ANSWERS = [("rugged", "Rugged Leather", "m_yes", "Keep", GREEN, "A recipe you know still gives skill points."),
           ("mageweave", "Mageweave Cloth", "m_yes", "Useful", GREEN, "No points, but you can make something now."),
           ("runecloth", "Runecloth", "m_wait", "Keep, learn first", GOLD, "Your skill is enough. The recipe waits at a trainer."),
           ("firefin", "Firefin Snapper", "m_no", "Not for you", GREY, "Only Alchemy uses it, and you do not have it.")]
C["10_verdicts"] = card("Keep it or not?", "One clear answer for every material.", kind="top", note=NOTE,
    art='<div class=abs style="left:62px;top:196px;width:996px;display:flex;justify-content:space-between">' + "".join(
        '<div style="width:232px;text-align:center;display:grid;justify-items:center">%s<div class=lab style="margin-top:16px">%s</div>'
        '<div class=row style="gap:7px;margin:8px 0;font-size:28px;color:%s;text-shadow:0 2px 4px #000;white-space:nowrap">%s%s</div><div class=lab style="font-size:23px;color:#d9cbb0">%s</div></div>'
        % (icon(i, 104), n, c, mark(m, 27), v, s) for i, n, m, v, c, s in ANSWERS) + '</div>')

# ---- 03: the Materials tab
C["03_materials"] = card("Sorted by use", "Your bags and your bank in one list, by what each material is good for.", kind="top",
    art=shot("mat_points", 66, 178, 484) + shot("mat_other", 570, 178, 484))


# ---- 09: Ctrl + click in the bags
def ctrl(t):
    a = slot(684, 437)
    x, y = path(t, [(0, 640, 480), (.4, 640, 480), (1.2,) + a, (5.6,) + a, (6.3, 640, 480)])
    won, key = there(t, 1.9, 5.7), there(t, 1.1, 1.9)
    art = swap(t, 1.9, 5.7, shot("bag", BX, BY, BW), shot("win_click", 446, 34, 622))
    if key:
        art += at(470, 236, '<div class="plate name" style="padding:12px 18px;font-size:26px;color:#ffd100;white-space:nowrap">Ctrl + click</div>')
    return card("Ctrl + click", "Its recipes open at once, on the profession it is best for.", "Ctrl + right click: the route of that profession.",
                art=art + (mouse(x, y, 52) if won < .5 else ""))


C["09_click"] = Film(ctrl, 6.4, 3.4, fps=10, colours=160)


# ---- 04: a route, as the Route tab lists it (Alchemy 150, the recipes trainers teach up to there known)
def strip(stages, start, end):
    """The bar of a recipe's skills: orange, yellow, green, with a mark where the step starts and ends"""
    def where(v):
        for i in range(3):
            if v <= stages[i + 1]:
                return (i + max(0, v - stages[i]) / float(stages[i + 1] - stages[i])) / 3
        return 1
    colors = ("#ff8040", "#ffff00", "#40bf40", GREY)
    out = "".join('<i class=abs style="left:%dpx;top:0;width:79px;height:12px;background:url(bar%d.png) center/100%% 100%%"></i>' % (80 * i, i) for i in range(3))
    out += "".join('<i class=abs style="left:%.1fpx;top:-3px;width:3px;height:18px;background:#fff;box-shadow:0 0 0 1px #000"></i>' % (240 * where(v) - 1) for v in (start, end))
    out += "".join('<span class=abs style="left:%dpx;top:15px;width:60px;text-align:%s;color:%s;font-size:18px">%d</span>'
                   % ((0, 50, 130, 180)[i], ("left", "center", "center", "right")[i], colors[i], stages[i]) for i in range(4))
    return '<div style="position:relative;width:240px;height:36px;margin-top:5px">%s</div>' % out


STEPS = [("lesserdefense", "Elixir of Lesser Defense", 6, 150, 156, (130, 155, 175, 195), "", [("steelbloom", 9, 6), ("vial", 20, 6), ("stranglekelp", 14, 6)]),
         ("shadowprot", "Shadow Protection Potion", 4, 156, 160, (135, 160, 180, 200), "Buy it first: Christoph Jeffcoat (Hillsbrad Foothills)",
          [("kingsblood", 11, 4), ("gravemoss", 2, 4), ("vial", 20, 4)]),
         ("manapotion", "Mana Potion", 5, 160, 165, (160, 180, 200, 220), "Learn it first: Rogvar (Swamp of Sorrows)", [("kingsblood", 11, 5), ("vial", 20, 5), ("stranglekelp", 14, 5)])]


def step(pic, name, times, start, end, stages, learn, needs):
    cells = "".join('<div style="width:78px;display:grid;justify-items:center">%s<span style="font-size:20px;margin-top:3px;color:%s">%d/%d</span></div>'
                    % (icon(i, 46, "", "bare"), GREEN if have >= need else RED, have, need) for i, have, need in needs)
    return ('<div class=row style="height:96px;gap:18px;text-shadow:0 2px 3px #000">%s<div style="width:480px"><div style="font-size:24px;line-height:1.1">%s</div>'
            '<div class=row style="gap:18px;align-items:flex-start">%s<div style="font-size:21px;line-height:1.1;margin-top:2px"><span style="color:%s">x%d</span><br><span style="color:%s">%d - %d</span></div></div>'
            '<div style="font-size:19px;line-height:1;color:%s">%s</div></div>%s</div>'
            % (icon(pic, 66, "", "bare"), name, strip(stages, start, end), GOLD, times, GREY, start, end, GOLD, learn, cells))


C["04_route"] = card("What to craft next", "Step by step to the next skill cap, with the fewest materials.", kind="top", note=NOTE,
    art='<div class="plate abs" style="left:126px;top:164px;width:868px;height:334px;padding:8px 24px"><div class=row style="gap:12px;font-size:23px;color:#ffd100;height:30px">%s Alchemy 150 &gt; 225</div>%s</div>'
    % (icon("alchemy", 28, "", "bare"), "".join(step(*s) for s in STEPS[:3])))


# ---- 11: a click opens the recipe in the game's own window
def craft(t):
    a = (690, 172)
    x, y = path(t, [(0, 980, 490), (.4, 980, 490), (1.3,) + a, (4.8,) + a, (5.6, 980, 490)])
    won = there(t, 1.8, 4.9)
    art = swap(t, 1.8, 4.9, shot("win_route300", 446, 72, 622), shot("win_cooking", 446, 34, 622))
    return card("One click to craft", "The game's profession window opens right on that recipe.", "At 300 the list shows what your materials still make.",
                art=art + (mouse(x, y, 52) if won < .5 else ""))


C["11_craft"] = Film(craft, 5.8, 3.2, fps=10, colours=160)

# ---- 05, 14: the Recipes tab
C["05_recipes"] = card("Still worth it?", "Orange, yellow, green, grey: the skill colours of every recipe.", "The white mark is you, the number your chance for a point.",
                       art=shot("rows_skill", 452, 58, 608))
C["14_search"] = card("Find any recipe", "Search for a recipe, a material, a zone or a creature.", kind="top",
                      art=shot("win_search", 90, 188, 940) + '<div class="abs small" style="left:0;width:1120px;top:480px;text-align:center;margin:0">One click lists only what you know, what you miss or what gives points.</div>')

# ---- 06: the four ways to a recipe, in the addon's own words
WAYS = [("turtlehelm", "Turtle Scale Helm", "m_trainer", "Trainer: Hahrana Ironhide (Feralas)"),
        ("cables", "Goblin Jumper Cables", "m_vendor", "Vendor: Kzixx (Duskwood), limited stock +2"),
        ("shadowmask", "Shadoweave Mask", "m_quest", "Quest: The Undermarket (50), Searing Gorge"),
        ("frostsaber", "Frostsaber Leggings", "m_drop", "Dropped by: Winterfall Den Watcher (Winterspring) 2 in 3 kills")]
C["06_sources"] = card("Where is it from?", "Trainer, vendor, quest or drop: every missing recipe says it.", kind="top", note=NOTE,
    art='<div class=abs style="left:120px;top:184px;width:900px">' + "".join(
        '<div class=row style="height:80px;gap:20px;border-top:1px solid #a07c3a55">%s<div><div class=lab style="font-size:27px">%s</div><div class="row lab" style="gap:8px;font-size:23px;color:#d9cbb0">%s%s</div></div></div>'
        % (icon(i, 58), n, mark(m, 22), s) for i, n, m, s in WAYS) + '</div>')


# ---- 07: from the recipe to the pin
def pin(t):
    k = 588 / 612.0
    wx, wy = 446, 120
    a = (wx + 16 + 160 * k, wy + 16 + 147 * k)
    x, y = path(t, [(0, 980, 490), (.4, 980, 490), (1.2,) + a, (5.8,) + a, (6.5, 980, 490)])
    won, hint = there(t, 2.5, 5.8), there(t, 1.2, 2.5)
    art = swap(t, 2.5, 5.8, shot("win_recipe_clean", wx, wy, 620), shot("map", 446, 34, 622))
    if hint > 0:
        art += at(700, 316, '<img src=tip_creature.png style="display:block;width:362px;height:140px;filter:drop-shadow(0 6px 10px #000)">', 0, "opacity:%.2f" % hint)
    if won > 0:
        m, mx, my = 590 / 678.0, 446, 34
        px, py = mx + 16 + (651 - 386) * m, my + 16 + (424 - 214) * m
        z = 190 * math.sin(math.pi * (t - 2.8) / 1.1) if 2.8 < t < 3.9 else 0
        art += at(px - z / 2, py - z / 2, '<img src=star.png style="display:block;width:%.0fpx;height:%.0fpx;mix-blend-mode:screen">' % (z, z)) if z else ""
    return card("One click, on your map", "Click a creature, a vendor or a trainer: the game's pin marks the place.", "In a dungeon it marks the entrance.",
                art=art + (mouse(x, y, 52) if won < .5 else ""))


C["07_map"] = Film(pin, 6.6, 4.2, fps=10, colours=160)

# ---- 12: the other characters, 13: the line in chat
C["12_alts"] = card("Not for you? For an alt", "It names your other characters who can use it.", "Those of your side that you have logged in with once.",
    scene="scene_barrens.jpg", light=1.7, note=NOTE,
    art=at(530, 128, icon("firefin", 96)) + at(642, 128, tip("Firefin Snapper", "Crafting Reagent", "m_no", "Not used by your professions: Alchemy", GREY, [
        ("Druid", "Alchemy 150, can use it", DRUID, GREEN), ("Warrior", "Alchemy 40, useful at 130", WARRIOR, GREEN)], size=22), 420))
C["13_loot"] = card("Told when you loot", "One line in chat when a useful material drops.", "Quiet in a fight: it waits until the end. You can turn it off.",
    scene="scene_barrens.jpg", light=1.7, note=NOTE,
    art='<div class=abs style="left:470px;top:330px;width:596px;padding:16px 18px;background:#0009;font-size:21px;line-height:1.5;white-space:nowrap;text-shadow:1px 2px 0 #000">'
        '<span style="color:#69ccf0">ReagentForever:</span> <span style="display:inline-block;vertical-align:-5px">%s</span> [Rugged Leather] x3: Keep - gives skill points</div>' % icon("rugged", 26, "", "bare"))

# ---- 08: what it knows (the counts of Data/Forever.lua in 0.1.0)
PROFS = [("leatherworking", "Leatherworking", 516), ("blacksmithing", "Blacksmithing", 445), ("tailoring", "Tailoring", 422),
         ("engineering", "Engineering", 259), ("enchanting", "Enchanting", 242), ("alchemy", "Alchemy", 183),
         ("cooking", "Cooking", 130), ("firstaid", "First Aid", 32), ("mining", "Mining", 17)]
C["08_professions"] = card("Every crafting profession", "2,255 recipes and 545 materials, with WoW Forever's own skill numbers.", kind="top", note=NOTE,
    art='<div class=abs style="left:92px;top:196px;display:grid;grid-template-columns:repeat(3,316px);gap:24px 6px">' + "".join(
        '<div class=row style="gap:16px">%s<div><div class="lab gold" style="font-size:28px">%s</div><div class=lab style="font-size:23px">%d recipes</div></div></div>'
        % (icon(i, 78), n, r) for i, n, r in PROFS) + '</div>')

render(C)
