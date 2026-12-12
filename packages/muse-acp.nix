{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
}:

let
  version = "0.28.0";

  # No "v" prefix in the filename; the release tag in the path keeps it.
  # .sha256 sidecar files next to each asset hold the expected hex digest
  # (`nix hash convert --hash-algo sha256 --to sri <hex>`).
  sources = {
    aarch64-darwin = {
      url = "https://github.com/BrokkAi/muse-acp/releases/download/v${version}/muse-acp-v${version}-aarch64-apple-darwin.tar.gz";
      hash = "sha256-rPg0/u0hJxjG1O6yqxH+bnkb0eSLEyyGsWltPQdxSOE=";
    };
    aarch64-linux = {
      url = "https://github.com/BrokkAi/muse-acp/releases/download/v${version}/muse-acp-v${version}-aarch64-unknown-linux-gnu.tar.gz";
      hash = "sha256-KmoRP/qGaOxgqRuI2h6R5lD/7d1/sXAFDJkx6L0QHEM=";
    };
    x86_64-darwin = {
      url = "https://github.com/BrokkAi/muse-acp/releases/download/v${version}/muse-acp-v${version}-x86_64-apple-darwin.tar.gz";
      hash = "sha256-Mhq0K0g0Ru3Ig+4I5UOMiVyjkMXC72bgG37Do8GHUaA=";
    };
    x86_64-linux = {
      url = "https://github.com/BrokkAi/muse-acp/releases/download/v${version}/muse-acp-v${version}-x86_64-unknown-linux-gnu.tar.gz";
      hash = "sha256-wI2zg34Upucn94IaYLAASJOdv/O6azKM8FvrBtp/MWQ=";
    };
  };

  src = fetchurl sources.${stdenv.hostPlatform.system};
in

stdenv.mkDerivation {
  pname = "muse-acp";
  inherit version src;

  # The Linux binaries are dynamically linked (gnu target), so the
  # interpreter and libgcc need rewriting for the Nix store. No-op on
  # Darwin (Mach-O), where the hook is skipped entirely.
  nativeBuildInputs = lib.optionals stdenv.hostPlatform.isLinux [
    autoPatchelfHook
  ];
  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [
    stdenv.cc.cc.lib
  ];

  installPhase = ''
    install -Dm755 muse-acp $out/bin/muse-acp
  '';

  meta = {
    description = "ACP adapter for Meta's Muse Code (Zed/JetBrains integration)";
    homepage = "https://github.com/BrokkAi/muse-acp";
    license = lib.licenses.asl20;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "muse-acp";
    platforms = builtins.attrNames sources;
  };
}
