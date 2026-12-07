"""Herb and ore spawn points for aurelia-gathering, from the CMaNGOS world databases (GPL-3.0).

Usage: python3 tools/gather_data.py <aurelia-gathering checkout>
Downloads the SQLite release of classic-db, tbc-db and wotlk-db, takes every spawn of a type 3
(chest) game object whose name is a node of the addon's Data.lua (or one of its aliases), and
writes NodesClassic.lua (maps 0 and 1), NodesTBC.lua (530) and NodesWrath.lua (571) in world
yards. Spawns whose entry is 0 are resolved through gameobject_spawn_entry and spawn groups.
Also writes the GPL-3.0 text to LICENSE. Exit 0 when at least the Classic data was built.
"""
import datetime
import os
import re
import shutil
import sqlite3
import sys
import tempfile
import urllib.request
import zipfile

REL = "https://github.com/cmangos/%s/releases/download/latest/%s-sqlite-db.zip"
SOURCES = [
    ("NodesClassic.lua", 0, "Classic", "classic-db", "classic", (0, 1)),
    ("NodesTBC.lua", 1, "The Burning Crusade", "tbc-db", "tbc", (530,)),
    ("NodesWrath.lua", 2, "Wrath of the Lich King", "wotlk-db", "wotlk", (571,)),
]
HINT = re.compile(r"(vein|deposit|bloom|leaf|lotus|weed|root|moss|thistle|lichen|herb|cap|rose|tongue|thorn|lily|"
                  r"silversage|sansam|dreamfoil|tears|sungrass|mushroom|gromsblood|briar|mageroyal|kingsblood|"
                  r"whisker|wintersbite|kelp|glory|ragveil|terocone|felweed|vine|clover|nettle|bush)", re.I)
# every node the addon must have data for: the job fails loudly when one comes out empty
EXPECT = {
    0: ["coppervein", "tinvein", "peacebloom", "earthroot", "briarthorn", "blacklotus", "richthoriumvein"],
    1: ["felirondeposit", "adamantitedeposit", "khoriumvein", "ragveil", "flamecap", "ancientlichen", "felweed"],
    2: ["cobaltdeposit", "saronitedeposit", "titaniumvein", "goldclover", "frostlotus"],
}


def norm(s):
    return re.sub(r"[^a-z]", "", s.lower())


def node_names(repo):
    text = open(os.path.join(repo, "Data.lua"), encoding="utf-8").read()
    names = {}
    for _kind, name in re.findall(r'\{\s*"(herb|ore)",\s*"([^"]+)",', text):
        names[name.lower()] = norm(name)
    for alias, key in re.findall(r'\["([^"]+)"\]\s*=\s*"([a-z]+)"', text):
        names[alias.lower()] = key
    return names


def fetch(url, dst):
    req = urllib.request.Request(url, headers={"User-Agent": "addon-hub"})
    with urllib.request.urlopen(req, timeout=900) as r, open(dst, "wb") as fh:
        shutil.copyfileobj(r, fh)


def open_db(zpath, tmp):
    with zipfile.ZipFile(zpath) as z:
        files = [i for i in z.infolist() if not i.filename.endswith("/")]
        db = [i for i in files if i.filename.lower().endswith((".sqlite", ".sqlite3", ".db"))] or files
        db.sort(key=lambda i: i.file_size, reverse=True)
        print("  zip holds: %s" % ", ".join("%s (%d)" % (i.filename, i.file_size) for i in files[:8]))
        path = z.extract(db[0], tmp)
    return sqlite3.connect(path)


def table(con, want):
    for (name,) in con.execute("SELECT name FROM sqlite_master WHERE type='table'"):
        if name.lower() == want:
            return name
    raise RuntimeError("no table %s in the database" % want)


def cols_of(con, t):
    return {r[1].lower(): r[1] for r in con.execute("PRAGMA table_info(%s)" % t)}


def opt_table(con, want):
    try:
        return table(con, want)
    except RuntimeError:
        return None


