{ lib, fetchurl }:
let
  version = "0.20.1";
in
fetchurl {
  pname = "nvidia-device-plugin";
  inherit version;
  url = "https://github.com/NVIDIA/k8s-device-plugin/releases/download/v${version}/nvidia-device-plugin-${version}.tgz";
  hash = "sha256-twUULwOsF5Br/PrOkxni97mlcNKvfwTyMlJyPOLAu44=";
  meta = {
    description = "Helm chart of the NVIDIA device plugin for Kubernetes";
    homepage = "https://github.com/NVIDIA/k8s-device-plugin";
    license = lib.licenses.asl20;
  };
}
