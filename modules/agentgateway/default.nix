{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib)
    mapAttrsToList
    mkDefault
    mkEnableOption
    mkIf
    mkOption
    types
    ;

  cfg = config.services.agentgateway;
  format = pkgs.formats.yaml { };

  credentialsDir = "/run/credentials/agentgateway.service";
  runtimeDir = "/run/agentgateway";

  # `--validate-only` reads the files that the config references.
  configFile =
    pkgs.runCommand "agentgateway.yaml"
      {
        config = format.generate "agentgateway-unchecked.yaml" cfg.settings;
        credentialNames = lib.attrNames cfg.credentials;
      }
      ''
        mkdir credentials
        for name in $credentialNames; do
          echo placeholder > "credentials/$name"
        done
        sed "s|${credentialsDir}/|$PWD/credentials/|g" "$config" > check.yaml
        ${cfg.package}/bin/agentgateway --validate-only --file check.yaml
        cp "$config" "$out"
      '';
in
{
  options.services.agentgateway = {
    enable = mkEnableOption "agentgateway, a gateway for LLM, MCP, and A2A traffic";

    package = mkOption {
      type = types.package;
      default = pkgs.callPackage ../../packages/agentgateway { };
      defaultText = lib.literalExpression "pkgs.callPackage ../../packages/agentgateway { }";
      description = "agentgateway package to run.";
    };

    settings = mkOption {
      inherit (format) type;
      default = { };
      description = ''
        agentgateway configuration, written to YAML as-is. See the upstream
        `schema/config.md` for the available fields. Reference secrets by file
        through {option}`services.agentgateway.credentials` instead of inlining them.
      '';
    };

    credentials = mkOption {
      type = types.attrsOf types.path;
      default = { };
      example = lib.literalExpression ''
        { deepseek = config.sops.secrets.deepseek-api-key.path; }
      '';
      description = ''
        Secret files passed with systemd `LoadCredential`. Each one is readable by the
        gateway at `/run/credentials/agentgateway.service/<name>`, for example from
        `llm.models[].params.apiKey.file`.
      '';
    };
  };

  config = mkIf cfg.enable {
    services.agentgateway.settings.config = {
      # The admin API has no auth, can shut the gateway down, and listens on TCP by default.
      adminAddr = mkDefault "unix:${runtimeDir}/admin.sock";
      storage.mode = mkDefault "readOnly";
      database.url = "postgres:///agentgateway?host=/run/postgresql&user=agentgateway";
      # Both listen on every interface by default.
      statsAddr = mkDefault "off";
      readinessAddr = mkDefault "off";
    };
    services.agentgateway.settings.frontendPolicies.logging.database.llm = mkDefault "metadata";

    services.postgresql = {
      enable = true;
      ensureDatabases = [ "agentgateway" ];
      ensureUsers = [
        {
          name = "agentgateway";
          ensureDBOwnership = true;
        }
      ];
    };

    users.users.agentgateway = {
      isSystemUser = true;
      group = "agentgateway";
    };
    users.groups.agentgateway = { };

    systemd.services.agentgateway = {
      description = "agentgateway";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      requires = [ "postgresql-setup.service" ];
      after = [
        "network-online.target"
        "postgresql.service"
        "postgresql-setup.service"
      ];
      serviceConfig = {
        ExecStart = "${cfg.package}/bin/agentgateway --file ${configFile}";
        User = "agentgateway";
        Group = "agentgateway";
        RuntimeDirectory = "agentgateway";
        LoadCredential = mapAttrsToList (name: path: "${name}:${path}") cfg.credentials;
        Restart = "on-failure";
        RestartSec = 5;

        CapabilityBoundingSet = "";
        LockPersonality = true;
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateTmp = true;
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectProc = "invisible";
        ProtectSystem = "strict";
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        SystemCallArchitectures = "native";
        UMask = "0077";
      };
    };
  };
}
