{ config, ... }:
let
  inherit (config.networking.sbee) currentHost;
  domain = "s3.sjanglab.org";
in
{
  imports = [ ../acme/sync.nix ];

  acmeSyncer.mkReceiver = [
    {
      inherit domain;
      user = "acme-sync-rustfs";
    }
  ];

  networking.hosts.${currentHost.wg-admin} = [ domain ];

  services.nginx = {
    enable = true;
    commonHttpConfig = ''
      map $http_host $rustfs_host {
        default "";
        ${domain} ${domain};
        ${domain}:443 ${domain}:443;
      }
    '';
    virtualHosts.${domain} = {
      forceSSL = true;
      extraConfig = ''
        if ($rustfs_host = "") { return 400; }
      '';
      sslCertificate = "/var/lib/acme/${domain}/fullchain.pem";
      sslCertificateKey = "/var/lib/acme/${domain}/key.pem";
      # The console port also serves S3; SigV4 needs the URI and this name's Host unchanged.
      locations."/" = {
        proxyPass = "http://127.0.0.1:9001";
        extraConfig = ''
          client_max_body_size 0;
          client_body_timeout 300s;
          send_timeout 300s;
          proxy_send_timeout 1800s;
          proxy_read_timeout 1800s;
          proxy_request_buffering off;
          proxy_buffering off;

          proxy_http_version 1.1;
          proxy_set_header Connection "";
          proxy_set_header Host $rustfs_host;
          proxy_set_header X-Forwarded-Proto $scheme;
        '';
      };
    };
  };

  networking.firewall.interfaces.wg-admin.allowedTCPPorts = [ 443 ];
}
