{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.infra) hosts currentHost others;

  label = domain: builtins.head (lib.splitString "." domain);
  syncUser = domain: "acme-sync-${label domain}";
  certDir = domain: "/var/lib/acme/${domain}";
  senderUnit = domain: vhost: "acme-sync-${label domain}-to-${vhost.edge.backend}";
  acmeSyncPubKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIO7mZ/UfOMpnrHaIigljsGWXCQAovWezdPpA3WQy1Qgu acme-sync@eta";

  vhosts = config.services.nginx.virtualHosts;
  edgeVhosts = lib.filterAttrs (_: vhost: vhost.edge != null) vhosts;
  senders = lib.filterAttrs (_: vhost: vhost.edge.backend != null) edgeVhosts;
  receivers = lib.filterAttrs (_: vhost: vhost.fromEdge) vhosts;
  realIpConfig =
    lib.concatMapStrings (host: "set_real_ip_from ${host.wg-admin};\n") (
      lib.filter (host: lib.elem "public-ip" host.tags) (lib.attrValues hosts)
    )
    + "real_ip_header X-Forwarded-For;\n";

  edgeOptions = {
    cert = lib.mkOption {
      type = lib.types.enum [
        "http01"
        "dns01"
      ];
      default = "http01";
      description = "ACME challenge. dns01 issues through Cloudflare when the name has no public HTTP endpoint on this host.";
    };
    backend = lib.mkOption {
      type = lib.types.nullOr (lib.types.enum (lib.attrNames others));
      default = null;
      description = "Host whose nginx serves this name over wg-admin. Proxies / there over TLS with the recommended proxy headers and syncs the certificate to it.";
    };
    group = lib.mkOption {
      type = lib.types.str;
      default = "nginx";
    };
    reloadServices = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
    };
  };

  vhostModule =
    { name, config, ... }:
    {
      options = {
        edge = lib.mkOption {
          type = lib.types.nullOr (lib.types.submodule { options = edgeOptions; });
          default = null;
          description = "Serve this name publicly from this host with a certificate issued here.";
        };
        fromEdge = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Serve this name over wg-admin with the certificate the edge host syncs here, taking the client address from the edge host's X-Forwarded-For.";
        };
      };

      config = lib.mkMerge [
        (lib.mkIf (config.edge != null) {
          forceSSL = true;
          enableACME = config.edge.cert == "http01";
          useACMEHost = lib.mkIf (config.edge.cert == "dns01") name;
        })
        (lib.mkIf (config.edge != null && config.edge.backend != null) {
          locations."/" = {
            proxyPass = "https://${hosts.${config.edge.backend}.wg-admin}";
            recommendedProxySettings = lib.mkDefault true;
          };
          extraConfig = ''
            proxy_ssl_server_name on;
            proxy_ssl_name ${name};
          '';
        })
        (lib.mkIf config.fromEdge {
          forceSSL = true;
          sslCertificate = "${certDir name}/fullchain.pem";
          sslCertificateKey = "${certDir name}/key.pem";
          extraConfig = lib.mkBefore realIpConfig;
        })
      ];
    };
