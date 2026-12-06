"""Aurelia CI static checks for a generic addon repo (run from the repo root)."""
import os
import re
import sys

problems = []


def bad(msg):
    problems.append(msg)


tocs = [f for f in os.listdir(".") if f.endswith(".toc")]
if len(tocs) != 1:
    print("::error::expected exactly one .toc in the repo root, found %s" % tocs)
    sys.exit(1)
toc = tocs[0]
addon = toc[:-4]
meta, files = {}, []
for line in open(toc, encoding="utf-8").read().splitlines():
    m = re.match(r"^##\s*([^:]+):\s*(.*)$", line)
    if m:
        meta[m.group(1).strip()] = m.group(2).strip()
    elif line.strip() and not line.startswith("#"):
        files.append(line.strip().replace("\\", "/"))

for k in ("Interface", "Title", "Version", "Notes", "X-CF-Name"):
    if not meta.get(k):
        bad("%s: ## %s: is missing" % (toc, k))
if not all(x.strip().isdigit() for x in meta.get("Interface", "x").split(",")):
    bad("## Interface: must be a comma list of numbers")
if not re.match(r"^\d+\.\d+\.\d+(-[A-Za-z0-9.]+)?$", meta.get("Version", "")):
    bad("## Version: must look like 1.0.0")
if "Aurelia" not in meta.get("X-CF-Name", ""):
    bad("## X-CF-Name: must contain Aurelia")
for sv in re.split(r"[,\s]+", meta.get("SavedVariables", "") + " " + meta.get("SavedVariablesPerCharacter", "")):
    if sv and not sv.startswith(addon):
        bad("saved variable %s must start with %s" % (sv, addon))
icon = meta.get("IconTexture", "").replace("\\", "/")
prefix = "interface/addons/%s/" % addon.lower()
if icon.lower().startswith(prefix):
    rel = icon[len(prefix):]
    if not any(os.path.isfile(rel + ext) for ext in ("", ".tga", ".blp")):
        bad("## IconTexture: %s is not in the repo (%s.tga or .blp)" % (icon, rel))
elif icon and not icon.lower().startswith("interface/icons/"):
    bad("## IconTexture: %s must be a game icon or a file of this addon" % icon)
for f in files:
    if not os.path.isfile(f):
        bad("the TOC lists %s but it is not in the repo" % f)
    if not f.endswith(".lua"):
        bad("%s: only .lua files are used by Aurelia addons" % f)

listed = set(files)
for root, dirs, names in os.walk("."):
    dirs[:] = [d for d in dirs if d not in (".git", "dist")]
    for n in names:
        p = os.path.relpath(os.path.join(root, n), ".").replace("\\", "/")
        if p.endswith(".lua") and not p.startswith("tests/") and p not in listed:
            bad("%s is not listed in the TOC (it would be left out of the zip)" % p)
        if p.startswith("media/") and os.path.splitext(p)[1].lower() not in (".tga", ".blp", ".ogg", ".mp3", ".ttf"):
            bad("%s: media/ only holds .tga .blp .ogg .mp3 .ttf" % p)
        if os.path.splitext(p)[1] in (".lua", ".toc", ".md", ".txt", ".json", ".py", ".sh") or n == "LICENSE":
            raw = open(p, "rb").read()
            try:
                text = raw.decode("utf-8")
            except UnicodeDecodeError:
                bad("%s is not UTF-8" % p)
                continue
            if "\r" in text:
                bad("%s has CR line endings" % p)
            if not text.endswith("\n") or text.endswith("\n\n"):
                bad("%s must end with exactly one newline" % p)
            if p.endswith(".lua") and not p.startswith("tests/"):
                first = [l for l in text.splitlines() if l.strip() and not l.strip().startswith("--")][:1]
                if not first or not re.match(r"^local\s+\w+\s*,\s*ns\s*=\s*\.\.\.", first[0]):
                    bad("%s must start with 'local ADDON, ns = ...' (no shared globals)" % p)

for f in ("README.md", "CHANGELOG.md", "LICENSE"):
    if not os.path.isfile(f):
        bad("%s is missing" % f)
if os.path.isfile("CHANGELOG.md"):
    if not re.search(r"^## +" + re.escape(meta.get("Version", "?")) + r"\b", open("CHANGELOG.md", encoding="utf-8").read(), re.M):
        bad("CHANGELOG.md has no '## %s' section" % meta.get("Version"))

if problems:
    for p in problems:
        print("::error::" + p)
    sys.exit(1)
print("static checks ok: %s %s, %d files in the TOC" % (addon, meta.get("Version"), len(files)))
