#!/usr/bin/env python3
"""Build ReagentForever/Data/Forever.lua from a forever-db checkout.

  python tools/gen_data.py <path to forever-db> [output.lua]

forever-db (https://github.com/foreverfraddons/forever-db) is GPL-3.0; the slice written here stays under GPL-3.0.
Only the profession tables are kept: recipes (skill thresholds, reagents, product, trainer flag, recipe items),
where each recipe is learned (trainers, and for recipe items vendors with limited stock, drops, quests, containers),
the names, sides, levels, zones and map spots of the NPCs among them, the dungeons' entrances, who teaches each
profession rank, and which reagents are common vendor goods.

The skill a trainer asks for is server data: forever-db has Classic's. Forever moved the thresholds of many recipes
down; learn_skill() moves that number by as much (tools/classic_yellow.txt has Classic's thresholds).
"""
import collections, glob, json, os, re, sys

ROW = re.compile(r'^t\[(\d+|"[^"]+")\]=(.*)$')
VENDOR_REAGENT_MIN = 5   # a reagent sold by at least this many vendors counts as a vendor good
MAX_PER_SIDE = 3         # vendors kept per recipe item and side ("A", "H", both)
MAX_TRAINERS = 6         # a recipe or rank taught by more than this many is "any trainer": they are not named
UNKNOWN_LEARN = 60       # a learn skill of 1 with a yellow skill above this is not known
MAX_DROPS = 5            # creatures kept per recipe item, the best chance first
WORLD_MIN = 20           # an item that at least this many kinds of creature drop is a world drop
FEW = 30                 # fewer looted creatures than this make no chance: the two numbers are written instead
# specialisations a trainer can ask for, with their English names (the game gives the player's own language)
SPECS = {9787: "Weaponsmith", 9788: "Armorsmith", 17039: "Master Swordsmith", 17040: "Master Hammersmith",
         17041: "Master Axesmith", 10656: "Dragonscale Leatherworking", 10658: "Elemental Leatherworking",
         10660: "Tribal Leatherworking", 20219: "Gnomish Engineer", 20222: "Goblin Engineer"}
# professions whose Expert and Artisan ranks no trainer teaches: a word of the book's name. The books are sold;
# Artisan can be a quest that asks for 225.
RANK_BOOKS = {185: "Cook", 129: "First Aid", 356: "Fishing"}
NEAR = 50                # spots this close on the map (0-1000) belong together: the pin goes where most of them are
CHUNK = 400
TIRISFAL, UNDERCITY = 1420, 1458  # UI maps


def classic_yellow():
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "classic_yellow.txt")
    return {int(s): int(y) for s, y in (row.split() for row in open(path, encoding="utf-8") if row[0] != "#")}


def learn_skill(spell, r, items, classic):
    """The skill to learn recipe r at; items = the item table, for what the recipe items ask for."""
    learn, yellow = r.get("l", 1), r.get("y", 0)
    if learn <= 1 and yellow > UNKNOWN_LEARN:  # 1 stands for "not known" in the source, past the first recipes:
        asks = [(items.get(i) or [])[10:11] for i in r.get("i") or []]  # what the recipe item asks for,
        asked = [a[0] for a in asks if a and 0 < a[0] <= yellow]
        return max(asked) if asked else yellow  # else its yellow skill (no orange part shown)
    if r.get("t"):
        down = classic.get(spell, yellow) - yellow
        return max(1, min(learn - down, yellow)) if yellow and down > 0 else learn
    if learn > yellow:  # several items teach it and the source took the highest: Classic's old one
        asks = [(items.get(i) or [])[10:11] for i in r.get("i") or []]
        return max((a[0] for a in asks if a and 0 < a[0] <= yellow), default=learn)
    return learn


