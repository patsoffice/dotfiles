{
  nixpkgs,
  home-manager,
  nix-darwin,
  nix-flatpak,
  claude-code,
  dank-greeter,
  dux-music,
  nixpkgs-stable,
  chevron,
  sak,
  sops-nix,
  vpinball-flake,
  ...
}:

let
  # Overlay: exposes pkgs.stable.* for pinning packages to the stable channel
  stableOverlay = system: final: prev: {
    stable = nixpkgs-stable.legacyPackages.${system};
  };

  # Overlay: exposes pkgs.chevron from the chevron flake input
  # (shiprock/chevron, formerly mmichie/plx).
  # Tests disabled: upstream node segment test fails in the Nix sandbox
  # because it assumes no package.json exists in parent directories.
  chevronOverlay = system: final: prev: {
    chevron = (chevron.packages.${system}.default).overrideAttrs { doCheck = false; };
  };

  # Overlay: exposes pkgs.sak from the sak flake input
  sakOverlay = system: final: prev: {
    sak = sak.packages.${system}.default;
  };

  # Overlay: skip pipx's test suite.
  # A newer `packaging` release changed the canonical form of PEP 508
  # direct-reference specifiers ("black @ url" instead of "black@ url"),
  # which breaks hardcoded string assertions in pipx 1.8.0's tests. The
  # built program is unaffected; only checkPhase fails. Remove once the
  # pipx package's tests are fixed upstream.
  pipxOverlay = final: prev: {
    pipx = prev.pipx.overridePythonAttrs (_: {
      doCheck = false;
    });
  };

  # Overlay: skip atuin's test suite.
  # Atuin 18.23.0's e2e tests drive a daemon, a PTY proxy, and live shells
  # over Unix sockets and fail in the Nix sandbox: `e2e_capture` times out
  # waiting for captured output (`captured: []`), and every `bash_preexec`
  # variant of `e2e_pty` fails with `bash: atuin: command not found` or a
  # session timeout while the other shell variants pass. The built program
  # is unaffected; only checkPhase fails. Remove once the e2e tests pass
  # in the sandbox.
  atuinOverlay = final: prev: {
    atuin = prev.atuin.overrideAttrs { doCheck = false; };
  };

  # Overlay: exposes pkgs.beads_rust from pre-built binary release
  beadsOverlay = final: prev: {
    beads_rust = final.callPackage ../packages/beads_rust.nix { };
  };

  # Overlay: exposes pkgs.muse-code (Meta's `muse` coding agent CLI) from
  # its pre-built binary release
  museCodeOverlay = final: prev: {
    muse-code = final.callPackage ../packages/muse-code.nix { };
  };

  # Overlay: exposes pkgs.antigravity-cli (Google's `agy` coding agent CLI)
  # from its pre-built binary release
  antigravityCliOverlay = final: prev: {
    antigravity-cli = final.callPackage ../packages/antigravity-cli.nix { };
  };

  # Overlay: exposes pkgs.muse-acp (ACP adapter bridging `muse` into Zed /
  # JetBrains) from its pre-built binary release
  museAcpOverlay = final: prev: {
    muse-acp = final.callPackage ../packages/muse-acp.nix { };
  };

  # Overlay: exposes pkgs.agent-memory (per-repo Basic Memory store shared
  # by Muse Code and Claude Code over MCP)
  agentMemoryOverlay = final: prev: {
    agent-memory = final.callPackage ../packages/agent-memory.nix { };
  };

  # Overlay: exposes pkgs.photocraft / pkgs.pdfcraft (storytold's Rust
  # photo and PDF editors), pkgs.artcraft (storytold's Tauri-based art
  # and video launcher) and pkgs.solidcraft (Tangency Labs' Rust
  # parametric CAD) from their pre-built binary releases. Linux
  # gets the tarballs; macOS gets the signed universal DMGs plus the
  # separately shipped CLIs (see packages/photocraft.nix).
  craftOverlay =
    system: final: prev:
    if
      builtins.elem system [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ]
    then
      {
        artcraft = final.callPackage ../packages/artcraft.nix { };
        photocraft = final.callPackage ../packages/photocraft.nix { };
        pdfcraft = final.callPackage ../packages/pdfcraft.nix { };
        solidcraft = final.callPackage ../packages/solidcraft.nix { };
      }
    else
      { };

  # Overlay: exposes pkgs.ultimarc-linux (the `umtool` CLI for programming
  # Ultimarc arcade control boards). Consumed by the arcade host.
  ultimarcOverlay = final: prev: {
    ultimarc-linux = final.callPackage ../packages/ultimarc-linux.nix { };
  };

  # Overlay: exposes pkgs.qtpyultimarc (the Python/QML successor to
  # Ultimarc-linux — `ultimarc` CLI + `ultimarc-ui` GUI). Two of its runtime
  # deps are missing from nixpkgs, so they are packaged here and also exposed
  # as pkgs.python-easy-json / pkgs.python-libusb. Consumed by the arcade host.
  qtpyUltimarcOverlay =
    final: prev:
    let
      py = final.python3Packages;
      python-easy-json = py.callPackage ../packages/python-easy-json.nix { };
      # libusb1 = the C library, not python3Packages.libusb1 (python-libusb1).
      python-libusb = py.callPackage ../packages/python-libusb.nix {
        libusb1 = final.libusb1;
      };
    in
    {
      inherit python-easy-json python-libusb;
      qtpyultimarc = py.callPackage ../packages/qtpyultimarc.nix {
        inherit python-easy-json python-libusb;
      };
    };

  # Overlay: exposes pkgs.dux-music from the dux-music flake input.
  # Linux only — upstream's flake builds x86_64-linux and aarch64-linux and
  # declares meta.platforms = linux, so there is nothing to expose on darwin.
  # Note the binary is `dmusic`, not `dux-music`.
  duxMusicOverlay =
    system: final: prev:
    if
      builtins.elem system [
        "x86_64-linux"
        "aarch64-linux"
      ]
    then
      {
        # Build against pkgs.dux-qt-runtime rather than the revision pinned in
        # dux-music's own flake. Three things in this config embed that Quickshell
        # runtime — dux-shell (from nixpkgs), dms-greeter (dank-greeter's pin) and
        # dux-music — and left alone they land on three versions, each built from
        # source. Pointing this one at the nixpkgs package means it shares
        # dux-shell's copy, which substitutes from cache.nixos.org instead of
        # building, and it tracks nixpkgs rather than a pin we would have to move
        # by hand (upstream cut five releases in the eleven days to 2026-12-29).
        # `duxQtRuntime` is an argument upstream exposes for this; the build
        # re-hashes whatever .so it is given into .dankrev, so the override stays
        # self-consistent. `final` so a later overlay on dux-qt-runtime carries
        # here too. dms-greeter is deliberately left on its own pin: it is the
        # login screen, so a runtime regression there locks you out of the
        # desktop. Its equivalent knob is programs.dms-greeter.duxQtRuntime.package.
        dux-music = dux-music.packages.${system}.dux-music.override {
          duxQtRuntime = final.dux-qt-runtime;
        };
      }
    else
      { };

  # Overlay: exposes pkgs.vpinball from the vpinball-flake input.
  # Only defined on x86_64-linux — the fork's flake outputs do not
  # support darwin or aarch64-linux.
  # Use the vpinball-debug variant so crashes in the binary produce
  # useful stack traces. Exposed as `pkgs.vpinball` so downstream
  # consumers (packages/vpinball-fhs.nix) don't need to care.
  vpinballOverlay =
    system: final: prev:
    if system == "x86_64-linux" then
      {
        vpinball = vpinball-flake.packages.${system}.vpinball-debug;
      }
    else
      { };

  overlays = system: [
    claude-code.overlays.default
    (stableOverlay system)
    (chevronOverlay system)
    (sakOverlay system)
    pipxOverlay
    atuinOverlay
    beadsOverlay
    museCodeOverlay
    museAcpOverlay
    antigravityCliOverlay
    agentMemoryOverlay
    (craftOverlay system)
    ultimarcOverlay
    qtpyUltimarcOverlay
    (duxMusicOverlay system)
    (vpinballOverlay system)
  ];

  # ── Home module sets ─────────────────────────────────────────────────

  # Shared across ALL classes (including servers)
  coreHomeModules = [
    ../modules/home/options.nix
    ../modules/home/user.nix
    ../modules/home/packages-core.nix
    ../modules/home/shell.nix
    ../modules/home/git.nix
    ../modules/home/ssh.nix
  ];

  # Additional home modules for workstation classes (macOS + Linux)
  workstationHomeModules = [
    ../modules/home/packages-dev.nix
    ../modules/home/zed.nix
    ../modules/home/agents.nix
  ];

  # Linux workstation GUI packages
  linuxGuiHomeModules = [
    ../modules/home/packages-linux-gui.nix
    ../modules/home/ghostty.nix
    ../modules/home/wezterm.nix
    ../modules/home/syncthing.nix
  ];

  # ── Class definitions ────────────────────────────────────────────────

  classConfig = {
    linux-workstation = {
      systemModules = [
        ../modules/nixos/base.nix
        ../modules/nixos/workstation.nix
      ];
      homeModules = coreHomeModules ++ workstationHomeModules ++ linuxGuiHomeModules;
      homeBase = ../hostclass/linux-workstation.nix;
      specialArgs = { inherit dank-greeter; };
      hmSharedModules = [ nix-flatpak.homeManagerModules.nix-flatpak ];
    };

    linux-server = {
      systemModules = [
        ../modules/nixos/base.nix
        ../modules/nixos/server.nix
      ];
      homeModules = coreHomeModules;
      homeBase = ../hostclass/linux-server.nix;
      specialArgs = { };
      hmSharedModules = [ ];
    };

    arcade = {
      systemModules = [
        ../modules/nixos/base.nix
        ../modules/nixos/arcade.nix
      ];
      homeModules = coreHomeModules ++ [
        ../modules/home/packages-arcade.nix
        ../modules/home/wezterm.nix
      ];
      homeBase = ../hostclass/arcade.nix;
      specialArgs = { };
      hmSharedModules = [ ];
    };
  };

  # ── Darwin class definitions ─────────────────────────────────────────
  # Mirrors classConfig above: system modules + home module set per class.
  # Workstations get dev packages, the 1Password-backed homeBase, and
  # Homebrew; servers get core Nix packages only, no Homebrew.

  darwinClassConfig = {
    darwin-workstation = {
      systemModules = [
        ../modules/darwin/base.nix
        ../modules/darwin/homebrew.nix
      ];
      homeModules = coreHomeModules ++ workstationHomeModules;
      homeBase = ../hostclass/darwin-workstation.nix;
    };

    darwin-server = {
      systemModules = [
        ../modules/darwin/base.nix
        ../modules/darwin/server.nix
      ];
      homeModules = coreHomeModules;
      homeBase = ../hostclass/darwin-server.nix;
    };
  };

  # ── Host constructors ────────────────────────────────────────────────

  mkNixosHost =
    {
      hostname,
      username ? "pjl",
      system ? "x86_64-linux",
      class,
      extraModules ? [ ],
      extraHomeModules ? [ ],
    }:
    let
      cc = classConfig.${class};
    in
    nixpkgs.lib.nixosSystem {
      inherit system;
      specialArgs = cc.specialArgs // {
        inherit username;
      };
      modules = [
        ../hosts/${hostname}/default.nix
      ]
      ++ cc.systemModules
      ++ [
        sops-nix.nixosModules.sops
        home-manager.nixosModules.home-manager
        {
          home-manager = {
            sharedModules = cc.hmSharedModules;
            useGlobalPkgs = true;
            useUserPackages = true;
            users.${username} = {
              imports = cc.homeModules ++ [ cc.homeBase ] ++ extraHomeModules;
            };
          };
        }
        (
          { pkgs, ... }:
          {
            nixpkgs.overlays = overlays system;
            environment.systemPackages = [ pkgs.claude-code ];
          }
        )
      ]
      ++ extraModules;
    };

  mkDarwinHost =
    {
      hostname,
      username ? "pjl",
      system ? "aarch64-darwin",
      class,
      extraModules ? [ ],
      extraHomeModules ? [ ],
    }:
    let
      dc = darwinClassConfig.${class};
    in
    nix-darwin.lib.darwinSystem {
      inherit system;
      specialArgs = {
        inherit username;
      };
      modules = [
        ../hosts/${hostname}/default.nix
      ]
      ++ dc.systemModules
      ++ [
        home-manager.darwinModules.home-manager
        {
          home-manager = {
            useGlobalPkgs = true;
            useUserPackages = true;
            backupFileExtension = "hm-backup";
            users.${username} = {
              imports = dc.homeModules ++ [ dc.homeBase ] ++ extraHomeModules;
            };
          };
        }
        (
          { pkgs, ... }:
          {
            nixpkgs.overlays = overlays system;
          }
        )
      ]
      ++ extraModules;
    };

in
{
  inherit mkNixosHost mkDarwinHost;
}
