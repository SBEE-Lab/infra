# Public Paperless reverse proxy for eta.
#
# Paperless signs people in through Authentik itself, so this edge adds no forward auth
# and API tokens keep working. Tailnet users resolve the name to tau through Headscale split DNS.
{ config, ... }:
let
  inherit (config.networking.sbee) hosts;
  domain = "paperless.sjanglab.org";
  upstream = "https://${hosts.tau.wg-admin}";
  proxyHeaders = ''
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
  '';
in
{
  services.sbee.nginx.edgeVhosts.${domain} = { };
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
    extraConfig = ''
      access_log /var/log/nginx/access-audit/paperless-edge.log nginx_access_json;
      client_max_body_size 256M;
    '';

    locations = {
      "/" = {
        proxyPass = upstream;
        proxyWebsockets = true;
        extraConfig = proxyHeaders;
      };

      "~ ^/(accounts/|api/token/)" = {
        proxyPass = upstream;
        extraConfig = proxyHeaders + ''
          limit_req zone=paperless_login burst=20 nodelay;
        '';
      };
    };
  };
}
