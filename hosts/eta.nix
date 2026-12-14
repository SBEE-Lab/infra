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
        http_health = {
          prober = "http";
          timeout = "10s";
          http = {
            preferred_ip_protocol = "ip4";
            follow_redirects = false;
            fail_if_not_ssl = true;
            valid_status_codes = [
              200
              204
            ];
          };
        };
        http_2xx_or_redirect = {
          prober = "http";
          timeout = "10s";
          http = {
            preferred_ip_protocol = "ip4";
            follow_redirects = false;
            fail_if_ssl = false;
            fail_if_not_ssl = true;
            valid_status_codes = [
              200
              204
              301
              302
              303
              307
              308
            ];
          };
        };
        tcp_connect = {
          prober = "tcp";
          timeout = "5s";
          tcp.preferred_ip_protocol = "ip4";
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
    ../modules/headscale
    ../modules/authentik
    ../modules/stalwart
    ../modules/vaultwarden
    ./eta/restic
    ../modules/buildbot/edge-proxy.nix
    ../modules/gitea-mq
    ../modules/container-registry/edge-proxy.nix
    ../modules/rustfs/edge-proxy.nix
    ../modules/nginx/edge.nix
    ../modules/harmonia/edge-proxy.nix
    ../modules/uptermd
    ../modules/gatus
    ../modules/monitoring/vector
    ../modules/monitoring/proxy/edge.nix
    ../modules/monitoring/exporters/systemd-status.nix
    ../modules/n8n/reverse-proxy.nix
    ../modules/nextcloud/reverse-proxy.nix
    ../modules/paperless/reverse-proxy.nix
    ../modules/acme/sync.nix
  ];

  acmeSyncer.mkSender = [
    {
      domain = "cloud.sjanglab.org";
      serviceName = "acme-sync-to-tau";
      remoteHost = hosts.tau.wg-admin;
    }
    {
      domain = "logging.sjanglab.org";
      serviceName = "acme-sync-logging-to-rho";
      remoteUser = "acme-sync-logging";
      remoteHost = hosts.rho.wg-admin;
    }
    {
      domain = "vault.sjanglab.org";
      serviceName = "acme-sync-vaultwarden-to-tau";
      remoteUser = "acme-sync-vaultwarden";
      remoteHost = hosts.tau.wg-admin;
    }
    {
      domain = "paperless.sjanglab.org";
      serviceName = "acme-sync-paperless-to-tau";
      remoteUser = "acme-sync-paperless";
      remoteHost = hosts.tau.wg-admin;
    }
  ];

  disko.rootDisk = "/dev/vda";

  # ACME certificates for internal services

  services.sbee.nginx.localCertificates = {
    "vault.sjanglab.org".group = "acme";
  };

  networking.hostName = "eta";

  services.sbee.nginx.streamProxies.k3s = {
    listenPort = 6443;
    upstreamHost = hosts.psi.wg-admin;
    upstreamPort = 6443;
  };

  services.sbee.systemdStatusExporter.enable = true;

  services.prometheus.exporters.blackbox = {
    enable = true;
    listenAddress = wgAdminAddr;
    port = 9115;
    configFile = blackboxConfig;
  };

  networking.firewall.interfaces."wg-admin".allowedTCPPorts = [
    9115 # blackbox exporter
  ];

  system.stateVersion = "25.05";
}
