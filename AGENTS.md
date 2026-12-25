# Working in this fork

This is a **public** fork of [Swih/pob-verdict](https://github.com/Swih/pob-verdict): anything committed here can be
read, copied and indexed by anyone, and stays reachable after it is deleted. Treat every commit, commit message,
branch name, pull request, issue and release as published.

## Never put player data in this repository

**Builds are never saved here.** Not in a test, a fixture, a document, an example, a commit message, a pull request or
an issue, and not "for now" on a branch. That covers every form of a build:

- PoB XML, PoB codes, in-game `.build` files, and links to a build (pobb.in, poe.ninja, maxroll, pastebin…);
- item text copied from the game or taken from a build, and tool output computed from a player's build;
- screenshots, which show character and account names.

Also never commit:

- character, account or real names, email addresses, and which characters someone plays;
- machine names, home folder paths, LAN addresses, tailnet names or anything about someone's network;
- secrets of any kind: tokens, cookies (`POESESSID` above all), keys, `.env` files;
- trade listings, prices paid, seller names, or data copied from poe.ninja, PoE2DB or the trade site.

When unsure, leave it out and ask the owner. Describe a problem in general terms ("a level 70 melee build loses life on
some passives"), never with the build that showed it.

## Where that data goes instead

| What | Where |
| --- | --- |
| Builds the server reads and saves | `POB_MCP_BUILDS_DIR`, by default on Linux `~/.local/share/pob-verdict/builds` |
| Notes, reports and results about a build | outside this checkout, next to the builds |
| Names that must never appear here | `~/.config/pob-verdict/private-terms.txt`, one per line (read by the check, never committed) |

## Test data

Make it up. Create a build through the tools (`pob_new_build`, `pob_apply`) with invented items, as
`tests/mcp.test.mjs` and `evals/fixtures/make-fixture.mjs` do. Never start from a real character and "anonymise" it.
If a bug only shows on a real build, find the mechanic behind it and reproduce that on an invented build.

## The check

`scripts/check-private.mjs` looks for the above. Git hooks run it on staged files, commit messages and every commit
about to be pushed; CI runs it on the whole tree. Turn the hooks on once per clone:

```sh
git config core.hooksPath .githooks
git config user.email "<id>+<login>@users.noreply.github.com"
```

- It is a safety net, not permission: it cannot recognise everything, so the rules above apply even when it passes.
- Never bypass it (`--no-verify`) or weaken a pattern to get a commit through.
- `scripts/private-allow.json` lists reviewed exceptions by hash. Only the owner adds one. Agents ask first.
- If something private was committed but not pushed, rewrite the commit. If it was pushed, tell the owner at once.

## Upstream

Never open an issue or pull request on Swih/pob-verdict, or comment there, unless the owner asks for that exact one.
Upstream's issue form asks for the build: do not give one. `gh` can default to the upstream repository in a fork: pass
`--repo` explicitly.

## Code

`CONTRIBUTING.md` applies: numbers come from PoB, a simulation leaves the build as it was, no request to
pathofexile.com or poe.ninja, no GPL code. Keep changes to upstream files small, so upstream merges stay easy.
`docs/LINUX.md` covers setup and tests on Linux.