def lua_to_py(s):
    """Parse one Lua table constructor (numbers, strings, nil, nested tables) into Python."""
    pos = 0

    def ws():
        nonlocal pos
        while pos < len(s) and s[pos] in " \t":
            pos += 1

    def value():
        nonlocal pos
        ws()
        c = s[pos]
        if c == "{":
            pos += 1
            arr, d = [], {}
            while True:
                ws()
                if s[pos] == "}":
                    pos += 1
                    break
                if s[pos] == "[":
                    pos += 1
                    k = value()
                    ws(); assert s[pos] == "]"; pos += 1
                    ws(); assert s[pos] == "="; pos += 1
                    d[k] = value()
                else:
                    m = re.match(r"([A-Za-z_]\w*)\s*=", s[pos:])
                    if m:
                        pos += m.end()
                        d[m.group(1)] = value()
                    else:
                        arr.append(value())
                ws()
                if s[pos] == ",":
                    pos += 1
            if d and not arr:
                return d
            if d:
                for i, v in enumerate(arr):
                    d[i + 1] = v
                return d
            return arr
        if c == '"':
            out, pos2 = [], pos + 1
            while s[pos2] != '"':
                if s[pos2] == "\\":
                    pos2 += 1
                out.append(s[pos2]); pos2 += 1
            pos = pos2 + 1
            return "".join(out)
        m = re.match(r"-?\d+\.?\d*", s[pos:])
        if m:
            pos += m.end()
            t = m.group(0)
            return float(t) if "." in t else int(t)
        m = re.match(r"nil|true|false", s[pos:])
        pos += m.end()
        return {"nil": None, "true": True, "false": False}[m.group(0)]

    return value()


def read_tables(db_dir, wanted):
    """Collect `t[id]=...` rows of the wanted D.<name> tables from every data file."""
    out = {name: {} for name in wanted}
    for path in sorted(glob.glob(os.path.join(db_dir, "ForeverDB*.lua"))):
        if path.endswith("_API.lua"):
            continue
        current = None
        with open(path, encoding="utf-8") as fh:
            for line in fh:
                line = line.rstrip("\n")
                m = re.match(r"^;?\(function\(\) local t = D\.(\w+)", line)
                if m:
                    current = m.group(1) if m.group(1) in out else None
                    continue
                if current:
                    r = ROW.match(line)
                    if r:
                        key = r.group(1)
                        out[current][key.strip('"') if key[0] == '"' else int(key)] = lua_to_py(r.group(2))
    return out


