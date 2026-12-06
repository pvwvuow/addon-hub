"""addon-hub: release every addon listed in addons.json, using ONE CurseForge key.

For each addon the hub clones the repo (default branch), runs its own ci/test.sh, then its own
ci/release.py with CF_API_KEY / GH_TOKEN / GITHUB_REPOSITORY / GITHUB_SHA pointing at that repo.
release.py already does the safe part: a version that already has a GitHub release is never
uploaded again, so running the hub every hour changes nothing until a TOC gets a new ## Version:.

Env: CF_API_KEY, HUB_TOKEN (fine-grained PAT: all repos, Contents read+write), ONLY (optional
repo name to run just one addon).
Per addon in addons.json: repo (owner/name), lua ("5.1" or "5.4", for ci/test.sh),
enabled (false = skip, for a hold).
A repo with no ci/release.py is skipped with a notice (not an error).
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile


def run(cmd, cwd=None, env=None):
    p = subprocess.run(cmd, cwd=cwd, env=env, text=True)
    return p.returncode


def out(cmd, cwd=None, env=None):
    p = subprocess.run(cmd, cwd=cwd, env=env, text=True, capture_output=True)
    return p.returncode, (p.stdout or "").strip()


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
    with open("addons.json", encoding="utf-8") as fh:
        addons = json.load(fh)["addons"]

    work = tempfile.mkdtemp(prefix="hub-")
    rows, bad = [], 0
    for a in addons:
        repo = a["repo"]
        name = repo.split("/")[-1]
        if only and only not in (repo, name):
            continue
        print("::group::" + repo)
        status = "ok"
        try:
            if a.get("enabled") is False:
                status = "held (enabled=false)"
                continue
            env = os.environ.copy()
            env["GH_TOKEN"] = tok
            env.pop("GITHUB_TOKEN", None)
            d = os.path.join(work, name)
            if run(["gh", "repo", "clone", repo, d], env=env) != 0:
                status = "FAILED: clone (HUB_TOKEN cannot read the repo?)"
                bad += 1
                continue
            if not os.path.isfile(os.path.join(d, "ci", "release.py")):
                print("::notice::%s has no ci/release.py, skipped" % repo)
                status = "skipped (no ci/release.py)"
                continue
            code, sha = out(["git", "rev-parse", "HEAD"], cwd=d)
            if code != 0:
                status = "FAILED: git rev-parse"
                bad += 1
                continue
            env["CF_API_KEY"] = cf
            env["GITHUB_REPOSITORY"] = repo
            env["GITHUB_SHA"] = sha
            ver = str(a.get("lua", "5.4"))
            lua = shutil.which("lua" + ver)
            if lua:
                shim = os.path.join(work, "bin-" + name)
                os.makedirs(shim, exist_ok=True)
                os.symlink(lua, os.path.join(shim, "lua"))
                luac = shutil.which("luac" + ver)
                if luac:
                    os.symlink(luac, os.path.join(shim, "luac"))
                env["PATH"] = shim + os.pathsep + env.get("PATH", "")
            else:
                print("::warning::lua%s is not installed, tests may fail" % ver)
            if os.path.isfile(os.path.join(d, "ci", "test.sh")):
                if run(["sh", "ci/test.sh"], cwd=d, env=env) != 0:
                    status = "FAILED: tests (nothing released)"
                    bad += 1
                    print("::error::%s tests failed, not releasing" % repo)
                    continue
            if run(["python3", "ci/release.py"], cwd=d, env=env) != 0:
                status = "FAILED: release.py"
                bad += 1
                print("::error::%s release failed (see the log above)" % repo)
        finally:
            print("::endgroup::")
            rows.append((repo, status))

    if only and not rows:
        print("::error::ONLY=%s matches nothing in addons.json" % only)
        return 1
    lines = ["| addon | result |", "|---|---|"] + ["| %s | %s |" % r for r in rows]
    print("\n".join(lines))
    summ = os.environ.get("GITHUB_STEP_SUMMARY")
    if summ:
        with open(summ, "a", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n")
    shutil.rmtree(work, ignore_errors=True)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
