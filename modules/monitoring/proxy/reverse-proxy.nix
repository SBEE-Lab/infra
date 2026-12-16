{
  config,
  ...
}:
let
  inherit (config.infra) hosts;
  authentikAuth = import ../../authentik/nginx-locations.nix { inherit hosts; };
  loggingDomain = "logging.sjanglab.org";
in
{
  services.nginx = {
    enable = true;

    virtualHosts.${loggingDomain} = {
      fromEdge = true;
      extraConfig = ''
        access_log /var/log/nginx/access-audit/grafana.log nginx_access_json;
      '';

      locations = authentikAuth.locations // {
        "/" = {
          proxyPass = "http://127.0.0.1:3000";
          recommendedProxySettings = true;
          extraConfig = authentikAuth.protectLocation;
        };
        "/api/live/" = {
          proxyPass = "http://127.0.0.1:3000";
          proxyWebsockets = true;
          recommendedProxySettings = true;
          extraConfig = authentikAuth.protectLocation;
        };
        "= /alertmanager" = {
          return = "301 /alertmanager/";
        };
        "/alertmanager/" = {
          proxyPass = "http://127.0.0.1:9093";
          recommendedProxySettings = true;
          extraConfig = authentikAuth.protectLocation;
        };
        "= /prometheus" = {
          return = "301 /prometheus/";
        };
        "/prometheus/" = {
          proxyPass = "http://127.0.0.1:9090/";
          recommendedProxySettings = true;
          extraConfig = authentikAuth.protectLocation;
        };
      };
    };
  };
}
