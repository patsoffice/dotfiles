#!/usr/bin/env bash
# Bump a pinned binary package to its latest upstream release
# (version + per-platform hashes in packages/<pkg>.nix).
#
# Usage:
#   scripts/bump.sh [<pkg>]          bump <pkg>, or every package
#   scripts/bump.sh --check [<pkg>]  report what is behind, change nothing
#   scripts/bump.sh --list           print the package names, one per line
#
# With no package, acts on all of them (continuing past individual
# failures and reporting them at the end).
set -euo pipefail

# The one place the package list is written down: the usage text, the
# no-argument loop, `--list` and `just outdated` all read it from here.
PKGS=(
  antigravity-cli
  muse-code
  muse-acp
  photocraft
  pdfcraft
  artcraft
  solidcraft
  beads-rust
  knossos-net
  vpin-studio-client
)

usage() {
  local names
  names="$(
    IFS='|'
    printf '%s' "${PKGS[*]}"
  )"
  echo "usage: scripts/bump.sh [--check|--list] [${names}]"
}

# Retry flaky release downloads (observed: minutes-long windows where GitHub
# serves 404s for assets that exist before and after). --retry-all-errors
# is what makes 404s retryable at all; the delay spaces attempts across
# short blips. Longer outages still fail cleanly — rerunning is safe
# because already-bumped packages exit early with no changes.
curl() { command curl --retry 4 --retry-delay 5 --retry-all-errors "$@"; }

# GitHub's "latest release" JSON, and the bare version from its tag.
gh_release() { curl -m 20 -fsSL "https://api.github.com/repos/$1/releases/latest"; }
gh_tag_version() {
  gh_release "$1" | python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"].lstrip("v"))'
}

check=0
while [ $# -gt 0 ]; do
  case "$1" in
    --list)
      printf '%s\n' "${PKGS[@]}"
      exit 0
      ;;
    -n | --check)
      check=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    --)
      shift
      break
      ;;
    -*)
      echo "unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
    *) break ;;
  esac
done

if [ $# -eq 0 ]; then
  failed=""
  fwd=()
  if [ "$check" -eq 1 ]; then
    fwd+=(--check)
  fi
  for p in "${PKGS[@]}"; do
    "$0" "${fwd[@]}" "$p" || failed="$failed $p"
  done
  if [ -n "$failed" ]; then
    echo "failed:$failed" >&2
    exit 1
  fi
  exit 0
fi

pkg="$1"
found=0
for p in "${PKGS[@]}"; do
  if [ "$p" = "$pkg" ]; then
    found=1
  fi
done
if [ "$found" -ne 1 ]; then
  echo "unknown package: $pkg" >&2
  usage >&2
  exit 1
fi

nixfile="packages/${pkg}.nix"
# This one file keeps the upstream repo's underscore spelling.
if [ "$pkg" = "beads-rust" ]; then
  nixfile="packages/beads_rust.nix"
fi
[ -f "$nixfile" ] || {
  echo "missing file: $nixfile" >&2
  exit 1
}

current="$(sed -n 's/^[[:space:]]*version = "\(.*\)";/\1/p' "$nixfile" | head -1)"

# Resolve the upstream version. Nothing in this block downloads an asset
# or a checksum file, so --check can stop as soon as it is done, and an
# already-current package costs one API call instead of a full fetch.
case "$pkg" in
  muse-code)
    latest="$(curl -m 20 -fsSL https://api.meta.ai/muse-code/channels/muse-stable | python3 -c 'import json,sys; print(json.load(sys.stdin)["version"])')"
    ;;
  antigravity-cli)
    repo="google-antigravity/antigravity-cli"
    # Keep the whole release JSON: there is no SHA256SUMS asset, so every
    # hash comes from a per-asset digest below.
    rel="$(gh_release "$repo")"
    # Tags here are bare ("1.6.5"), with no `v` to strip.
    latest="$(printf '%s' "$rel" | python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])')"
    ;;
  muse-acp)
    repo="BrokkAi/muse-acp"
    latest="$(gh_tag_version "$repo")"
    ;;
  photocraft | pdfcraft)
    repo="storytold/${pkg}"
    latest="$(gh_tag_version "$repo")"
    ;;
  solidcraft)
    repo="tangency-labs/solidcraft"
    latest="$(gh_tag_version "$repo")"
    ;;
  beads-rust)
    repo="Dicklesworthstone/beads_rust"
    latest="$(gh_tag_version "$repo")"
    ;;
  artcraft)
    repo="storytold/artcraft"
    # Keep the whole release JSON: the DMG's hash comes from its per-asset
    # digest below, and re-fetching it there would race a new release.
    rel="$(gh_release "$repo")"
    # Tags here are "artcraft-v0.41.1", not the bare "v0.41.1" the other
    # storytold projects use.
    latest="$(printf '%s' "$rel" | python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"].removeprefix("artcraft-").lstrip("v"))')"
    ;;
  knossos-net)
    # Versionless asset name; GitHub's API carries each asset's sha256, so
    # the release JSON is reused below.
    rel="$(gh_release "KnossosNET/Knossos.NET")"
    latest="$(printf '%s' "$rel" | python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"].lstrip("v"))')"
    ;;
  vpin-studio-client)
    # Upstream tags are bare ("6.3.0"), matching the url in the .nix file.
    latest="$(gh_tag_version "syd711/vpin-studio")"
    ;;
