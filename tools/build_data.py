"""Builds FarmPlanner's Data/*.lua completely from scratch from ForeverDB.net, LootCodex, LootInsight and
ForeverItemFinder (Items.lua). Does NOT read back old Data/*.lua files.

Usage: python tools/build_data.py [path to ForeverDB\\Data]

Upstream addons are expected to sit next to ForeverDB in the same AddOns folder:
  - ForeverDB/Data/*.lua
  - LootCodex/LootCodexDB_Forever.lua
  - LootInsight/core/DungeonDatabaseData.lua & WorldDatabaseData.lua
  - ForeverItemFinder/Data/Items.lua (optional; used for item names & qualities)
Running it again with the same inputs gives identical files.

ForeverDB knows open-world drops only by creature name (Items.lua "d", LootCommunity.lua). A name is resolved to every
creature of that name that has known spawn spots (a name shared by more than MAX_SAME_NAME is too vague and skipped).
When sources disagree about one item and creature, the first of these wins:
  1 dungeon/raid boss loot ForeverDB players measured (Loot.lua)   2 ForeverDB's best measured source (Items.lua)
  3 other players' counts (LootCommunity.lua)   4 the baked Item Finder / Classic chance   5 Classic quest items
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(ROOT, "Data")
DEFAULT_SRC = r"C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\ForeverDB\Data"
MAX_SAME_NAME = 12
B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
STR = r'"((?:[^"\\]|\\.)*)"'
JUNK = re.compile(r"^(OLD|zz|DEPRECATED|\[?DNT\]?)", re.I)


def q(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def unq(s):
    return re.sub(r"\\(.)", r"\1", s)


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def write(name, parts):
    with open(os.path.join(DATA, name), "w", encoding="utf-8", newline="\n") as f:
        f.write("".join(parts))


def section(text, name):
    """Lines of a `name = {` table in one of our generated files, up to its closing brace line."""
    m = re.search(r"^" + name + r" = \{\n(.*?)^\},?$", text, re.S | re.M)
    return m.group(1) if m else ""


def pairs(text):
    """[id]="string", lines -> {id: string}"""
    return dict((int(a), unq(b)) for a, b in re.findall(r"^\[(\d+)\]=" + STR + ",$", text, re.M))


def ns_table(text, name):
    """Body of `ns.<name> = {...}`, whether it spans one line or many."""
    m = re.search(r"^ns\." + name + r"\s*=\s*\{", text, re.M)
    if not m:
        return ""
    depth, in_str, i = 0, False, m.end() - 1
    while i < len(text):
        c = text[i]
        if in_str:
            if c == "\\":
                i += 1
            elif c == '"':
                in_str = False
        elif c == '"':
            in_str = True
        elif c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return text[m.end():i]
        i += 1
    return text[m.end():]


def enc_spot(x, y):
    """Per-mille x and y as four base-64 characters (World/Vendors.lua decodeSpots)."""
    x, y = max(0, min(4095, int(round(x)))), max(0, min(4095, int(round(y))))
    return B64[x // 64] + B64[x % 64] + B64[y // 64] + B64[y % 64]


def decode_points(s):
    """ForeverDB gathering points: 4 base-36 characters each, x then y in tenths of a percent (= per mille)."""
    return [(int(s[i:i + 2], 36), int(s[i + 2:i + 4], 36)) for i in range(0, len(s) - 3, 4)]


def parse_spots(raw):
    """'map:xyxy..;map:xyxy..' -> {map: [(x, y)]} (World/Vendors.lua decodeSpots)."""
    out = {}
    for part in raw.split(";"):
        mp, _, s = part.partition(":")
        if not mp.isdigit():
            continue
        for i in range(0, len(s) - 3, 4):
            a, b, c, d = (B64.index(ch) for ch in s[i:i + 4])
            out.setdefault(int(mp), []).append((a * 64 + b, c * 64 + d))
    return out


class SpotSet:
    """Spots per map that refuses a point within NEAR per mille of one it already holds."""
    NEAR = 5

    def __init__(self):
        self.pts, self.grid = {}, {}

    def add(self, mp, x, y):
        g, n = self.grid.setdefault(mp, {}), self.NEAR
        cx, cy = x // n, y // n
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for ox, oy in g.get((cx + dx, cy + dy), ()):
                    if abs(ox - x) < n and abs(oy - y) < n:
                        return False
        g.setdefault((cx, cy), []).append((x, y))
        self.pts.setdefault(mp, []).append((x, y))
        return True

    def encode(self, only=None):
        pts = self.pts if only is None else only
        return ";".join("%d:%s" % (mp, "".join(enc_spot(x, y) for x, y in pts[mp])) for mp in sorted(pts) if pts[mp])


def find_cmangos_sql(addons, table_name):
    """Finds a CMaNGOS classic-db SQL dump (either a table-specific file or a full DB dump)."""
    candidates = [
        os.path.join(ROOT, "tools", table_name + ".sql"),
        os.path.join(ROOT, "tools", "classic-db.sql"),
        os.path.join(addons, table_name + ".sql"),
        os.path.join(addons, "classic-db", "Full_DB", table_name + ".sql"),
        os.path.join(addons, "classic-db", "Full_DB", "classic-db.sql"),
        os.path.join(addons, "classic-db", table_name + ".sql"),
    ]
    return next((p for p in candidates if os.path.isfile(p)), None)


def read_cmangos_vendors(addons):
    """Reads CMaNGOS classic-db npc_vendor SQL dump (if present) for (item_id, npc_id) pairs."""
    path = find_cmangos_sql(addons, "npc_vendor")
    if not path:
        print("CMaNGOS npc_vendor SQL not found, skipped.")
        return []
    text = read(path)
    pairs_out = []
    # Matches INSERT INTO `npc_vendor` (...) VALUES (entry, item, ...), ...;
    for block in re.findall(r"INSERT INTO\s+`?npc_vendor`?\s*(?:\([^)]*\))?\s*VALUES\s*(.+?);", text, re.S | re.I):
        for entry_s, item_s in re.findall(r"\(\s*(\d+)\s*,\s*(\d+)\s*,", block):
            pairs_out.append((int(item_s), int(entry_s)))
    print("CMaNGOS npc_vendor: %d (item, npc) pairs read from %s" % (len(pairs_out), path))
    return pairs_out


def read_cmangos_levels(addons):
    """Reads CMaNGOS classic-db creature_template SQL dump (if present) for {npc_id: 'min-max|rank'}.
    Only used to backfill creatures that have no level info from ForeverDB / LootInsight.
    """
    path = find_cmangos_sql(addons, "creature_template")
    if not path:
        print("CMaNGOS creature_template SQL not found, skipped.")
        return {}
    text = read(path)
    out = {}
    # Match INSERT statements that specify column names so column ordering changes don't break parsing.
    for cols_s, block in re.findall(
        r"INSERT INTO\s+`?creature_template`?\s*\(([^)]+)\)\s*VALUES\s*(.+?);",
        text, re.S | re.I
    ):
        cols = [c.strip().strip("`").lower() for c in cols_s.split(",")]
        if not all(k in cols for k in ("entry", "minlevel", "maxlevel")):
            continue
        i_entry = cols.index("entry")
        i_min = cols.index("minlevel")
        i_max = cols.index("maxlevel")
        i_rank = cols.index("rank") if "rank" in cols else None
        max_idx = max(i_entry, i_min, i_max, i_rank or 0)
        for row in re.findall(r"\(([^()]+)\)", block):
            vals = [v.strip() for v in re.split(r",(?=(?:[^']*'[^']*')*[^']*$)", row)]
            if len(vals) <= max_idx:
                continue
            if not (vals[i_entry].isdigit() and vals[i_min].isdigit() and vals[i_max].isdigit()):
                continue
            npc_id = int(vals[i_entry])
            lo, hi = int(vals[i_min]), int(vals[i_max])
            if lo <= 0 or hi < lo:
                continue
            rank = int(vals[i_rank]) if (i_rank is not None and vals[i_rank].isdigit()) else 0
            out[npc_id] = "%d-%d|%d" % (lo, hi, rank)
    print("CMaNGOS creature_template: %d creature levels read from %s" % (len(out), path))
    return out


def read_questie_objects(src, item_names, known):
    """Reads ForeverDB/Data/QuestQuestie.lua (if present) for world-object quest spawns
    like [630588]="Rotflesh Mushroom|165ga91 165ghzb" and maps them to matching item IDs
    by exact lowercase name (so GatherData.lua gets nodes/objects for quest pickups).
    Returns {item_id: [(obj_id, obj_name, {map_id: encoded_spots})]}.
    """
    path = os.path.join(src, "QuestQuestie.lua")
    if not os.path.isfile(path):
        return {}
    text = read(path)
    # Build lowercase item-name -> [item_id, ...] index from known + item_names.
    name_to_items = {}
    for iid, nm in known.items():
        if nm:
            name_to_items.setdefault(nm.lower(), set()).add(iid)
    for iid, qnm in item_names.items():
        nm = qnm[1:] if len(qnm) > 1 and qnm[0].isdigit() else qnm
        if nm:
            name_to_items.setdefault(nm.lower(), set()).add(iid)

    out = {}
    found_objs = 0
    # Matches [objId]="Name|spot1 spot2 ..." anywhere in QuestQuestie.lua
    for obj_s, raw in re.findall(r'^\[(\d+)\]=' + STR + r',?$', text, re.M):
        raw = unq(raw)
        if "|" not in raw:
            continue
        obj_name, spots_s = raw.split("|", 1)
        obj_name = obj_name.strip()
        if not obj_name or not spots_s.strip():
            continue
        # Only accept lines whose space-separated tokens look like base-36 encoded coordinates.
        tokens = spots_s.split()
        if not all(re.match(r"^[0-9a-z]{6,9}$", tok) for tok in tokens):
            continue
        by_map = {}
        for tok in tokens:
            v = int(tok, 36)
            mp, x, y = v // 10 ** 6, (v % 10 ** 6) // 1000, v % 1000
            if 0 < mp < 10000 and 0 <= x <= 1000 and 0 <= y <= 1000:
                by_map[mp] = by_map.get(mp, "") + enc_spot(x, y)
        if not by_map:
            continue
        found_objs += 1
        for iid in name_to_items.get(obj_name.lower(), ()):
            out.setdefault(iid, []).append((int(obj_s), obj_name, by_map))
    print("QuestQuestie.lua: %d object spawn entries parsed, matched %d quest/object items" % (found_objs, len(out)))
    return out


def read_skinning(src):
    """LootCodex's skinning tables: {item: [(npc, chance in percent)]}; empty when LootCodex is not installed."""
    path = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(src))), "LootCodex", "LootCodexDB_Forever.lua")
    if not os.path.isfile(path):
        print("LootCodex not found, skinning chances skipped:", path)
        return {}
    text = read(path)
    start = text.find("\nLootCodexDB_SkinningIndex = {")
    if start < 0:
        return {}
    end = text.find("\n}\n", start)
    out = {}
    for item, body in re.findall(r'^    \[(\d+)\] = \{"[^"]*",\d,\{(.*)\}\},?$', text[start:end], re.M):
        out[int(item)] = [(int(n), float(r)) for n, r in re.findall(r"\{(\d+),([\d.]+)\}", body)]
    return out


