{ pkgs, ... }:
{
  imports = [ ./monitoring.nix ];

  services.postgresql = {
    enable = true;
    package = pkgs.postgresql_17;
  };
}
