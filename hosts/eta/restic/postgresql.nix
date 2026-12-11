{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.sbee.backups.postgresql;
  repo = config.services.sbee.backups.restic.repositories.postgresql;
  dumpService = "postgresql-dump-${repo.job}.service";
  restoreIncludes = [
    "${cfg.location}/globals.sql"
  ]
  ++ map (db: "${cfg.location}/${db}.dump") cfg.databases;
  restoreIncludeArgs = lib.concatMapStringsSep " " (
    path: "--include ${lib.escapeShellArg path}"
  ) restoreIncludes;
  inherit (lib.sbee.monitoring) mkSystemdJobSpec;
in
{
  options.services.sbee.backups.postgresql = {
    enable = lib.mkEnableOption "PostgreSQL logical dumps to the S3 backup store";

    databases = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "PostgreSQL databases to dump with pg_dump.";
    };

    location = lib.mkOption {
      type = lib.types.path;
      default = "/var/backup/postgresql";
      description = "Directory where logical PostgreSQL dumps are staged before restic backup.";
    };

    startAt = lib.mkOption {
      type = with lib.types; either (listOf str) str;
      default = "daily";
      description = "Systemd calendar for the PostgreSQL restic backup.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.databases != [ ];
        message = "services.sbee.backups.postgresql.databases must list at least one database";
      }
    ];

    systemd.tmpfiles.rules = [
      "d ${cfg.location} 0750 postgres postgres -"
      "d /var/lib/restic-restore 0755 root root - -"
    ];

    systemd.services."postgresql-dump-${repo.job}" = {
      description = "Dump PostgreSQL databases for restic backup: ${repo.job}";
      after = [ "postgresql.service" ];
      requires = [ "postgresql.service" ];
      path = [
        config.services.postgresql.package
        pkgs.coreutils
      ];
      serviceConfig = {
        Type = "oneshot";
        User = "postgres";
        Group = "postgres";
      };
      script = ''
        set -euo pipefail
        umask 0077

        cd ${lib.escapeShellArg cfg.location}

        rotate_dump() {
          target=$1
          if [ -e "$target" ]; then
            mv -f "$target" "$target.prev"
          fi
          mv "$target.in-progress" "$target"
        }

        pg_dumpall --globals-only > globals.sql.in-progress
        rotate_dump globals.sql

        for db in ${lib.escapeShellArgs cfg.databases}; do
          pg_dump --format=custom --create --clean --if-exists --file="$db.dump.in-progress" "$db"
          rotate_dump "$db.dump"
        done
      '';
    };

    services.sbee.backups.restic.repositories.postgresql = {
      paths = [ cfg.location ];
      inherit dumpService;
      inherit (cfg) startAt;
    };

    systemd.services."restic-restore-drill-${repo.job}" = {
      description = "Restore drill for PostgreSQL restic repository: ${repo.job}";
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      environment = {
        RESTIC_REPOSITORY = repo.url;
        RESTIC_PASSWORD_FILE = repo.passwordFile;
        RESTIC_CACHE_DIR = "/var/cache/restic-restore-drill-${repo.job}";
      };
      path = [ config.services.postgresql.package ];
      serviceConfig = {
        Type = "oneshot";
        EnvironmentFile = config.sops.templates.eta-restic-r2-env.path;
        CacheDirectory = "restic-restore-drill-${repo.job}";
        CacheDirectoryMode = "0700";
      };
      script = ''
        set -euo pipefail
        target=/var/lib/restic-restore/${repo.job}
        restore_dir="$target${cfg.location}"

        ${pkgs.coreutils}/bin/rm -rf "$target"
        ${pkgs.coreutils}/bin/mkdir -p "$target"
        ${pkgs.restic}/bin/restic --no-lock restore latest --target "$target" ${restoreIncludeArgs}

        test -s "$restore_dir/globals.sql"
        for db in ${lib.escapeShellArgs cfg.databases}; do
          test -s "$restore_dir/$db.dump"
          pg_restore --list "$restore_dir/$db.dump" >/dev/null
        done

        ${pkgs.coreutils}/bin/rm -rf "$target"
      '';
    };

    systemd.timers."restic-restore-drill-${repo.job}" = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "weekly";
        Persistent = true;
        Unit = "restic-restore-drill-${repo.job}.service";
      };
    };

    services.sbee.systemdStatusExporter.units = [
      (mkSystemdJobSpec {
        unit = "restic-restore-drill-${repo.job}.service";
        jobClass = "backup";
        triggerKind = "timer";
        maxSuccessAgeSeconds = 9 * 24 * 3600;
      })
    ];
  };
}
