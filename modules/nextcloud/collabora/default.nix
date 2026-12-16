{ config, ... }:
let
  domain = config.services.nextcloud.hostName;
  port = 9980;
in
{
  imports = [
    ./fonts.nix
    ./spreadsheet-template.nix
  ];

  services.collabora-online = {
    enable = true;
    inherit port;
    settings = {
      server_name = domain;
      storage.wopi."@allow" = true;
      ssl = {
        enable = false;
        termination = true;
      };
      net.post_allow.host = [
        "127\\.0\\.0\\.1"
        "::1"
      ];
    };
    aliasGroups = [
      {
        host = "https://${domain}:443";
      }
    ];
  };

  services.nginx.virtualHosts.${domain}.locations = {
    "^~ /browser" = {
      proxyPass = "http://127.0.0.1:${toString port}";
      proxyWebsockets = true;
    };
    "^~ /hosting/discovery" = {
      proxyPass = "http://127.0.0.1:${toString port}";
    };
    "^~ /hosting/capabilities" = {
      proxyPass = "http://127.0.0.1:${toString port}";
    };
    # Must use ^~ to prevent Nextcloud's static file regex from intercepting
    "^~ /cool/" = {
      proxyPass = "http://127.0.0.1:${toString port}";
      proxyWebsockets = true;
    };
  };
}
