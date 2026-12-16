{
  config,
  lib,
  ...
}:
let
  seungwonKeys = [
    "ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBAbiIX1IpgsaylNgtDb04IM4jQKlU+RVwDr8YGfXLwuHWn3xydzTYeg3o/T9UX/j2326D7tnL7kMq7XvmhuSd8Y= ssh@secretive.rhesus.local"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILsNxLymPlu3+FJmn1/uBATTN8xgJ2UJQi7VddQJfif6 seungwon@citra"
  ];

  extraGroups = [
    "wheel"
    "docker"
    "admin"
    "input"
  ];
in
{
  users.users = {
    root = {
      hashedPasswordFile = lib.mkIf config.users.withSops config.sops.secrets.root-password-hash.path;
      openssh.authorizedKeys.keys = seungwonKeys;
    };

    seungwon = {
      isNormalUser = true;
      home = "/home/seungwon";
      inherit extraGroups;
      shell = "/run/current-system/sw/bin/zsh";
      uid = 1000;
      openssh.authorizedKeys.keys = seungwonKeys;
    };

  };

  nix.settings.trusted-users = [
    "seungwon"
  ];
}
