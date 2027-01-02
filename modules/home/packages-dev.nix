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
    ]
    ++ [

      # ── Development — Go ───────────────────────────────────────────────
      delve
      go
      gofumpt
      golangci-lint
      gopls

      # ── Development — Rust (skipped on Darwin; managed by rustup) ──────
    ]
    ++ lib.optionals (!pkgs.stdenv.hostPlatform.isDarwin) [
      cargo
      clippy
      rust-analyzer
      rustc
      rustfmt
    ]
    ++ [
      # ── Development — Python ───────────────────────────────────────────
      pipx
      pyright
      ruff
      uv
    ]
    ++ lib.optionals (!pkgs.stdenv.hostPlatform.isDarwin) [
      # Linux has no system Python; macOS ships one.
      python3
    ]
    ++ [

      # ── Development — C/C++ ────────────────────────────────────────────
      clang-tools # includes clang-format
      cmake

      # ── Development — Nix ───────────────────────────────────────────────
      nil # Nix language server (wired into Zed via settings.json)

      # ── Development — Infra ─────────────────────────────────────────────
      talosctl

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
      sak

      # ── Misc ───────────────────────────────────────────────────────────
      asciinema
      bandwhich
      figlet
      gum
      toilet
      vhs
    ];
}
