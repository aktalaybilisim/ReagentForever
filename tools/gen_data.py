#!/usr/bin/env python3
"""Build ReagentForever/Data/Forever.lua from a forever-db checkout.

  python tools/gen_data.py <path to forever-db> <path to AllTheThings> [output.lua]

forever-db (https://github.com/foreverfraddons/forever-db) is GPL-3.0; the slice written here stays under GPL-3.0.
Only the profession tables are kept: recipes (skill thresholds, reagents, product, trainer flag, recipe items),
where each recipe is learned (trainers, and for recipe items vendors with limited stock, drops, quests, containers),
the names, sides, levels, zones and map spots of the NPCs among them, the dungeons' entrances, who teaches each
profession rank, which reagents are common vendor goods, and the crafts that have a cooldown (from ForeverDB_Full).
And prices: what vendors ask for reagents and recipes and give for what is crafted, and what the auction houses asked.

AllTheThings (https://github.com/ATTWoWAddon/AllTheThings, MIT) says how the recipes are learned that forever-db names no
source for: together with the profession (the game's own table SkillLineAbility), from trainers, or by a quest. Its folders:
  git clone --depth 1 --filter=blob:none --sparse https://github.com/ATTWoWAddon/AllTheThings <dir>
  git -C <dir> sparse-checkout set --no-cone "/.contrib/.db/forever/*" "!/.contrib/.db/forever/.config/*"
      "/.contrib/.db/forever/.config/.wago/SkillLineAbility*"

The skill a trainer asks for is server data: forever-db has Classic's. Forever moved the thresholds of many recipes
down; learn_skill() moves that number by as much (tools/classic_yellow.txt has Classic's thresholds).
"""
import collections, csv, glob, json, os, re, statistics, sys

ROW = re.compile(r'^t\[(\d+|"[^"]+")\]=(.*)$')
VENDOR_REAGENT_MIN = 5   # a reagent sold by at least this many vendors counts as a vendor good
MAX_PER_SIDE = 3         # vendors kept per recipe item and side ("A", "H", both)
MAX_TRAINERS = 6         # a recipe or rank taught by more than this many is "any trainer": they are listed apart
UNKNOWN_LEARN = 60       # a learn skill of 1 with a yellow skill above this is not known
MAX_DROPS = 5            # creatures kept per recipe item, the best chance first
WORLD_MIN = 20           # an item that at least this many kinds of creature drop is a world drop
MIN_COOLDOWN = 60        # seconds: a shorter one is no reason to wait
TRADE_GOODS = 7          # the item class of materials
MIN_HOUSES = 3           # a market price needs this many auction houses: one of them can be far off
FEW = 30                 # fewer looted creatures than this make no chance: the two numbers are written instead
# specialisations a trainer can ask for, with their English names (the game gives the player's own language)
SPECS = {9787: "Weaponsmith", 9788: "Armorsmith", 17039: "Master Swordsmith", 17040: "Master Hammersmith",
         17041: "Master Axesmith", 10656: "Dragonscale Leatherworking", 10658: "Elemental Leatherworking",
         10660: "Tribal Leatherworking", 20219: "Gnomish Engineer", 20222: "Goblin Engineer"}
# professions whose Expert and Artisan ranks no trainer teaches: a word of the book's name. The books are sold;
# Artisan can be a quest that asks for 225.
RANK_BOOKS = {185: "Cook", 129: "First Aid", 356: "Fishing"}
SPEC_NAMES = {"GNOMISH_ENGINEERING": 20219, "GOBLIN_ENGINEERING": 20222}  # as AllTheThings writes them
RANK_SKILLS = {50: 2, 125: 3, 200: 4}  # the skill a trainer asks for a rank: Journeyman, Expert, Artisan
RANK_LEVELS = {2: 10, 3: 20, 4: 35}  # and the character's level
TRAINER, STARTER = 1, 2  # the trainer flag: taught by trainers, or learned together with the profession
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
        return str(int(v) if v == int(v) else v)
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


