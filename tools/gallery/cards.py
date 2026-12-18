"""Reagent Forever's picture cards (CurseForge page and gallery): see gallery.py here and store-page.md in the skill.

    python tools/gallery/cards.py [02 05]   -> media/gallery/*.jpg

src/ holds crops of the author's own screenshots (no character name in any of them) and the game's own icons and art
(game_art.py). The backgrounds are the author's screenshots, shared with the other Forever addons. The drawn cards say
so in their corner; their lines are the addon's own output for that character (Tooltip.lua, real data).
"""
import os
import sys

sys.dont_write_bytecode = True
from PIL import Image

import game_art
from gallery import ALL, DARK, HERO, LEFT, NOTE, SRC, crop, icon, page, render

LOGO = "../../../media/ReagentForever_logo.png"  # seen from src/
b = icon

# The game's own icons, by spell and item ID
SPELLS = dict(alchemy=2259, blacksmithing=2018, enchanting=7411, engineering=4036, leatherworking=2108, tailoring=3908,
              cooking=2550, firstaid=3273, mining=2575)
ITEMS = dict(rugged=8170, mageweave=4338, runecloth=14047, enchanted=12810, soulpouch=21340, runebag=14046, bolt=4339,
             runebolt=14048, bandage=8544, heavybandage=8545, firefin=6359)
game_art.save(SPELLS, ITEMS, {})

GOLD, WHITE, GREEN, YELLOW, GREY, ORANGE, BLUE = "#ffd100", "#ffffff", "#40ff40", "#ffff00", "#9d9d9d", "#ff8040", "#7fb8ea"
DRUID, WARRIOR = "#ff7c0a", "#c69b6d"  # class colours: the other characters are named by their class here, not by name


