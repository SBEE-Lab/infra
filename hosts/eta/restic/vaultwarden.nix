{
  config,
  lib,
  ...
}:
let
  repo = config.services.sbee.backups.restic.repositories.vaultwarden;
  inherit (lib.sbee.monitoring) mkSystemdJobSpec;
in
{
  options.services.sbee.backups.vaultwarden.enable =
    lib.mkEnableOption "Vaultwarden file backup to the S3 backup store";

  config = lib.mkIf config.services.sbee.backups.vaultwarden.enable {
    services.sbee.backups.restic.repositories.vaultwarden = { };

    systemd.tmpfiles.rules = [
      "d /var/lib/restic-restore 0755 root root - -"
    ];

    services.restic.backups.${repo.job} = {
      repository = repo.url;
      inherit (repo) passwordFile;
      environmentFile = config.sops.templates.eta-restic-r2-env.path;
      initialize = true;
      paths = [
        "/var/lib/vaultwarden"
        "/var/backup/vaultwarden"
      ];
      timerConfig = {
        OnCalendar = "*-*-* 02:45:00";
        Persistent = true;
        RandomizedDelaySec = "10m";
      };
      pruneOpts = [
        "--keep-daily 7"
        "--keep-weekly 4"
        "--keep-monthly 6"
      ];
      checkOpts = [ "--read-data-subset=10%" ];
    };

    systemd.services."restic-backups-${repo.job}".after = [ "vaultwarden.service" ];

    services.sbee.systemdStatusExporter.units = [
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
        maxSuccessAgeSeconds = 8 * 24 * 3600;
      })
    ];
  };
}
