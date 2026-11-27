{ lib, pkgs, ... }:

{
  # Pinball cabinet Hyprland configuration (experimental).
  # The arcade hostclass enables Sway via home-manager; override here.
  wayland.windowManager.sway.enable = lib.mkForce false;

  # VPinFE spawns VPinballX_BGFX with its own LD_LIBRARY_PATH polluted
  # by the PyInstaller bundle's _internal/ dir, which makes VPinballX
  # silently fail to find its runtime libs. This wrapper clears the
  # polluted env vars and captures stderr to a log before exec'ing
  # the real binary.
  #
  # Uses dash because bash's /bin/sh startup loads libreadline, and
  # VPinFE's polluted LD_LIBRARY_PATH makes it pick an incompatible
  # version. Dash doesn't link readline.
  #
  # Point vpinfe.ini's vpxbinpath at ~/bin/vpinballx-wrapper.
  home.file."bin/vpinballx-wrapper" = {
    executable = true;
    text = ''
      #!${pkgs.dash}/bin/dash
      LOGDIR="$HOME/.cache/vpinballx-wrapper"
      mkdir -p "$LOGDIR"
      LOG="$LOGDIR/$(date +%Y%m%dT%H%M%S).log"
      {
        echo "=== vpinballx-wrapper $(date -Iseconds) ==="
        echo "=== args ==="
        i=1
        for a in "$@"; do echo "$i: $a"; i=$((i+1)); done
        echo "=== env (before cleanup) ==="
        env | sort
        echo "=== launching VPinballX ==="
      } > "$LOG" 2>&1

      unset LD_LIBRARY_PATH LD_PRELOAD PYTHONHOME PYTHONPATH

      exec /home/pjl/ws/vpinball/build/VPinballX_BGFX "$@" >> "$LOG" 2>&1
    '';
  };

  # Auto-start Hyprland on TTY1 login (overrides the arcade hostclass
  # .zprofile that starts Sway).
  home.file.".zprofile".text = lib.mkForce ''
    if [ -z "$WAYLAND_DISPLAY" ] && [ "$XDG_VTNR" -eq 1 ]; then
      # Ensure the LG TV (playfield) is powered on before starting the
      # compositor. If the TV is off, the HDMI-A-1 output won't configure
      # and the playfield window will be invisible. Skip if lgtvremote
      # has not been paired yet (no devices.json).
      if [ -f "$HOME/.config/lgtvremote/devices.json" ]; then
        for i in 1 2 3 4 5 6 7 8 9 10; do
          if lgtv power-status 2>/dev/null | grep -q '"power": *"on"'; then
            break
          fi
          lgtv on 2>/dev/null || true
          sleep 2
        done
      fi
      exec Hyprland
    fi
  '';

  wayland.windowManager.hyprland = {
    enable = true;
    # Hyprland 0.57 only reads hyprland.lua — if that file exists,
    # hyprland.conf is ignored entirely. So this must stay on the lua
    # backend: each settings attribute maps to an `hl.<name>(...)` call
    # (lists emit one call per element), plain option groups nest under
    # `config`, and anything hyphenated in hyprlang (exec-once, $mod)
    # uses the native Lua API instead.
    configType = "lua";

    settings = {
      # Plain option groups render as one `hl.config({...})` call.
      config = {
        debug.disable_logs = false;

        # Hide the cursor when idle — this is a cabinet, not a desktop.
        cursor = {
          inactive_timeout = 5;
          hide_on_key_press = true;
        };

        # No focus-follows-mouse so mouse drift between displays can't
        # steal focus from the playfield.
        input = {
          follow_mouse = 0;
        };
      };

      # NVIDIA-friendly env vars. `_args` renders a multi-argument call:
      # `hl.env("NAME", "value")`.
      env = [
        {
          _args = [
            "LIBVA_DRIVER_NAME"
            "nvidia"
          ];
        }
        {
          _args = [
            "XDG_SESSION_TYPE"
            "wayland"
          ];
        }
        {
          _args = [
            "GBM_BACKEND"
            "nvidia-drm"
          ];
        }
        {
          _args = [
            "__GLX_VENDOR_LIBRARY_NAME"
            "nvidia"
          ];
        }
        {
          _args = [
            "WLR_NO_HARDWARE_CURSORS"
            "1"
          ];
        }
      ];

      # Display layout, left to right: HDMI-A-1 (4K playfield), DP-1
      # (backglass), DP-2 (DMD).
      monitor = [
        {
          output = "HDMI-A-1";
          mode = "3840x2160@119.88";
          position = "0x0";
          scale = 1;
        }
        {
          output = "DP-1";
          mode = "1920x1080@60";
          position = "3840x0";
          scale = 1;
        }
        {
          output = "DP-2";
          mode = "1920x1080@60";
          position = "5760x0";
          scale = 1;
        }
      ];

      # Pin workspaces to outputs:
      #   ws1 → HDMI-A-1 (playfield)
      #   ws2 → DP-1    (backglass)
      #   ws3 → DP-2    (DMD)
      workspace_rule = [
        {
          workspace = "1";
          monitor = "HDMI-A-1";
          default = true;
        }
        {
          workspace = "2";
          monitor = "DP-1";
        }
        {
          workspace = "3";
          monitor = "DP-2";
        }
      ];

      # Launch swaybg as the desktop background (Hyprland itself
      # doesn't paint one), then launch vpinfe.
      on = {
        _args = [
          "hyprland.start"
          (lib.generators.mkLuaInline ''
            function()
              hl.exec_cmd("${pkgs.swaybg}/bin/swaybg -i ${./assets/pinball-neon.jpg} -m fit")
              hl.exec_cmd("${pkgs.vpinfe}/bin/vpinfe")
            end
          '')
        ];
      };

      # Minimal keybinds — the cabinet is keyboardless in normal use,
      # but these let us recover during bring-up.
      bind = [
        {
          _args = [
            "SUPER + Return"
            (lib.generators.mkLuaInline "hl.dsp.exec_cmd(\"${pkgs.wezterm}/bin/wezterm\")")
          ];
        }
        {
          _args = [
            "SUPER + Q"
            (lib.generators.mkLuaInline "hl.dsp.window.kill()")
          ];
        }
        {
          _args = [
            "SUPER + SHIFT + E"
            (lib.generators.mkLuaInline "hl.dsp.exit()")
          ];
        }
      ];

      # DudesCab keyboard HID grab makes SDL unable to read the joystick
      # interface. Disable Hyprland's input handling for it so events
      # pass through to /dev/input/js0.
      device = {
        name = "l'atelier-d'arnoz-dudescab";
        enabled = false;
      };

      # Route VPinFE front-end and VPinballX in-game windows to their
      # target workspaces (each pinned to one output) and fullscreen
      # them. `silent` keeps the move from stealing focus. Match values
      # are regexes — no anchors needed for substring matches.
      window_rule = [
        {
          match = {
            title = "VPinFE Table";
          };
          workspace = "1 silent";
          fullscreen = true;
        }
        {
          match = {
            title = "VPinFE BG";
          };
          workspace = "2 silent";
          fullscreen = true;
        }
        {
          match = {
            title = "VPinFE DMD";
          };
          workspace = "3 silent";
          fullscreen = true;
        }

        {
          match = {
            title = "Visual Pinball Player";
          };
          workspace = "1 silent";
          fullscreen = true;
        }
        {
          match = {
            title = "Visual Pinball Backglass";
          };
          workspace = "2 silent";
          fullscreen = true;
        }
        {
          match = {
            title = "Visual Pinball Score View";
          };
          workspace = "3 silent";
          fullscreen = true;
        }
      ];
    };
  };
}
