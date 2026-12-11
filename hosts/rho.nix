{ ... }:
{
  imports = [
    ../modules/hardware/asrock-deskmini-x600.nix
    ../modules/disko/xfs-root.nix
    ../modules/disko/xfs-mdadm.nix
    ../modules/wake-on-lan.nix
    ../modules/tailscale
    ../modules/postgresql
    ../modules/neko
    ../modules/backup/borg.nix
    ../modules/backup/restic.nix
    ../modules/monitoring/vector/monitor-systems.nix
    ../modules/monitoring/exporters/systemd-status.nix
    ../modules/monitoring/proxy/reverse.nix
  ];

  disko.rootDisk = "/dev/disk/by-id/nvme-eui.00000000000000006479a79cdac0038a";
  disko.xfsMdadm = {
    enable = true;
    arrays = {
      # HDD RAID1 for data (2TB usable)
      data = {
        level = 1;
        disks.hdd1 = "/dev/disk/by-id/ata-WDC_WD20SPZX-00UA7T0_WD-WXB2A153H96N";
        disks.hdd2 = "/dev/disk/by-id/ata-WDC_WD20SPZX-00UA7T0_WD-WXB2A153H6KD";
        mountpoint = "/srv";
        extraXfsOptions = [
          "largeio"
          "allocsize=64m"
          "filestreams"
        ];
      };
    };
  };

  # These hosts use a local display and keyboard, not a serial console.
  srvos.boot.consoles = [ "tty0" ];
  systemd.services."serial-getty@ttyS0".enable = false;

  networking.hostName = "rho";

  services.sbee.backups.restic.state = {
    paths = [
      "/var/lib/grafana/data"
      "/var/lib/private/alertmanager"
      "/var/lib/neko/chrome-profile/Default"
      "/var/lib/neko/chrome-profile/Local State"
    ];
    exclude = [
      "Cache"
      "Code Cache"
      "DawnGraphiteCache"
      "DawnWebGPUCache"
      "GPUCache"
    ];
    postgresqlDump = false;
  };

  services.sbee.systemdStatusExporter = {
    enable = true;
    lokiEndpoint = "http://127.0.0.1:3100";
  };

  system.stateVersion = "25.05";
}
