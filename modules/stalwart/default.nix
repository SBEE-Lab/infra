{ config, ... }:
let
  inherit (config.sops) secrets;
in
{
  imports = [
    ./server.nix
    ./authentik.nix
    ./reverse-proxy.nix
    ./backup.nix
  ];

  sops.secrets = {
    resend-api-key.sopsFile = ./secrets.yaml;
    stalwart-admin-password.sopsFile = ./secrets.yaml;
    stalwart-r2-access-key-id.sopsFile = ./secrets.yaml;
    stalwart-r2-secret-access-key.sopsFile = ./secrets.yaml;
  };

  services.stalwart.credentials = {
    admin = secrets.stalwart-admin-password.path;
    r2-access-key-id = secrets.stalwart-r2-access-key-id.path;
    r2-secret-access-key = secrets.stalwart-r2-secret-access-key.path;
    resend-api-key = secrets.resend-api-key.path;
  };
}