def lua(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return str(v)
    if isinstance(v, str):
        return '"' + v.replace("\\", "\\\\").replace('"', '\\"') + '"'
    if isinstance(v, dict):
        return "{" + ",".join("[%s]=%s" % (k, lua(x)) for k, x in sorted(v.items())) + "}"
    if isinstance(v, (list, tuple)):
        return "{" + ",".join(lua(x) for x in v) + "}"
    raise TypeError(v)


def pairs(flat):
    """[a, b, a, b, ...] -> [(a, b), ...]"""
    return list(zip(flat[::2], flat[1::2]))


class Zones:
    """Where an NPC stands: a UI map id for a zone, minus the instance map id for a dungeon, 0 when not known."""

    def __init__(self, db):
        self.db, self.names = db, {}
        self.instances = {}  # [instance map] = name; 0 and 1 are the two continents
        dungeons = {row[0] for row in db["dng"].values()}
        for _, row in sorted(db["area"].items(), key=lambda a: (a[1][0] not in dungeons, a[0])):
            if row[1] > 1 and not row[2]:
                self.instances.setdefault(row[1], row[0])
        self.borders = collections.defaultdict(list)  # [continent] = { (ui map, loops), ... }
        for z in db["zbord"].values():
            if z.get("ui"):
                self.borders[z["c"]].append((z["ui"], [pairs(loop) for loop in z["w"]]))
        self.frames = {(row[0], row[1]): row[7:] for row in db["umaa"].values()}  # [ui map, continent] = its corners

    def at(self, continent, x, y):
        for ui, loops in self.borders[continent]:
            inside = False  # even-odd over the outlines and the holes
            for loop in loops:
                for (x1, y1), (x2, y2) in zip(loop, loop[1:] + loop[:1]):
                    if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1:
                        inside = not inside
            if inside:
                return ui
        return 0

    def of(self, npc):
        votes = collections.Counter()
        spots = self.db["spm"].get("c%d" % npc) or {}
        for ui, xy in (spots.items() if isinstance(spots, dict) else []):
            if (self.db["umap"].get(ui) or [None, 0, 0])[2] >= 3:  # a zone or smaller, not a continent
                votes[ui] += len(xy) // 2
        if not votes:
            for row in self.db["spwz"].get("c%d" % npc) or []:
                for k in range(1, len(row) - 1, 3):
                    ui = -row[0] if row[0] in self.instances else self.at(row[0], row[k], row[k + 1])
                    if ui == TIRISFAL and row[k + 2] < -20:  # the city lies under it, at the same x and y
                        ui = UNDERCITY
                    if ui:
                        votes[ui] += 1
        if not votes:
            return 0
        best = min(votes, key=lambda ui: (-votes[ui], ui))
        self.names[best] = self.instances[-best] if best < 0 else self.db["umap"][best][0]
        return best

    def spot(self, npc, ui):
        """Where to look for the NPC on the zone's map (x, y from 0 to 1000): the spot with most of its others around it."""
        spots, outside = [], []
        for row in self.db["spw"].get("c%d" % npc) or []:
            frame = self.frames.get((ui, row[0]))
            for x, y in pairs(row[1:]) if frame else []:  # the world's x runs north, its y west
                at = (1000 * (frame[4] - y) / (frame[4] - frame[1]), 1000 * (frame[3] - x) / (frame[3] - frame[0]), 1)
                if 0 < at[0] < 1000 and 0 < at[1] < 1000:
                    (spots if self.at(row[0], x, y) == ui else outside).append(at)
        drawn = self.db["spm"].get("c%d" % npc) or {}
        spots += [(x, y, 0) for x, y in pairs(drawn.get(ui, []) if isinstance(drawn, dict) else [])]  # coarser ones
        spots = spots or outside  # a city's spots can lie in the zone around it
        if not spots:
            return []

        def worth(a):
            near = [abs(a[0] - b[0]) + abs(a[1] - b[1]) for b in spots if (a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2 <= NEAR ** 2]
            return (len(near), a[2], -sum(near) / len(near), a)

        best = max(spots, key=worth)
        return [round(best[0]), round(best[1])]

    def entrances(self):
        """[zone below 0] = [ui map, x, y, ...] for the dungeons named so far."""
        out, named = {}, {name: zone for zone, name in self.names.items() if zone < 0}
        for area, row in sorted(self.db["dng"].items()):
            zone = -(self.db["area"].get(area) or [None, 0])[1]
            zone = zone if zone in self.names else named.get(row[0])  # Blackrock's two have areas of the mountain
            if zone and len(row) > 2 and row[2]:
                out.setdefault(zone, row[2])
        return out


def main():
    src = sys.argv[1]
    dst = sys.argv[2] if len(sys.argv) > 2 else os.path.join("ReagentForever", "Data", "Forever.lua")
    db = read_tables(os.path.join(src, "ForeverDB"), ["recipe", "vend", "vlim", "npc", "nfac", "drop",
                     "odrop", "idrop", "rew", "quest", "qflag", "qg", "obj", "seen", "prank", "zbord", "spm", "spw", "spwz", "umap",
                     "umaa", "area", "dng", "item", "trainer", "qx"])
    manifest = json.load(open(os.path.join(src, "manifest.json"), encoding="utf-8"))
    if not db["recipe"]:
        sys.exit("no recipe rows found: is this a forever-db checkout?")

    recipes, reagent_ids, recipe_items, classic, moved = {}, set(), set(), classic_yellow(), 0
    for spell, r in sorted(db["recipe"].items()):
        re_ = r.get("re") or {}
        flat = []
        for item in sorted(re_):
            flat += [item, re_[item]]
            reagent_ids.add(item)
        items = sorted(r.get("i") or [])
        recipe_items.update(items)
        # skill line, learn, yellow, green, grey, made item (0 = none), reagents, trainer-taught (1/0), recipe items
        learn = learn_skill(spell, r, db["item"], classic)
        moved += learn != r.get("l", 1)
        # every trainer of it asks for the same specialisation, and no recipe item teaches it: only those who have the
        # specialisation can learn it
        need = {(db["trainer"].get(n) or {}).get("need") for n in r.get("t") or []}
        spec = next(iter(need)) if len(need) == 1 and None not in need and next(iter(need)) in SPECS and not items else 0
        recipes[spell] = [r["s"], learn, r.get("y", 0), r.get("g", 0), r.get("r", 0), r.get("m") or 0,
                          flat, 1 if r.get("t") else 0, items, spec]

    vend, vlim, nfac = db["vend"], db["vlim"], db["nfac"]
    npc = {n: (row + [None] * 4)[:4] for n, row in db["npc"].items()}  # name, title, lowest, highest level
    zones, used = Zones(db), set()  # used: the NPCs named somewhere below

    def side(n):
        s = nfac.get(n)
        return s if isinstance(s, str) else ""

    def quest_row(q):
        """title, side, level, the npc that gives it (the first one, if any)"""
        flags = str(db["qflag"].get(q) or "")
        givers = [int(k[1:]) for k in db["qg"].get(q) or [] if k[0] == "c" and int(k[1:]) in npc]
        used.update(givers[:1])
        return [db["quest"][q][0], "A" if "A" in flags else "H" if "H" in flags else "", db["quest"][q][1] or 0] + givers[:1]

    def sellers_of(item):
        """[vendor, limited stock 1/0, ...], at most MAX_PER_SIDE for each side"""
        kept, rows = collections.Counter(), []
        for n in vend.get(item) or []:
            if kept[side(n)] < MAX_PER_SIDE:
                kept[side(n)] += 1
                rows += [n, 1 if item in (vlim.get(n) or {}) else 0]
        used.update(rows[::2])
        return rows

    def sample(n, item):
        """(times it dropped, creatures looted) behind a recorded chance, or None for one from the server databases."""
        rows = db["seen"].get("c%d" % n)
        return rows.get(item) if isinstance(rows, dict) else None

    vendors, drops, world, quests, boxes, chests, quest_rows = {}, {}, {}, {}, {}, {}, {}
    for item in sorted(recipe_items):
        sellers = vend.get(item) or []
        rows = sellers_of(item)
        if rows:
            vendors[item] = rows
        # the source lists vendors among the creatures that drop an item, with no chance
        mobs = [(n, c) for n, c in pairs(db["drop"].get(item) or []) if n not in sellers and n in npc]
        few = {n: 10000 * s[0] // (s[1] + FEW) for n, _ in mobs for s in [sample(n, item)] if s and s[1] < FEW}
        mobs.sort(key=lambda m: (-few.get(m[0], m[1]), m[0]))  # 1 of 1 is no better than 1 of 31
        mobs = [(n, -(100 * sample(n, item)[1] + sample(n, item)[0]) if n in few else c) for n, c in mobs]
        if mobs:
            drops[item] = [v for m in mobs[:MAX_DROPS] for v in m]
            used.update(drops[item][::2])
        levels = sorted(npc[n][3] or npc[n][2] for n, _ in mobs if npc[n][3] or npc[n][2])
        if len(mobs) >= WORLD_MIN and levels:
            world[item] = [levels[len(levels) // 10], levels[-1 - len(levels) // 10]]  # without the odd ones out
        for q in db["rew"].get(item) or []:
            if q in db["quest"]:
                quest_rows[q] = quest_row(q)
                quests.setdefault(item, []).append(q)
        if not mobs:
            found = sorted(pairs(db["idrop"].get(item) or []), key=lambda m: (-m[1], m[0]))
            if found:
                boxes[item] = [i for i, _ in found[:3]]
            names = [db["obj"][o][0] for o, _ in pairs(db["odrop"].get(item) or []) if o in db["obj"]]
            if names:
                chests[item] = sorted(set(names))[:3]

    trainers = {}
    for spell, r in db["recipe"].items():
        who = r.get("t") or []
        if 0 < len(who) <= MAX_TRAINERS:
            trainers[spell] = who
            used.update(who)
    ranks = {}
    for line in {r["s"] for r in db["recipe"].values()}:
        steps = db["prank"].get(line) or {}
        steps = steps.items() if isinstance(steps, dict) else enumerate(steps, 1)
        for step, who in steps:
            if 0 < len(who) <= MAX_TRAINERS:
                ranks.setdefault(line, {})[step] = who
                used.update(who)

    books, rank_quests = {}, {}
    for i, row in sorted(db["item"].items()):
        name = row[0] if row and isinstance(row[0], str) else ""
        step = 3 if name.startswith("Expert ") else 4 if name.startswith("Artisan ") else 0
        line = next((k for k, word in RANK_BOOKS.items() if word in name), None)
        rows = step and line and vend.get(i) and sellers_of(i)
        if rows:
            books.setdefault(line, {})[step] = [i, name] + rows[::2]
    for q, x in sorted(db["qx"].items()):
        need = x[13] if isinstance(x, list) and len(x) > 13 else None
        if isinstance(need, list) and len(need) == 2 and need[0] in RANK_BOOKS and need[1] == 225 and q in db["quest"]:
            quest_rows[q] = quest_row(q)
            rank_quests.setdefault(need[0], {}).setdefault(4, []).append(q)
    for steps in rank_quests.values():  # the quest a chain starts with before the one it leads to
        chain = set(steps[4])
        steps[4].sort(key=lambda q: (db["qx"][q][6] not in chain, q))
    specs = {s: SPECS[s] for s in sorted({r[9] for r in recipes.values()} - {0})}

    npcs = {}
    for n in sorted(used):
        row = npc.get(n) or [None] * 4
        zone = zones.of(n)
        npcs[n] = [row[0] or "", side(n), zone, row[2] or 0, row[3] or 0] + (zones.spot(n, zone) if zone > 0 else [])
    entrances = zones.entrances()
    vendor_goods = sorted(i for i in reagent_ids if len(vend.get(i) or []) >= VENDOR_REAGENT_MIN)

    lines = [
        "-- Generated by tools/gen_data.py from forever-db (https://github.com/foreverfraddons/forever-db). Do not edit.",
        "-- Data licence: GPL-3.0 (see Data/LICENSE-DATA.txt). Game data belongs to Blizzard Entertainment.",
        "-- What trainers ask for is corrected with Classic thresholds from Skillet-Classic (GPL-3.0).",
        "local ADDON, ns = ...",
        "if WOW_PROJECT_ID and WOW_PROJECT_ID ~= 18 then return end -- WoW Forever only (WOW_PROJECT_CAMELOT)",
        "",
        "ns.DATA = { flavor = \"forever\", source = \"forever-db\", built = %s, hash = %s }"
        % (lua(str(manifest.get("build", ""))), lua(str(manifest.get("hash", "")))),
        "",
        "-- [spell] = { skillLine, learnAt, yellow, green, grey, madeItem, {reagent, count, ...}, trainer, {recipe items},",
        "--           specialisation its trainers ask for (a spell, 0 = none) }",
        "local R = {}",
        "ns.Recipes = R",
    ]
    spells = list(recipes)
    for i in range(0, len(spells), CHUNK):
        lines.append(";(function()")
        for s in spells[i:i + CHUNK]:
            lines.append("R[%d]=%s" % (s, lua(recipes[s])))
        lines.append("end)()")
    def table(comment, name, rows):
        lines.extend(["", "-- " + comment, "ns.%s = {" % name])
        lines.extend("[%s]=%s," % (k, lua(v)) for k, v in sorted(rows.items()))
        lines.append("}")

    table("[recipe item] = { vendor npc, limited stock (1/0), ... }", "RecipeVendors", vendors)
    table("[recipe item] = { creature, chance per 10000, ... }, the best first; 0 = not known, below 0: -(100 * looted + dropped), only a few were looted", "RecipeDrops", drops)
    table("[recipe item] = { lowest, highest level }: many kinds of creature drop it", "RecipeWorld", world)
    table("[recipe item] = { quest that rewards it, ... }", "RecipeQuests", quests)
    table("[recipe item] = { container item it is found in, ... } (only when no creature drops it)", "RecipeBoxes", boxes)
    table("[recipe item] = { English name of the chest it is found in, ... } (the same)", "RecipeChests", chests)
    table("[spell] = { trainer npc, ... }: recipes that only a few trainers teach", "RecipeTrainers", trainers)
    table("[skillLine] = { [1 Apprentice .. 4 Artisan] = { trainer npc, ... } }: ranks that only a few teach", "RankTrainers", ranks)
    table("[skillLine] = { [3 Expert, 4 Artisan] = { book item, English name, vendor, ... } }: ranks a book teaches",
          "RankBooks", books)
    table("[skillLine] = { [4 Artisan] = { quest, ... } }: ranks a quest gives, a chain's first quest before the next", "RankQuests", rank_quests)
    table("[spell] = English name: specialisations a recipe can ask for", "Specs", specs)
    table("[npc] = { English name, friendly to (\"A\", \"H\", \"AH\" or \"\"), zone, lowest, highest level, x, y }: where most of "
          "them stand on the zone's map, from 0 to 1000 (not in dungeons)", "Npcs", npcs)
    table("[quest] = { English title, side (\"A\", \"H\" or \"\" for both), level, the npc that gives it or nil }", "Quests", quest_rows)
    table("[zone below 0] = { UI map, x, y, ... }: the dungeon's entrances, on a map outside", "Entrances", entrances)
    table("[zone] = English name: a UI map, or minus the instance map of a dungeon", "Zones", zones.names)
    lines += ["", "-- reagents that many vendors sell (vials, thread, spices ...)", "ns.VendorGoods = {"]
    lines += ["[%d]=true," % i for i in vendor_goods]
    lines += ["}", ""]
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    with open(dst, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(lines))
    print("recipes %d (learn skill corrected %d); recipe items with vendors %d, drops %d (world %d), quests %d, containers %d; NPCs %d (zone known %d, "
          "spot %d); dungeon entrances %d of %d; vendor goods %d -> %s (%d KB)" % (
              len(recipes), moved, len(vendors), len(drops), len(world), len(quests), len(set(boxes) | set(chests)), len(npcs),
              sum(1 for n in npcs.values() if n[2]), sum(1 for n in npcs.values() if len(n) > 5), len(entrances),
              sum(1 for z in zones.names if z < 0), len(vendor_goods), dst, os.path.getsize(dst) // 1024))


if __name__ == "__main__":
    main()
