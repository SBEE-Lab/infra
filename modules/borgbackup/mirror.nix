{
  config,
  pkgs,
  ...
}:
let
  tauWgAdmin = config.networking.sbee.hosts.tau.wg-admin;
  mirrorDir = "/backup/borg-mirror";
in
{
  systemd.tmpfiles.rules = [
    "d ${mirrorDir} 0750 root root -"
  ];

  systemd.services.borg-mirror-sync = {
    description = "Mirror borg repos from tau";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];

    serviceConfig = {
      Type = "oneshot";
      User = "root";
    };

    script = ''
      ${pkgs.rsync}/bin/rsync -avz --delete \
        -e "ssh -p 10022" \
        root@${tauWgAdmin}:/backup/borg/ \
        ${mirrorDir}/
    '';
  };

  systemd.timers.borg-mirror-sync = {
    description = "Daily mirror of borg repos from tau";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*-*-* 06:00:00"; # After all borg backups complete
      Persistent = true;
    };
  };
}
