# VPin Studio client: toolbox for managing Visual Pinball tables.
# Connects to the VPin Studio server running on the cabinet.
#
# Upstream ships a Linux x64 zip (5.7.3+) containing a launcher script,
# the client jar, seed resources and a bundled Zulu FX JRE tarball, so
# this follows the binary-drop siblings (photocraft.nix): fetchzip +
# autoPatchelfHook. The app writes logs/config to its working directory,
# which is read-only in the store — the wrapper therefore runs from a
# versioned per-user data dir seeded with a writable copy of resources.
#
# Media previews work through the bundled JavaFX ffmpeg plugin matching
# system ffmpeg (preferring ffmpeg_7 while nixpkgs ships it, since the
# plugins top out at libavcodec.so.61). Other generations are dropped at
# install time because their ancient libav sonames cannot be satisfied.
#
# To bump: read `tag_name` from
#   https://api.github.com/repos/syd711/vpin-studio/releases/latest
# then take the `digest` field of the `VPin-Studio-Client-linux-x64.zip`
# asset (`nix hash convert --hash-algo sha256 --to sri <hex>`). If the
# build reports a hash mismatch, upstream re-cut the asset after the
# API read — adopt the hash Nix reports (it came from this URL).
{
  lib,
  stdenv,
  fetchzip,
  autoPatchelfHook,
  alsa-lib,
  atk,
  cairo,
  fontconfig,
  ffmpeg,
  ffmpeg_7 ? null,
  freetype,
  gdk-pixbuf,
  gsettings-desktop-schemas,
  glib,
  gtk3,
  libGL,
  libx11,
  libxext,
  libxi,
  libxrender,
  libxtst,
  libxxf86vm,
  pango,
  zlib,
}:

let
  pname = "vpin-studio-client";
  version = "5.7.3";

  src = fetchzip {
    url = "https://github.com/syd711/vpin-studio/releases/download/${version}/VPin-Studio-Client-linux-x64.zip";
    hash = "sha256-Imlwl9m63jHYYFl2V9mYrRMGfJ0t8JkmTTtmGDSJ5mk=";
    # The zip extracts flat (launcher, jar, resources/, JRE tarball).
    stripRoot = false;
  };

  # The default ffmpeg may be newer than any bundled JavaFX plugin
  # generation (which top out at libavcodec.so.61, i.e. ffmpeg 7.x), so
  # prefer the older major when nixpkgs still ships it.
  mediaFfmpeg = if ffmpeg_7 != null then ffmpeg_7 else ffmpeg;

  # Direct NEEDED entries observed via `ldd` on the bundled JRE
  # (libjvm resolves through the java launcher itself).
  runtimeLibs = [
    stdenv.cc.cc.lib
    zlib
    alsa-lib
    atk
    cairo
    fontconfig
    mediaFfmpeg
    freetype
    gdk-pixbuf
    glib
    gtk3
    libGL
    pango
    libx11
    libxext
    libxi
    libxrender
    libxtst
    libxxf86vm
  ];
in

