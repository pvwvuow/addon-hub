"""addon-hub: test and release every addon in addons.json with ONE CurseForge key.

Per addon: clone the default branch, run its tests, run its release script.
  "generic": true  -> the shared Aurelia CI in shared/ (fake WoW client on the Retail and the
                      Classic API set, static checks, generic release.py). Before the tests the
                      hub makes Kit.lua equal to shared/kit/Kit.lua and puts the Aurelia icon
                      (brand/aurelia.tga.zb64, zlib+base64) at media/aurelia.tga, and commits
                      that to the repo when it changed.
  otherwise        -> the repo's own ci/test.sh + ci/release.py
A version that already has a GitHub release is never uploaded again, so the hourly run changes
nothing until a TOC gets a new ## Version:. A repo without ## X-Curse-Project-ID: is only built:
its zip goes to the repo's test-builds branch, for testing in game.
Every run writes reports/<repo>.md here (committed only when a report changed).
assets.json {"id", "zip_url", "owner"}: binary files (art) that cannot be pushed through the API.
  The zip holds <repo>/<path...>; every top folder is copied into that repo's default branch in
  one commit ("addon-hub" = this repo). Done once per id, recorded in reports/assets.md.
jobs.json [{"id", "script", "repo"}]: a script of this repo run once per id against a fresh clone
  of the repo (python3 <script> <checkout>, with internet); what it changes is committed to the
  repo. Its output is in reports/jobs.md; a failed job is tried again on the next run.
Env: CF_API_KEY, HUB_TOKEN (fine-grained PAT: all repos, Contents read+write), ONLY (optional).
Per addon in addons.json: repo, lua ("5.1"/"5.4"), generic (bool), enabled (false = hold).
"""
import base64
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import zipfile
import zlib

HUB = os.path.dirname(os.path.abspath(__file__))
SHARED = os.path.join(HUB, "shared")
REPORTS = os.path.join(HUB, "reports")
IDENT = ["-c", "user.name=addon-hub", "-c", "user.email=addon-hub@users.noreply.github.com"]


