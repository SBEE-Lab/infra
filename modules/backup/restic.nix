{
  config,
  lib,
  ...
}:
let
  host = config.networking.hostName;
  cfg = config.services.sbee.backups.restic;
  pg = config.services.postgresqlBackup;
  endpoint = "https://0572d3fa726276fa78f433d5ba90048e.r2.cloudflarestorage.com";
  environmentFile = config.sops.templates."${host}-restic-r2-env".path;
  scheduled = lib.filterAttrs (_: repo: repo.paths != [ ]) cfg.repositories;
  statePaths = cfg.state.paths ++ lib.optional cfg.state.postgresqlDump "${pg.location}/all.sql";
  inherit (lib.sbee.monitoring) mkSystemdJobSpec;
in
{
  imports = [ ../monitoring/exporters/systemd-status.nix ];

  options.services.sbee.backups.restic = {
    repositories = lib.mkOption {
      default = { };
      description = ''
        Restic repositories under the prefix <host>/<name> of the host's private
        R2 bucket <host>-restic-backups. A repository with paths gets a backup
        job, a monthly check and a weekly prune; one without paths only gets its
        location and password, and its caller defines the job.
      '';
      type = lib.types.attrsOf (
        lib.types.submodule (
          { name, ... }:
          {
            options = {
              job = lib.mkOption {
                type = lib.types.str;
                readOnly = true;
                default = "${host}-${name}";
                description = "Name of the services.restic.backups job and of the password secret.";
              };

              url = lib.mkOption {
                type = lib.types.str;
                readOnly = true;
                default = "s3:${endpoint}/${host}-restic-backups/${host}/${name}";
                description = "Restic repository location.";
              };

              passwordFile = lib.mkOption {
                type = lib.types.str;
                readOnly = true;
                default = config.sops.secrets."${host}-${name}-repository-password".path;
                description = "Repository password, from the host's SOPS file.";
              };

              paths = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                default = [ ];
                description = "Paths to back up.";
              };

              exclude = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                default = [ ];
                description = "Restic exclude patterns.";
              };

              dumpService = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                default = null;
                description = "Service that writes files under paths and must succeed before each backup.";
              };

              startAt = lib.mkOption {
                type = with lib.types; either (listOf str) str;
                default = "daily";
                description = "Systemd calendar for the backup.";
              };
            };
          }
        )
      );
    };

    state = {
      paths = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Service state of this host, backed up daily to the repository named state.";
      };

      exclude = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Restic exclude patterns for the state repository.";
      };

      postgresqlDump = lib.mkOption {
        type = lib.types.bool;
        default = pg.enable;
        defaultText = lib.literalExpression "config.services.postgresqlBackup.enable";
        description = "Whether the state repository includes the all-database dump of services.postgresqlBackup, taken before each backup.";
      };
    };
  };

  config = lib.mkMerge [
    (lib.mkIf (cfg.repositories != { }) {
      sops.secrets = {
        restic-r2-access-key-id = { };
        restic-r2-secret-access-key = { };
      }
      // lib.mapAttrs' (
        _: repo: lib.nameValuePair "${repo.job}-repository-password" { }
      ) cfg.repositories;

      sops.templates."${host}-restic-r2-env" = {
        owner = "root";
        group = "root";
        mode = "0400";
        content = ''
          AWS_ACCESS_KEY_ID=${config.sops.placeholder.restic-r2-access-key-id}
          AWS_SECRET_ACCESS_KEY=${config.sops.placeholder.restic-r2-secret-access-key}
          AWS_DEFAULT_REGION=auto
        '';
      };

      services.restic.backups = lib.concatMapAttrs (_: repo: {
        ${repo.job} = {
          repository = repo.url;
          inherit (repo) passwordFile paths exclude;
          inherit environmentFile;
          initialize = true;
          timerConfig = {
            OnCalendar = repo.startAt;
            Persistent = true;
            RandomizedDelaySec = "30m";
          };
        };

        "${repo.job}-check" = {
          repository = repo.url;
          inherit (repo) passwordFile;
          inherit environmentFile;
          timerConfig = {
            OnCalendar = "monthly";
            Persistent = true;
          };
          runCheck = true;
          checkOpts = [ "--no-lock" ];
          createWrapper = false;
        };

        "${repo.job}-prune" = {
          repository = repo.url;
          inherit (repo) passwordFile;
          inherit environmentFile;
          timerConfig = {
            OnCalendar = "weekly";
            Persistent = true;
          };
          pruneOpts = [
            "--keep-daily 7"
            "--keep-weekly 4"
            "--keep-monthly 6"
          ];
          createWrapper = false;
        };
      }) scheduled;

      systemd.services = lib.concatMapAttrs (
        _: repo:
        lib.optionalAttrs (repo.dumpService != null) {
          "restic-backups-${repo.job}" = {
            after = [ repo.dumpService ];
            requires = [ repo.dumpService ];
          };
        }
      ) scheduled;

      services.sbee.systemdStatusExporter.units = lib.concatMap (
        repo:
        lib.optional (repo.dumpService != null) (mkSystemdJobSpec {
          unit = repo.dumpService;
          jobClass = "backup";
          triggerKind = "dependency";
          maxSuccessAgeSeconds = 36 * 3600;
        })
        ++ [
          (mkSystemdJobSpec {
            unit = "restic-backups-${repo.job}.service";
            jobClass = "backup";
            triggerKind = "timer";
            maxSuccessAgeSeconds = 36 * 3600;
          })
          (mkSystemdJobSpec {
            unit = "restic-backups-${repo.job}-check.service";
            jobClass = "backup";
            triggerKind = "timer";
            maxSuccessAgeSeconds = 45 * 24 * 3600;
          })
          (mkSystemdJobSpec {
            unit = "restic-backups-${repo.job}-prune.service";
            jobClass = "backup";
            triggerKind = "timer";
            maxSuccessAgeSeconds = 9 * 24 * 3600;
          })
        ]
      ) (lib.attrValues scheduled);
    })

    (lib.mkIf (statePaths != [ ]) {
      services.sbee.backups.restic.repositories.state = {
        paths = statePaths;
        inherit (cfg.state) exclude;
        dumpService = if cfg.state.postgresqlDump then "postgresqlBackup.service" else null;
        startAt = "*-*-* 06:00:00";
      };

      services.sbee.jobResults.extraJobs =
        lib.genAttrs
          [
            "restic-backups-${host}-state"
            "restic-backups-${host}-state-check"
            "restic-backups-${host}-state-prune"
          ]
          (_: {
            scheduled = true;
          });
    })
  ];
}
