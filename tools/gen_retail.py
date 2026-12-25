#!/usr/bin/env python3
"""Build ReagentForever/Data/Retail.lua from an AllTheThings checkout.

  git clone --depth 1 --filter=blob:none --sparse https://github.com/ATTWoWAddon/AllTheThings <dir>
  cd <dir>
  git config core.longpaths true
  git sparse-checkout set --no-cone "/LICENSE" "/.contrib/.db/standard/00 - DB/*" \\
      "/.contrib/.db/standard/00 - Profession DB/*" "/.contrib/.db/standard/00 - Item DB/itemDB.json" \\
      "/.contrib/.db/standard/.config/.wago/12 - Midnight/*" "/.contrib/.db/shared/constants/Parser Setup Data/*"
  python tools/gen_retail.py <dir> [output.lua]

(In Git Bash set MSYS_NO_PATHCONV=1 first, or the patterns are turned into Windows paths.)

AllTheThings is MIT; its licence text is in ReagentForever/Data/LICENSE-AllTheThings.txt. Read from it:
- the reagents of every recipe (ReagentsDB.Retail.lua, harvested in the game from the recipes' schematics),
- what kind of source a recipe has and the item that teaches it (the Profession DB folder),
- the skills at which a recipe turns yellow and grey, its branch and its ranks, and the quality of each reagent
  (the game tables it ships: SkillLineAbility and Item),
- item names, only to find the qualities of one reagent; they are not written.

Everything else (learned or not, the branches' skills, where a recipe comes from in words) the addon asks the game for.
"""
import collections, csv, glob, json, os, re, sys

PROFESSIONS = {171, 164, 333, 202, 165, 197, 185, 755, 773, 186, 182, 393, 356}  # First Aid is gone on Retail
# The quality of a reagent in the Item table: three tiers from Dragon Isles on, two in Midnight.
TIERS = ((1, 2, 3), (13, 14))
DB = ".contrib/.db/standard/"
TABLES = DB + ".config/.wago/12 - Midnight/"
BRANCHES = ".contrib/.db/shared/constants/Parser Setup Data/SKILL_ID_CONVERSION_TABLE.lua"
CHUNK = 400
GONE = -1  # in the trainer field: nobody can learn the recipe any more


def read(*path):
    with open(os.path.join(*path), encoding="utf-8-sig") as fh:
        return fh.read()


def rows(root, table):
    found = glob.glob(os.path.join(glob.escape(os.path.join(root, TABLES)), table + ".*.csv"))
    if len(found) != 1:
        sys.exit("%s: expected one %s table, found %d" % (TABLES, table, len(found)))
    with open(found[0], encoding="utf-8-sig", newline="") as fh:
        return list(csv.DictReader(fh)), re.search(r"\.(\d+\.\d+\.\d+\.\d+)\.csv$", found[0]).group(1)


def branches(root):
    """{ branch's skill line: (profession, place among its branches with the newest as 1, English name) }"""
    of = collections.defaultdict(list)
    for m in re.finditer(r"^\t\[(\d+)\] = (\d+),\s*-- (.+?) \[(\d+)\.", read(root, BRANCHES), re.M):
        line, prof, name, patch = int(m.group(1)), int(m.group(2)), m.group(3), int(m.group(4))
        if prof in PROFESSIONS and line != prof and patch >= 8:
            of[prof].append((patch, line, name))
    out = {}
    for prof, found in of.items():
        # Patch 8.0 split the old professions and gave the older expansions the higher numbers.
        found.sort(key=lambda b: (-b[0], b[1] if b[0] == 8 else -b[1]))
        for i, (_, line, name) in enumerate(found, 1):
            out[line] = (prof, i, name)
    return out


def reagents(root):
    """{ recipe: (made item, { reagent item: count }) }"""
    out, item = {}, None
    for m in re.finditer(r"^\t\[(\d+)\] = \{|^\t\t\[(\d+)\] = \{\s*(\d+),\s*(\d+)",
                         read(root, DB + "00 - DB/ReagentsDB.Retail.lua"), re.M):
        if m.group(1):
            item = int(m.group(1))
        else:
            recipe = out.setdefault(int(m.group(2)), (int(m.group(3)), {}))
            recipe[1][item] = int(m.group(4))
    return out


