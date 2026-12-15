{ config, pkgs, ... }:
let
  inherit (config.networking.sbee) hosts;
  wgAdminAddr = config.networking.sbee.currentHost.wg-admin;

  blackboxConfig = pkgs.writeText "blackbox.yml" (
    builtins.toJSON {
      modules = {
        http_2xx = {
          prober = "http";
          timeout = "10s";
          http = {
            preferred_ip_protocol = "ip4";
            follow_redirects = true;
            fail_if_ssl = false;
            fail_if_not_ssl = true;
          };
        };
        icmp = {
          prober = "icmp";
          timeout = "5s";
          icmp.preferred_ip_protocol = "ip4";
        };
      };
    }
  );
in
{
  imports = [
    ../modules/nix-grpc-store/edge-proxy.nix
    ../modules/neko/edge.nix
    ../modules/hardware/vultr-vms.nix
    ../modules/disko/ext4-root.nix
    ../modules/authentik
    ../modules/stalwart
    ../modules/vaultwarden
    ../modules/vaultwarden/edge.nix
    ./eta/restic
    ../modules/buildbot/edge-proxy.nix
    ../modules/gitea-mq
    ../modules/container-registry/edge-proxy.nix
    ../modules/rustfs/edge-proxy.nix
    ../modules/nginx/edge.nix
    ../modules/harmonia/edge-proxy.nix
    ../modules/gatus
    ../modules/monitoring/vector
    ../modules/monitoring/proxy/edge.nix
    ../modules/monitoring/exporters/systemd-status.nix
    ../modules/nextcloud/reverse-proxy.nix
  ];

  disko.rootDisk = "/dev/vda";

  networking.hostName = "eta";

  services.nginx.streamConfig = ''
    upstream k3s {
      server ${hosts.psi.wg-admin}:6443;
    }

    server {
      listen 6443;
      proxy_connect_timeout 5s;
      proxy_timeout 1h;
      proxy_socket_keepalive on;
      proxy_pass k3s;
    }
  '';

  networking.firewall.allowedTCPPorts = [ 6443 ];

  services.sbee.systemdStatusExporter.enable = true;

  services.prometheus.exporters.blackbox = {
    enable = true;
    listenAddress = wgAdminAddr;
    port = 9115;
    configFile = blackboxConfig;
  };

  networking.firewall.interfaces."wg-admin".allowedTCPPorts = [
    config.services.prometheus.exporters.blackbox.port
  ];

  system.stateVersion = "25.05";
}
