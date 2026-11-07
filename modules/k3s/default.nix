{ config, ... }:
{
  imports = [ ./gpu.nix ];

  services.k3s = {
    enable = true;
    role = "server";
    disable = [
      "traefik"
      "servicelb"
    ];
    # Keep the certificate-authenticated API on the administrative WireGuard network.
    extraFlags = [
      "--bind-address=${config.infra.currentHost.wg-admin}"
      "--advertise-address=${config.infra.currentHost.wg-admin}"
      "--node-ip=${config.infra.currentHost.wg-admin}"
      "--tls-san=${config.infra.currentHost.wg-admin}"
      "--tls-san=k3s.sjanglab.org"
    ];
  };
}