esac

if [ "$latest" = "$current" ]; then
  echo "$pkg is already at the latest release ($current)"
  exit 0
fi
if [ "$check" -eq 1 ]; then
  echo "$pkg: $current -> $latest (behind)"
  exit 0
fi
echo "$pkg: $current -> $latest"

# Per-package checksums, only fetched once the package is known to be
# behind. The asset lists are in the same order as the `hash = ...` lines
# in the .nix file, with {VER} as the placeholder.
case "$pkg" in
  muse-code)
    base="https://lookaside.facebook.com/lookaside/muse/download/?channel=muse&version=${latest}"
    manifest="$(curl -m 60 -fsSL "${base}&file=manifest.json")"
    mapfile -t assets < <(printf '%s\n' muse-aarch64-macos muse-aarch64-linux muse-x86-macos muse-x86-linux)
    hexes="$(python3 - "$manifest" "${assets[@]}" <<'EOF'
import json, sys
m = json.loads(sys.argv[1])
arts = list(m["artifacts"].values()) if isinstance(m.get("artifacts"), dict) else m["artifacts"]
for want in sys.argv[2:]:
    for a in arts:
        if a["url"].endswith("file=" + want):
            print(a["checksum"])
            break
    else:
        sys.exit("missing artifact for " + want)
EOF
    )"
    ;;
  antigravity-cli)
    # Order must match the `hash = ...` lines in the .nix file: linux
    # aarch64, linux x86_64, then macOS aarch64 and x86_64. The Windows
    # zips in the same release are ignored.
    hexes=""
    for a in agy_cli_linux_arm64.tar.gz agy_cli_linux_x64.tar.gz agy_cli_mac_arm64.tar.gz agy_cli_mac_x64.tar.gz; do
      hexes+="$(printf '%s' "$rel" | python3 -c '
import json, sys
want = sys.argv[1]
for a in json.load(sys.stdin)["assets"]:
    if a["name"] == want:
        print(a["digest"].removeprefix("sha256:"))
        break
else:
    sys.exit("missing " + want)