def run(cmd, cwd=None, env=None):
    p = subprocess.run(cmd, cwd=cwd, env=env, text=True,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    out = p.stdout or ""
    sys.stdout.write(out)
    sys.stdout.flush()
    return p.returncode, out


def quiet(cmd, cwd=None, env=None):
    p = subprocess.run(cmd, cwd=cwd, env=env, text=True, capture_output=True)
    return p.returncode, (p.stdout or "").strip()


def lua_shim(ver, work, name):
    lua = shutil.which("lua" + ver)
    if not lua:
        return None
    shim = os.path.join(work, "bin-" + name)
    os.makedirs(shim, exist_ok=True)
    os.symlink(lua, os.path.join(shim, "lua"))
    luac = shutil.which("luac" + ver)
    if luac:
        os.symlink(luac, os.path.join(shim, "luac"))
    return shim


def toc_version(d):
    for f in sorted(os.listdir(d)):
        if f.endswith(".toc"):
            text = open(os.path.join(d, f), encoding="utf-8", errors="replace").read()
            m = re.search(r"^##\s*Version:\s*(\S+)", text, re.M)
            if m:
                return m.group(1)
    return "?"


def read(path):
    try:
        return open(path, encoding="utf-8").read()
    except OSError:
        return ""


def sync_shared(d, repo, tok, log):
    """Kit.lua = shared/kit/Kit.lua, media/aurelia.tga = the brand icon; commit when changed."""
    changed = []
    kit = os.path.join(SHARED, "kit", "Kit.lua")
    dst = os.path.join(d, "Kit.lua")
    if os.path.isfile(kit) and os.path.isfile(dst):
        new = open(kit, "rb").read()
        if open(dst, "rb").read() != new:
            with open(dst, "wb") as fh:
                fh.write(new)
            changed.append("Kit.lua")
    icon = os.path.join(HUB, "brand", "aurelia.tga.zb64")
    if os.path.isfile(icon):
        try:
            data = zlib.decompress(base64.b64decode("".join(read(icon).split())))
        except Exception as e:
            data = None
            log.append("::warning::brand/aurelia.tga.zb64 is broken: %s\n" % e)
        tga = os.path.join(d, "media", "aurelia.tga")
        if data and (not os.path.isfile(tga) or open(tga, "rb").read() != data):
            os.makedirs(os.path.dirname(tga), exist_ok=True)
            with open(tga, "wb") as fh:
                fh.write(data)
            changed.append("media/aurelia.tga")
    if not changed:
        return
    quiet(["git", "add"] + changed, cwd=d)
    quiet(["git"] + IDENT + ["commit", "-q", "-m", "sync %s from addon-hub" % ", ".join(changed)], cwd=d)
    branch = quiet(["git", "rev-parse", "--abbrev-ref", "HEAD"], cwd=d)[1] or "main"
    url = "https://x-access-token:%s@github.com/%s.git" % (tok, repo)
    if quiet(["git", "push", "-q", url, "HEAD:" + branch], cwd=d)[0] == 0:
        log.append("synced from addon-hub: %s\n" % ", ".join(changed))
    else:
        log.append("::warning::could not push the synced %s (the build still has them)\n" % ", ".join(changed))


def push_test_build(repo, zpath, tok, sha):
    tmp = tempfile.mkdtemp(prefix="tb-")
    shutil.copy(zpath, tmp)
    with open(os.path.join(tmp, "README.md"), "w", encoding="utf-8") as fh:
        fh.write("# Test build\n\nBuilt by addon-hub from main at %s. Not released: unzip into\n"
                 "World of Warcraft/_retail_ (or _classic_era_, ...)/Interface/AddOns and test in game.\n" % sha[:7])
    url = "https://x-access-token:%s@github.com/%s.git" % (tok, repo)
    for c in (["git", "init", "-q"], ["git", "checkout", "-q", "-b", "test-builds"],
              ["git", "add", "-A"], ["git"] + IDENT + ["commit", "-q", "-m", "test build " + sha[:7]],
              ["git", "push", "-q", "-f", url, "test-builds"]):
        if subprocess.run(c, cwd=tmp, capture_output=True).returncode != 0:
            print("::warning::could not push the test build to %s (step: %s)" % (repo, c[1] if len(c) > 1 else c[0]))
            return False
    print("test build pushed to %s branch test-builds" % repo)
    return True


def sync_assets(tok):
    """Copy the art zip of assets.json into the repos, once per id. Never fails the run."""
    spec = os.path.join(HUB, "assets.json")
    if not os.path.isfile(spec):
        return
    try:
        a = json.load(open(spec, encoding="utf-8"))
    except ValueError as e:
        print("::warning::assets.json is not valid JSON: %s" % e)
        return
    aid, url, owner = str(a.get("id", "")), str(a.get("zip_url", "")), str(a.get("owner", "pvwvuow"))
    state = os.path.join(REPORTS, "assets.md")
    if not aid or not url.startswith("https://") or ("done: %s\n" % aid) in read(state):
        return
    print("::group::assets " + aid)
    tmp = tempfile.mkdtemp(prefix="assets-")
    zp, root = os.path.join(tmp, "a.zip"), os.path.join(tmp, "x")
    lines, ok = ["## %s" % aid], True
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "addon-hub"})
        with urllib.request.urlopen(req, timeout=300) as r, open(zp, "wb") as fh:
            shutil.copyfileobj(r, fh)
        with zipfile.ZipFile(zp) as z:
            for n in z.namelist():
                if n.startswith("/") or ".." in n.split("/"):
                    raise ValueError("unsafe path in zip: " + n)
            z.extractall(root)
    except Exception as e:  # expired link, bad zip: report and try again next run
        print("::warning::assets %s: could not get the zip (%s). Put a fresh zip_url in assets.json." % (aid, e))
        lines.append("download failed: %s" % e)
        ok = False
    if ok:
        for name in sorted(os.listdir(root)):
            src = os.path.join(root, name)
            if not os.path.isdir(src) or not re.match(r"^[A-Za-z0-9._-]+$", name):
                continue
            if name == "addon-hub":
                shutil.copytree(src, HUB, dirs_exist_ok=True)
                lines.append("addon-hub: copied (committed with the reports)")
                continue
            dst = os.path.join(tmp, "repo-" + name)
            rurl = "https://x-access-token:%s@github.com/%s/%s.git" % (tok, owner, name)
            if subprocess.run(["git", "clone", "-q", rurl, dst], capture_output=True).returncode != 0:
                lines.append("%s: clone failed" % name)
                ok = False
                continue
            shutil.copytree(src, dst, dirs_exist_ok=True)
            quiet(["git", "add", "-A"], cwd=dst)
            if subprocess.run(["git", "diff", "--cached", "--quiet"], cwd=dst).returncode == 0:
                lines.append("%s: already up to date" % name)
                continue
            quiet(["git"] + IDENT + ["commit", "-q", "-m", "art: %s (addon-hub)" % aid], cwd=dst)
            pushed = False
            for _ in range(3):
                if quiet(["git", "push", "-q", "origin", "HEAD"], cwd=dst)[0] == 0:
                    pushed = True
                    break
                quiet(["git"] + IDENT + ["pull", "-q", "--rebase"], cwd=dst)
            lines.append("%s: %s" % (name, "committed" if pushed else "PUSH FAILED"))
            ok = ok and pushed
    if ok:
        lines.append("done: %s" % aid)
    for l in lines:
        print(l)
    os.makedirs(REPORTS, exist_ok=True)
    with open(state, "a", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n\n")
    shutil.rmtree(tmp, ignore_errors=True)
    print("::endgroup::")


def run_jobs(tok):
    """jobs.json: run each hub script once per id against a fresh clone of its repo."""
    spec = os.path.join(HUB, "jobs.json")
    if not os.path.isfile(spec):
        return
    try:
        jobs = json.load(open(spec, encoding="utf-8"))
    except ValueError as e:
        print("::warning::jobs.json is not valid JSON: %s" % e)
        return
    state = os.path.join(REPORTS, "jobs.md")
    os.makedirs(REPORTS, exist_ok=True)
    for j in jobs if isinstance(jobs, list) else []:
        jid, script, repo = str(j.get("id", "")), str(j.get("script", "")), str(j.get("repo", ""))
        if not jid or ("done: %s\n" % jid) in read(state):
            continue
        path = os.path.join(HUB, script)
        if ".." in script or not os.path.isfile(path) or not re.match(r"^[\w.-]+/[\w.-]+$", repo):
            print("::warning::job %s: bad script or repo" % jid)
            continue
        print("::group::job " + jid)
        tmp = tempfile.mkdtemp(prefix="job-")
        d = os.path.join(tmp, "repo")
        url = "https://x-access-token:%s@github.com/%s.git" % (tok, repo)
        lines = ["## %s (%s on %s)" % (jid, script, repo)]
        ok = subprocess.run(["git", "clone", "-q", url, d], capture_output=True).returncode == 0
        if ok:
            code, out = run(["python3", path, d])
            lines.append("```\n" + "\n".join(out.splitlines()[-150:]) + "\n```")
            ok = code == 0
        else:
            lines.append("clone failed")
        if ok:
            quiet(["git", "add", "-A"], cwd=d)
            if subprocess.run(["git", "diff", "--cached", "--quiet"], cwd=d).returncode != 0:
                quiet(["git"] + IDENT + ["commit", "-q", "-m", "data: %s (addon-hub job)" % jid], cwd=d)
                pushed = False
                for _ in range(3):
                    if quiet(["git", "push", "-q", "origin", "HEAD"], cwd=d)[0] == 0:
                        pushed = True
                        break
                    quiet(["git"] + IDENT + ["pull", "-q", "--rebase"], cwd=d)
                lines.append("pushed" if pushed else "PUSH FAILED")
                ok = pushed
            else:
                lines.append("no changes")
        lines.append(("done: %s" % jid) if ok else "failed (tried again on the next run)")
        with open(state, "a", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n\n")
        shutil.rmtree(tmp, ignore_errors=True)
        print("::endgroup::")


def commit_reports():
    os.makedirs(REPORTS, exist_ok=True)
    for p in ("reports", "brand"):
        if os.path.exists(os.path.join(HUB, p)):
            quiet(["git", "add", p], cwd=HUB)
    if subprocess.run(["git", "diff", "--cached", "--quiet"], cwd=HUB).returncode == 0:
        print("reports unchanged")
        return
    quiet(["git"] + IDENT + ["commit", "-q", "-m", "reports"], cwd=HUB)
    for _ in range(3):
        quiet(["git"] + IDENT + ["pull", "-q", "--rebase", "origin", "main"], cwd=HUB)
        if quiet(["git", "push", "-q", "origin", "HEAD:main"], cwd=HUB)[0] == 0:
            print("reports committed")
            return
    print("::warning::could not push the reports")


def main():
    cf = os.environ.get("CF_API_KEY", "")
    tok = os.environ.get("HUB_TOKEN", "")
    only = os.environ.get("ONLY", "").strip()
    if not cf:
        print("::error::secret CF_API_KEY is missing in the addon-hub repo")
        return 1
    if not tok:
        print("::error::secret HUB_TOKEN is missing in the addon-hub repo")
        return 1
    with open(os.path.join(HUB, "addons.json"), encoding="utf-8") as fh:
        addons = json.load(fh)["addons"]
    os.makedirs(REPORTS, exist_ok=True)
    try:
        sync_assets(tok)
    except Exception as e:
        print("::warning::assets step crashed: %s" % e)
    try:
        run_jobs(tok)
    except Exception as e:
        print("::warning::jobs step crashed: %s" % e)

    work = tempfile.mkdtemp(prefix="hub-")
    rows, bad = [], 0
    for a in addons:
        repo = a["repo"]
        name = repo.split("/")[-1]
        if only and only not in (repo, name):
            continue
        print("::group::" + repo)
        status, sha, ver, log = "ok", "?", "?", []
        rpath = os.path.join(REPORTS, name + ".md")
        old = read(rpath)
        try:
            if a.get("enabled") is False:
                status = "held (enabled=false)"
                continue
            env = os.environ.copy()
            env["GH_TOKEN"] = tok
            env.pop("GITHUB_TOKEN", None)
            d = os.path.join(work, name)
            code, out = run(["gh", "repo", "clone", repo, d, "--", "-q"], env=env)
            if code != 0:
                status = "FAILED: clone (HUB_TOKEN cannot read the repo?)"
                bad += 1
                log.append(out)
                continue
            generic = bool(a.get("generic"))
            if generic:
                try:
                    sync_shared(d, repo, tok, log)
                except Exception as e:
                    log.append("::warning::sync from addon-hub crashed: %s\n" % e)
            sha = quiet(["git", "rev-parse", "HEAD"], cwd=d)[1] or "?"
            ver = toc_version(d)
            rel_script = os.path.join(SHARED, "release.py") if generic else os.path.join(d, "ci", "release.py")
            if not os.path.isfile(rel_script):
                status = "skipped (no ci/release.py)"
                continue
            env["CF_API_KEY"] = cf
            env["GITHUB_REPOSITORY"] = repo
            env["GITHUB_SHA"] = sha
            shim = lua_shim(str(a.get("lua", "5.1" if generic else "5.4")), work, name)
            if shim:
                env["PATH"] = shim + os.pathsep + env.get("PATH", "")
            test = os.path.join(SHARED, "test.sh") if generic else os.path.join(d, "ci", "test.sh")
            if os.path.isfile(test):
                code, out = run(["sh", test], cwd=d, env=env)
                log.append(out)
                if code != 0:
                    status = "FAILED: tests (nothing released)"
                    bad += 1
                    print("::error::%s tests failed, not releasing" % repo)
                    continue
            code, out = run(["python3", rel_script], cwd=d, env=env)
            log.append(out)
            if code != 0:
                status = "FAILED: release"
                bad += 1
                print("::error::%s release failed (see the log above)" % repo)
            elif "Not released" in out:
                status = "ok (test build only: no X-Curse-Project-ID yet)"
                zips = sorted(glob.glob(os.path.join(d, "dist", "*.zip")))
                if zips and ("commit: %s" % sha) not in old:
                    push_test_build(repo, zips[-1], tok, sha)
        finally:
            print("::endgroup::")
            rows.append((repo, status))
            tail = "\n".join("".join(log).splitlines()[-300:])
            with open(rpath, "w", encoding="utf-8") as fh:
                fh.write("# %s\n\nresult: %s\ncommit: %s\nversion: %s\n\n```\n%s\n```\n" % (repo, status, sha, ver, tail))

    if only and not rows:
        print("::error::ONLY=%s matches nothing in addons.json" % only)
        return 1
    lines = ["| addon | result |", "|---|---|"] + ["| %s | %s |" % r for r in rows]
    print("\n".join(lines))
    summ = os.environ.get("GITHUB_STEP_SUMMARY")
    if summ:
        with open(summ, "a", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n")
    with open(os.path.join(REPORTS, "README.md"), "w", encoding="utf-8") as fh:
        fh.write("# Last results\n\n" + "\n".join(lines) + "\n")
    commit_reports()
    shutil.rmtree(work, ignore_errors=True)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