def read_item_finder(addons):
    """Reads ForeverItemFinder's Items.lua (if installed) for build version and {item_id: (quality_digit, name)}."""
    candidates = [
        os.path.join(addons, "ForeverItemFinder", "Data", "Items.lua"),
        os.path.join(addons, "ForeverItemFinder", "Items.lua"),
    ]
    path = next((p for p in candidates if os.path.isfile(p)), None)
    if not path:
        print("ForeverItemFinder Items.lua not found, skipped.")
        return "?", {}
    text = read(path)
    m = re.search(r'D\.build\s*=\s*"([^"]+)"', text)
    if_build = m.group(1) if m else "?"
    out = {}
    for line in text.splitlines():
        if ":" not in line or line.startswith("--") or line.startswith("local ") or line.startswith("D."):
            continue
        parts = line.split(":", 10)
        if len(parts) == 11 and parts[0].isdigit() and parts[2].isdigit():
            item_id = int(parts[0])
            qual = parts[2][:1]
            name = parts[10].strip()
            if name and not JUNK.match(name):
                out[item_id] = (qual, name)
    print("ForeverItemFinder build %s: %d items read" % (if_build, len(out)))
    return if_build, out


def build_gather(src, fdb_build, header, spawn, quest_objects=None):
    """Adds ForeverDB's herb, ore and skinning points to the baked GatherData.lua; nothing already there is removed.
    Skinning entries are "npc.map~chance" (chance in 1/10000) when LootCodex knows how often the beast gives the item."""
    gather_path = os.path.join(DATA, "GatherData.lua")
    if os.path.isfile(gather_path):
        text = read(gather_path)
        nodes, skin, names = pairs(section(text, "nodes")), pairs(section(text, "skin")), pairs(section(text, "names"))
        objects, beasts = pairs(section(text, "objects")), pairs(section(text, "beasts"))
    else:
        nodes, skin, names = {}, {}, {}
        objects, beasts = {}, {}
    g_t = read(os.path.join(src, "Gather.lua"))

    kinds = {}
    for k, body in re.findall(r"^\s{4}\[(\d+)\] = \{ (.*) \},?$", g_t.split("  zones = {")[0], re.M):
        kind = {}
        for fld in ("n", "p"):
            m = re.search(r'\b%s = "((?:[^"\\]|\\.)*)"' % fld, body)
            kind[fld] = unq(m.group(1)) if m else ""
        for fld in ("item",):
            m = re.search(r"\b%s = (\d+)" % fld, body)
            kind[fld] = int(m.group(1)) if m else 0
        for fld in ("o", "npc"):
            m = re.search(r"\b%s = \{([\d, ]*)\}" % fld, body)
            kind[fld] = [int(v) for v in m.group(1).split(",") if v.strip()] if m else []
        kinds[int(k)] = kind

    points = {}  # kind -> {map: [(x, y)]}
    zones_t = g_t.split("  zones = {", 1)[1]
    for zone, zbody in re.findall(r"^    \[(\d+)\] = \{ fish = .*?\bk = \{\n(.*?)^    \} \},?$", zones_t, re.S | re.M):
        for k, body in re.findall(r"^\s{6}\[(\d+)\] = \{ (.*) \},?$", zbody, re.M):
            for fld in ("c", "f"):
                m = re.search(r'\b%s = "([0-9a-z]*)"' % fld, body)
                if m:
                    points.setdefault(int(k), {}).setdefault(int(zone), []).extend(decode_points(m.group(1)))

    def spotset(raw_list):
        s = SpotSet()
        for raw in raw_list:
            for mp, pts in parse_spots(raw).items():
                for x, y in pts:
                    s.add(mp, x, y)
        return s

    stats = dict(spots=0, objects=0, items=0, beasts=0)
    for k, kind in sorted(kinds.items()):
        if kind["p"] not in ("herb", "mine") or not kind["item"] or not kind["o"] or k not in points:
            continue
        item, cat = kind["item"], "herb" if kind["p"] == "herb" else "ore"
        refs = [int(r.split("~")[0]) for r in nodes.get(item, "").split(",") if r]
        target = next((r for r in refs if r in objects), None)
        if target is None:  # an item the baked data has no node for
            target = kind["o"][0]
            nodes[item] = ",".join(x for x in (nodes.get(item), "%d~10000" % target) if x)
            objects[target] = "%s|%s|" % (kind["n"], cat)
            names.setdefault(item, kind["n"])
            stats["objects"] += 1
            stats["items"] += 1
        known = spotset(objects[r].split("|", 2)[2] for r in set(refs + [target]) if r in objects)
        name, ocat, _ = objects[target].split("|", 2)
        fresh = {}
        for mp, pts in points[k].items():
            for x, y in pts:
                if known.add(mp, x, y):
                    fresh.setdefault(mp, []).append((x, y))
                    stats["spots"] += 1
        if fresh:
            have = parse_spots(objects[target].split("|", 2)[2])
            merged = SpotSet()
            for mp, pts in have.items():
                for x, y in pts:
                    merged.pts.setdefault(mp, []).append((x, y))
            for mp, pts in fresh.items():
                merged.pts.setdefault(mp, []).extend(pts)
            objects[target] = "%s|%s|%s" % (name, ocat, merged.encode())

    for kind in kinds.values():
        if kind["p"] != "skin":
            continue
        for npc in kind["npc"]:
            if npc not in beasts:
                if npc in spawn and spawn[npc][1]:
                    beasts[npc] = spawn[npc][0] + "|" + ";".join(
                        "%d:%s" % (mp, spawn[npc][1][mp]) for mp in sorted(spawn[npc][1])
                    )
                    stats["beasts"] += 1
                else:
                    continue
            name, spots = beasts[npc].split("|", 1)
            known = spotset([spots])
            fresh = {}
            for k2, pts_by_map in points.items():
                if kinds.get(k2) is kind:
                    for mp, pts in pts_by_map.items():
                        for x, y in pts:
                            if known.add(mp, x, y):
                                fresh.setdefault(mp, []).append((x, y))
            if fresh:
                have = parse_spots(spots)
                merged = SpotSet()
                for mp, pts in list(have.items()) + list(fresh.items()):
                    merged.pts.setdefault(mp, []).extend(pts)
                beasts[npc] = "%s|%s" % (name, merged.encode())
                stats["beasts"] += 1
                stats["spots"] += sum(len(p) for p in fresh.values())

    for item, rows in read_skinning(src).items():
        keys, chance = [], {}
        for m in re.finditer(r"(\d+)\.(\d+)(?:~(\d+))?", skin.get(item, "")):
            keys.append((int(m.group(1)), int(m.group(2))))
            if m.group(3):
                chance[int(m.group(1))] = int(m.group(3))
        for npc, rate in rows:
            if npc in beasts:
                maps = [int(p.split(":")[0]) for p in beasts[npc].split("|", 1)[1].split(";") if ":" in p]
            elif rate > 0 and npc in spawn and spawn[npc][1]:
                maps = sorted(spawn[npc][1])
                beasts[npc] = spawn[npc][0] + "|" + ";".join("%d:%s" % (mp, spawn[npc][1][mp]) for mp in maps)
                stats["beasts"] += 1
            else:
                continue
            for mp in maps:
                if (npc, mp) not in keys:
                    keys.append((npc, mp))
            chance[npc] = max(1, int(round(rate * 100)))
        if keys:
            skin[item] = ",".join("%d.%d%s" % (n, mp, "~%d" % chance[n] if n in chance else "") for n, mp in keys)

    if quest_objects:
        qobj_added = 0
        for item_id, rows in quest_objects.items():
            existing_refs = [int(r.split("~")[0]) for r in nodes.get(item_id, "").split(",") if r]
            for obj_id, obj_name, by_map in rows:
                encoded = ";".join("%d:%s" % (mp, by_map[mp]) for mp in sorted(by_map))
                if obj_id not in objects:
                    objects[obj_id] = "%s|quest|%s" % (obj_name, encoded)
                    stats["objects"] += 1
                if obj_id not in existing_refs:
                    nodes[item_id] = ",".join(x for x in (nodes.get(item_id), "%d~10000" % obj_id) if x)
                    existing_refs.append(obj_id)
                    qobj_added += 1
                names.setdefault(item_id, obj_name)
        if qobj_added:
            print("GatherData: added %d quest world-object node link(s) from QuestQuestie.lua" % qobj_added)

    out = [header, "local _, FP = ...\n", "FP.GatherData = {\nnodes = {\n"]
    for title, tbl in (("nodes", None), ("skin", skin), ("names", names), ("objects", objects), ("beasts", beasts)):
        if tbl is None:
            out += ["[%d]=%s,\n" % (i, q(nodes[i])) for i in sorted(nodes)]
            continue
        out.append("},\n%s = {\n" % title)
        out += ["[%d]=%s,\n" % (i, q(tbl[i])) for i in sorted(tbl)]
    out.append("},\n}\n")
    write("GatherData.lua", out)
    return stats, beasts


