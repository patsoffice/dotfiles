{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  undmg,
  wrapGAppsHook3,
  cairo,
  dbus,
  gdk-pixbuf,
  glib,
  glib-networking,
  gtk3,
  libsoup_3,
  webkitgtk_4_1,
}:

let
  version = "0.41.1";

  # storytold/artcraft — "intentional crafting engine" for artists; the
  # launcher is a Tauri app, so unlike its photocraft/pdfcraft siblings
  # (pure-Rust winit + wgpu) it links webkit2gtk, libsoup and GTK.
  #
  # Upstream tags are `artcraft-v<version>`, not the bare `v<version>`
  # photocraft uses, and SHA256SUMS.txt covers the Linux assets only —
  # the macOS DMG hash comes from the GitHub API's per-asset digest.
  # `just bump artcraft` handles both.
  sources = {
    aarch64-linux = {
      url = "https://github.com/storytold/artcraft/releases/download/artcraft-v${version}/artcraft-${version}-linux-aarch64.tar.gz";
      hash = "sha256-y3gOAuhyNJJ9M5yH3uA7Ik4WQTIHWL6BPTHUQtmmka4=";
    };
    x86_64-linux = {
      url = "https://github.com/storytold/artcraft/releases/download/artcraft-v${version}/artcraft-${version}-linux-x86_64.tar.gz";
      hash = "sha256-FJ+XSOozVTF3wCHhreR6GV+tJbiBEp1BeP5b2SKpTrQ=";
    };
    aarch64-darwin = {
      url = "https://github.com/storytold/artcraft/releases/download/artcraft-v${version}/ArtCraft_${version}_universal.dmg";
      hash = "sha256-iQCbiYPYiRlIGsk24q2gQJ3/Dg/HP0h8zj5zJGmYZqY=";
    };
    x86_64-darwin = {
      url = "https://github.com/storytold/artcraft/releases/download/artcraft-v${version}/ArtCraft_${version}_universal.dmg";
      hash = "sha256-iQCbiYPYiRlIGsk24q2gQJ3/Dg/HP0h8zj5zJGmYZqY=";
    };
  };

  src = fetchurl sources.${stdenv.hostPlatform.system};
in

stdenv.mkDerivation (
  {
    pname = "artcraft";
    inherit version src;

    # The Linux release binary is dynamically linked (gnu target), so the
    # interpreter and the webkit/GTK sonames need rewriting for the store.
    # wrapGAppsHook3 supplies what autoPatchelfHook cannot see: GSettings
    # schemas (GTK dialogs abort without them), gdk-pixbuf loaders, and the
    # GIO TLS modules libsoup needs for HTTPS.
    nativeBuildInputs =
      lib.optionals stdenv.hostPlatform.isLinux [
        autoPatchelfHook
        wrapGAppsHook3
      ]
      ++ lib.optionals stdenv.hostPlatform.isDarwin [
        undmg
      ];
    buildInputs = lib.optionals stdenv.hostPlatform.isLinux [
      stdenv.cc.cc.lib
      cairo
      dbus
      gdk-pixbuf
      glib
      glib-networking
      gtk3
      libsoup_3
      webkitgtk_4_1
    ];

    installPhase =
      if stdenv.hostPlatform.isDarwin then
        ''
          runHook preInstall
          mkdir -p $out/Applications $out/bin
          cp -a ArtCraft.app $out/Applications/
          ln -s ../Applications/ArtCraft.app/Contents/MacOS/artcraft $out/bin/artcraft
          runHook postInstall
        ''
      else
        ''
          runHook preInstall
          install -Dm755 bin/artcraft $out/bin/artcraft
          # Upstream ships the desktop entry, icons and AppStream metadata
          # alongside the binary; installing them is what puts ArtCraft in
          # the application menu (Exec=artcraft, Icon=artcraft both resolve
          # against what we install above).
          mkdir -p $out/share
          cp -a share/applications share/icons share/metainfo $out/share/
          runHook postInstall
        '';

    meta = {
      description = "Intentional crafting engine for artists, designers, and filmmakers";
      homepage = "https://github.com/storytold/artcraft";
      license = lib.licenses.asl20;
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      mainProgram = "artcraft";
      platforms = builtins.attrNames sources;
    };
  }
  // lib.optionalAttrs stdenv.hostPlatform.isDarwin {
    # undmg leaves the .app at the top of the build directory.
    sourceRoot = ".";
    # Preserve upstream's Developer ID signature; stripping would
    # invalidate it and force an ad-hoc re-sign in fixup.
    dontStrip = true;
  }
)
