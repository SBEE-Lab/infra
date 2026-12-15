{
  config,
  lib,
  pkgs,
  ...
}:
{
  environment.systemPackages = with pkgs.cudaPackages; [
    cudatoolkit
    cudnn
    cuda_cudart
  ];
  hardware.graphics.enable = true;
  # dc_565 does not support kernels newer than 6.13.
  hardware.nvidia.datacenter.enable = false;
  hardware.nvidia.package = config.boot.kernelPackages.nvidiaPackages.production;
  hardware.nvidia.open = true; # Required for driver versions >= 560
  systemd.services.nvidia-fabricmanager.enable = lib.mkForce false;

  # Add nvidia to videoDrivers to satisfy nvidia-container-toolkit assertion
  services.xserver.videoDrivers = [ "nvidia" ];

  virtualisation.docker.enable = true;
  hardware.nvidia-container-toolkit.enable = true;

  hardware.graphics.enable32Bit = false;
}
# psi runs CUDA services, not 32-bit desktop apps. Keeping this off avoids
# pulling i686 graphics drivers into every system build.