def version(s):
    return tuple(int(x) for x in re.findall(r"\d+", s))


def is_gone(note):
    """Does the comment behind a recipe say that it left the game for good?"""
    if re.search(r"trainer", note, re.I):  # "Available at Trainer after 2.1.0, Item REMOVED: 4.0.3"
        return bool(re.search(r"TRAINER: [\d.]+, REMOVED", note))
    last = None
    for what, when in re.findall(r"(REMOVED|READDED|ADDED):? ([\d.]+)", note):
        if last is None or version(when) >= last[0]:
            last = (version(when), what)
    return last is not None and last[1] == "REMOVED"


def sources(root):
    """{ recipe: { "trainer": bool, "gone": bool, "nyi": bool, "items": { item, ... } } }"""
    out = {}
    for path in sorted(glob.glob(os.path.join(glob.escape(os.path.join(root, DB + "00 - Profession DB")), "*.lua"))):
        heading, conditions = "", []
        for line in read(path).split("\n"):
            m = re.match(r"\s*-- #(if|else|endif)\b(.*)", line, re.I)
            if m:
                word, what = m.group(1).lower(), m.group(2).upper()
                if word == "if":  # for the newest Retail: after everything, before nothing
                    conditions.append("BEFORE" not in what and ("ANYCLASSIC" not in what or "NOT ANYCLASSIC" in what))
                elif word == "else":
                    conditions[-1] = not conditions[-1]
                else:
                    conditions.pop()
                continue
            if not all(conditions):
                continue
            m = re.match(r"\s*--- (.+?) ---", line)
            if m:
                heading = m.group(1).upper()
                continue
            m = re.match(r"\s*i\((\d+)\s*,\s*(\d+).*?\);?\s*(?:--(.*))?$", line)
            if not m:
                continue
            item, spell, note = int(m.group(1)), int(m.group(2)), m.group(3) or ""
            s = out.setdefault(spell, {"trainer": False, "gone": True, "nyi": True, "items": set()})
            s["nyi"] = s["nyi"] and ("NYI" in heading or "[DNT]" in note)
            s["gone"] = s["gone"] and is_gone(note)
            s["trainer"] = s["trainer"] or heading == "TRAINER" or bool(re.search(r"TRAINER: |Trainer after", note))
            if item:
                s["items"].add(item)
    return out


def qualities(root, used):
    """{ reagent item: the lowest quality of the same reagent } for the reagents that have qualities"""
    table, _ = rows(root, "Item")
    tier = {int(r["ID"]): int(r["CraftingQualityID"]) for r in table if r["CraftingQualityID"] != "0"}
    names = {x["itemID"]: x.get("name") for x in json.loads(read(root, DB + "00 - Item DB/itemDB.json"))["items"]}
    lead, alone = {}, 0
    for tiers in TIERS:
        items = sorted(i for i in used if tier.get(i) in tiers)
        left = {t: [i for i in items if tier[i] == t] for t in tiers}
        for first in left[tiers[0]]:
            group = [first]
            for t in tiers[1:]:
                same = [i for i in left[t] if names.get(first) and names.get(i) == names[first]]
                if not same and first + len(group) in left[t] and not (names.get(first) and names.get(first + len(group))):
                    same = [first + len(group)]  # a name is missing: the next number
                if same:
                    group.append(min(same, key=lambda i: abs(i - first)))
                    left[t].remove(group[-1])
            if len(group) == 1:
                alone += 1
            for i in group:
                lead[i] = first
        alone += sum(len(left[t]) for t in tiers[1:])
    return lead, alone