def read_att(root):
    """What AllTheThings' WoW Forever part knows: (spells learned with the profession, spells trainers teach, {spell:
    quests that teach it}, {spell: (the only trainer, specialisation he asks for)})"""
    base = os.path.join(root, ".contrib", ".db", "forever")
    tables = glob.glob(os.path.join(base, ".config", ".wago", "SkillLineAbility.*.csv"))
    if len(tables) != 1:
        sys.exit("expected one SkillLineAbility table in the AllTheThings checkout, found %d" % len(tables))
    with open(tables[0], encoding="utf-8", newline="") as fh:  # AcquireMethod 1: learned by itself at skill 1
        start = {int(r["Spell"]) for r in csv.DictReader(fh) if r["AcquireMethod"] == "1" and r["MinSkillLineRank"] == "1"}
    taught, quests, alone = set(), collections.defaultdict(list), {}
    for path in glob.glob(os.path.join(base, "profession db", "*.lua")):
        section = ""
        for line in open(path, encoding="utf-8"):
            head = re.match(r"-{2,3}\s*([A-Za-z][\w ]*?)\s*-*\s*$", line)
            section = head[1] if head else section
            row = re.match(r"i\(0, (\d+)\)", line)
            if row and section == "TRAINER":
                taught.add(int(row[1]))
    for path in sorted(glob.glob(os.path.join(base, "**", "*.lua"), recursive=True)):
        if os.sep + "00 - " in path:  # its lists of what is missing
            continue
        text = re.sub(r"--\[\[.*?--\]\]", "", open(path, encoding="utf-8").read(), flags=re.S)
        inside = []  # the quests and NPCs around this line: (indent, "q" or "n", id, specialisation)
        for line in text.split("\n"):
            body = line.lstrip("\t")
            depth = len(line) - len(body)
            if body.strip():
                while inside and depth <= inside[-1][0]:
                    inside.pop()
            opens = re.match(r"([qn])\((\d+), \{", body)
            if opens:
                inside.append([depth, opens[1], int(opens[2]), None])
            asks = re.match(r"requireSkill = (\w+)", body)
            if asks and inside and depth == inside[-1][0] + 1:
                inside[-1][3] = SPEC_NAMES.get(asks[1])
            for spell in re.findall(r"\b(?:recipe|r)\((\d+)\b", body):
                if inside and inside[-1][1] == "q":
                    quests[int(spell)].append(inside[-1][2])
                elif inside and inside[-1][3]:
                    alone[int(spell)] = (inside[-1][2], inside[-1][3])
    return start, taught, quests, alone


