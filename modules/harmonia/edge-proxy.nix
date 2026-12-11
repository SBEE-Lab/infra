{ config, ... }:
let
  domain = "cache.sjanglab.org";
  inherit (config.networking.sbee) hosts;
in
{
  services.sbee.nginx.localCertificates.${domain} = { };
  services.nginx.virtualHosts.${domain} = {
    forceSSL = true;
    useACMEHost = domain;
    locations = {
      "/".return = "404";
      "~ ^/(nix-cache-info$|[a-z0-9]+\\.narinfo$|nar/)" = {
        proxyPass = "http://${hosts.psi.wg-admin}";
        extraConfig = ''
          limit_except GET { deny all; }
          proxy_set_header Host ${domain};
          proxy_buffering off;
          proxy_connect_timeout 3s;
        '';
      };
    };
  };
}
