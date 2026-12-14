{ config, ... }:
let
  domain = "vault.sjanglab.org";
  upstream = "http://127.0.0.1:${toString config.services.vaultwarden.config.ROCKET_PORT}";
in
{
  services.sbee.nginx.edgeVhosts.${domain} = { };
  imports = [
    ../monitoring/audit/nginx-access-logs.nix
    ../gatus/check.nix
  ];

  gatusCheck.pull = [
    {
      name = "Vaultwarden (public edge)";
      url = "https://${domain}/alive";
      group = "apps";
    }
  ];

  services.nginx.virtualHosts.${domain} = {
    extraConfig = ''
      access_log /var/log/nginx/access-audit/vaultwarden-edge.log nginx_access_json;
    '';

    locations = {
      "/" = {
        proxyPass = upstream;
        proxyWebsockets = true;
        extraConfig = ''
          proxy_set_header Host $host;
          proxy_set_header X-Real-IP $remote_addr;
          proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
          proxy_set_header X-Forwarded-Proto $scheme;
        '';
      };

      "= /admin".return = "404";
      "^~ /admin/".return = "404";
    };
  };
}