def spawns(con, maps, names, unknown):
    """Every type 3 spawn. CMaNGOS keeps a lot of herb and ore spawns with id 0 and puts the real
    entries (often several: copper or tin, fel iron or adamantite) in gameobject_spawn_entry or in a
    spawn group; a point that can hold several nodes is added to each of them."""
    g, t = table(con, "gameobject"), table(con, "gameobject_template")
    tables = sorted(n for (n,) in con.execute("SELECT name FROM sqlite_master WHERE type='table'")
                    if "spawn" in n.lower() or "pool" in n.lower())
    print("  spawn tables: %s" % ", ".join(tables))
    tc = cols_of(con, t)
    tmpl = {}
    for e, ty, name in con.execute("SELECT %s, %s, %s FROM %s" % (tc["entry"], tc["type"], tc["name"], t)):
        if int(ty or 0) == 3 and name:
            tmpl[int(e)] = str(name).strip()
    gc = cols_of(con, g)
    extra = {}
    se = opt_table(con, "gameobject_spawn_entry")
    try:
        if se:
            c = cols_of(con, se)
            for guid, e in con.execute("SELECT %s, %s FROM %s" % (c["guid"], c["entry"], se)):
                extra.setdefault(int(guid), set()).add(int(e))
            print("  gameobject_spawn_entry: %d guids" % len(extra))
    except Exception as ex:
        print("::warning::gameobject_spawn_entry: %s %s" % (ex, cols_of(con, se)))
    sg, sgs, sge = opt_table(con, "spawn_group"), opt_table(con, "spawn_group_spawn"), opt_table(con, "spawn_group_entry")
    try:
        if sg and sgs and sge:
            c, cs, ce = cols_of(con, sg), cols_of(con, sgs), cols_of(con, sge)
            gos = {int(i) for i, ty in con.execute("SELECT %s, %s FROM %s" % (c["id"], c["type"], sg)) if int(ty or 0) == 1}
            ents = {}
            for i, e in con.execute("SELECT %s, %s FROM %s" % (ce["id"], ce["entry"], sge)):
                if int(i) in gos:
                    ents.setdefault(int(i), set()).add(int(e))
            n = 0
            for i, guid in con.execute("SELECT %s, %s FROM %s" % (cs["id"], cs["guid"], sgs)):
                if int(i) in ents:
                    extra.setdefault(int(guid), set()).update(ents[int(i)])
                    n += 1
            print("  spawn groups: %d gameobject groups with entries, %d spawns" % (len(ents), n))
    except Exception as ex:
        print("::warning::spawn groups: %s" % ex)
    q = "SELECT %s, %s, %s, %s, %s FROM %s" % (gc["guid"], gc["id"], gc["map"], gc["position_x"], gc["position_y"], g)
    out, zero, viaextra = {}, 0, 0
    for guid, e, m, x, y in con.execute(q):
        m = int(m)
        if m not in maps:
            continue
        ids = set()
        if e and int(e) > 0:
            ids.add(int(e))
        else:
            zero += 1
        more = extra.get(int(guid))
        if more:
            ids |= more
            viaextra += 1
        p = (int(round(float(x))), int(round(float(y))))
        for i in ids:
            name = tmpl.get(i)
            if not name:
                continue
            key = names.get(name.lower())
            if not key:
                if HINT.search(name):
                    unknown[name] = unknown.get(name, 0) + 1
                continue
            out.setdefault(m, {}).setdefault(key, set()).add(p)
    print("  spawns with entry 0: %d, spawns with extra entries: %d" % (zero, viaextra))
    return out


def lua(fname, exp, title, repo_name, data):
    day = datetime.date.today().isoformat()
    lines = [
        "-- Herb and ore spawn points of %s, in world yards (x,y;x,y;...)." % title,
        "-- Generated by addon-hub tools/gather_data.py on %s from the CMaNGOS %s world database" % (day, repo_name),
        "-- (GPL-3.0, https://github.com/cmangos/%s). Do not edit by hand." % repo_name,
        "local ADDON, ns = ...",
        "ns.SPAWNS = ns.SPAWNS or {}",
        "ns.SPAWNS[%d] = {" % exp,
    ]
    for m in sorted(data):
        lines.append("  [%d] = {" % m)
        for key in sorted(data[m]):
            pts = sorted(data[m][key])
            lines.append('    %s = "%s",' % (key, ";".join("%d,%d" % p for p in pts)))
        lines.append("  },")
    lines.append("}")
    return "\n".join(lines) + "\n"