stdenv.mkDerivation {
  inherit pname version src;

  nativeBuildInputs = [ autoPatchelfHook ];

  buildInputs = runtimeLibs;

  installPhase = ''
    runHook preInstall

    appDir=$out/opt/${pname}
    mkdir -p $appDir $out/bin $out/share/applications

    cp -a vpin-studio-ui.jar $appDir/
    cp -a resources $appDir/

    # The bundled JRE may ship pre-extracted or as a tarball, and the
    # exact dirname tracks upstream's Zulu build. Discover, don't assume.
    # (Plain dollar-vars only here; brace expansion would reopen Nix interpolation.)
    jreDir=""
    for d in zulu*-linux_x64; do
      if [ -d "$d" ]; then jreDir="$d"; break; fi
    done
    if [ -z "$jreDir" ]; then
      for t in zulu*-linux_x64.tar.gz; do
        if [ -f "$t" ]; then
          tar -xzf "$t"
          for d in zulu*-linux_x64; do
            if [ -d "$d" ]; then jreDir="$d"; break; fi
          done
          break
        fi
      done
    fi
    if [ -z "$jreDir" ]; then
      echo "vpin-studio-client: no bundled JRE in src; contents:" >&2
      ls -la >&2
      exit 1
    fi
    # JavaFX ships one media plugin per ffmpeg generation. Keep the one
    # matching system ffmpeg so table video previews work; drop the rest
    # (their NEEDED entries reference ffmpeg sonames nixpkgs cannot
    # provide, which would fail autoPatchelf). Without any match, media
    # previews stay unavailable but the client UI is unaffected.
    pluginMajor=$(ls "${mediaFfmpeg}/lib"/libavcodec.so.* 2>/dev/null | grep -o '[0-9][0-9]*$' | head -n 1 || true)
    echo "vpin-studio-client: system ffmpeg libavcodec major: $pluginMajor" >&2
    if [ -n "$pluginMajor" ]; then
      # Match the filename only: the JRE dirname is part of the full
      # path and could itself contain the major as a substring.
      for p in "$jreDir"/lib/libavplugin-*.so; do
        base=$(basename "$p")
        case "$base" in
          *"$pluginMajor"*) ;;
          *) rm -f "$p" ;;
        esac
      done
    else
      echo "vpin-studio-client: no system ffmpeg match; dropping media plugins" >&2
      rm -f "$jreDir"/lib/libavplugin-*.so
    fi
    cp -a "$jreDir" $appDir/jre

    cat > $out/bin/vpin-studio-client <<EOF
    #!${stdenv.shell}
    set -eu
    appDir=$out/opt/${pname}
    dataDir="\''${XDG_DATA_HOME:-\$HOME/.local/share}/vpin-studio-client/${version}"
    mkdir -p "\$dataDir"
    if [ ! -e "\$dataDir/resources" ]; then
      cp -a "\$appDir/resources" "\$dataDir/resources"
    fi
    export LD_LIBRARY_PATH="${lib.makeLibraryPath runtimeLibs}:\''${LD_LIBRARY_PATH:-}"
    # GTK file choosers read GSettings schemas; without these the first
    # file dialog aborts the app (same class of issue as the workstation
    # session-wide gsettings-schemas env, but the package must not rely
    # on inheriting it). Mirrors hostclass/linux-workstation.nix.
    export XDG_DATA_DIRS="${gtk3}/share/gsettings-schemas/${gtk3.name}:${gsettings-desktop-schemas}/share/gsettings-schemas/${gsettings-desktop-schemas.name}:\''${XDG_DATA_DIRS:-/usr/local/share/:/usr/share/}"
    cd "\$dataDir"
    exec "\$appDir/jre/bin/java" \
      --add-exports=javafx.graphics/com.sun.javafx.iio=ALL-UNNAMED \
      --add-exports=javafx.graphics/com.sun.javafx.iio.common=ALL-UNNAMED \
      --enable-native-access=javafx.graphics \
      --enable-native-access=javafx.web \
      -jar "\$appDir/vpin-studio-ui.jar" "\$@"
    EOF
    chmod +x $out/bin/vpin-studio-client

    cat > $out/share/applications/vpin-studio-client.desktop <<EOF
    [Desktop Entry]
    Type=Application
    Name=VPin Studio Client
    Comment=Manage Visual Pinball tables on the cabinet
    Exec=vpin-studio-client
    Terminal=false
    Categories=Game;
    EOF

    runHook postInstall
  '';

  meta = {
    description = "VPin Studio client (Visual Pinball table management)";
    homepage = "https://github.com/syd711/vpin-studio";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "vpin-studio-client";
    platforms = [ "x86_64-linux" ];
  };
}

# Wiring (applied in hosts/pjl-desktop/default.nix):
#   vpin-studio-client = pkgs.callPackage ../../packages/vpin-studio-client.nix { };
#   environment.systemPackages = [ ... vpin-studio-client ];
