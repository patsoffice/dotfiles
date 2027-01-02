{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
}:

let
  version = "1.6.7";

  # google-antigravity/antigravity-cli — Google's agentic coding CLI, the
  # terminal counterpart to the Antigravity IDE. Upstream ships one
  # self-contained ~360MB ELF/Mach-O binary per platform, named
  # `antigravity` inside the tarball; their install.sh copies it to
  # ~/.local/bin/agy, so `agy` is the command users are told to run and
  # the name this package installs.
  #
  # The repo carries no license (the API reports `license: null`) and the
  # CLI is governed by Google's terms of service, so this is unfree and
  # has to be allowed by name in the allowUnfreePredicate lists in
  # modules/nixos/base.nix and modules/darwin/base.nix.
  #
  # Tags are bare ("1.6.5"), with no `v` prefix. There is no SHA256SUMS
  # asset, so hashes come from the GitHub API's per-asset digest, as for
  # knossos-net. `just bump antigravity-cli` handles it.
  sources = {
    aarch64-linux = {
      url = "https://github.com/google-antigravity/antigravity-cli/releases/download/${version}/agy_cli_linux_arm64.tar.gz";
      hash = "sha256-ZOa0oRs1Hmuae90XdjZxzA7Ru0mkOcLQOV1gV5gbEgA=";
    };
    x86_64-linux = {
      url = "https://github.com/google-antigravity/antigravity-cli/releases/download/${version}/agy_cli_linux_x64.tar.gz";
      hash = "sha256-W5d2FAAcy5RjdTuJBzx4rSo4yx8o9BFRL58XZOjX9Zc=";
    };
    aarch64-darwin = {
      url = "https://github.com/google-antigravity/antigravity-cli/releases/download/${version}/agy_cli_mac_arm64.tar.gz";
      hash = "sha256-tz7IfqFo3uqDPJA0lN+w22tcv4wGEflSXMqr1gTYAbg=";
    };
    x86_64-darwin = {
      url = "https://github.com/google-antigravity/antigravity-cli/releases/download/${version}/agy_cli_mac_x64.tar.gz";
      hash = "sha256-s4Sc6dtTCgGR2oxf9sSkxY4qMbsf42MdujrxB6xMjdU=";
    };
  };

  src = fetchurl sources.${stdenv.hostPlatform.system};
in
stdenv.mkDerivation {
  pname = "antigravity-cli";
  inherit version src;

  # The tarball holds a single bare file, not a versioned directory, so
  # there is no source root for stdenv to descend into.
  sourceRoot = ".";

  nativeBuildInputs = [
    makeWrapper
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];

  # Only glibc is in NEEDED (libc, libm, libdl, librt, libpthread,
  # libresolv), all of which come from stdenv, so no buildInputs are
  # needed for autoPatchelf to resolve the binary.
  #
  # Note the unpatched binary happens to run on this host anyway, because
  # modules/nixos/base.nix enables programs.nix-ld. That is a fallback for
  # foreign executables, not something a package should lean on: patching
  # the interpreter here keeps `agy` working regardless of nix-ld.

  # ~360MB with an embedded payload; stripping risks disturbing it for no
  # real gain, since there are no debug symbols worth removing here.
  dontStrip = true;

  installPhase = ''
    runHook preInstall

    install -Dm755 antigravity $out/bin/agy

    # The CLI self-updates in the background by default, rewriting its own
    # binary. That cannot work from the read-only store: at best it fails
    # every run, at worst it fights the next `just switch`. Upstream's
    # documented off switch is this variable, which only accepts the
    # literal "true". Updates come from `just bump antigravity-cli`.
    wrapProgram $out/bin/agy \
      --set-default AGY_CLI_DISABLE_AUTO_UPDATE true

    runHook postInstall
  '';

  meta = {
    description = "Google Antigravity's agentic coding CLI (`agy`)";
    homepage = "https://github.com/google-antigravity/antigravity-cli";
    downloadPage = "https://antigravity.google/download/";
    # No license file upstream; governed by Google's terms of service.
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "agy";
    platforms = builtins.attrNames sources;
  };
}
