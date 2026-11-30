# Knossos.NET — mod launcher/installer for FreeSpace Open, and how Star
# Wars: Fate of the Galaxy (and other FSO total conversions) is installed
# and played. Pinned upstream AppImage from GitHub releases.
#
# Wrapped with appimageTools.wrapType2 (an FHS env) rather than patchelf:
# Knossos downloads prebuilt FSO engine binaries at runtime, and those
# only run on NixOS because they inherit this env's /lib and ld.so.
#
# extraPkgs on top of the stock AppImage env:
#   - icu:    the bundled .NET runtime aborts at startup without libicu
#   - openal: FSO engine audio (libopenal.so.1)
#
# FSO engine builds are themselves AppImages, which can't FUSE-mount
# inside the bwrap sandbox (no setuid fusermount); Knossos reports that
# as "libfuse is missing!". APPIMAGE_EXTRACT_AND_RUN=1 makes the AppImage
# runtime unpack to $TMPDIR and run from there instead. It has no effect
# on Knossos itself, which wrapType2 already runs extracted.
#
# To bump: just bump knossos-net
{
  appimageTools,
  fetchurl,
  lib,
  makeWrapper,
}:
let
  pname = "knossos-net";
  version = "1.3.14";
  src = fetchurl {
    url = "https://github.com/KnossosNET/Knossos.NET/releases/download/v${version}/Knossos.NET-x86_64.AppImage";
    hash = "sha256-cMUVliW8gjZHv//UTd4wXo934qlhLiPWuKnwtiOo2wQ=";
  };
  appimageContents = appimageTools.extract { inherit pname version src; };
  appId = "io.github.knossosnet.Knossos_NET";
in
appimageTools.wrapType2 {
  inherit pname version src;

  extraPkgs = pkgs: [
    pkgs.icu
    pkgs.openal
  ];

  nativeBuildInputs = [ makeWrapper ];

  extraInstallCommands = ''
    wrapProgram $out/bin/${pname} --set APPIMAGE_EXTRACT_AND_RUN 1
    install -m 444 -D ${appimageContents}/${appId}.desktop \
      $out/share/applications/${appId}.desktop
    substituteInPlace $out/share/applications/${appId}.desktop \
      --replace-fail 'Exec=Knossos.NET' 'Exec=${pname}'
    cp -r ${appimageContents}/usr/share/icons $out/share/
  '';

  meta = {
    description = "Mod launcher and installer for FreeSpace Open";
    homepage = "https://github.com/KnossosNET/Knossos.NET";
    license = lib.licenses.gpl3Only;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = pname;
    platforms = [ "x86_64-linux" ];
  };
}
