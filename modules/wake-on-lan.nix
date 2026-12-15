{
  config,
  pkgs,
  lib,
  ...
}:
{
  systemd.network.links."10-wol" = lib.mkIf (config.infra.currentHost.mac != null) {
    matchConfig.MACAddress = config.infra.currentHost.mac;
    linkConfig = {
      WakeOnLan = "magic";
    };
  };

  environment.systemPackages = with pkgs; [
    ethtool
    wakeonlan
  ];

}