def build_market(src, header, wanted):
    """Auction house market prices per region, in copper, for items the addon knows (worth: sold by 2+ auctions)."""
    text = read(os.path.join(src, "Market.lua"))
    out = [header, "local _, FP = ...\n",
           "-- [region][itemId] = market price in copper (Blizzard auction house data from ForeverDB.net)\n",
           "FP.MarketData = {\n"]
    kept = {}
    for region, at, body in re.findall(r'^  (\w+) = \{ at = "([^"]*)", items = "([^"]*)"', text, re.M):
        rows = {}
        for ent in body.split(";"):
            f = ent.split(",")  # item, price, houses, units
            if len(f) == 4 and f[0].isdigit() and f[1].isdigit() and int(f[0]) in wanted and int(f[1]) > 0:
                rows[int(f[0])] = int(f[1])
        kept[region] = len(rows)
        out.append("%s = { at = %s, p = {\n" % (region, q(at)))
        out += ["[%d]=%d,\n" % (i, rows[i]) for i in sorted(rows)]
        out.append("} },\n")
    out.append("}\n")
    write("MarketData.lua", out)
    return kept


def build_recipes(src, header, names_out):
    """Profession recipes by the item they make; reagent and product names are added to names_out when missing."""
    text = read(os.path.join(src, "Recipes.lua"))
    body = ns_table(text, "recipes")
    by_item, count = {}, 0
    pos_prof = [(m.start(), m.group(1)) for m in re.finditer(r"(\w+)=\{\{", body)]
    row_rx = re.compile(r"\{(\d+)," + STR + r",(\d+),(\d+),(\d+),(\d+),(\d+),(\d+)," + STR + ",")
    for m in row_rx.finditer(body):
        spell, name, skill, yellow, _, _, made, n, reagents = m.groups()
        if not int(made) or not reagents:
            continue
        prof = [p for pos, p in pos_prof if pos <= m.start()][-1]
        by_item.setdefault(int(made), []).append("|".join([spell, prof, unq(name), skill, yellow, n, reagents]))
        count += 1
    for i, n in re.findall(r"\[(\d+)\]=" + STR, ns_table(text, "names")):
        names_out.setdefault(int(i), "9" + unq(n))
    out = [header, "local _, FP = ...\n",
           "-- [itemMade] = \"spell|profession|name|skill needed|yellow|count|item:n,item:n\" rows joined by ';'\n",
           "FP.RecipeData = {\n"]
    out += ["[%d]=%s,\n" % (i, q(";".join(by_item[i]))) for i in sorted(by_item)]
    out.append("}\n")
    write("RecipeData.lua", out)
    return count, len(by_item)


