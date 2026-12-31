{
  config,
  lib,
  pkgs,
  dank-greeter,
  username,
  ...
}:

{
  imports = [
    dank-greeter.nixosModules.default
  ];

  programs.dms-greeter = {
    enable = true;
    compositor.name = "niri";

    # Try the fingerprint reader before asking for a password.
    #
    # /etc/pam.d/greetd substacks login, whose auth stack already runs
    # pam_fprintd (sufficient) ahead of pam_unix, so PAM's own order is
    # fingerprint-first. The greeter's UI was what reordered it: its
    # "external auth" path — start greetd's PAM conversation as soon as a user
    # is picked, before any password — is gated on the DMS setting
    # greeterEnableFprint, which defaults to false. With it off the password
    # field is the only way to begin, so pam_fprintd's "place your finger"
    # prompt only appeared *after* a password had been typed.
    #
    # The greeter reads its settings from its own cache dir, not from
    # ~/.config/dms, and configFiles are copied there by greetd's preStart
    # under their basename — hence writeTextDir, so the copy lands as
    # settings.json. Keys left out fall back to the shipped defaults, so this
    # changes the auth order and nothing else; point configHome at the user's
    # home instead to also sync their theme, wallpaper and widget layout.
    configFiles = [
      "${
        pkgs.writeTextDir "settings.json" (
          builtins.toJSON {
            greeterEnableFprint = true;
          }
        )
      }/settings.json"
    ];

    logs = {
      save = true;
      path = "/tmp/dms-greeter.log";
    };
  };

  # Dedicated PAM service for the DankMaterialShell lock screen's password
  # prompt. Its Pam.qml opens a "dankshell" PamContext and only falls back to
  # the generic "login" stack when this service is absent; defining it lets the
  # lock screen carry its own policy instead of riding login's.
  #
  # fprintAuth is forced off because DMS runs the fingerprint reader in a
  # SEPARATE, concurrent PamContext (its bundled "fprint" service, just
  # pam_fprintd). If this password service also pulled in pam_fprintd — which
  # services.fprintd would otherwise add by default — both contexts would race
  # to claim the one fprintd device at lock time. Keep this one password-only.
  security.pam.services.dankshell.fprintAuth = false;

  # TODO(revisit): vesktop's build pulls in pnpm as a nativeBuildInput, and a
  # nixpkgs bump moved pnpm to 10.29.2, which is flagged insecure (CVE-2026-48995
  # and friends). pnpm is build-time only — it is not in vesktop's runtime
  # closure — so allow it to unblock the rebuild. Drop this once nixpkgs ships a
  # patched pnpm (or vesktop stops needing this version).
  #
  # TODO(revisit): keybase-gui bundles vendored Electron 39.2.7, flagged
  # insecure by nixpkgs. Unlike pnpm this one IS runtime and network-facing, so
  # it is a real (accepted) exposure, not just a build-time gate. The keybase
  # CLI and the KBFS daemon below are Go and unaffected. Drop this — and
  # probably keybase-gui with it — if upstream stays on the insecure Electron.
  nixpkgs.config.permittedInsecurePackages = [
    "pnpm-10.29.2"
    "keybase-gui-6.6.3"
  ];

  hardware.bluetooth.enable = true;

  # Hardware graphics (mesa RADV Vulkan + OpenGL) for the AMD GPU, with 32-bit
  # support for Steam and steam-run games. Declared here rather than relying
  # on the greeter module's copy so the workstation class owns it explicitly.
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };

  programs.niri.enable = true;

  # Route file dialogs to the GTK portal instead of niri's default (gnome),
  # which delegates to Nautilus. When an X11 client (Avalonia/Knossos.NET,
  # Steam, ...) passes an x11: parent handle, Nautilus 51 tries Mutter's
  # X11-interop Wayland protocol, which niri lacks, and segfaults in
  # gxdp_wayland_set_x11_parent — so the dialog never appears. Merges into
  # the niri module's xdg.portal.config.niri.
  xdg.portal.config.niri."org.freedesktop.impl.portal.FileChooser" = "gtk";

  # 1Password GUI via the NixOS module rather than a home-manager package.
  # Setting polkitPolicyOwners rebuilds the package so it installs the
  # com.1password.1Password polkit action (the default package ships none) and
  # the setgid 1Password-BrowserSupport wrapper. That polkit action — together
  # with the pam_fprintd entry that services.fprintd adds to the polkit-1 PAM
  # service — is what lets "Unlock using system authentication" use the
  # fingerprint reader. A polkit authentication agent must also run in the niri
  # session to present the challenge (see hostclass/linux-workstation.nix);
  # then enable system authentication in 1Password's Settings → Security.
  programs._1password-gui = {
    enable = true;
    polkitPolicyOwners = [ username ];
  };

  # LocalSend: cross-platform AirDrop alternative for moving files (e.g. iPhone
  # photos) over the LAN. openFirewall opens TCP+UDP 53317 for discovery and
  # transfers, which the active firewall would otherwise block.
  programs.localsend = {
    enable = true;
    openFirewall = true;
  };

  # niri 26.x spawns xwayland-satellite on demand when an X11 client connects,
  # but it expects the binary on $PATH. Without this, X11 apps (Steam, etc.)
  # cannot open a display under niri.
  #
  # pkgs.gvfs is here (not just enabled via the service below) so its
  # share/gvfs/mounts/*.mount files land on XDG_DATA_DIRS — see services.gvfs.
  environment.systemPackages = [
    pkgs.xwayland-satellite
    pkgs.gvfs
  ];

  # Enable CUPS to print documents.
  services.printing = {
    enable = true;
    drivers = [ pkgs.brlaser ];
  };

  hardware.printers = {
    ensurePrinters = [
      {
        name = "Brother";
        location = "Office";
        deviceUri = "ipp://brother-printer.internal/ipp/print";
        model = "everywhere";
        ppdOptions.PageSize = "Letter";
      }
    ];
    ensureDefaultPrinter = "Brother";
  };

  # Scanning on the same Brother MFC-L2700DW. It has no eSCL (AirScan)
  # endpoint, so driverless sane-airscan can't see it; Brother's brscan4
  # backend talks to it over the network instead.
  hardware.sane = {
    enable = true;
    brscan4 = {
      enable = true;
      netDevices.office = {
        model = "MFC-L2700DW";
        nodename = "brother-printer.internal";
      };
    };
  };

  # nixpkgs' sane module now requires every extraBackends package to set
  # passthru.saneBackendNames, but brscan4 was missed (brscan5 and the
  # rest got it), so evaluation throws. "brother4" is the name brscan4
  # writes to its own etc/sane.d/dll.conf. Drop once nixpkgs adds it.
  nixpkgs.overlays = [
    (final: prev: {
      brscan4 = prev.brscan4.overrideAttrs (old: {
        passthru = (old.passthru or { }) // {
          saneBackendNames = [ "brother4" ];
        };
      });
    })
  ];

  users.users.${username}.extraGroups = [
    "scanner"
    "lp"
  ];

  services.flatpak.enable = true;

  # Flatpak works out the sandbox timezone in flatpak_get_timezone(): it reads
  # the first-level target of /etc/localtime and keeps it only when that string
  # starts with $TZDIR (default /usr/share/zoneinfo), otherwise it reads
  # /etc/timezone, and failing both returns "UTC". On NixOS the first test can
  # never pass — /etc/localtime points at /etc/zoneinfo/<zone> while TZDIR,
  # which niri.service sets for everything in the graphical session, names a
  # tzdata store path — and NixOS ships no /etc/timezone, so every Flatpak got
  # UTC: inside the sandbox /etc/localtime became a symlink to zoneinfo/UTC and
  # /etc/timezone read "UTC". That is what made BlueBubbles stamp messages in
  # UTC. Writing /etc/timezone satisfies the second test regardless of how the
  # app was launched, which an in-sandbox TZ override would not: BlueBubbles
  # bundles flutter_timezone, whose Linux plugin reads /etc/timezone and
  # ignores TZ. Upstream: nixpkgs#238386, flatpak/flatpak#3338.
  environment.etc."timezone" = lib.mkIf (config.time.timeZone != null) {
    text = "${config.time.timeZone}\n";
  };

  # Run the UDisks2 daemon so `udisksctl` (in the core package set) can mount
  # removable media without root; the CLI is just a client and does nothing
  # without the daemon's D-Bus service.
  services.udisks2.enable = true;

  # GVfs daemon (incl. gvfsd-smb) so SMB shares can be mounted entirely in
  # userspace, no root or /etc fstab entry:
  #   gio mount smb://server.example.com/share
  # The share then appears under /run/user/$(id -u)/gvfs/ for the session.
  #
  # services.gvfs.enable only runs the daemon. On a minimal (non-GNOME) niri
  # session the GIO *client* must also be wired up or `gio mount smb://…` fails
  # with "volume doesn't implement mount":
  #   - pkgs.gvfs in systemPackages (above) puts the *.mount files on
  #     XDG_DATA_DIRS so the daemon knows how to spawn gvfsd-smb;
  #   - GIO_EXTRA_MODULES adds libgvfsdbus.so so the gio client routes smb://
  #     URIs to the daemon instead of the local-only VFS.
  # Both take effect on next login (session env is captured at PAM login).
  services.gvfs.enable = true;
  environment.sessionVariables.GIO_EXTRA_MODULES = [ "${pkgs.gvfs}/lib/gio/modules" ];

  # Keybase daemon + KBFS (~/keybase FUSE mount). keybase-gui (in the Linux GUI
  # package set) needs kbfsfuse present or it refuses to start.
  services.keybase.enable = true;
  services.kbfs.enable = true;

  # Compat wrapper: the kbfs NixOS module and kbfsfuse itself exec
  # `fusermount` from /run/wrappers/bin, but nixpkgs only ships a
  # `fusermount3` wrapper (programs/fuse.nix is fuse3-only). Without the v2
  # name, kbfs can never (re)mount ~/keybase — the daemon stays up but the
  # mount fails with "fusermount: executable file not found in $PATH" — and
  # ExecStop fails too, leaving a stale dead mount that breaks the next
  # start's `mkdir -p` pre-start. fusermount3's CLI covers everything kbfs
  # uses (`-u/-z` and mounting), so expose it under the v2 name as well.
  security.wrappers.fusermount = {
    owner = "root";
    group = "root";
    setuid = true;
    source = "${lib.getBin pkgs.fuse3}/bin/fusermount3";
  };

  # Upstream's kbfs.service sets PrivateTmp=true, which puts the unit in a
  # private mount namespace. A FUSE mount made there fails with EPERM and can't
  # propagate to the user session, so ~/keybase stays empty. Drop the namespace
  # so the mount lands in the session's namespace and is visible to the shell
  # and the Keybase GUI.
  systemd.user.services.kbfs.serviceConfig.PrivateTmp = lib.mkForce false;

  # Enable gnome-keyring for secrets service (org.freedesktop.secrets), but
  # launch it without the SSH component so 1Password handles SSH instead.
  services.gnome.gnome-keyring.enable = true;
  systemd.user.services.gnome-keyring = {
    serviceConfig.ExecStart = lib.mkForce [
      ""
      "${pkgs.gnome-keyring}/bin/gnome-keyring-daemon --start --foreground --components=pkcs11,secrets"
    ];
  };

  # Mask gcr-ssh-agent so PAM doesn't export its socket as SSH_AUTH_SOCK and
  # shadow the 1Password agent. The gnome-keyring daemon above already runs
  # without its SSH component; this finishes the job for the gcr-shipped unit.
  systemd.user.services.gcr-ssh-agent.enable = false;
  systemd.user.sockets.gcr-ssh-agent.enable = false;

  # Compressed RAM swap, as a first tier in front of the disk swapfile.
  #
  # A dev session here keeps a lot of *cold* anonymous memory resident — one
  # rust-analyzer or clangd per repo per editor, plus a wide browser tab fleet.
  # That is the workload swap exists for, and the 8G btrfs swapfile on
  # pjl-desktop had filled completely, leaving the kernel no room to page
  # anything else out: a burst then goes straight to reclaim or the OOM killer
  # instead of quietly evicting something idle.
  #
  # zram buys that headroom without disk I/O, and these pages compress well
  # (roughly 3:1 under zstd), so the device holds far more than it costs in
  # RAM. Defaults supply the rest: algorithm zstd, and priority 5, which sits
  # above the swapfile's -1 so zram fills first and the disk is only the
  # overflow tier.
  #
  # Not a fix for a runaway process — a leak big enough to exhaust 31G of RAM
  # still ends in an OOM kill, just later and after more thrashing. This is
  # headroom for a legitimately swap-hungry session, nothing more.
  zramSwap = {
    enable = true;
    # Pinned rather than left to the default (currently also 50) so memory
    # behaviour does not shift under us on a nixpkgs bump. The size is the
    # *uncompressed* capacity, not RAM consumed.
    memoryPercent = 50;
  };
}
