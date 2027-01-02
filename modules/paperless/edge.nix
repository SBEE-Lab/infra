{ config, ... }:
let
  domain = "paperless.sjanglab.org";
in
{
  imports = [
    ../gatus/check.nix
  ];

  gatusCheck.pull = [
    {
      name = "Paperless (public edge)";
      url = "https://${domain}/accounts/login/";
      group = "apps";
    }
  ];

  services.nginx.commonHttpConfig = ''
    limit_req_zone $binary_remote_addr zone=paperless_login:10m rate=10r/m;
  '';

  services.nginx.virtualHosts.${domain} = {
    edge.backend = "tau";

    extraConfig = ''
      access_log /var/log/nginx/access-audit/paperless-edge.log nginx_access_json;
      client_max_body_size 256M;
    '';

    locations = {
      "/".proxyWebsockets = true;

      "~ ^/(accounts/|api/token/)" = {
        proxyPass = config.services.nginx.virtualHosts.${domain}.locations."/".proxyPass;
        recommendedProxySettings = true;
        extraConfig = ''
          limit_req zone=paperless_login burst=20 nodelay;
        '';
      };
    };
  };
}
