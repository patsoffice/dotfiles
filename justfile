# Dotfiles management via Nix

# Apply system configuration
switch:
    @if [ "$(uname)" = "Darwin" ]; then \
        if command -v brew >/dev/null; then \
        brew update || true; \
        brew upgrade --greedy; \
        fi; \
        sudo darwin-rebuild switch --flake .#$(hostname -s); \
    elif [ -f /etc/NIXOS ]; then \
        sudo nixos-rebuild switch --flake .#$(hostname -s); \
    fi

# Update all flake inputs
update:
    nix flake update

# Update a single flake input (e.g. just update-input sak), leaving the
# rest of the lockfile alone. Pinned binary packages use `just bump`.
# To see how stale each input is first: just outdated
[doc("Update one flake input, leaving the rest of the lock alone")]
update-input input:
    nix flake update {{ input }}

# Check flake validity
check:
    nix flake check

# Show what would change
dry-run:
    @if [ "$(uname)" = "Darwin" ]; then \
        darwin-rebuild build --flake .#$(hostname -s) && nvd diff /run/current-system result; \
    elif [ -f /etc/NIXOS ]; then \
        nixos-rebuild build --flake .#$(hostname -s) && nvd diff /run/current-system result; \
    fi

# Show diff between running system and new config
diff:
    @if [ "$(uname)" = "Darwin" ]; then \
        darwin-rebuild build --flake .#$(hostname -s) && nvd diff /run/current-system result; \
    elif [ -f /etc/NIXOS ]; then \
        nixos-rebuild build --flake .#$(hostname -s) && nvd diff /run/current-system result; \
    fi

# Format all nix files
fmt:
    nix fmt

# Garbage collect old generations, keeping at least the last 15 days and never
# pruning anything since the last boot (so the booted known-good system and any
# newer generations stay as rollback targets); macOS uses the flat 15-day floor
[doc("Garbage collect old generations (keeps >=15d and the booted one)")]
gc:
    @if [ "$(uname)" = "Linux" ]; then \
        days=$(( ( $(date +%s) - $(date -d "$(uptime -s)" +%s) + 86399 ) / 86400 )); \
        [ "$days" -lt 15 ] && days=15; \
        echo "Keeping generations from the last ${days}d"; \
        nix-collect-garbage --delete-older-than ${days}d; \
        sudo nix-collect-garbage --delete-older-than ${days}d; \
    else \
        nix-collect-garbage --delete-older-than 15d; \
        sudo nix-collect-garbage --delete-older-than 15d; \
    fi

# Report what is behind upstream, changing nothing: pinned packages (which
# `just bump` updates) and flake inputs (which `just update-input` updates),
# in one report. Start here if you don't remember which covers what.
[doc("What's behind upstream? (packages + flake inputs, read-only)")]
outdated:
    ./scripts/outdated.sh

# The names come from PKGS in scripts/bump.sh, the only place they are listed.
[doc("List the package names `just bump` accepts")]
bump-list:
    ./scripts/bump.sh --list

# One API call per package and no asset downloads, so it is safe to run
# whenever. Usage: just bump-check [pkg]
[doc("Dry run: what would `just bump` do? (writes nothing)")]
bump-check pkg="":
    ./scripts/bump.sh --check {{ pkg }}

# Bump a pinned binary package to its latest upstream release (version +
# per-platform hashes in packages/<pkg>.nix). With no package, bumps all
# of them. Checksums are fetched only for a package that is actually
# behind, which matters most for vpin-studio-client: hashing its asset
# needs a ~290MB download.
#
# Usage: just bump [pkg]
#   names:    just bump-list
#   preview:  just bump-check [pkg]
#   what's stale: just outdated
[doc("Bump a pinned package (see bump-list, bump-check, outdated)")]
bump pkg="":
    ./scripts/bump.sh {{ pkg }}
