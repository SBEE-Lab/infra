{ config, ... }:
{
  imports = [
    ./postgresql.nix
    ./vaultwarden.nix
  ];

  assertions = [
    {
      assertion = config.networking.hostName == "eta";
      message = "The legacy Restic backup module belongs to eta.";
    }
  ];

  services.sbee.backups = {
    postgresql = {
      enable = true;
      databases = [
        "authentik"
        "gitea-mq"
        "stalwart-mail"
      ];
      startAt = "*-*-* 03:30:00";
    };
    vaultwarden.enable = true;
  };
}
