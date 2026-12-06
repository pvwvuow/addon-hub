# addon-hub

The CurseForge key lives here, once. Every addon repo is released from here.

## One-time setup (already done = never again)

1. Copy `workflow-proposal/publish.yml` to `.github/workflows/publish.yml` (GitHub web UI).
2. Settings > Secrets and variables > Actions, two secrets in THIS repo:
   - `CF_API_KEY`: the CurseForge API token.
   - `HUB_TOKEN`: a fine-grained personal access token, resource owner pvwvuow, **All repositories**,
     permissions Contents: read and write, Metadata: read. (All repositories means new repos are
     covered automatically.)
3. Actions > publish > Run workflow once to check the table at the end of the run.

## New addon

Add one line to `addons.json`: `{"repo": "pvwvuow/name", "lua": "5.4"}`. The repo needs
`ci/release.py` (and optionally `ci/test.sh`) like the others, and the TOC needs
`## X-Curse-Project-ID:`. It does NOT need its own release workflow or its own CF_API_KEY.

## How a release happens

The hub runs hourly, on demand, and when `addons.json` changes. For each addon: clone the default
branch, run `ci/test.sh`, run `ci/release.py`. `release.py` skips any version that already has a
GitHub release, so nothing is uploaded twice. A new `## Version:` on main = a release.

## Hold an addon

Set `"enabled": false` on its line. Run just one: Actions > publish > Run workflow > `only`.

## Old per-repo setups

The old `release.yml` + `CF_API_KEY` in each addon repo can be deleted once the hub works.
Until then both paths are safe: whichever runs first creates the GitHub release, the other sees it
and does nothing (a simultaneous run is the only risk, so delete the old ones soon).