' "$a")"$'\n'
    done
    ;;
  muse-acp)
    base="https://github.com/${repo}/releases/download/v${latest}"
    # NOTE: unlike the other projects here, muse-acp keeps a "v" prefix in
    # the file names themselves (muse-acp-v0.18.0-...), not just the tag.
    mapfile -t assets < <(printf '%s\n' muse-acp-v{VER}-aarch64-apple-darwin.tar.gz muse-acp-v{VER}-aarch64-unknown-linux-gnu.tar.gz muse-acp-v{VER}-x86_64-apple-darwin.tar.gz muse-acp-v{VER}-x86_64-unknown-linux-gnu.tar.gz)
    hexes=""
    for a in "${assets[@]}"; do
      a="${a//\{VER\}/$latest}"
      hexes+="$(curl -m 30 -fsSL "${base}/${a}.sha256" | awk '{print $1}')"$'\n'
    done
    ;;
  photocraft | pdfcraft)
    sums="$(curl -m 30 -fsSL "https://github.com/${repo}/releases/download/v${latest}/SHA256SUMS.txt")"
    # Order must match the `hash = ...` lines in the .nix file: the two
    # Linux tarballs, the shared macOS DMG twice (one entry per arch),
    # then the macOS CLI zip (darwinCliSrc).
    mapfile -t assets < <(printf '%s\n' "${pkg}-{VER}-linux-aarch64.tar.gz" "${pkg}-{VER}-linux-x86_64.tar.gz" "${pkg}-{VER}-macos-universal.dmg" "${pkg}-{VER}-macos-universal.dmg" "${pkg}-cli-{VER}-macos-universal.zip")
    hexes=""
    for a in "${assets[@]}"; do
      a="${a//\{VER\}/$latest}"
      # `|| true`: a renamed asset must surface as a hash-count mismatch
      # below, not a bare grep failure.
      hexes+="$(printf '%s' "$sums" | grep -F " $a" | head -1 | awk '{print $1}' || true)"$'\n'
    done
    ;;
  artcraft)
    sums="$(curl -m 30 -fsSL "https://github.com/${repo}/releases/download/artcraft-v${latest}/SHA256SUMS.txt")"
    # Order must match the `hash = ...` lines in the .nix file: the two
    # Linux tarballs, then the shared universal DMG twice (one entry per
    # darwin arch). There is no separate CLI asset.
    #
    # Exact field match rather than `grep -F " $a"`: every asset here also
    # ships a detached `.asc`, whose line contains the asset name as a
    # substring, so a substring match would depend on line order.
    hexes=""
    for a in "artcraft-{VER}-linux-aarch64.tar.gz" "artcraft-{VER}-linux-x86_64.tar.gz"; do
      a="${a//\{VER\}/$latest}"
      hexes+="$(printf '%s' "$sums" | awk -v f="$a" '$2 == f { print $1; exit }')"$'\n'
    done
    # SHA256SUMS.txt covers the Linux assets only, so the DMG's hash comes
    # from the GitHub API's per-asset digest (as for knossos-net).
    dmg="$(printf '%s' "$rel" | python3 -c '
import json, sys
want = sys.argv[1]
for a in json.load(sys.stdin)["assets"]:
    if a["name"] == want:
        print(a["digest"].removeprefix("sha256:"))
        break
else:
    sys.exit("missing " + want)
' "ArtCraft_${latest}_universal.dmg")"
    hexes+="$dmg"$'\n'"$dmg"$'\n'
    ;;
  solidcraft)
    sums="$(curl -m 30 -fsSL "https://github.com/${repo}/releases/download/v${latest}/SHA256SUMS.txt")"
    # Order must match the `hash = ...` lines in the .nix file: the two
    # Linux tarballs, the shared macOS DMG twice (one entry per arch),
    # then the two per-arch macOS CLI zips (darwinCliSrcs). Upstream
    # dropped the universal CLI zip in 0.62.0.
    mapfile -t assets < <(printf '%s\n' "solidcraft-{VER}-linux-aarch64.tar.gz" "solidcraft-{VER}-linux-x86_64.tar.gz" "solidcraft-{VER}-macos-universal.dmg" "solidcraft-{VER}-macos-universal.dmg" "solidcraft-cli-{VER}-macos-aarch64.zip" "solidcraft-cli-{VER}-macos-x86_64.zip")
    hexes=""
    for a in "${assets[@]}"; do
      a="${a//\{VER\}/$latest}"
      # `|| true`: a renamed asset must surface as a hash-count mismatch
      # below, not a bare grep failure.
      hexes+="$(printf '%s' "$sums" | grep -F " $a" | head -1 | awk '{print $1}' || true)"$'\n'
    done
    ;;
  beads-rust)
    base="https://github.com/${repo}/releases/download/v${latest}"
    mapfile -t assets < <(printf '%s\n' br-{VER}-darwin_arm64.tar.gz br-{VER}-linux_amd64.tar.gz)
    hexes=""
    for a in "${assets[@]}"; do
      a="${a//\{VER\}/$latest}"
      hexes+="$(curl -m 30 -fsSL "${base}/${a}.sha256" | awk '{print $1}')"$'\n'
    done
    ;;
  knossos-net)
    hexes="$(printf '%s' "$rel" | python3 -c '
