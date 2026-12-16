{ config, lib, ... }:
let
  inherit (config.networking.sbee) hosts;
  authentikAuth = import ../authentik/nginx-locations.nix { inherit hosts; };
  domain = "status.sjanglab.org";
  port = 8081;
  systemCollector = hosts.rho.wg-admin;
  cfg = config.gatusCheck;
  monitoringSecretsText = builtins.readFile ../monitoring/secrets.yaml;
  hasAlertmanagerSecrets = lib.all (name: lib.hasInfix "${name}:" monitoringSecretsText) [
    "alertmanager-bridge-token"
    "alertmanager-healthchecks-ping-url"
  ];
in
{
  imports = [
    ./check.nix
    ../monitoring/audit/nginx-access-logs.nix
  ];

  services.sbee.nginx.edgeVhosts.${domain} = { };

  services.nginx.virtualHosts.${domain} = {
    extraConfig = ''
      access_log /var/log/nginx/access-audit/gatus.log nginx_access_json;
    '';

    locations = authentikAuth.locations // {
      "/" = {
        proxyPass = "http://127.0.0.1:${toString port}";
        proxyWebsockets = true;
        extraConfig = authentikAuth.protectLocation;
      };

      # Hosts push results over wg-admin; the public edge never accepts them.
      "~ ^/api/v1/endpoints/[^/]+/external$".return = "404";
    };
  };

  gatusCheck.pull = [
    {
      name = "Binary cache";
      group = "cache";
      url = "https://cache.sjanglab.org/nix-cache-info";
    }
  ];

  gatusCheck.push = [
    {
      name = "Gatus";
      group = "monitoring";
      url = "http://127.0.0.1:${toString port}/health";
    }
  ];

  services.gatus = {
    enable = true;
    environmentFile = config.sops.secrets.gatus-env.path;
    settings = {
      web = {
        address = "0.0.0.0";
        inherit port;
      };
      metrics = true;

      storage = {
        type = "sqlite";
        path = "/var/lib/gatus/gatus.sqlite";
        caching = true;
        maximum-number-of-results = 720;
        maximum-number-of-events = 200;
      };

      ui.default-sort-by = "group";

      endpoints = map (ep: {
        inherit (ep)
          name
          url
          group
          interval
          ;
        conditions =
          ep.conditions ++ lib.optional (lib.hasPrefix "https://" ep.url) "[CERTIFICATE_EXPIRATION] > 168h";
      }) cfg.pull;

      external-endpoints =
        # External endpoints: each remote host pushes its own health status
        # Cannot be auto-collected from gatusCheck.push (cross-host boundary)
        # Token interpolated from environmentFile at runtime
        let
          mkExtEndpoint = name: group: {
            inherit name group;
            token = "\${GATUS_EXTERNAL_TOKEN}";
            heartbeat.interval = "15m";
          };
        in
        [
          (mkExtEndpoint "Nixbot" "ci")
          # psi
          (mkExtEndpoint "Harmonia" "cache")
          (mkExtEndpoint "vLLM" "ai")
          (mkExtEndpoint "Nextcloud" "apps")
          # tau
          (mkExtEndpoint "Gatus" "monitoring")
          # rho
          (mkExtEndpoint "Grafana" "monitoring")
          (mkExtEndpoint "Prometheus" "monitoring")
          (mkExtEndpoint "Loki" "monitoring")
        ]
        ++ lib.optional hasAlertmanagerSecrets (mkExtEndpoint "Alertmanager" "monitoring")
        ++ [
          (mkExtEndpoint "PostgreSQL primary rho" "platform")
          (mkExtEndpoint "PostgreSQL replica tau" "platform")
          (mkExtEndpoint "Slack group sync" "platform")
          # eta
        ];
    };
  };

  sops.secrets.gatus-env = {
    sopsFile = ./secrets.yaml;
  };

  services.vector.settings = {
    sources.gatus_metrics = {
      type = "prometheus_scrape";
      endpoints = [ "http://127.0.0.1:${toString port}/metrics" ];
      scrape_interval_secs = 60;
    };
    sinks.gatus_metrics_remote = lib.mkIf (config.networking.hostName != "rho") (
      lib.sbee.monitoring.mkVectorRemoteWriteSink {
        input = "gatus_metrics";
        endpoint = "http://${systemCollector}:9090/api/v1/write";
      }
    );
  };

  networking.firewall.interfaces.wg-admin.allowedTCPPorts = [ port ];
}