def lua(v):
    if isinstance(v, (list, tuple)):
        return "{%s}" % ",".join(lua(x) for x in v)
    if isinstance(v, str):
        return '"%s"' % v.replace("\\", "\\\\").replace('"', '\\"')
    return str(v)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    root = sys.argv[1]
    dst = sys.argv[2] if len(sys.argv) > 2 else os.path.join(
        os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "ReagentForever", "Data", "Retail.lua")

    lines_of, uses, learned = branches(root), reagents(root), sources(root)
    table, build = rows(root, "SkillLineAbility")
    lead, alone = qualities(root, {i for _, re_ in uses.values() for i in re_})

    recipes, before, dropped = {}, {}, collections.Counter()
    for r in table:
        spell, line, grey = int(r["Spell"]), int(r["SkillupSkillLineID"]), int(r["TrivialSkillLineRankHigh"])
        if line not in lines_of or grey <= 1 or spell in recipes:
            continue
        s = learned.get(spell)
        if spell not in uses or s is None or s["nyi"]:
            dropped["no reagents known" if spell not in uses else "not in the game"] += 1
            continue
        made, needs = uses[spell]
        joined = {}
        for item in sorted(needs):
            joined.setdefault(lead.get(item, item), needs[item])  # the qualities of a reagent fill one slot
        yellow = min(int(r["TrivialSkillLineRankLow"]), grey)
        recipes[spell] = [line, max(1, min(int(r["MinSkillLineRank"]), max(yellow, 1))), yellow, (yellow + grey) // 2, grey, made,
                          [x for pair in joined.items() for x in pair], GONE if s["gone"] else int(s["trainer"]),
                          sorted(s["items"])]
        if r["SupercedesSpell"] != "0":
            before[spell] = int(r["SupercedesSpell"])
    before = {s: p for s, p in before.items() if p in recipes}
    used = {i for r in recipes.values() for i in r[6][::2]}
    groups = collections.defaultdict(list)
    for item, first in sorted(lead.items()):
        if item != first and first in used:
            groups[first].append(item)

    out = [
        "-- Generated by tools/gen_retail.py from AllTheThings (https://github.com/ATTWoWAddon/AllTheThings). Do not edit.",
        "-- MIT licence, see Data/LICENSE-AllTheThings.txt. Game data belongs to Blizzard Entertainment.",
        "local ADDON, ns = ...",
        "if WOW_PROJECT_ID ~= 1 then return end -- Retail only (WOW_PROJECT_MAINLINE)",
        "",
        'ns.DATA = { flavor = "retail", source = "AllTheThings", built = %s }' % lua(build),
        "",
        "-- [a branch's skill line] = { its profession, its place among the branches: 1 = the newest, English name,",
        "--                           how many recipes it has }. Every branch is here: a character may only have ones without any.",
        "ns.Branches = {",
    ]
    count = collections.Counter(r[0] for r in recipes.values())
    out += ["[%d]=%s," % (b, lua(lines_of[b] + (count[b],))) for b in sorted(lines_of, key=lambda b: lines_of[b][:2])]
    out += [
        "}",
        "",
        "-- [spell] = { the branch's skill line, learnAt, yellow, green, grey, madeItem, {reagent, count, ...},",
        "--           trainer (1 = one teaches it, 0 = none, -1 = nobody can learn it any more), {recipe items} }",
        "local R, N = {}, {}",
        "ns.Recipes = R",
    ]
    spells = sorted(recipes)
    for i in range(0, len(spells), CHUNK):
        out.append(";(function()")
        for s in spells[i:i + CHUNK]:
            r = recipes[s]
            out.append("R[%d]={%s,%s}" % (s, ",".join(lua(v) for v in r[:8]), lua(r[8]) if r[8] else "N"))
        out.append("end)()")
    out += ["", "-- [spell] = the spell of the rank before it: ranked recipes, each learned after the other", "ns.RankBefore = {"]
    out += ["[%d]=%d," % x for x in sorted(before.items())]
    out += ["}", "", "-- [reagent, lowest quality] = { the same reagent in its higher qualities }", "ns.Qualities = {"]
    out += ["[%d]=%s," % (i, lua(q)) for i, q in sorted(groups.items())]
    out += ["}", ""]
    with open(dst, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(out))

    trainer = collections.Counter(r[7] for r in recipes.values())
    print("recipes %d (a trainer teaches %d, gone %d; with a recipe item %d), ranks above the first %d, branches %d of %d; "
          "reagents %d, with qualities %d (%d left alone); left out: %s -> %s (%d KB)" % (
              len(recipes), trainer[1], trainer[GONE], sum(1 for r in recipes.values() if r[8]), len(before), len(count), len(lines_of),
              len(used), len(groups), alone, dict(dropped), dst, os.path.getsize(dst) // 1024))


if __name__ == "__main__":
    main()
