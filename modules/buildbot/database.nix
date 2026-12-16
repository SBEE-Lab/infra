{
  lib,
  pkgs,
  ...
}:
{
  services.postgresql = {
    # services.nixbot provisions the nixbot database and peer-authenticated user.
    enable = true;
    package = pkgs.postgresql_17;

    settings = {
      listen_addresses = lib.mkForce "localhost";
      port = 5432;
    };
  };
}
