#!/bin/sh
# Sets PoB Verdict up on Linux, for the current user, without root: a LuaJIT recent enough for Path of Building, PoB's
# source at a pinned commit, and a `pob-verdict` command that starts the MCP server from its own copy of this checkout.
# Safe to run again. Needs git, make, a C compiler, and Node.js 20 or later (x64).
#   scripts/setup-linux.sh             set up, or update to this checkout's current commit
#   POB_REF=<commit> scripts/setup-linux.sh   another Path of Building commit
set -eu
LUAJIT_REF=${LUAJIT_REF:-b82d612fe6d4d9901e63cb9fb9d7ddd201b03180}
POB_REF=${POB_REF:-60e8e7c4b761f12421c6b883e17cf6fa7a94ab65} # PoB 0.28.1
DATA=${POB_MCP_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/pob-verdict}
BIN=${BIN:-$HOME/.local/bin}
HERE=$(cd "$(dirname "$0")/.." && pwd)

for c in git make cc node npm; do command -v "$c" >/dev/null || { echo "Missing: $c" >&2; exit 1; }; done
[ "$(node -p 'process.arch')" = x64 ] || { echo "Node.js x64 is needed" >&2; exit 1; }
NODE=$(node -p process.execPath) # the program itself: a version manager's shim can change with the folder
umask 077 # builds are kept here: for this user only
mkdir -p "$DATA/builds" "$DATA/pob" "$BIN"

# One commit of a repository, fetched into a folder
fetch() { # url ref dir [sparse paths...]
  url=$1 ref=$2 dir=$3; shift 3
  [ -d "$dir/.git" ] || { git init -q "$dir"; git -C "$dir" remote add origin "$url"; }
  [ $# -eq 0 ] || git -C "$dir" sparse-checkout set "$@"
  if [ "$(git -C "$dir" rev-parse -q --verify HEAD 2>/dev/null || :)" != "$ref" ]; then
    git -C "$dir" fetch -q --depth 1 --filter=blob:none origin "$ref"
    git -C "$dir" -c advice.detachedHead=false checkout -q FETCH_HEAD
  fi
}

LJ="$DATA/luajit/$LUAJIT_REF"
if [ ! -e "$LJ/lib/libluajit-5.1.so.2" ]; then
  echo "Building LuaJIT"
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
  git init -q "$tmp"; git -C "$tmp" fetch -q https://github.com/LuaJIT/LuaJIT "$LUAJIT_REF"; git -C "$tmp" checkout -q FETCH_HEAD
  make -C "$tmp" -j4 PREFIX="$LJ" >"$DATA/luajit-build.log" 2>&1 && make -C "$tmp" install PREFIX="$LJ" >>"$DATA/luajit-build.log" 2>&1 ||
    { echo "LuaJIT did not build: see $DATA/luajit-build.log" >&2; exit 1; }
fi

POB="$DATA/pob/$POB_REF"
[ -e "$POB/src/HeadlessWrapper.lua" ] || echo "Fetching Path of Building"
fetch https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2.git "$POB_REF" "$POB" src runtime

# The server runs from a copy of a commit, so that editing the checkout never breaks a running agent
COMMIT=$(git -C "$HERE" rev-parse HEAD)
[ -z "$(git -C "$HERE" status --porcelain)" ] || echo "Note: uncommitted changes are not installed, only $COMMIT"
APP="$DATA/app/$COMMIT"
if [ ! -d "$APP/node_modules" ]; then
  rm -rf "$APP"; mkdir -p "$APP"
  git -C "$HERE" archive "$COMMIT" | tar -xf - -C "$APP"
  (cd "$APP" && npm ci --omit=dev --ignore-scripts --no-audit --no-fund --silent)
fi

cat >"$BIN/pob-verdict.new" <<RUN
#!/bin/sh
# Written by scripts/setup-linux.sh
export POB_MCP_DATA_DIR="\${POB_MCP_DATA_DIR:-$DATA}"
export POB_MCP_BUILDS_DIR="\${POB_MCP_BUILDS_DIR:-$DATA/builds}"
export POB_MCP_POB_DIR="\${POB_MCP_POB_DIR:-$POB}"
export POB_MCP_LUAJIT="\${POB_MCP_LUAJIT:-$LJ/lib/libluajit-5.1.so.2}"
export POB_MCP_OFFLINE="\${POB_MCP_OFFLINE:-1}"
exec nice -n 5 "$NODE" "$APP/src/server.mjs"
RUN
chmod 755 "$BIN/pob-verdict.new"; mv "$BIN/pob-verdict.new" "$BIN/pob-verdict"
echo "Ready: $BIN/pob-verdict (commit $(echo "$COMMIT" | cut -c1-9), builds in $DATA/builds)"
