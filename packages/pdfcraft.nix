{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  undmg,
  unzip,
  wayland,
  libxkbcommon,
  vulkan-loader,
}:

let
  version = "0.23.2";

  # storytold/pdfcraft — open-source PDF reader and editor in pure Rust.
  # Release assets ship a .sha256 sidecar in SHA256SUMS.txt / a GitHub
  # digest next to each asset (`nix hash convert --hash-algo sha256
  # --to sri <hex>`). macOS ships a signed universal DMG plus a separate
  # CLI zip instead of the Linux tarball.
  sources = {
    aarch64-linux = {
      url = "https://github.com/storytold/pdfcraft/releases/download/v${version}/pdfcraft-${version}-linux-aarch64.tar.gz";
      hash = "sha256-d6feDgc4kbYLR/EUrKKSdi/NmOeLTNtOsG+nQihO9fM=";
    };
    x86_64-linux = {
      url = "https://github.com/storytold/pdfcraft/releases/download/v${version}/pdfcraft-${version}-linux-x86_64.tar.gz";
      hash = "sha256-gihdRb2cpFCsRTEyjUW7JfGmBjzpqO8+gMp2V46khX4=";
    };
    aarch64-darwin = {
      url = "https://github.com/storytold/pdfcraft/releases/download/v${version}/pdfcraft-${version}-macos-universal.dmg";
      hash = "sha256-Jq7/9az1VkEbpxVYak4pkpBGam5FyZUMmLKAa5d6xWQ=";
    };
    x86_64-darwin = {
      url = "https://github.com/storytold/pdfcraft/releases/download/v${version}/pdfcraft-${version}-macos-universal.dmg";
      hash = "sha256-Jq7/9az1VkEbpxVYak4pkpBGam5FyZUMmLKAa5d6xWQ=";
    };
  };

  # The macOS CLI ships separately from the DMG.
  darwinCliSrc = fetchurl {
    url = "https://github.com/storytold/pdfcraft/releases/download/v${version}/pdfcraft-cli-${version}-macos-universal.zip";
    hash = "sha256-8HGDC/4dtlEXhylhMau6CKa6RQoYcdosEP57Y3cUG/Q=";
  };

  src = fetchurl sources.${stdenv.hostPlatform.system};
in

stdenv.mkDerivation (
  {
    pname = "pdfcraft";
    inherit version src;

    # The Linux release binaries are dynamically linked (gnu target), so
    # the interpreter and libgcc need rewriting for the Nix store.
    nativeBuildInputs =
      lib.optionals stdenv.hostPlatform.isLinux [
        autoPatchelfHook
        makeWrapper
      ]
      ++ lib.optionals stdenv.hostPlatform.isDarwin [
        undmg
        unzip
      ];
    buildInputs = lib.optionals stdenv.hostPlatform.isLinux [
      stdenv.cc.cc.lib
      wayland
      libxkbcommon
      vulkan-loader
    ];

    installPhase =
      if stdenv.hostPlatform.isDarwin then
        ''
          runHook preInstall
          mkdir -p $out/Applications $out/bin
          cp -a PdfCraft.app $out/Applications/
          ln -s ../Applications/PdfCraft.app/Contents/MacOS/PdfCraft $out/bin/pdfcraft
          unzip -q ${darwinCliSrc} -d cli
          install -Dm755 cli/*/pdfcraft-cli $out/bin/pdfcraft-cli
          runHook postInstall
        ''
      else
        ''
          install -Dm755 bin/pdfcraft $out/bin/pdfcraft
          install -Dm755 bin/pdfcraft-cli $out/bin/pdfcraft-cli
          # Upstream ships more than docs here, so this tree is not
          # optional: besides the .desktop entry, hicolor icons, MIME
          # packages and AppStream metadata, share/pdfcraft/models holds
          # the text-detection and text-recognition ONNX models the OCR
          # path loads at runtime (~12MB of the ~13MB total). Installing
          # only bin/ left PdfCraft out of the application launcher and
          # shipped it without its OCR models. Exec=pdfcraft is a bare
          # name resolved against PATH, so the entry needs no patching.
          cp -a share $out/
        '';

    # winit dlopens libwayland-client at runtime (likewise xkbcommon for
    # keyboard input and the Vulkan loader for wgpu rendering), so expose
    # them through the wrapper — autoPatchelfHook only sees linked libs.
    postFixup = lib.optionalString stdenv.hostPlatform.isLinux ''
      wrapProgram $out/bin/pdfcraft \
        --prefix LD_LIBRARY_PATH : "${
          lib.makeLibraryPath [
            wayland
            libxkbcommon
            vulkan-loader
          ]
        }"
      wrapProgram $out/bin/pdfcraft-cli \
        --prefix LD_LIBRARY_PATH : "${
          lib.makeLibraryPath [
            wayland
            libxkbcommon
            vulkan-loader
          ]
        }"
    '';

    meta = {
      description = "Open-source PDF reader and editor";
      homepage = "https://github.com/storytold/pdfcraft";
      license = with lib.licenses; [
        mit
        asl20
      ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      mainProgram = "pdfcraft";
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