def window(name, keep=(), within=None):
    """src/<name>.png, a screenshot of the addon's window, with the world around it made clear: the frame's edge lies 7
    pixels outside its inner dark line on every side, the medallion is a circle over its top left corner. keep: more
    boxes (x0, y0, x1, y1) to show, such as a tooltip beside it; within: the window's width, when more is to its right.
    Writes src/_<name>.png and returns its size."""
    import numpy as np
    im = Image.open(os.path.join(SRC, name + ".png")).convert("RGB")
    a = np.asarray(im).astype(int).sum(2) // 3
    a = a[:, :within] if within else a
    h, w = a.shape
    W = im.size[0]

    def inner(line):  # the first dark pixel from the outside, within 45 pixels
        hits = [i for i in range(min(45, len(line))) if line[i] < 12]
        return hits[0] if hits else None

    def edge(lines):
        found = sorted(i for i in (inner(x) for x in lines) if i is not None)
        return found[len(found) // 2]

    rows, cols = range(h // 3, 2 * h // 3, 9), range(w // 4, 3 * w // 4, 9)
    x0 = max(0, edge([a[y] for y in rows]) - 7)
    x1 = min(w, w - edge([a[y][::-1] for y in rows]) + 7)
    y0 = max(0, edge([a[:, x] for x in cols]) - 7)
    y1 = min(h, h - edge([a[::-1, x] for x in cols]) + 7)
    k = 4  # drawn 4 times larger, then made smaller: smooth edges
    from PIL import ImageDraw
    mask = Image.new("L", (W * k, h * k), 0)
    d = ImageDraw.Draw(mask)
    d.rectangle([x0 * k, y0 * k, x1 * k - 1, y1 * k - 1], fill=255)
    cx, cy, r = x0 + 29.5, y0 + 30, 35
    d.ellipse([(cx - r) * k, (cy - r) * k, (cx + r) * k, (cy + r) * k], fill=255)
    for bx0, by0, bx1, by1 in keep:
        d.rectangle([bx0 * k, by0 * k, bx1 * k - 1, by1 * k - 1], fill=255)
    mask = mask.resize((W, h), Image.LANCZOS)
    mask.save(os.path.join(SRC, "_mask_" + name + ".png"))  # for clean_sources(): what of the screenshot is shown
    out = im.convert("RGBA")
    out.putalpha(mask)
    box = mask.getbbox()
    out.crop(box).save(os.path.join(SRC, "_" + name + ".png"))
    return box[2] - box[0], box[3] - box[1]


def pic(name, k, x, y, more="", keep=(), within=None, cut=None):
    """A screenshot of the window, k times its size, without the world around it. cut: only its top that many pixels
    high, fading out at the bottom."""
    w, h = window(name, keep, within)
    img = ('<img class=abs src=_%s.png style="left:%dpx;top:%dpx;width:%dpx;height:%dpx;'
           'filter:drop-shadow(0 16px 26px #000d);%s">' % (name, 0 if cut else x, 0 if cut else y, round(w * k), round(h * k), more))
    if not cut:
        return img
    return ('<div class=abs style="left:%dpx;top:%dpx;width:%dpx;height:%dpx;overflow:hidden;'
            '-webkit-mask-image:linear-gradient(180deg,#000 84%%,#0000)">%s</div>' % (x, y, round(w * k), round(cut * k), img))


def shaped(name, k, x, y):
    """src/<name>.png shown through src/<name>_mask.png (drawn by hand for a window not of this addon: Bag Forever's,
    with a tooltip over it), k times its size."""
    im = Image.open(os.path.join(SRC, name + ".png")).convert("RGBA")
    im.putalpha(Image.open(os.path.join(SRC, name + "_mask.png")))
    im.save(os.path.join(SRC, "_" + name + ".png"))
    return ('<img class=abs src=_%s.png style="left:%dpx;top:%dpx;width:%dpx;height:%dpx;filter:drop-shadow(0 16px 26px #000d)">'
            % (name, x, y, round(im.width * k), round(im.height * k)))


def left(title, *texts, w=760):
    return '<div class=in><div style="width:%dpx"><h1>%s</h1>%s</div></div>' % (w, title, "".join("<p class=s>%s</p>" % t for t in texts))


def head(title, text, w=1640):
    return '<div class=in><h1>%s</h1><p class=s style="width:%dpx">%s</p></div>' % (title, w, text)


def tip(x, y, w, item, name, verdict, color, lines, size=20, say=""):
    """A tooltip as the game draws it, with the addon's block: lines are (left, right, colour, right colour, indent,
    icon), as Tooltip.lua writes them."""
    rows = "".join(
        '<div class=row style="justify-content:space-between;gap:20px;font-size:%dpx;line-height:1.48;padding-left:%dpx">'
        '<span class=row style="gap:10px;color:%s;min-width:0;align-items:flex-start">%s<span>%s</span></span>'
        '<span style="color:%s;white-space:nowrap">%s</span></div>'
        % (size, 24 * ind, c, b(ic, size + 2, "", "bare") if ic else "", l, rc or c, r)
        for l, r, c, rc, ind, ic in lines)
    return ('<div class=abs style="left:%dpx;top:%dpx;width:%dpx"><div class=plate style="padding:26px 30px 30px;border-radius:10px;min-height:456px">'
            '<div class=row style="gap:18px;margin-bottom:14px">%s<div><div style="font-size:%dpx">%s</div>'
            '<div style="font-size:%dpx;color:%s">Crafting Reagent</div></div></div>'
            '<div style="font-size:%dpx;color:#69ccf0;margin-top:6px">Reagent Forever</div>'
            '<div style="font-size:%dpx;line-height:1.3;color:%s;margin:2px 0 6px">%s</div>%s</div>'
            '<div class=lab style="margin-top:26px;text-align:center">%s</div></div>'
            % (x, y, w, b(item, 70), size + 8, name, size - 3, BLUE, size, size + 2, color, verdict, rows, say))


C = {}

# ---- 01: the logo, the promise, the window
C["01_hero"] = page("bg_mesa", HERO, '''
<img class="abs logo" src=%s style="left:56px;top:40px;width:620px">
<div class=abs style="left:96px;top:660px;width:800px"><h1>What is this material good for?</h1>
<p class=s style="width:760px">Your bags and your bank, judged by your professions: keep it, make something, or let it go.</p></div>
''' % LOGO + pic("shot_uses", 1.4, 900, 88))

# ---- 03: the Materials tab
C["03_materials"] = page("bg_ruins", LEFT, left("Your bags and your bank",
    "Every material in a group: skill points now, later, once you learn a recipe, or only for professions you do not "
    "have, and which.",
    "Bag Forever, Bagnon or Baganator tell what is in the bank, without a visit. Ctrl + click a material in your bags: "
    "its recipes.", w=560)
    + pic("shot_materials", 1.1, 670, 40) + pic("shot_materials2", 1.1, 1128, 318))

# ---- 04: the Route tab (Cooking at 300: what is left to make), and the game's window a click on a recipe opened
C["04_route"] = page("bg_sand", ALL, head("What to craft next",
    "A route to 300 from what you hold and keep in the bank; at 300, what your materials still make. Click a recipe: "
    "the game's profession window opens on it.")
    + pic("shot_route_craft", 1.13, 130, 300, keep=[(694, 0, 1458, 666)], within=690))

# ---- 05: the Recipes tab
C["05_recipes"] = page("bg_dusk", LEFT, left("Every recipe, with its skill colours",
    "Known or not, and where each one comes from: a trainer, a vendor, a quest or a drop.",
    "Search by recipe, material, zone or creature.", w=740)
    + pic("shot_recipes", 1.4, 900, 84))

# ---- 06: a recipe's page, with the creature that drops it
C["06_sources"] = page("bg_camp", ALL, head("Where a recipe comes from",
    "Who drops it, sells it or teaches it, and what it takes from your bags. Point at a creature: its level and where to find it.")
    + pic("shot_detail", 1.5, 290, 330, keep=[(643, 155, 892, 250)], within=705, cut=470))

# ---- 09: Ctrl + click on a material in the bags (Bag Forever's window: the character's name blurred)
C["09_click"] = page("bg_ruins", ALL, head("Ctrl + click a material in your bags",
    "The Recipes tab opens on the profession it is best for, searching for it. Ctrl + right click: that profession's route.")
    + shaped("shot_click_bag", 1.2, 70, 330) + pic("shot_click", 1.17, 1000, 300))

# ---- 07: the game's own pin on the map
crop_map = Image.open(os.path.join(SRC, "shot_map.png")).crop((76, 44, 792, 586))
crop_map.save(os.path.join(SRC, "_map.png"))
C["07_map"] = page("bg_mesa", LEFT, left("One click on the map",
    "Click a creature, a vendor or a trainer on a recipe's page: the game's own pin marks the place.", w=700)
    + '<img class="abs shot" src=_map.png style="left:820px;top:150px;width:%dpx;height:%dpx">'
    % (round(716 * 1.38) + 48, round(542 * 1.38) + 48))

# ---- 02: four materials, four answers (drawn: Tooltip.lua's lines for a mage with Enchanting 250, Tailoring 208,
# First Aid 234, and two other characters with Alchemy, shown by class)
C["02_tooltip"] = page("bg_dusk", DARK, head("Point at a material: is it worth keeping?",
    "One verdict on its tooltip, then your professions and the recipes behind it. Not yours? It names the professions "
    "that use it, and which of your characters can.")
    + tip(56, 330, 430, "rugged", "Rugged Leather", "Keep - gives skill points", GREEN, [
        ("Enchanting", "250/300", GOLD, None, 0, "enchanting"),
        ("Enchanted Leather", "yellow ~100%", YELLOW, None, 1, "enchanted"),
        ("Tailoring", "208/225", GOLD, None, 0, "tailoring"),
        ("Runecloth Bag x2", "skill 215", WHITE, None, 1, "runebag"),
        ("Soul Pouch x4", "skill 215", WHITE, None, 1, "soulpouch"),
        ("You have", "1", WHITE, None, 0, "")], say="A recipe you know still gives points")
    + tip(512, 330, 430, "mageweave", "Mageweave Cloth", "Useful - you can make 1 thing with what you hold", GREEN, [
        ("Tailoring", "208/225", GOLD, None, 0, "tailoring"),
        ("Bolt of Mageweave x5", "can make 17", WHITE, GREEN, 1, "bolt"),
        ("First Aid", "234/300", GOLD, None, 0, "firstaid"),
        ("Mageweave Bandage", "recipe missing", WHITE, None, 1, "bandage"),
        ("Heavy Mageweave Bandage x2", "skill 240", WHITE, None, 1, "heavybandage"),
        ("For your route: First Aid 300", "89/61", WHITE, GREEN, 0, "")], say="No points, but you can make something")
    + tip(968, 330, 430, "runecloth", "Runecloth", "Keep - learn the recipe first", GOLD, [
        ("Tailoring", "208/225", GOLD, None, 0, "tailoring"),
        ("Bolt of Runecloth x5", "recipe missing", WHITE, None, 1, "runebolt"),
        ("Trainer: Daryl Stack (Hillsbrad Foothills) +1", "", GREY, None, 2, ""),
        ("For your route: Tailoring 225", "20/10", WHITE, GREEN, 0, ""),
        ("Shift: 2 more recipes", "", GREY, None, 0, "")], say="The recipe is waiting at a trainer")
    + tip(1424, 330, 430, "firefin", "Firefin Snapper", "Not used by your professions: Alchemy", GREY, [
        ("Druid", "Alchemy 150, can use it", DRUID, GREEN, 0, ""),
        ("Warrior", "Alchemy 40, useful at 130", WARRIOR, GREEN, 0, "")], say="Not yours: who can use it")
    + NOTE)

# ---- 08: what it knows (drawn: the game's icons, the counts of Data/Forever.lua)
PROFS = [("leatherworking", "Leatherworking", 516, 161, "Dragonscale, Elemental, Tribal"),
         ("blacksmithing", "Blacksmithing", 445, 122, "Armorsmith, Weaponsmith"),
         ("tailoring", "Tailoring", 422, 118, ""),
         ("engineering", "Engineering", 259, 174, "Gnomish, Goblin"),
         ("enchanting", "Enchanting", 242, 114, ""),
         ("alchemy", "Alchemy", 183, 86, ""),
         ("cooking", "Cooking", 130, 112, "Expert book, Artisan quest"),
         ("firstaid", "First Aid", 32, 42, "Expert book, Artisan quest"),
         ("mining", "Mining", 17, 25, "Smelting; its points come from veins")]
STATS = [("545", "materials"), ("2,255", "recipes"), ("9", "professions, to 300")]
C["08_professions"] = page("bg_camp", DARK, '<div class=in><h1>What it knows</h1></div>'
    + '<div class="abs row" style="left:96px;top:196px;gap:90px">'
    + "".join('<div><span style="font-size:86px;line-height:1;color:%s;text-shadow:0 3px 8px #000">%s</span>'
              '<span class=lab style="font-size:34px;margin-left:16px">%s</span></div>' % (GOLD, n, t) for n, t in STATS)
    + '</div><div class=abs style="left:96px;top:352px;display:grid;grid-template-columns:repeat(3,560px);gap:40px 44px">'
    + "".join('<div class=row style="gap:22px">%s<div><div class=h2 style="font-size:38px">%s</div>'
              '<div class=lab style="font-size:27px;margin-top:2px">%d recipes, %d materials</div>'
              '<div class=lab style="font-size:23px;color:%s;margin-top:2px">%s</div></div></div>'
              % (b(i, 96), n, r, m, GREY, t or "&nbsp;") for i, n, r, m, t in PROFS)
    + '</div><p class="abs s" style="left:96px;top:906px;width:1700px;font-size:31px">WoW Forever&#39;s own recipes and skill colours. '
      'Every recipe says where it comes from: a trainer, a vendor of your side, a quest or a drop.</p>' + NOTE)

render(C)
