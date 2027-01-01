{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
}:
buildNpmPackage (finalAttrs: {
  pname = "zui";
  # The release Makefile of the packaged zot selects this tag as ZUI_VERSION.
  version = "commit-ce3819c";
  src = fetchFromGitHub {
    owner = "project-zot";
    repo = "zui";
    tag = finalAttrs.version;
    hash = "sha256-FwqpghOsuSLRsJN/d7uxO1Tp8RGPZompkdQAdtPeenc=";
  };
  npmDepsHash = "sha256-gcO5P5VRkOGfv6HmdONyXO8kHmC6ZsF+rn6vP+WYR8I=";
  installPhase = ''
    runHook preInstall
    cp -r build $out
    runHook postInstall
  '';
  meta = {
    description = "Web UI for the zot OCI registry";
    homepage = "https://github.com/project-zot/zui";
    license = lib.licenses.asl20;
  };
})