def build_npcs(src, header, qc_t, npcs_t, fdb_npcs, v_npcs, spawn):
    """Vendors, trainers and quest givers by id: "name|title|flags|map:spots|quest~level;..." (flags v, t, q)."""
    title = dict((int(n), unq(t)) for n, _, t in re.findall(r"\[(\d+)\]=\{" + STR + "," + STR, ns_table(npcs_t, "npcs")))
    sells = set(int(n) for n in re.findall(r"\[(\d+)\]=\{\d+,\d+\}", ns_table(npcs_t, "npcSells")))
    trainers = set()
    for name in ("classTrainers", "profTrainers"):
        for body in re.findall(r"=\{([\d,]*)\}", ns_table(npcs_t, name)):
            trainers.update(int(v) for v in body.split(",") if v)
    trainers.update(n for n, t in title.items() if "Trainer" in t)
    quests = {}
    for raw in pairs(re.search(r"^ns\.qcQuests = \{\n(.*?)^\}", qc_t, re.S | re.M).group(1)).values():
        f = raw.split("|")
        if len(f) > 9 and f[9].startswith("n") and f[9][1:].isdigit() and f[0] and f[1].isdigit():
            quests.setdefault(int(f[9][1:]), []).append((int(f[1]), re.sub(r"[|;~]", " ", f[0])))
    names = {}
    spots = {}
    for npc, raw in pairs(re.search(r"^ns\.qcNpc = \{\n(.*?)^\}", qc_t, re.S | re.M).group(1)).items():
        name, _, sp = raw.partition("|")
        names[npc] = name
        by_map = {}
        for s in sp.split():
            v = int(s, 36)
            by_map[v // 10 ** 6] = by_map.get(v // 10 ** 6, "") + enc_spot((v % 10 ** 6) // 1000, v % 1000)
        spots[npc] = by_map
    for npc, (name, mp, x, y, _) in fdb_npcs.items():
        names.setdefault(npc, name)
        if not spots.get(npc):
            spots[npc] = {mp: enc_spot(x * 10, y * 10)}
    ids = sorted(n for n in names if spots.get(n) and (n in title or n in sells or n in trainers or n in quests or n in v_npcs))
    out = [header, "local _, FP = ...\n",
           "-- [npcId] = \"name|title|flags (v vendor, t trainer, q quest giver)|map:xyxy;map:xyxy|quest~level;quest~level\"\n",
           "FP.NpcData = {\n"]
    for n in ids:
        flags = ("v" if n in sells or n in v_npcs else "") + ("t" if n in trainers else "") + ("q" if n in quests else "")
        qs = ";".join("%s~%d" % (t, lv) for lv, t in sorted(set(quests.get(n, [])))[:8])
        sp = ";".join("%d:%s" % (mp, spots[n][mp]) for mp in sorted(spots[n]))
        out.append("[%d]=%s,\n" % (n, q("|".join([names[n], title.get(n, ""), flags, sp, qs]))))
    out.append("}\n")
    write("NpcData.lua", out)
    return len(ids)


def git_show(rel_path, refs=("main", "origin/main")):
    """Reads a file's UTF-8 text from git branch `main` (or `origin/main`). Returns (text, ref) or (None, None)."""
    for ref in refs:
        try:
            res = subprocess.run(
                ["git", "show", "%s:%s" % (ref, rel_path)],
                cwd=ROOT,
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
            )
            if res.returncode == 0:
                return res.stdout, ref
        except OSError:
            return None, None
    return None, None


def count_dataset_metrics(filename, text):
    """Returns a list of (label, count) metrics parsed from one generated Data/*.lua file."""
    if not text:
        return []
    if filename == "DropData.lua":
        items_sec = section(text, "items")
        entries = re.findall(r"^\[(\d+)\]=" + STR + r",$", items_sec, re.M)
        pair_count = sum(len(unq(v).split(",")) for _, v in entries if v)
        return [("Drop items", len(entries)), ("Drop pairs", pair_count)]
    if filename == "SpawnData.lua":
        return [("Spawn NPCs", len(re.findall(r"^\[(\d+)\]=", text, re.M)))]
    if filename == "DungeonData.lua":
        mobs = set()
        dungeons = re.findall(r"^\[(\d+)\]=\{.*mobs=" + STR, text, re.M)
        for _, m_str in dungeons:
            mobs.update(m_str.split())
        return [("Dungeons", len(dungeons)), ("Dungeon mobs", len(mobs))]
    if filename == "MobLevels.lua":
        return [("Mob levels", len(re.findall(r"^\[(\d+)\]=", text, re.M)))]
    if filename == "ItemNames.lua":
        return [("Item names", len(re.findall(r"^\[(\d+)\]=", text, re.M)))]
    if filename == "VendorData.lua":
        items_sec = section(text, "items")
        npcs_sec = section(text, "npcs")
        return [
            ("Vendor items", len(re.findall(r"^\[(\d+)\]=", items_sec, re.M))),
            ("Vendors", len(re.findall(r"^\[(\d+)\]=", npcs_sec, re.M))),
        ]
    if filename == "NpcData.lua":
        return [("Role NPCs", len(re.findall(r"^\[(\d+)\]=", text, re.M)))]
    if filename == "RecipeData.lua":
        rows = re.findall(r"^\[(\d+)\]=" + STR + r",$", text, re.M)
        recipe_count = sum(len(unq(v).split(";")) for _, v in rows if v)
        return [("Recipe items", len(rows)), ("Recipes", recipe_count)]
    if filename == "GatherData.lua":
        return [
            ("Gather nodes", len(re.findall(r"^\[(\d+)\]=", section(text, "nodes"), re.M))),
            ("Gather objects", len(re.findall(r"^\[(\d+)\]=", section(text, "objects"), re.M))),
            ("Skin items", len(re.findall(r"^\[(\d+)\]=", section(text, "skin"), re.M))),
            ("Skin beasts", len(re.findall(r"^\[(\d+)\]=", section(text, "beasts"), re.M))),
        ]
    if filename == "MarketData.lua":
        out = []
        for region, body in re.findall(
            r"^(\w+)\s*=\s*\{\s*at\s*=\s*\"[^\"]*\",\s*p\s*=\s*\{\n(.*?)^\}\s*\},?$",
            text, re.S | re.M
        ):
            out.append(("Market (%s)" % region, len(re.findall(r"^\[(\d+)\]=\d+,$", body, re.M))))
        return out
    return []


def compare_with_main():
    """Compares generated Data/*.lua files against `main` and prints changelog-ready numbers."""
    files = [
        "DropData.lua",
        "SpawnData.lua",
        "DungeonData.lua",
        "MobLevels.lua",
        "ItemNames.lua",
        "VendorData.lua",
        "NpcData.lua",
        "RecipeData.lua",
        "GatherData.lua",
        "MarketData.lua",
    ]
    used_ref = None
    rows = []
    for fname in files:
        new_path = os.path.join(DATA, fname)
        if not os.path.isfile(new_path):
            continue
        new_text = read(new_path)
        old_text, ref = git_show("Data/" + fname)
        if ref and not used_ref:
            used_ref = ref
        old_metrics = dict(count_dataset_metrics(fname, old_text))
        for label, new_val in count_dataset_metrics(fname, new_text):
            old_val = old_metrics.get(label, 0)
            diff = new_val - old_val
            rows.append((fname, label, old_val, new_val, diff))

    if not used_ref:
        print("\n[compare] Could not read Data/*.lua from 'main' or 'origin/main' (skipped).")
        return

    print("\n=== Data Comparison vs %s ===" % used_ref)
    for fname, label, old_val, new_val, diff in rows:
        sign = "+" if diff > 0 else ""
        print("  %-18s %-15s %7d -> %7d (%s%d)" % (fname, label, old_val, new_val, sign, diff))

    improved = [(l, o, n, d) for _, l, o, n, d in rows if d > 0]
    print("\n=== Changelog Snippet ===")
    if not improved:
        print("No dataset counts increased compared to %s." % used_ref)
    else:
        for label, old_val, new_val, diff in improved:
            print("- **%s**: %d -> %d (+%d)" % (label, old_val, new_val, diff))


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_SRC
    for need in ("Items.lua", "Loot.lua", "LootCommunity.lua", "QuestClassic.lua", "QuestXP.lua", "Rares.lua",
                 "NPCs.lua", "SearchNames.lua", "Dungeons.lua"):
        if not os.path.isfile(os.path.join(src, need)):
            raise SystemExit("not a ForeverDB Data folder, missing %s: %s" % (need, src))
    items_t = read(os.path.join(src, "Items.lua"))
    fdb_build = re.search(r"build (\d[\d.]*\d)", items_t.split("\n", 1)[0]).group(1)

    # ---- from-scratch base (no old Data/*.lua files read) ----------------------------------------------------------
    addons = os.path.dirname(os.path.dirname(os.path.abspath(src)))
    if_build, if_items = read_item_finder(addons)
    spawn = {}  # npc -> [name, {map: encoded spots}]
    refs = {}
    prio = {}   # (item, npc) -> (rank, chance in hundredths of a percent)

    def put(item, npc, chance, rank):
        cur = prio.get((item, npc))
        if cur is None or rank < cur[0] or (rank == cur[0] and chance > cur[1]):
            prio[(item, npc)] = (rank, chance)

    world = {}
    levels = {}
    item_names = {i: qd + nm for i, (qd, nm) in if_items.items()}
    v_items = {}
    v_names = {}
    v_npcs = {}
    base = (0, 0, 0, len(item_names), 0)
    base_items = set()

    # ---- ForeverDB: creatures (names, spawn spots, levels) ------------------------------------------------------------
    def add_spawn(npc, name, by_map):
        if not by_map:
            return
        cur = spawn.setdefault(npc, [name, {}])
        for mp, s in by_map.items():
            cur[1].setdefault(mp, s)

    qc_t = read(os.path.join(src, "QuestClassic.lua"))
    for npc, raw in pairs(re.search(r"^ns\.qcNpc = \{\n(.*?)^\}", qc_t, re.S | re.M).group(1)).items():
        name, _, spots = raw.partition("|")
        by_map = {}
        for sp in spots.split():
            v = int(sp, 36)  # map * 1e6 + x per-mille * 1e3 + y per-mille
            mp, x, y = v // 10 ** 6, (v % 10 ** 6) // 1000, v % 1000
            by_map[mp] = by_map.get(mp, "") + enc_spot(x, y)
        add_spawn(npc, name, by_map)

    for npc, row in pairs(read(os.path.join(src, "Rares.lua"))).items():
        f = row.split("|")
        if len(f) < 14:
            continue
        by_map = {}
        for grp in f[12].split():  # "map:x,y;x,y map:x,y" in percent
            mp, _, pts = grp.partition(":")
            for tok in pts.split(";"):
                xy = re.match(r"^([\d.]+),([\d.]+)$", tok)
                if mp.isdigit() and xy:
                    by_map[int(mp)] = by_map.get(int(mp), "") + enc_spot(float(xy.group(1)) * 10, float(xy.group(2)) * 10)
        add_spawn(npc, f[0], by_map)
        if npc not in levels and f[1].isdigit() and f[2].isdigit() and f[4].isdigit():
            levels[npc] = "%s-%s|%s" % (f[1], f[2], f[4])

    # Dungeon and raid bosses have no spawn data of their own, so they stand at the instance entrance on the outdoor map,
    # which is where you go to farm them. Their loot (item:boss:s, seen by players, no rate) gets the modest default
    # and ranks last. Instances without a known entrance are skipped.
    dg_t = read(os.path.join(src, "Dungeons.lua"))
    dungeon_bosses = 0
    instances = {}
    for line in ns_table(dg_t, "dungeons").split("\n"):
        d = re.match(r"^\[(\d+)\]=\{(.*)\},?$", line)
        if not d:
            continue
        f = dict((k, v.strip('"')) for k, v in re.findall(r'(\w+)=("(?:[^"\\]|\\.)*"|[^,]*)', d.group(2)))
        by_map = {}
        for tok in f.get("ent", "").split():
            v = int(tok, 36)
            mp = v // 10 ** 6
            by_map[mp] = by_map.get(mp, "") + enc_spot((v % 10 ** 6) // 1000, v % 1000)
        if not by_map:
            continue
        iid = int(d.group(1))
        info = instances[iid] = dict(name=f.get("n", ""), kind=f.get("kind", "dungeon"), by_map=by_map, bosses={},
                                     ent=int(f["ent"].split()[0], 36), lv=(0, 0))
        override = dict(p.split(":", 1) for p in f.get("npc", "").split() if ":" in p)
        lv = [int(n) for n in f.get("lv", "0:0").split(":")[:2]]
        info["lv"] = tuple(lv)
        boss_npc = info["bosses"]
        for tok in f.get("boss", "").split("|"):
            idx, _, rest = tok.partition(":")
            npc, _, name = rest.partition(":")
            if not (idx.isdigit() and npc.isdigit() and name):
                continue
            npc = int(override.get(idx, npc))
            npc = npc if npc >= 800000000 else (900000000 + npc)
            boss_npc[int(idx)] = npc
            info.setdefault("names", {})[npc] = name
            dungeon_bosses += 1
        for tok in f.get("loot", "").split():
            item, _, rest = tok.partition(":")
            idx, _, kind = rest.partition(":")
            if item.isdigit() and idx.isdigit() and kind == "s" and int(idx) in boss_npc:
                put(int(item), boss_npc[int(idx)], 100, 6)
    print("dungeon bosses placed at their entrances:", dungeon_bosses)


    # Dungeon and raid bosses have no spawn data, and trash has none anywhere, so both stand at the instance entrance on
    # the outdoor map (where you go to farm them). Trash comes from LootInsight's dungeon journal (single creatures and
    # named groups with their drops). The addon draws no dungeon maps.
    def norm(s):
        return re.sub(r"[^a-z0-9]", "", re.sub(r"^the ", "", s.lower()))

    journal = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(src))), "LootInsight", "core",
                           "DungeonDatabaseData.lua")
    trash_mobs = 0
    if os.path.isfile(journal):
        jt = read(journal)
        sources = {}
        for sid, nm, kind, items in re.findall(r'^\s*\[(\d+)\]=\{name="([^"]*)",de="[^"]*",kind="(\w+)",items=\{([\d,]*)\}', jt, re.M):
            sources[int(sid)] = (nm, kind, [int(i) for i in items.split(",") if i])
        by_norm = dict((norm(i["name"]), iid) for iid, i in instances.items())
        journal_list = re.findall(r'^\s*\{id=\d+,name="([^"]*)",de="[^"]*",incomplete=\w+,sources=\{([\d,]*)\}\}', jt, re.M)

        # Dungeons only the journal knows (no ForeverDB entry): the entrance map comes from LootInsight's travel list, the
        # spot and level range from our own TravelData.
        travel_map = {}
        zt = os.path.join(os.path.dirname(journal), "ZoneTravelData.lua")
        if os.path.isfile(zt):
            for mp, nm in re.findall(r'\["map"\]=(\d+),\["name"\]="([^"]*)",\["de"\]="[^"]*",\["faction"\]=\d,\["atlas"\]="Dungeon"', read(zt)):
                travel_map[norm(nm)] = int(mp)
        travel_spot = {}
        with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Travel", "TravelData.lua"), encoding="utf-8") as fh:
            for nm, lo, hi, x, y in re.findall(r"^\s*dungeon\|\w\|[^|]*\|([^|(]*?)\s*\(dungeon (\d+)-(\d+)[^)]*\)\|([\d.]+)\|([\d.]+)", fh.read(), re.M):
                travel_spot[norm(nm)] = (int(lo), int(hi), float(x), float(y))
        # Our travel list has the exact entrance spots; ForeverDB's are rougher, so they replace them (single-entrance dungeons).
        moved = 0
        for iid, info in instances.items():
            t = travel_spot.get(norm(info["name"]))
            if t and len(info["by_map"]) == 1:
                mp = next(iter(info["by_map"]))
                info["by_map"] = {mp: enc_spot(t[2] * 10, t[3] * 10)}
                info["ent"] = mp * 10 ** 6 + int(t[2] * 10) * 1000 + int(t[3] * 10)
                moved += 1
        print("dungeon entrances taken from the travel list:", moved, "of", len(instances))
        next_id = 9001
        for jname, srcs in journal_list:
            if by_norm.get(norm(jname)) or ":" in jname or norm(jname) == "stockade":
                continue
            key = norm(jname)
            if key not in travel_map or key not in travel_spot:
                continue
            lo, hi, x, y = travel_spot[key]
            mp = travel_map[key]
            iid = next_id
            next_id += 1
            info = instances[iid] = dict(name=jname, kind="dungeon", by_map={mp: enc_spot(x * 10, y * 10)}, bosses={},
                                         ent=mp * 10 ** 6 + int(x * 10) * 1000 + int(y * 10), lv=(lo, hi), names={})
            by_norm[key] = iid
            for sid in [int(s) for s in srcs.split(",") if s]:
                nm, kind, items = sources.get(sid, (None, None, []))
                if kind == "boss":
                    synth_id = sid if sid >= 800000000 else (900000000 + sid)
                    info["bosses"][len(info["bosses"]) + 1] = synth_id
                    info["names"][synth_id] = nm
                    for item in items:
                        put(item, synth_id, 100, 6)
        alias = {"stockade": "stormwindstockade", "lowerblackrockspire": "blackrockspire",
                 "upperblackrockspire": "blackrockspire"}
        for jname, srcs in journal_list:
            key = norm(jname.split(":")[0]) if ":" in jname else norm(jname)
            iid = by_norm.get(norm(jname)) or by_norm.get(alias.get(key, key))
            if iid is None:
                continue
            info = instances[iid]
            for sid in [int(s) for s in srcs.split(",") if s]:
                nm, kind, items = sources.get(sid, (None, None, []))
                if kind != "trash":
                    continue
                synth_id = sid if sid >= 800000000 else (900000000 + sid)
                info.setdefault("trash", set()).add(synth_id)
                add_spawn(synth_id, nm, info["by_map"])
                if info["lv"][0] > 0:
                    levels.setdefault(synth_id, "%d-%d|0" % info["lv"])
                for item in items:
                    put(item, synth_id, 100, 6)
                trash_mobs += 1
    for iid, info in instances.items():
        for npc, name in info.get("names", {}).items():
            add_spawn(npc, name, info["by_map"])
            if info["lv"][0] > 0 and info["lv"][1] >= info["lv"][0]:
                levels.setdefault(npc, "%d-%d|3" % info["lv"])
    # Earlier builds put these creatures on dungeon floor maps (ids from 100000); the baked base layer still has them.
    for npc in spawn:
        for mp in [m for m in spawn[npc][1] if m >= 100000]:
            del spawn[npc][1][mp]
    print("dungeon trash mobs placed:", trash_mobs, "dungeons:", len(instances))

    xp_t = read(os.path.join(src, "QuestXP.lua"))
    packed = re.search(r"^local packed = \{\n(.*?)^\}", xp_t, re.S | re.M)
    for lv, s in re.findall(r'^\[(\d+)\]="([^"]*)"', packed.group(1) if packed else "", re.M):
        lo, hi, npc = int(lv) // 100, int(lv) % 100, 0
        for d in s.split():  # base-36 differences from the creature before
            npc += int(d, 36)
            if npc in spawn and npc not in levels and lo and hi:
                levels[npc] = "%d-%d|0" % (lo, hi)

    for npc, targets in refs.items():
        for t in targets:
            for mp, s in (spawn.get(t) or [None, {}])[1].items():
                spawn[npc][1].setdefault(mp, s)

    by_name = {}
    for npc, (name, maps) in spawn.items():
        if maps:
            by_name.setdefault(name.lower(), []).append(npc)

    # ---- ForeverDB: drops -----------------------------------------------------------------------------------------------
    stats = dict(boss=0, items=0, community=0, quest=0, vague=0, unknown=0)

    def by_creature_name(item, name, chance, rank, key):
        ids = by_name.get(name.lower())
        if not ids:
            stats["unknown"] += 1
        elif len(ids) > MAX_SAME_NAME:
            stats["vague"] += 1
        else:
            for npc in ids:
                put(item, npc, chance, rank)
            stats[key] += 1

    for npc, loot in re.findall(r'npc = (\d+),[^{}]*?loot = "([^"]*)"', read(os.path.join(src, "Loot.lua"))):
        for ent in loot.split(";"):  # item:pct:src:h:kills:seen
            f = ent.split(":")
            if len(f) >= 2 and f[0].isdigit() and float(f[1]) > 0:
                put(int(f[0]), int(npc), int(round(float(f[1]) * 100)), 1)
                stats["boss"] += 1

    for item, entry in re.findall(r"\[(\d+)\]=" + STR, ns_table(items_t, "items")):
        for part in unq(entry).split("|"):  # d<creature>~<x10>~<classic>~<sources>~<hundredths of a percent>
            f = part[1:].split("~")
            if part.startswith("d") and len(f) >= 5 and not f[0].startswith("a creature in Forever") \
                    and f[4].isdigit() and int(f[4]) > 0:
                by_creature_name(int(item), f[0], min(int(f[4]), 10000), 2, "items")

    for item, entry in re.findall(r"\[(\d+)\]=" + STR, read(os.path.join(src, "LootCommunity.lua"))):
        for part in unq(entry).split(";"):  # creature~hundredths of a percent~corpses
            f = part.split("~")
            if len(f) == 3 and not f[0].startswith("NPC ") and f[1].isdigit() and int(f[1]) > 0:
                by_creature_name(int(item), f[0], min(int(f[1]), 10000), 3, "community")

    for item, s in pairs(ns_table(qc_t, "qcItem")).items():  # "n<creature>:<%> o<object>:<%>"
        for npc, pct in re.findall(r"n(\d+):([\d.]+)", s):
            if float(pct) > 0:
                put(item, int(npc), int(round(float(pct) * 100)), 5)
                stats["quest"] += 1
    for item, body in re.findall(r"^\[(\d+)\]=\{(.*?)\},?$", ns_table(xp_t, "qdrop"), re.M):
        for npc, pct in re.findall(r"\[(\d+)\]=([\d.]+)", body):
            if float(pct) > 0:
                put(int(item), int(npc), min(int(round(float(pct) * 100)), 10000), 5)
                stats["quest"] += 1

    # Rares are known by id, so their loot (item,quality,percent,seen|classic,name~...) needs no name matching.
    loot_names = {}
    for npc, row in pairs(read(os.path.join(src, "Rares.lua"))).items():
        f = row.split("|")
        for ent in (f[15].split("~") if len(f) > 15 else []):
            p = ent.split(",", 4)
            if len(p) < 4 or not p[0].isdigit():
                continue
            if len(p) == 5:
                loot_names.setdefault(int(p[0]), p[4])
            if re.match(r"^[\d.]+$", p[2]) and float(p[2]) > 0:
                put(int(p[0]), npc, min(int(round(float(p[2]) * 100)), 10000), 1 if p[3] == "s" else 2)
                stats["rare"] = stats.get("rare", 0) + 1

    # The gear finder lists creatures players saw drop an item, mostly without a rate: those get a modest default
    # (1%) and rank last, so every measured source wins over them. "c" (clue) sources are unconfirmed and skipped.
    for line in read(os.path.join(src, "GearSources.lua")).split("\n"):
        f = line.split("|")
        if len(f) < 8 or not re.match(r"^[0-9a-z]+$", f[0]):
            continue
        item = int(f[0], 36)
        for s in f[7].split("~"):
            p = s.split("^")
            if p[0] == "m" and len(p) >= 5 and p[1].isdigit() and p[4] in ("s", "k"):
                pct = float(p[3]) if re.match(r"^[\d.]+$", p[3]) else 0
                put(item, int(p[1]), min(int(round(pct * 100)), 10000) if pct > 0 else 100, 6)
                stats["gear"] = stats.get("gear", 0) + 1
                loot_names.setdefault(item, f[1])

    # ---- LootCodex and LootInsight (optional, installed next to ForeverDB) ----------------------------------------------
    addons = os.path.dirname(os.path.dirname(os.path.abspath(src)))
    cq = {}  # item -> quality digit from LootCodex
    codex = os.path.join(addons, "LootCodex", "LootCodexDB_Forever.lua")
    if os.path.isfile(codex):
        full_codex = read(codex)
        names_pos = full_codex.find("\nLootCodexDB_Names")
        if names_pos >= 0:
            by_norm_inst = {norm(i["name"]): iid for iid, i in instances.items()}
            names_end = full_codex.find("\n}\n", names_pos)
            names_chunk = full_codex[names_pos:names_end if names_end >= 0 else len(full_codex)]
            for nid_s, nm_s, zn_s in re.findall(r'\[(\d+)\]\s*=\s*\{' + STR + r',' + STR, names_chunk):
                nid = int(nid_s)
                if nid in spawn and spawn[nid][1]:
                    continue
                iid = by_norm_inst.get(norm(unq(zn_s)))
                if iid is not None and instances[iid].get("by_map"):
                    info = instances[iid]
                    add_spawn(nid, unq(nm_s), info["by_map"])
                    info.setdefault("trash", set()).add(nid)
                    if info["lv"][0] > 0:
                        levels.setdefault(nid, "%d-%d|0" % info["lv"])
                    stats["codex_dungeon_trash"] = stats.get("codex_dungeon_trash", 0) + 1
        text = full_codex[:names_pos] if names_pos >= 0 else full_codex
        npc = None
        for line in text.split("\n"):
            h = re.match(r"^    \[(\d+)\] = \{", line)
            if h:
                npc = int(h.group(1))
                continue
            e = re.match(r'^        \{(\d+),' + STR + r',([\d.]+),(\d)', line)
            if e and npc is not None and npc in spawn and spawn[npc][1] and float(e.group(3)) > 0 \
                    and (float(e.group(3)) >= 0.5 or int(e.group(4)) >= 2):  # skip the long tail of rare grey and white items
                item = int(e.group(1))
                put(item, npc, min(int(round(float(e.group(3)) * 100)), 10000), 3)
                loot_names.setdefault(item, unq(e.group(2)))
                cq.setdefault(item, e.group(4))
                stats["codex"] = stats.get("codex", 0) + 1
    else:
        print("LootCodex not found, skipped:", codex)

    # LootInsight only says which items a creature can drop (no rates): used for creatures LootCodex has no table for,
    # ranked last with a modest default.
    insight = os.path.join(addons, "LootInsight", "core", "WorldDatabaseData.lua")
    codex_npcs = set(n for (_, n), (r, _) in prio.items() if r == 3)
    if os.path.isfile(insight):
        for line in read(insight).split("\n"):
            h = re.match(r"^\s*\[(\d+)\]=\{name=", line)
            if not h:
                continue
            npc_id = int(h.group(1))
            lv_m = re.search(r'[,{]level=(\d+)', line)
            if lv_m and npc_id not in levels:
                lv = int(lv_m.group(1))
                if lv > 0:
                    cls_m = re.search(r'[,{]class="([^"]*)"', line)
                    cls = cls_m.group(1) if cls_m else "normal"
                    rank_bit = 1 if ("elite" in cls or cls in ("worldboss", "rareelite")) else 0
                    levels[npc_id] = "%d-%d|%d" % (lv, lv, rank_bit)
                    stats["insight_levels"] = stats.get("insight_levels", 0) + 1
            d = re.search(r'[,{]drop="([^"]*)"', line)
            if not d or npc_id in codex_npcs or npc_id not in spawn:
                continue
            item = 0
            for tok in d.group(1).split("."):
                item += int(tok, 36)
                put(item, npc_id, 100, 7)
                stats["insight"] = stats.get("insight", 0) + 1
    else:
        print("LootInsight not found, skipped:", insight)

    # ---- item names for everything with a source ----------------------------------------------------------------------
    known, quality = dict(loot_names), dict(cq)
    for i, n in re.findall(r"\[(\d+)\]=" + STR, ns_table(read(os.path.join(src, "SearchNames.lua")), "searchItemNames")):
        known[int(i)] = unq(n)
    for i, n in pairs(ns_table(read(os.path.join(src, "Dungeons.lua")), "dgItems")).items():
        nm, _, qd = n.rpartition("|")
        known.setdefault(i, nm)
        if qd.isdigit():
            quality[i] = qd[:1]
    npcs_t = read(os.path.join(src, "NPCs.lua"))
    for i, n in re.findall(r"\[(\d+)\]=" + STR, ns_table(npcs_t, "soldNames")):
        known.setdefault(int(i), unq(n))

    items_out = {}
    for (item, npc), (rank, chance) in prio.items():
        if item not in item_names:
            nm = known.get(item)
            if nm and not JUNK.match(nm):
                item_names[item] = quality.get(item, "9") + nm
            elif item not in base_items:  # items the baked data already had stay; the client names them
                continue
        items_out.setdefault(item, []).append((npc, chance, rank))

    # ---- vendors ----------------------------------------------------------------------------------------------------
    npc_rx = re.compile(r"\[(\d+)\]=\{" + STR + "," + STR + r",(\d+),([\d.]+),([\d.]+)," + STR + r",\d\}")
    fdb_npcs = dict((int(n), (unq(name), int(mp), float(x), float(y), side.lower()))
                    for n, name, _, mp, x, y, side in npc_rx.findall(ns_table(npcs_t, "npcs")))
    # Index all NPCs that have spawn spots so vendors missing from ForeverDB's npcs table
    # (e.g. Kyra Boucher 1275 selling Rune of Teleportation 17031) can be backfilled from qcNpc/spawn.
    new_vendors = 0
    backfilled_vendors = 0
    for item, nums in re.findall(r"\[(\d+)\]=\{([\d,]*)\}", ns_table(npcs_t, "sold")):
        item = int(item)
        if item not in known and item not in v_names:
            continue
        for npc in [int(v) for v in nums.split(",") if v][0::4]:  # npc, price, stack, limited
            if npc not in v_npcs:
                if npc in fdb_npcs:
                    name, mp, x, y, side = fdb_npcs[npc]
                    v_npcs[npc] = "|".join([name, side, "%d:%s" % (mp, enc_spot(x * 10, y * 10))])
                    new_vendors += 1
                elif npc in spawn and spawn[npc][1]:
                    sp_name, sp_maps = spawn[npc]
                    encoded = ";".join("%d:%s" % (mp, sp_maps[mp]) for mp in sorted(sp_maps))
                    v_npcs[npc] = "|".join([sp_name, "", encoded])
                    backfilled_vendors += 1
                else:
                    continue
            if npc not in v_items.setdefault(item, []):
                v_items[item].append(npc)
            v_names.setdefault(item, known.get(item, ""))
    cmangos_added = 0
    for item, npc in read_cmangos_vendors(addons):
        if item not in known and item not in v_names:
            continue
        if npc not in v_npcs:
            if npc in fdb_npcs:
                name, mp, x, y, side = fdb_npcs[npc]
                v_npcs[npc] = "|".join([name, side, "%d:%s" % (mp, enc_spot(x * 10, y * 10))])
                new_vendors += 1
            elif npc in spawn and spawn[npc][1]:
                sp_name, sp_maps = spawn[npc]
                encoded = ";".join("%d:%s" % (mp, sp_maps[mp]) for mp in sorted(sp_maps))
                v_npcs[npc] = "|".join([sp_name, "", encoded])
                backfilled_vendors += 1
            else:
                continue
        if npc not in v_items.setdefault(item, []):
            v_items[item].append(npc)
            cmangos_added += 1
        v_names.setdefault(item, known.get(item, ""))
    if cmangos_added:
        print("CMaNGOS npc_vendor: added %d missing (item, vendor) links" % cmangos_added)
    v_names = dict((i, n) for i, n in v_names.items() if n)
    v_items = dict((i, sorted(l)) for i, l in v_items.items() if i in v_names)
    for i in v_items:
        item_names.setdefault(i, quality.get(i, "9") + v_names[i])

    # ---- write ------------------------------------------------------------------------------------------------------
    header = ("-- Generated by tools/build_data.py from Forever Item Finder data (build %s, GPL-3.0) merged with ForeverDB.net "
              "data (build %s; Data from ForeverDB.net, https://foreverdb.net; community drop counts: Forever Drop Tables "
              "contributors, https://github.com/valcheffnet/DropTables, CC BY-SA 4.0), LootCodex (per-creature drop rates) and "
              "LootInsight (creature loot lists). Do not edit.\n") % (if_build, fdb_build)
    head = [header, "local _, FP = ...\n"]

    recipes = build_recipes(src, header, item_names)
    quest_objects = read_questie_objects(src, item_names, known)
    gather, beasts = build_gather(src, fdb_build, header, spawn, quest_objects)
    # Ensure every skinnable beast in GatherData has a spawn entry (e.g. 249224 Child of Tortolla in Mount Hyjal 2482).
    if isinstance(beasts, dict):
        for npc_id, raw in beasts.items():
            if "|" not in raw:
                continue
            bname, bspots = raw.split("|", 1)
            by_map = {}
            for part in bspots.split(";"):
                if ":" in part:
                    mp, pts = part.split(":", 1)
                    if mp.isdigit() and pts:
                        by_map[int(mp)] = pts
            if by_map:
                add_spawn(npc_id, bname, by_map)
    market = build_market(src, header, set(item_names))

    out = head + ["FP.DropData = {\nitems = {\n"]
    for item in sorted(items_out):
        rows = sorted(items_out[item], key=lambda r: (-r[1], r[2], r[0]))
        out.append("[%d]=%s,\n" % (item, q(",".join("%d~%d" % (n, c) for n, c, _ in rows))))
    out.append("},\nworld = {\n")
    out += ["[%d]=%d,\n" % (i, world[i]) for i in sorted(world)]
    out.append("},\n}\n")
    write("DropData.lua", out)

    out = head + ["-- [npcId] = \"name|map:xyxy;map:xyxy\" (same base64 per-mille format as VendorData)\n", "FP.SpawnData = {\n"]
    kept = 0
    for npc in sorted(set(n for _, n in prio) | set(beasts)):
        if npc in spawn and spawn[npc][1]:
            name, maps = spawn[npc]
            out.append("[%d]=%s,\n" % (npc, q(name + "|" + ";".join("%d:%s" % (mp, maps[mp]) for mp in sorted(maps)))))
            kept += 1
    out.append("}\n")
    write("SpawnData.lua", out)

    out = head + ["-- [instanceId] = { name, kind, mobs = \"npc ids\" } the bosses and trash that stand at the dungeon's entrance in SpawnData\n",
                  "FP.DungeonData = {\n"]
    for iid in sorted(instances):
        i = instances[iid]
        mobs = sorted(set(i.get("names", {})) | i.get("trash", set()))
        out.append("[%d]={name=%s,kind=%s,mobs=%s},\n" % (iid, q(i["name"]), q(i["kind"]), q(" ".join(map(str, mobs)))))
    out.append("}\n")
    write("DungeonData.lua", out)

    cmangos_lv_added = 0
    for npc_id, lv_str in read_cmangos_levels(addons).items():
        if npc_id not in levels and npc_id in spawn:
            levels[npc_id] = lv_str
            cmangos_lv_added += 1
    if cmangos_lv_added:
        print("CMaNGOS creature_template: backfilled %d missing creature levels" % cmangos_lv_added)

    out = head + ["-- npc = \"min-max|rank\" (rank 1 elite, 2 rare elite, 3 boss, 4 rare)\n", "FP.MobLevels = {\n"]
    out += ["[%d]=%s,\n" % (n, q(levels[n])) for n in sorted(levels)]
    out.append("}\n")
    write("MobLevels.lua", out)

    out = head + ["-- [itemId] = quality digit (9 unknown) followed by the name\n", "FP.ItemNames = {\n"]
    out += ["[%d]=%s,\n" % (i, q(item_names[i])) for i in sorted(item_names)]
    out.append("}\n")
    write("ItemNames.lua", out)

    used = sorted(set(n for l in v_items.values() for n in l))
    out = head + ["FP.VendorData = {\nitems = {\n"]
    out += ["[%d]=%s,\n" % (i, q(",".join(map(str, v_items[i])))) for i in sorted(v_items)]
    out.append("},\nnames = {\n")
    out += ["[%d]=%s,\n" % (i, q(v_names[i])) for i in sorted(v_items)]
    out.append("},\nnpcs = {\n")
    out += ["[%d]=%s,\n" % (n, q(v_npcs[n])) for n in used if n in v_npcs]
    out.append("},\n}\n")
    write("VendorData.lua", out)

    npc_count = build_npcs(src, header, qc_t, npcs_t, fdb_npcs, v_npcs, spawn)

    print("ForeverDB build", fdb_build, "| Item Finder build", if_build)
    print("npcs with a role (vendor, trainer, quest giver): %d" % npc_count)
    print("base: drop pairs %d, spawn npcs %d, levels %d, item names %d, vendors %d" % base)
    print("name/boss/quest drops merged:", stats)
    print("recipes %d for %d items | gather added %s | market prices per region %s" % (recipes + (gather, market)))
    print("now: drop pairs %d (items %d), spawn npcs %d, levels %d, item names %d, vendor items %d, vendors %d (+%d new, +%d backfilled from spawn)"
          % (len(prio), len(items_out), kept, len(levels), len(item_names), len(v_items), len(used), new_vendors, backfilled_vendors))

    # Kills and drops players recorded with /farm export (newest saved variables, plus tools/evidence/*.txt).
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import import_evidence
    import_evidence.refresh()
    compare_with_main()


main()
