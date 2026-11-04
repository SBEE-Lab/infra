{
  lib,
  rust_1_100,
  stdenvNoCC,
  fetchFromGitHub,
  fetchPnpmDeps,
  fetchpatch2,
  nodejs_26,
  pnpm_12,
  pnpmConfigHook,
  aws-lc,
  cmake,
  perl,
  pkg-config,
  rust-jemalloc-sys-unprefixed,
  sqlite,
  versionCheckHook,
  zstd,
}:

rust_1_100.packages.stable.rustPlatform.buildRustPackage (finalAttrs: {
  pname = "agentgateway";
  version = "1.9.0";

  __structuredAttrs = true;

  src = fetchFromGitHub {
    owner = "agentgateway";
    repo = "agentgateway";
    tag = "v${finalAttrs.version}";
    hash = "sha256-m9Iw49t2e7Zwb6CRUTUta84BKeKh52RTVnRSqa4X7cg=";
  };

  # Upstream requires Rust 1.101. Drop this once nixpkgs has it.
  cargoPatches = [
    (fetchpatch2 {
      name = "revert-rust-1.101.patch";
      url = "https://github.com/agentgateway/agentgateway/commit/0d2b59303052b6c93e11b19935b5f1e9ebfbd645.patch?full_index=1";
      revert = true;
      hash = "sha256-eoUSdjgZn73LgEenCpXPmimYbyJfT6DThczp4tgzepQ=";
    })
  ];
  cargoHash = "sha256-sU9XFmiSRDbvBxE3lRizG3TBp7BqMtvf3W1MJan2LBs=";

  frontend = stdenvNoCC.mkDerivation (uiAttrs: {
    pname = "${finalAttrs.pname}-ui";
    inherit (finalAttrs) version src;

    # Schema generation reads ../schema from the full source archive.
    sourceRoot = "${uiAttrs.src.name}/ui";

    pnpmDeps = fetchPnpmDeps {
      inherit (uiAttrs)
        pname
        version
        src
        sourceRoot
        ;
      pnpm = pnpm_12;
      fetcherVersion = 4;
      hash = "sha256-70UHuxUikAer2FkQx1OSBQRtz5UAJu5pTv9bpOt40Ys=";
    };

    nativeBuildInputs = [
      nodejs_26
      pnpm_12
      pnpmConfigHook
    ];

    buildPhase = ''
      runHook preBuild
      pnpm build
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      mkdir -p "$out/share/agentgateway/ui"
      cp -r dist/. "$out/share/agentgateway/ui/"
      runHook postInstall
    '';
  });

  cargoBuildFlags = [
    "--package"
    "agentgateway-app"
  ];
  cargoTestFlags = [
    "--package"
    "agentgateway"
    "--lib"
  ];
  buildFeatures = [ "agentgateway-app/ui" ];
  # checkFeatures defaults to buildFeatures, and the agentgateway crate has no ui feature.
  checkFeatures = [ ];

  checkFlags = [
    "config::tests::"
    "http::route::tests::"
  ];
  dontUseCargoParallelTests = true;

  nativeBuildInputs = [
    cmake
    perl
    pkg-config
  ];
  # nixpkgs' cargo hook makes the crates of these libraries link the system copy.
  buildInputs = [
    aws-lc
    rust-jemalloc-sys-unprefixed
    sqlite
    zstd
  ];
  dontUseCmakeConfigure = true;

  env = {
    VERSION = finalAttrs.version;
    GIT_REVISION = finalAttrs.src.tag;
  };

  postPatch = ''
    patchShebangs tools/report_build_info.sh
  '';

  preBuild = ''
    mkdir -p ui/dist
    cp -r ${finalAttrs.frontend}/share/agentgateway/ui/. ui/dist/
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [ versionCheckHook ];
  versionCheckProgramArg = [ "-V" ];
  postInstallCheck = ''
    "$out/bin/agentgateway" --validate-only --config \
      '{"binds":[{"port":18080,"listeners":[{"routes":[{"policies":{"directResponse":{"status":200,"body":"ok"}}}]}]}]}'
  '';

  meta = {
    description = "Gateway for LLM, MCP, and A2A traffic";
    homepage = "https://agentgateway.dev";
    changelog = "https://github.com/agentgateway/agentgateway/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.asl20;
    mainProgram = "agentgateway";
    platforms = [
      "aarch64-darwin"
      "x86_64-linux"
      "aarch64-linux"
    ];
  };
})
