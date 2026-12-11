{ config, pkgs, ... }:
let
  domain = "cache.sjanglab.org";
  origin = "cache-r2.sjanglab.org";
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
          proxy_intercept_errors on;
          error_page 404 500 502 503 504 = @legacy;
        '';
      };
      "@legacy" = {
        proxyPass = "https://${origin}";
        extraConfig = ''
          proxy_set_header Host ${origin};
          proxy_ssl_server_name on;
          proxy_ssl_verify on;
          proxy_ssl_trusted_certificate ${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt;
          proxy_buffering off;
        '';
      };
    };
  };
}