import json, sys
for a in json.load(sys.stdin)["assets"]:
    if a["name"] == "Knossos.NET-x86_64.AppImage":
        print(a["digest"].removeprefix("sha256:"))
        break
else:
    sys.exit("missing Knossos.NET-x86_64.AppImage asset")
')"$'\n'
    ;;
  vpin-studio-client)
    # Unlike the others, this one's `hash` is a fetchzip hash: the NAR hash
    # of the *unpacked* tree, not the sha256 of the asset. The asset digest
    # the API carries therefore can't be used, and the zip has to be
    # unpacked to hash it. `--name source` matches fetchzip's default
    # output name, so the prefetched path IS the one the later build wants
    # and `just switch` reuses it instead of downloading again.
    #
    # This is the only package whose checksum step costs a large download,
    # which is why it is worth knowing it is behind first — `--check` and
    # the up-to-date exit above both avoid it entirely.
    echo "$pkg: unpacking ~290MB asset to hash it (fetchzip hashes the tree)" >&2
    hexes="$(nix store prefetch-file --json --unpack --hash-type sha256 --name source \
      "https://github.com/syd711/vpin-studio/releases/download/${latest}/VPin-Studio-Client-linux-x64.zip" \
      | python3 -c 'import json,sys; print(json.load(sys.stdin)["hash"])')"$'\n'
    ;;
esac

# NOTE: the trailing newline matters — `read` silently skips a final
# line without one, and command substitution strips it.
mapfile -t sris < <(printf '%s\n' "$hexes" | while IFS= read -r h; do
  [ -n "$h" ] && nix hash convert --hash-algo sha256 --to sri "$h"
done)
want="$(printf '%s\n' "$hexes" | grep -c .)"
[ "${#sris[@]}" -eq "$want" ] || {
  echo "checksum conversion dropped lines" >&2
  exit 1
}
python3 - "$nixfile" "$latest" "${sris[@]}" <<'EOF'
import re, sys
path, newver, *hashes = sys.argv[1:]
with open(path) as f:
    lines = f.readlines()
n_hash = sum(1 for ln in lines if re.match(r'\s*hash = "sha256-', ln))
assert n_hash == len(hashes), f"hash count mismatch: file has {n_hash}, got {len(hashes)}"
assert any(re.match(r'\s*version = "', ln) for ln in lines), "version line not found"
hi = 0
out = []
for ln in lines:
    if re.match(r'\s*version = "', ln):
        out.append(re.sub(r'version = "[^"]*"', f'version = "{newver}"', ln, count=1))
    elif re.match(r'\s*hash = "sha256-', ln):
        out.append(re.sub(r'hash = "sha256-[^"]*"', f'hash = "{hashes[hi]}"', ln, count=1))
        hi += 1
    else:
        out.append(ln)
with open(path, "w") as f:
    f.writelines(out)
EOF

nix-instantiate --parse "$nixfile" >/dev/null
echo "patched $nixfile; next: git add $nixfile && just check, then just switch"
