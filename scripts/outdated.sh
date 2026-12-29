#!/usr/bin/env bash
# Show what in this repo is behind upstream, without changing anything.
#
# Two kinds of pin live here and they are updated by different commands,
# so both are reported together — remembering which command covers which
# is the thing this script exists to avoid.
#
#   packages/*.nix  pinned version + hashes  ->  just bump <pkg>
#   flake.lock      pinned input revisions   ->  just update-input <name>
#
# Usage:
#   scripts/outdated.sh            both sections
#   scripts/outdated.sh --pkgs     pinned packages only (hits the network)
#   scripts/outdated.sh --inputs   flake inputs only (reads flake.lock)
set -euo pipefail

cd "$(dirname "$0")/.."

want_pkgs=1
want_inputs=1
case "${1-}" in
  --pkgs) want_inputs=0 ;;
  --inputs) want_pkgs=0 ;;
  -h | --help)
    echo "usage: scripts/outdated.sh [--pkgs|--inputs]"
    exit 0
    ;;
  "") ;;
  *)
    echo "unknown option: $1" >&2
    exit 1
    ;;
esac

if [ "$want_pkgs" -eq 1 ]; then
  echo "Pinned packages (packages/*.nix) — update with: just bump <pkg>"
  # One GitHub API call per package, no asset or checksum downloads.
  # `|| true`: a single unreachable upstream should not hide the rest of
  # the report, and bump.sh already prints which package failed.
  scripts/bump.sh --check 2>&1 | sed 's/^/  /' || true
  if [ "$want_inputs" -eq 1 ]; then
    echo
  fi
fi

if [ "$want_inputs" -eq 1 ]; then
  echo "Flake inputs (flake.lock) — update with: just update-input <name>"
  # Read the lockfile rather than querying each upstream: resolving every
  # input's current HEAD would mean a fetch per input, and the lock date
  # already answers the question being asked ("what have I not refreshed
  # in a while?"). `nix flake update` is what moves these.
  python3 -I - <<'EOF' | sed 's/^/  /'
import json, time

with open("flake.lock") as f:
    lock = json.load(f)

nodes = lock["nodes"]
root = nodes[lock["root"]]["inputs"]
now = time.time()

rows = []
for name, ref in root.items():
    # An input's entry is its node key, or a path through other nodes when
    # it is a follows-style indirection.
    key = ref if isinstance(ref, str) else ref[0]
    locked = nodes.get(key, {}).get("locked", {})
    stamp = locked.get("lastModified")
    if stamp is None:
        rows.append((-1, name, "—", "no lastModified (path/indirect input)"))
        continue
    age = int((now - stamp) // 86400)
    when = time.strftime("%Y-%m-%d", time.localtime(stamp))
    rev = locked.get("rev") or locked.get("ref") or ""
    rows.append((age, name, when, rev[:12]))

if not rows:
    print("no inputs found")
else:
    # Stalest first: that is the thing worth acting on.
    rows.sort(key=lambda r: -r[0])
    w = max(len(r[1]) for r in rows)
    for age, name, when, rev in rows:
        age_s = "unknown" if age < 0 else f"{age}d ago"
        print(f"{name:<{w}}  {when}  {age_s:>9}  {rev}")
EOF
fi