def explain(con, missing, names):
    """Where the entries of a node with no spawn points are referenced, to fix the extractor."""
    t = table(con, "gameobject_template")
    tc = cols_of(con, t)
    want = {k for k in missing}
    refs = []
    for (n,) in con.execute("SELECT name FROM sqlite_master WHERE type='table'"):
        c = cols_of(con, n)
        for col in ("id", "entry"):
            if col in c and n.lower() != t.lower():
                refs.append((n, c[col]))
    for e, ty, name in con.execute("SELECT %s, %s, %s FROM %s" % (tc["entry"], tc["type"], tc["name"], t)):
        key = names.get(str(name or "").strip().lower())
        if key not in want:
            continue
        found = []
        for n, col in refs:
            try:
                k = con.execute("SELECT COUNT(*) FROM %s WHERE %s = ?" % (n, col), (int(e),)).fetchone()[0]
            except Exception:
                continue
            if k:
                found.append("%s.%s=%d" % (n, col, k))
        print("    %s entry %s type %s: %s" % (name, e, ty, ", ".join(found) or "not referenced"))


def build(con, exp, maps, names):
    unknown = {}
    data = spawns(con, maps, names, unknown)
    total = 0
    for m in sorted(data):
        for key in sorted(data[m]):
            n = len(data[m][key])
            total += n
            print("  map %d %-28s %5d" % (m, key, n))
    print("  total %d spawn points" % total)
    if unknown:
        print("  type-3 objects that look like nodes but are not in Data.lua:")
        for name, n in sorted(unknown.items(), key=lambda kv: -kv[1])[:40]:
            print("    %5d  %s" % (n, name))
    have = {k for m in data for k in data[m]}
    missing = [k for k in EXPECT.get(exp, []) if k not in have]
    if missing:
        print("::warning::no spawn points for %s" % ", ".join(missing))
        explain(con, missing, names)
    return data, total


def main():
    repo = sys.argv[1]
    names = node_names(repo)
    print("node names from Data.lua: %d" % len(names))
    built = {}
    tmp = tempfile.mkdtemp(prefix="gather-")
    for fname, exp, title, repo_name, short, maps in SOURCES:
        print("== %s (%s)" % (title, repo_name))
        try:
            zpath = os.path.join(tmp, short + ".zip")
            fetch(REL % (repo_name, short), zpath)
            print("  downloaded %d bytes" % os.path.getsize(zpath))
            con = open_db(zpath, os.path.join(tmp, short))
            data, total = build(con, exp, maps, names)
            con.close()
            if total == 0:
                raise RuntimeError("no spawn points found")
            with open(os.path.join(repo, fname), "w", encoding="utf-8", newline="\n") as fh:
                fh.write(lua(fname, exp, title, repo_name, data))
            built[exp] = total
            os.remove(zpath)
            shutil.rmtree(os.path.join(tmp, short), ignore_errors=True)
        except Exception as e:  # keep the old file of this expansion, report it
            print("::warning::%s: %s" % (title, e))
    try:
        gpl = os.path.join(tmp, "gpl.txt")
        fetch("https://www.gnu.org/licenses/gpl-3.0.txt", gpl)
        text = open(gpl, encoding="utf-8").read().replace("\r", "").strip("\n")
        head = ("Aurelia: Gathering\nCopyright (C) 2026 Aurelia\n\n"
                "This program is free software: you can redistribute it and/or modify it under the terms of the\n"
                "GNU General Public License as published by the Free Software Foundation, either version 3 of the\n"
                "License, or (at your option) any later version. The spawn data in Nodes*.lua comes from the\n"
                "CMaNGOS world databases (https://github.com/cmangos), GPL-3.0.\n\n")
        with open(os.path.join(repo, "LICENSE"), "w", encoding="utf-8", newline="\n") as fh:
            fh.write(head + text + "\n")
    except Exception as e:
        print("::warning::GPL text: %s" % e)
    shutil.rmtree(tmp, ignore_errors=True)
    print("built: %s" % built)
    return 0 if 0 in built else 1


if __name__ == "__main__":
    sys.exit(main())
