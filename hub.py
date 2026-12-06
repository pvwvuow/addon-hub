"""addon-hub: test and release every addon in addons.json with ONE CurseForge key.

Per addon: clone the default branch, run its tests, run its release script.
  "generic": true  -> the shared Aurelia CI in shared/ (fake WoW client on the Retail and the
                      Classic API set, static checks, generic release.py)
  otherwise        -> the repo's own ci/test.sh + ci/release.py
A version that already has a GitHub release is never uploaded again, so the hourly run changes
nothing until a TOC gets a new ## Version:. A repo without ## X-Curse-Project-ID: is only built:
its zip goes to the repo's test-builds branch, for testing in game.
Every run writes reports/<repo>.md here (committed only when a report changed).
Env: CF_API_KEY, HUB_TOKEN (fine-grained PAT: all repos, Contents read+write), ONLY (optional).
Per addon in addons.json: repo, lua ("5.1"/"5.4"), generic (bool), enabled (false = hold).
"""
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

HUB = os.path.dirname(os.path.abspath(__file__))
SHARED = os.path.join(HUB, "shared")
REPORTS = os.path.join(HUB, "reports")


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


def push_test_build(repo, zpath, tok, sha):
    tmp = tempfile.mkdtemp(prefix="tb-")
    shutil.copy(zpath, tmp)
    with open(os.path.join(tmp, "README.md"), "w", encoding="utf-8") as fh:
        fh.write("# Test build\n\nBuilt by addon-hub from main at %s. Not released: unzip into\n"
                 "World of Warcraft/_retail_ (or _classic_era_, ...)/Interface/AddOns and test in game.\n" % sha[:7])
    url = "https://x-access-token:%s@github.com/%s.git" % (tok, repo)
    ident = ["-c", "user.name=addon-hub", "-c", "user.email=addon-hub@users.noreply.github.com"]
    for c in (["git", "init", "-q"], ["git", "checkout", "-q", "-b", "test-builds"],
              ["git", "add", "-A"], ["git"] + ident + ["commit", "-q", "-m", "test build " + sha[:7]],
              ["git", "push", "-q", "-f", url, "test-builds"]):
        if subprocess.run(c, cwd=tmp, capture_output=True).returncode != 0:
            print("::warning::could not push the test build to %s (step: %s)" % (repo, c[1] if len(c) > 1 else c[0]))
            return False
    print("test build pushed to %s branch test-builds" % repo)
    return True


def commit_reports():
    os.makedirs(REPORTS, exist_ok=True)
    quiet(["git", "add", "reports"], cwd=HUB)
    if subprocess.run(["git", "diff", "--cached", "--quiet"], cwd=HUB).returncode == 0:
        print("reports unchanged")
        return
    ident = ["-c", "user.name=addon-hub", "-c", "user.email=addon-hub@users.noreply.github.com"]
    quiet(["git"] + ident + ["commit", "-q", "-m", "reports"], cwd=HUB)
    for _ in range(3):
        quiet(["git"] + ident + ["pull", "-q", "--rebase", "origin", "main"], cwd=HUB)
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
            sha = quiet(["git", "rev-parse", "HEAD"], cwd=d)[1] or "?"
            ver = toc_version(d)
            generic = bool(a.get("generic"))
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
