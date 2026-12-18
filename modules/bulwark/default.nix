{
  config,
  lib,
  pkgs,
  ...
}:
let
  domain = "mail.sjanglab.org";
  stalwartDomain = "stalwart.sjanglab.org";
  stalwartProxyPass = "http://127.0.0.1:8082";
  stalwartProxyExtraConfig = ''
    proxy_set_header Host ${stalwartDomain};
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
  '';
  stalwartProxyLocation = {
    proxyPass = stalwartProxyPass;
    extraConfig = stalwartProxyExtraConfig;
    recommendedProxySettings = false;
  };

  plugins = [
    {
      package = pkgs.bulwark-plugins.external-link-warning;
      config.trustedDomains = "sjanglab.org";
    }
    {
      package = pkgs.bulwark-plugins.external-mail-warning;
      config.safeDomains = "sjanglab.org";
    }
  ];

  # services.bulwark.plugins reads each manifest during evaluation; drop after NixOS/nixpkgs#561326.
  pluginDirectory = pkgs.runCommand "bulwark-plugins" { nativeBuildInputs = [ pkgs.jq ]; } ''
    mkdir -p "$out/config"
    ${lib.concatMapStringsSep "\n" (plugin: ''
      jq --arg hash "$(sha256sum ${plugin.package}/index.js | cut -d' ' -f1)" \
        '. + { enabled: true, forceEnabled: true, bundleHash: $hash }' \
        ${plugin.package}/manifest.json > "${plugin.package.pluginName}.json"
      ln -s ${plugin.package}/index.js "$out/${plugin.package.pluginName}.js"
      ln -s ${(pkgs.formats.json { }).generate "${plugin.package.pluginName}.json" plugin.config} \
        "$out/config/${plugin.package.pluginName}.json"
    '') plugins}
    jq -s '{ plugins: . }' ${
      lib.concatMapStringsSep " " (plugin: "${plugin.package.pluginName}.json") plugins
    } > "$out/registry.json"
  '';

  adminConfigDir = config.systemd.services.bulwark.environment.ADMIN_CONFIG_DIR;
in
{
  services.bulwark = {
    enable = true;
    # Next proxies its locale rewrites over TLS when bound to any host but localhost.
    hostname = "localhost";
    updateCheck.enabled = false;

    settings = {
      # nginx proxies Stalwart's JMAP and DAV paths on this origin.
      jmapServerUrl = "https://${domain}";
      sessionSecretFile = config.sops.secrets.bulwark-session-secret.path;
      pluginSigningKeyFile = config.sops.secrets.bulwark-plugin-signing-key.path;
      settingsSyncEnabled = true;

      oauth = {
        enabled = true;
        only = true;
        clientId = "bulwark";
        clientSecretFile = config.sops.secrets.bulwark-oidc-client-secret.path;
        issuerUrl = "https://auth.sjanglab.org/application/o/bulwark/";
        # mail carries mail_name; app passwords need security and the other three to cover the account's permissions.
        scopes = lib.concatStringsSep " " [
          "openid"
          "email"
          "profile"
          "offline_access"
          "urn:ietf:params:oauth:scope:mail"
          "urn:ietf:params:oauth:scope:contacts"
          "urn:ietf:params:oauth:scope:calendars"
          "urn:ietf:params:oauth:scope:files"
          "urn:stalwart:oauth:scope:security"
        ];
      };
    };

    policies.forceEnabledPlugins = map (plugin: plugin.package.pluginName) plugins;
  };

  services.nginx.virtualHosts.${domain} = {
    edge = { };
    locations = {
      "/" = {
        proxyPass = "http://[::1]:${toString config.services.bulwark.port}";
        proxyWebsockets = true;
        recommendedProxySettings = true;
      };
      "= /.well-known/caldav" = stalwartProxyLocation;
      "= /.well-known/carddav" = stalwartProxyLocation;
      "= /.well-known/jmap" = stalwartProxyLocation // {
        proxyPass = "${stalwartProxyPass}/jmap/session";
        extraConfig = stalwartProxyExtraConfig + ''
          proxy_set_header Accept-Encoding "";
          sub_filter "https://${stalwartDomain}/" "https://${domain}/";
          sub_filter "wss://${stalwartDomain}/" "wss://${domain}/";
          sub_filter_once off;
          sub_filter_types application/json;
        '';
      };
      "/dav/" = stalwartProxyLocation;
      "/jmap/" = stalwartProxyLocation // {
        proxyWebsockets = true;
        extraConfig = stalwartProxyExtraConfig + ''
          client_max_body_size 50M;
          proxy_read_timeout 3600s;
          proxy_send_timeout 3600s;
        '';
      };
    };
  };

  systemd.services.bulwark = {
    # The module signs only its own plugins and turns plugins off when it has none.
    preStart = lib.mkAfter ''
      cd ${adminConfigDir}
      rm -rf plugins plugin-config
      cp --no-preserve=mode -r ${pluginDirectory} plugins
      ln -s ${pluginDirectory}/config plugin-config
      for js in plugins/*.js; do
        ${lib.getExe pkgs.openssl} pkeyutl -sign -rawin -in "$js" \
          -inkey "$CREDENTIALS_DIRECTORY/settings_pluginSigningKeyFile" \
          | ${lib.getExe pkgs.openssl} enc -base64 > "''${js%.js}.sig"
      done
      policy=$(readlink policy.json)
      rm policy.json
      ${lib.getExe pkgs.jq} '.features.pluginsEnabled = true' "$policy" > policy.json
    '';
    # The module points Bulwark at the key's source path, which only root can read.
    environment.PLUGIN_SIGNING_KEY_FILE = lib.mkForce "/run/credentials/bulwark.service/settings_pluginSigningKeyFile";
    serviceConfig = {
      # Port 3000 needs no capability.
      AmbientCapabilities = lib.mkForce [ "" ];
      CapabilityBoundingSet = lib.mkForce [ "" ];
      StateDirectoryMode = "0700";
      UMask = "0077";
      Restart = "on-failure";
      RestartSec = "5s";
      MemoryHigh = "256M";
      MemoryMax = "512M";
    };
  };

  sops.secrets = {
    bulwark-session-secret = {
      sopsFile = ./secrets.yaml;
      restartUnits = [ "bulwark.service" ];
    };
    bulwark-plugin-signing-key = {
      sopsFile = ./secrets.yaml;
      restartUnits = [ "bulwark.service" ];
    };
    bulwark-oidc-client-secret = {
      sopsFile = ../../terraform/authentik/bulwark-secrets.yaml;
      key = "BULWARK_OIDC_CLIENT_SECRET";
      restartUnits = [ "bulwark.service" ];
    };
  };
}
