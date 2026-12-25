# PoB Verdict on Linux

This fork runs the server on Linux, without Wine. Upstream supports Windows only.

```sh
scripts/setup-linux.sh
claude mcp add --scope user pob -- ~/.local/bin/pob-verdict
codex mcp add pob -- ~/.local/bin/pob-verdict
```

The script needs no root. It puts everything under `~/.local/share/pob-verdict`:

| Folder | Holds |
| --- | --- |
| `luajit/` | LuaJIT at a pinned commit. Path of Building uses syntax (`+=`) that LuaJIT reads only since mid-2026, so the one in most distributions is too old |
| `pob/` | Path of Building's source at a pinned commit |
| `app/` | the copy of this repository the server runs from |
| `builds/` | your builds: `pob_load_build saved="…"` reads them, `pob_export save_as="…"` writes them. **They never go in the repository** (see [AGENTS.md](../AGENTS.md)) |

- **Update the server:** run the script again after a pull. Conversations already open keep the old copy.
- **Update Path of Building:** set `POB_REF` to the commit of the release, run the tests, then change the default in the
  script. Keep it on the version you play with, or numbers will not match your own PoB.
- **From another machine:** `ssh <host> .local/bin/pob-verdict` as the MCP command.
- `pob_update`, the clipboard tools and the installer are for Windows.
- An engine takes about 0.8 GB of memory once it has searched.

## What this fork adds

- `pob_plan_upgrades` finds the best combination of items, support swaps and passives, with constraints and a budget.
- `pob_verify` makes a plan for real, saves it, opens it again and computes it in full. `pob_plan_upgrades` does it for
  every plan it returns.

## Tests

```sh
npm ci --ignore-scripts
eval "$(grep '^export' ~/.local/bin/pob-verdict)"
node --test --test-concurrency=3
```
