{
  config,
  pkgs,
  lib,
  ...
}:

{
  home.packages =
    with pkgs;
    [
      # ── Editors (vscode on Darwin via Homebrew cask) ──────────────────
    ]
    ++ lib.optionals (!pkgs.stdenv.hostPlatform.isDarwin) [
      vscode
      zed-editor

      # ── Development — Python ───────────────────────────────────────────
      # Linux has no system Python; macOS ships one. scripts/bump.sh and
      # scripts/outdated.sh (`just bump`, `bump-check`, `outdated`) need it.
      python3
    ]
    ++ [

      # ── Development — Nix ───────────────────────────────────────────────
      nil # Nix language server (wired into Zed via settings.json)

      # ── Development — Other ────────────────────────────────────────────
      hyperfine
      lefthook
      pre-commit
      shellcheck
      tokei
      watchexec

      # ── Media & Documents ──────────────────────────────────────────────
      ffmpeg
      imagemagick
      pandoc
      texliveSmall

      # ── Emulators ──────────────────────────────────────────────────────
    ]
    ++ lib.optionals (!pkgs.stdenv.hostPlatform.isDarwin) [
      # Linux-only for now: mame 0.289 is uncached on aarch64-darwin and
      # fails to build there (newer clang's -Wunused-but-set-global under
      # MAME's -Werror, in src/mame/apollo/apollo.cpp). Re-add to Darwin
      # once nixpkgs ships a fix and cache.nixos.org has a build.
      mame
      igir # ROM collection manager; Linux-only upstream
    ]
    ++ [
      # ── LLM Tools ──────────────────────────────────────────────────────
      agent-memory # per-repo Basic Memory store shared by muse + claude
      antigravity-cli # Google's terminal coding agent (`agy`)
      muse-acp # ACP adapter bridging `muse` into Zed/JetBrains
      muse-code # Meta's terminal coding agent (`muse`)
      # Two of sak's domains shell out to a vendor CLI, so those CLIs have to
      # be on PATH or the domain fails at runtime: `sak talos` drives talosctl
      # and `sak k8s` drives kubectl. talosctl lives here, next to its only
      # consumer, rather than in a section of its own. kubectl is already in
      # packages-core.nix, where it stands on its own merits — listing it
      # again here would just duplicate the entry.
      sak
      talosctl

      # ── Misc ───────────────────────────────────────────────────────────
      asciinema
      bandwhich
      figlet
      gum
      toilet
      vhs
    ];
}
