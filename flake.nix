{
  description = "Pat's NixOS configuration";

  nixConfig = {
    extra-substituters = [ "https://patsoffice.cachix.org" ];
    extra-trusted-public-keys = [
      "patsoffice.cachix.org-1:C1fBDvGbwf7jjrcbCTT6epSnlq7IrZyYN/5H3pb+GtQ="
    ];
  };

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Escape hatch only: exposes pkgs.stable.* (see stableOverlay in
    # lib/mkHost.nix) for pinning an individual package when unstable breaks
    # it. Nothing consumes it today — kept so the hatch is ready to use rather
    # than needing the input and overlay re-added mid-breakage. Track the
    # current release, not the previous one: an EOL branch would hand back
    # stale, unpatched packages, which defeats the point of a fallback.
    nixpkgs-stable.url = "github:NixOS/nixpkgs/nixos-26.11";
    # Tracks main, which upstream advances one commit per Claude Code release
    # ("chore: update claude-code to version X"), so main's tip is the latest
    # release. Deliberately unpinned: a `?ref=vX.Y.Z` in the URL made
    # `just update-input claude-code` a no-op, since it re-resolved the same
    # tag and the version only moved by hand-editing this line. flake.lock is
    # the pin that matters for reproducibility; read the locked version with
    #   nix eval .#nixosConfigurations.<host>.pkgs.claude-code.version
    claude-code.url = "github:sadjow/claude-code-nix";

    home-manager = {
      # Tracks master, which is what pairs with nixpkgs/nixos-unstable
      # (27.05pre-git as of 2026-12-22). A release-NN.NN branch pairs with the
      # matching nixpkgs release branch, so repinning this while nixpkgs.url
      # stays on unstable would reintroduce the home-manager/nixpkgs
      # version-mismatch warning, not fix it — release-26.11 exists now, but
      # adopting it is only correct if nixpkgs.url moves to nixos-26.11 too.
      # Keep the two on the same footing: both unstable, or both the same
      # release.
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-darwin = {
      url = "github:LnL7/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-flatpak = {
      url = "github:gmodena/nix-flatpak/?ref=latest";
    };

    chevron = {
      url = "github:shiprock/chevron"; # formerly mmichie/plx
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sak = {
      url = "github:patsoffice/sak";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    vpinball-flake = {
      url = "github:raiford/vpinball-flake";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # The greeter split out of the DankMaterialShell repo into its own; the
    # shell itself comes from nixpkgs (dux-shell), so this is the only piece
    # of DMS proper pulled in as a flake input.
    dank-greeter = {
      url = "github:AvengeMedia/dank-greeter";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Conava's Qt/QML music player (`dmusic`): local libraries plus Subsonic,
    # Jellyfin and YouTube Music. Built for the dux shell but standalone, and
    # third-party — not part of DMS, despite the shared name.
    #
    # Deliberately follows our nixpkgs, which forfeits upstream's binary cache
    # (nix-cache.duxlabs.dev only has builds against their own pin). Not
    # following would add a second nixpkgs to the lock and a second Qt 6.12 to
    # the closure, duplicating the stack niri, quickshell and dux-shell already
    # share. With the runtime override below that leaves one real build, the Go
    # binary; everything else substitutes from cache.nixos.org.
    #
    # Its dux-qt-runtime input stays locked but goes unused: duxMusicOverlay in
    # lib/mkHost.nix overrides `duxQtRuntime` to pkgs.dux-qt-runtime so this
    # shares dux-shell's copy instead of building a third version of that
    # library. The input is not removable — upstream's default argument still
    # references it — it simply never gets built.
    dux-music = {
      url = "github:Conava/dux-music";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      chevron,
      sak,
      ...
    }@inputs:
    let
      helpers = import ./lib/mkHost.nix inputs;
    in
    {
      # ── NixOS hosts ───────────────────────────────────────────────────
      nixosConfigurations = {
        heather-desktop = helpers.mkNixosHost {
          hostname = "heather-desktop";
          class = "linux-server";
          extraModules = [
            inputs.disko.nixosModules.disko
          ];
        };
        pjl-desktop = helpers.mkNixosHost {
          hostname = "pjl-desktop";
          class = "linux-workstation";
        };
        nas0 = helpers.mkNixosHost {
          hostname = "nas0";
          class = "linux-server";
          extraModules = [
            inputs.disko.nixosModules.disko
          ];
        };
        pinball = helpers.mkNixosHost {
          hostname = "pinball";
          class = "arcade";
          extraModules = [
            inputs.disko.nixosModules.disko
          ];
          extraHomeModules = [
            ./hosts/pinball/home.nix
          ];
        };
        arcade = helpers.mkNixosHost {
          hostname = "arcade";
          class = "arcade";
          extraModules = [
            inputs.disko.nixosModules.disko
          ];
        };
      };

      # ── macOS hosts ───────────────────────────────────────────────────
      darwinConfigurations = {
        pjl-mbpro = helpers.mkDarwinHost {
          hostname = "pjl-mbpro";
          class = "darwin-workstation";
        };
        bubbles = helpers.mkDarwinHost {
          hostname = "bubbles";
          class = "darwin-server";
        };
      };

      # ── Packages ───────────────────────────────────────────────────
      packages = {
        aarch64-darwin.chevron = (chevron.packages.aarch64-darwin.default).overrideAttrs {
          doCheck = false;
        };
        aarch64-linux.chevron = (chevron.packages.aarch64-linux.default).overrideAttrs { doCheck = false; };
        x86_64-linux.chevron = (chevron.packages.x86_64-linux.default).overrideAttrs { doCheck = false; };
        aarch64-darwin.sak = sak.packages.aarch64-darwin.default;
        aarch64-linux.sak = sak.packages.aarch64-linux.default;
        x86_64-linux.sak = sak.packages.x86_64-linux.default;
        x86_64-linux.mame-nodelog =
          nixpkgs.legacyPackages.x86_64-linux.callPackage ./packages/mame-nodelog.nix
            { };
      };

      # ── Formatter ────────────────────────────────────────────────────
      formatter = {
        aarch64-darwin = nixpkgs.legacyPackages.aarch64-darwin.nixfmt-tree;
        aarch64-linux = nixpkgs.legacyPackages.aarch64-linux.nixfmt-tree;
        x86_64-linux = nixpkgs.legacyPackages.x86_64-linux.nixfmt-tree;
      };
    };
}
