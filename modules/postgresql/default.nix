{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.networking.sbee) currentHost hosts;
in
{
  imports = [ ./monitoring.nix ];

  services.postgresql = {
    enable = true;
    package = pkgs.postgresql_17;

    settings = {
      listen_addresses = lib.mkForce currentHost.wg-admin;
      port = 5432;
    };

    ensureDatabases = [
      "nextcloud"
    ];
    ensureUsers = [
      {
        name = "nextcloud";
        ensureDBOwnership = true;
      }
    ];

    authentication = ''
      # Nextcloud database access from tau via wg-admin
      host nextcloud nextcloud ${hosts.tau.wg-admin}/32 scram-sha-256
    '';
  };

  sops.secrets.pg-nextcloud-password = {
    owner = "postgres";
    group = "postgres";
  };

  systemd.services.postgresql-setup.postStart =
    let
      psql = "${config.services.postgresql.package}/bin/psql --port=${toString config.services.postgresql.settings.port}";
    in
    # Run after ensureUsers in postgresql-setup so fresh clusters have roles before passwords are set.
    lib.mkOrder 2000 ''
      NEXTCLOUD_PW=$(cat ${config.sops.secrets.pg-nextcloud-password.path})

      ${psql} -tAc "ALTER USER nextcloud WITH PASSWORD '$NEXTCLOUD_PW'" -d postgres
    '';

  networking.firewall.interfaces.wg-admin.allowedTCPPorts = [ 5432 ];
}