in
{
  options.services.nginx.virtualHosts = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule vhostModule);
  };

  config = lib.mkMerge [
    {
      assertions =
        lib.mapAttrsToList (domain: _: {
          assertion = lib.elem "public-ip" currentHost.tags;
          message = "nginx vhost ${domain} sets edge on ${config.networking.hostName}, which has no public-ip tag";
        }) edgeVhosts
        ++ lib.mapAttrsToList (domain: vhost: {
          assertion = !vhost.fromEdge;
          message = "nginx vhost ${domain} sets both edge and fromEdge";
        }) edgeVhosts;

      security.acme.certs = lib.mapAttrs (
        domain: vhost:
        {
          inherit (vhost.edge) group reloadServices;
        }
        // lib.optionalAttrs (vhost.edge.cert == "dns01") {
          inherit domain;
          dnsProvider = "cloudflare";
          # Certificate-only services have no public HTTP challenge endpoint.
          dnsResolver = "8.8.8.8:53";
          environmentFile = config.sops.secrets.cloudflare-credentials.path;
          webroot = null;
        }
        // lib.optionalAttrs (vhost.edge.backend != null) {
          postRun = ''
            ${pkgs.systemd}/bin/systemctl start --no-block ${senderUnit domain vhost}.service || true
          '';
        }
      ) edgeVhosts;

      systemd.services =
        lib.mapAttrs' (
          domain: vhost:
          let
            remote = hosts.${vhost.edge.backend}.wg-admin;
          in
          lib.nameValuePair (senderUnit domain vhost) {
            description = "Sync ${domain} certificate to ${vhost.edge.backend}";
            serviceConfig = {
              Type = "oneshot";
              User = "acme";
              ExecStart = pkgs.writeShellScript "sync-${senderUnit domain vhost}" ''
                ${pkgs.rsync}/bin/rsync \
                  -e "${pkgs.openssh}/bin/ssh -i ${config.sops.secrets.acme-sync-ssh-key.path} -p 10022 -o StrictHostKeyChecking=accept-new" \
                  -avz --chmod=D750,F640 \
                  ${certDir domain}/ \
                  ${syncUser domain}@${remote}:${certDir domain}/
              '';
            };
            after = [ "network-online.target" ];
            wants = [ "network-online.target" ];
          }
        ) senders
        // lib.mapAttrs' (
          domain: _:
          lib.nameValuePair "${syncUser domain}-reload-nginx" {
            description = "Reload nginx after certificate sync for ${domain}";
            serviceConfig = {
              Type = "oneshot";
              ExecStart = "${pkgs.systemd}/bin/systemctl reload nginx";
            };
          }
        ) receivers;

      systemd.timers = lib.mapAttrs' (
        domain: vhost:
        lib.nameValuePair (senderUnit domain vhost) {
          description = "Periodically sync ${domain} certificate to ${vhost.edge.backend}";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "5min";
            OnUnitActiveSec = "12h";
            RandomizedDelaySec = "30min";
            Persistent = true;
            Unit = "${senderUnit domain vhost}.service";
          };
        }
      ) senders;

      systemd.paths = lib.mapAttrs' (
        domain: _:
        lib.nameValuePair "${syncUser domain}-watch" {
          wantedBy = [ "multi-user.target" ];
          pathConfig = {
            PathChanged = "${certDir domain}/fullchain.pem";
            Unit = "${syncUser domain}-reload-nginx.service";
          };
        }
      ) receivers;

      users.users = lib.mapAttrs' (
        domain: _:
        lib.nameValuePair (syncUser domain) {
          isSystemUser = true;
          group = syncUser domain;
          home = certDir domain;
          shell = pkgs.bashInteractive;
          openssh.authorizedKeys.keys = [ acmeSyncPubKey ];
        }
      ) receivers;

      users.groups = lib.mapAttrs' (
        domain: _: lib.nameValuePair (syncUser domain) { members = [ "nginx" ]; }
      ) receivers;
    }

    (lib.mkIf (receivers != { }) {
      systemd.services.nginx.serviceConfig.SupplementaryGroups = lib.mapAttrsToList (
        domain: _: syncUser domain
      ) receivers;

      # tmpfiles refuses a directory owned by another user under acme's /var/lib/acme.
      systemd.services.acme-sync-own = {
        description = "Hand synced certificates to their sync users";
        wantedBy = [
          "multi-user.target"
          "nginx.service"
        ];
        before = [ "nginx.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = lib.concatMapStrings (domain: ''
          install -d -m 0750 -o ${syncUser domain} -g ${syncUser domain} ${certDir domain}
          chown -R ${syncUser domain}:${syncUser domain} ${certDir domain}
        '') (lib.attrNames receivers);
      };

      networking.firewall.interfaces.wg-admin.allowedTCPPorts = [ 443 ];
    })
  ];
}