def main():
    src = sys.argv[1]
    start, taught, teaching, alone = read_att(sys.argv[2])
    dst = sys.argv[3] if len(sys.argv) > 3 else os.path.join("ReagentForever", "Data", "Forever.lua")
    db = read_tables(os.path.join(src, "ForeverDB"), ["recipe", "vend", "vlim", "npc", "nfac", "drop",
                     "odrop", "idrop", "rew", "quest", "qflag", "qg", "obj", "seen", "prank", "zbord", "spm", "spw", "spwz", "umap",
                     "umaa", "area", "dng", "item", "trainer", "qx", "ieff", "smake", "vp"])
    full = read_tables(os.path.join(src, "ForeverDB_Full"), ["spell", "iprice", "ahprice", "ahhouse"])
    spells = full["spell"]
    manifest = json.load(open(os.path.join(src, "manifest.json"), encoding="utf-8"))
    if not db["recipe"]:
        sys.exit("no recipe rows found: is this a forever-db checkout?")
    if not spells:
        sys.exit("no spell rows found: the checkout needs the ForeverDB_Full folder too")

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
        flag = TRAINER if r.get("t") else 0
        if spell in start:
            learn, flag = 1, STARTER
        elif not flag and not items and spell in alone:
            flag, spec = TRAINER, alone[spell][1]
        elif not flag and not items and spell in taught:
            flag = TRAINER
        # The first camp item of each profession: every new crafter has it, says a player of the game. The better ones drop.
        if not items and learn == 1 and r.get("y") == r.get("r") and spell in teaching:
            flag = STARTER
        recipes[spell] = [r["s"], learn, r.get("y", 0), r.get("g", 0), r.get("r", 0), r.get("m") or 0,
                          flat, flag, items, spec]

    def cooldown(spell):
        """[seconds, shared 1/0] or None; shared: it is the cooldown of a group of spells (the transmutes)"""
        row = spells.get(spell) or {}
        own, group = row.get("cd", 0) // 1000, row.get("ccd", 0) // 1000
        return [max(own, group), 1 if group > own else 0] if max(own, group) >= MIN_COOLDOWN else None

    cooldowns = {spell: cooldown(spell) for spell in recipes if cooldown(spell)}
    timed_items = {}  # a thing a profession uses to make a material, such as the Salt Shaker
    for item, effects in sorted(db["ieff"].items()):
        row = db["item"].get(item) or []
        line, skill = (row[9:11] + [0, 0])[:2]
        for spell in [e[0] for e in effects if e and line in {r["s"] for r in db["recipe"].values()}]:
            made, cd = db["smake"].get(spell), cooldown(spell)
            if cd and made in reagent_ids and (db["item"].get(made) or [0] * 5)[4] == TRADE_GOODS and spell not in recipes:
                takes = spells[spell].get("reag") or {}
                timed_items[item] = [cd[0], spell, made, [v for i in sorted(takes) for v in (i, takes[i])], line, skill]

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
        elif not who and spell in alone and alone[spell][0] in npc and recipes[spell][7] == TRAINER:
            trainers[spell] = [alone[spell][0]]
            used.update(trainers[spell])
    # The others: many recipes share the same trainers. One that no source names a trainer for has those of the recipe of its
    # profession that is learned next after it: who teaches the harder one is of the rank for it.
    groups, group_of = {}, {}
    by_line = collections.defaultdict(list)
    for spell, r in db["recipe"].items():
        if r.get("t") and recipes[spell][7] == TRAINER and not recipes[spell][9]:
            by_line[r["s"]].append((recipes[spell][1], spell))
    for spell, row in sorted(recipes.items()):
        if row[7] != TRAINER or spell in trainers:
            continue
        who = db["recipe"][spell].get("t")
        if not who:
            rows = sorted(by_line[row[0]])
            after = [s for at, s in rows if at >= row[1]] or [s for _, s in rows[-1:]]
            who = db["recipe"][after[0]]["t"] if after else []
        who = [n for n in sorted(who) if n in npc]
        if who:
            group_of[spell] = groups.setdefault(tuple(who), len(groups) + 1)
            used.update(who)
    # What a trainer asks: the source lists it for the spell that teaches a recipe, with the recipe's old skill, not for the
    # recipe. So it is what its trainers ask for one of that profession and skill, the middle one when they differ.
    fees = {}
    asked = collections.defaultdict(dict)  # [profession, skill] = { teaching spell: copper }
    for t in db["trainer"].values():
        for teach, row in (t.get("s") or {}).items():
            if row[1] and not row[3]:  # one with a level is the training of a rank
                asked[row[1], row[2]][teach] = row[0]
    for spell, row in recipes.items():
        if row[7] != TRAINER:
            continue
        old = db["recipe"][spell].get("l", 1)
        below = [skill for line, skill in asked if line == row[0] and skill <= old]
        if below:
            fees[spell] = round(statistics.median(asked[row[0], max(below)].values()))
    spell_quests = {}  # quests that teach the recipe itself, where no recipe item does
    for spell, row in recipes.items():
        known = [q for q in sorted(set(teaching.get(spell) or [])) if q in db["quest"]]
        if known and not row[8]:
            spell_quests[spell] = known
            quest_rows.update((q, quest_row(q)) for q in known)
    ranks = {}
    for line in {r["s"] for r in db["recipe"].values()}:
        steps = db["prank"].get(line) or {}
        steps = steps.items() if isinstance(steps, dict) else enumerate(steps, 1)
        for step, who in steps:
            who = [n for n in who if n in npc]
            if who:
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
    # What a rank asks for: skill, level and copper. A trainer's row with a level is one; a book has it as an item; a quest's
    # level is the lowest it can be taken at.
    asks = {}
    for t in db["trainer"].values():
        for teach, row in (t.get("s") or {}).items():
            step = RANK_SKILLS.get(row[2])
            if row[3] and step in ranks.get(row[1], {}):
                asks.setdefault(row[1], {}).setdefault(step, []).append(row[0])
    asks = {line: {step: [skill, level, round(statistics.median(steps[step]))] for skill, step in RANK_SKILLS.items()
                   for level in [RANK_LEVELS[step]] if step in steps} for line, steps in asks.items()}
    for line, steps in ranks.items():  # no trainer's list has it: what the other professions ask for, without a price
        for skill, step in RANK_SKILLS.items():
            if step in steps:
                asks.setdefault(line, {}).setdefault(step, [skill, 0 if line in RANK_BOOKS else RANK_LEVELS[step], 0])
    for line, steps in books.items():
        for step, row in steps.items():
            asks.setdefault(line, {})[step] = [(db["item"][row[0]] + [0] * 11)[10] or 0, 0, 0]
    quest_items = {}
    for line, steps in rank_quests.items():
        for step, chain in steps.items():
            asks.setdefault(line, {})[step] = [225, max(db["quest"][q][2] or 0 for q in chain), 0]
            for q in chain:
                items = (db["qx"][q] + [None] * 10)[9]
                if items:
                    quest_items[q] = items
    specs = {s: SPECS[s] for s in sorted({r[9] for r in recipes.values()} - {0})}

    npcs = {}
    for n in sorted(used):
        row = npc.get(n) or [None] * 4
        zone = zones.of(n)
        npcs[n] = [row[0] or "", side(n), zone, row[2] or 0, row[3] or 0] + (zones.spot(n, zone) if zone > 0 else [])
    entrances = zones.entrances()
    vendor_goods = sorted(i for i in reagent_ids if len(vend.get(i) or []) >= VENDOR_REAGENT_MIN)

    seen = collections.defaultdict(list)  # [item] = what vendors in the game asked for one
    for rows in db["vp"].values():
        for i, v in rows.items() if isinstance(rows, dict) else []:
            seen[i].append(v[0] / max(v[1], 1))

    def buy_price(item):
        """Copper for one at a vendor, 0 when it is not sold for money, None when not known."""
        listed, sell = full["iprice"].get(item) or [0, 0]
        asked = statistics.median(seen[item]) if seen[item] else None
        if asked is not None and (not listed or not asked or not 1 / 1.5 < asked / listed < 1.5):
            return round(asked, 1)  # the listed price is for a pack of five, or not Forever's
        if asked is None and sell and listed / sell > 12:  # vendors give a quarter of the price: this one is a pack's
            return round(listed / round(listed / sell / 4), 1)
        return listed or None

    def endless(item):
        return sum(1 for n in vend.get(item) or [] if item not in (vlim.get(n) or {}))

    def market_price(item):
        """What one costs on a usual auction house of a side: the middle one of their medians of the last week."""
        rows = [t[item] for house, t in full["ahprice"].items() if full["ahhouse"][house]["side"] != "Neutral" and item in t]
        return round(statistics.median(r[4] or r[1] for r in rows)) if len(rows) >= MIN_HOUSES else None

    def priced(items, price):
        return {i: p for i, p in ((i, price(i)) for i in sorted(items)) if p is not None}

    made = {r[5] for r in recipes.values()} - {0}
    vendor_prices = priced((i for i in vendor_goods if endless(i) >= VENDOR_REAGENT_MIN), buy_price)
    recipe_prices = priced(vendors, buy_price)
    sell_prices = priced(made, lambda i: (full["iprice"].get(i) or [0, 0])[1] or None)
    market_prices = priced(made | reagent_ids, market_price)
    market_day = max(h["lastDay"] for h in full["ahhouse"].values())

    lines = [
        "-- Generated by tools/gen_data.py from forever-db (https://github.com/foreverfraddons/forever-db). Do not edit.",
        "-- Data licence: GPL-3.0 (see Data/LICENSE-DATA.txt). Game data belongs to Blizzard Entertainment.",
        "-- How the recipes without a source there are learned: AllTheThings (MIT, see Data/LICENSE-AllTheThings.txt).",
        "-- What trainers ask for is corrected with Classic thresholds from Skillet-Classic (GPL-3.0).",
        "local ADDON, ns = ...",
        "if WOW_PROJECT_ID and WOW_PROJECT_ID ~= 18 then return end -- WoW Forever only (WOW_PROJECT_CAMELOT)",
        "",
        "ns.DATA = { flavor = \"forever\", source = \"forever-db\", built = %s, hash = %s, market = %s }"
        % (lua(str(manifest.get("build", ""))), lua(str(manifest.get("hash", ""))), lua(market_day)),
        "",
        "-- [spell] = { skillLine, learnAt, yellow, green, grey, madeItem, {reagent, count, ...}, trainer, {recipe items},",
        "--           (trainer: 1 = trainers teach it, 2 = learned together with the profession, 0 = neither)",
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
    table("[spell] = { quest that teaches it, ... } (recipes without a recipe item)", "SpellQuests", spell_quests)
    table("[spell] = { trainer npc, ... }: recipes that only a few trainers teach", "RecipeTrainers", trainers)
    table("[n] = { trainer npc, ... }: more trainers than that, the same ones for many recipes", "Trainers", {n: list(who) for who, n in groups.items()})
    table("[spell] = n: the recipe's trainers in ns.Trainers", "TrainersOf", group_of)
    table("[spell] = copper: about what its trainers ask", "TrainerFees", fees)
    table("[skillLine] = { [1 Apprentice .. 4 Artisan] = { trainer npc, ... } }: who teaches a rank", "RankTrainers", ranks)
    table("[skillLine] = { [2 Journeyman .. 4 Artisan] = { skill, level, copper } }: what a rank asks for; 0 = not known", "RankAsks", asks)
    table("[quest] = { item it asks for, ... }: of the quests that give a rank; the source has no counts", "RankItems", quest_items)
    table("[skillLine] = { [3 Expert, 4 Artisan] = { book item, English name, vendor, ... } }: ranks a book teaches",
          "RankBooks", books)
    table("[skillLine] = { [4 Artisan] = { quest, ... } }: ranks a quest gives, a chain's first quest before the next", "RankQuests", rank_quests)
    table("[spell] = English name: specialisations a recipe can ask for", "Specs", specs)
    table("[npc] = { English name, friendly to (\"A\", \"H\", \"AH\" or \"\"), zone, lowest, highest level, x, y }: where most of "
          "them stand on the zone's map, from 0 to 1000 (not in dungeons)", "Npcs", npcs)
    table("[quest] = { English title, side (\"A\", \"H\" or \"\" for both), level, the npc that gives it or nil }", "Quests", quest_rows)
    table("[zone below 0] = { UI map, x, y, ... }: the dungeon's entrances, on a map outside", "Entrances", entrances)
    table("[zone] = English name: a UI map, or minus the instance map of a dungeon", "Zones", zones.names)
    table("[spell] = { seconds, shared (1/0) }: recipes with a cooldown; shared = making one makes all the shared ones of the profession wait",
          "Cooldowns", cooldowns)
    table("[item] = { seconds, spell, the material it makes, { reagent, count, ... }, skillLine, skill it needs }: used, not crafted",
          "TimedItems", timed_items)
    table("[reagent] = copper for one, from the many vendors that always have it", "VendorPrices", vendor_prices)
    table("[recipe item] = copper at its vendors; 0 = not sold for money", "RecipePrices", recipe_prices)
    table("[item a recipe makes] = copper a vendor gives for one", "SellPrices", sell_prices)
    table("[reagent or item a recipe makes] = copper for one on the auction houses of WoW Forever, a middle value of the week before ns.DATA.market",
          "MarketPrices", market_prices)
    lines += ["", "-- reagents that many vendors sell (vials, thread, spices ...)", "ns.VendorGoods = {"]
    lines += ["[%d]=true," % i for i in vendor_goods]
    lines += ["}", ""]
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    with open(dst, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(lines))
    flags = collections.Counter(r[7] for r in recipes.values() if not r[8])
    print("recipes %d (learn skill corrected %d); without a recipe item: trainers %d, with the profession %d, a quest %d, not known %d; recipe items with vendors %d, drops %d (world %d), quests %d, containers %d; NPCs %d (zone known %d, "
          "spot %d); dungeon entrances %d of %d; vendor goods %d; cooldowns %d and %d items; prices: vendor %d, recipe %d, sell %d, market %d -> %s (%d KB)" % (
              len(recipes), moved, flags[TRAINER], flags[STARTER], sum(1 for s in spell_quests if not recipes[s][7]),
              sum(1 for s, r in recipes.items() if not (r[7] or r[8] or s in spell_quests)), len(vendors), len(drops), len(world), len(quests), len(set(boxes) | set(chests)), len(npcs),
              sum(1 for n in npcs.values() if n[2]), sum(1 for n in npcs.values() if len(n) > 5), len(entrances),
              sum(1 for z in zones.names if z < 0), len(vendor_goods), len(cooldowns), len(timed_items),
              len(vendor_prices), len(recipe_prices), len(sell_prices), len(market_prices), dst, os.path.getsize(dst) // 1024))


if __name__ == "__main__":
    main()
