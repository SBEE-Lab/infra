{ config, ... }:
let
  domain = "cloud.sjanglab.org";
  proxyConfig = ''
    proxy_set_header X-Forwarded-Ssl on;

    proxy_request_buffering off;
    proxy_read_timeout 3600s;
    proxy_send_timeout 3600s;
  '';
in
{
  imports = [
    ../gatus/check.nix
  ];

  gatusCheck.pull = [
    {
      name = "Nextcloud (public edge)";
      url = "https://${domain}/status.php";
      group = "apps";
      conditions = [
        "[STATUS] == 200"
        "[BODY].needsDbUpgrade == false"
      ];
    }
  ];

  services.nginx.commonHttpConfig = ''
    limit_req_zone $binary_remote_addr zone=nextcloud_login:10m rate=10r/m;
  '';

  services.nginx.virtualHosts.${domain} = {
    edge.backend = "tau";

    extraConfig = ''
      access_log /var/log/nginx/access-audit/nextcloud-edge.log nginx_access_json;

      # Nextcloud handles large uploads through chunking, but direct uploads and
      # WebDAV clients still need a generous edge limit.
      client_max_body_size 10G;

      client_body_timeout 300s;
      client_header_timeout 60s;
      keepalive_timeout 75s;
    '';

    locations = {
      "/" = {
        proxyWebsockets = true;
        extraConfig = proxyConfig;
      };

      "~ ^/(login|index\\.php/login)$" = {
        proxyPass = config.services.nginx.virtualHosts.${domain}.locations."/".proxyPass;
        proxyWebsockets = true;
        recommendedProxySettings = true;
        extraConfig = proxyConfig + ''
          limit_req zone=nextcloud_login burst=20 nodelay;
        '';
      };
    };
  };
}
