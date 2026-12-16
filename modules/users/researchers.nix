let
  extraGroups = [
    "docker"
    "researcher"
    "input"
  ];
  dasolKey = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHwTbesocbUbs0EL6OqVcsB4EqB7/fFGmwjaC5dX9cOD"
  ];
  hyeonahKey = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDhl8J3I9zHxpaIjcVbo/MooyfBki+d9YGhAv9fmR4bY"
  ];
  saebomKey = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFTnfSD0B4AixKN8CRjgISQkEkWZuXAtATTuWy4QoMGm"
  ];
  yoojinKey = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICxu/66OKP+sLMOxxQpxvSN0L0WlXKFTz30WwDlt758z"
  ];
  yujungKey = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICd3GdOfwNuzafEV9d/41ZT7uijFjFvWKWyUyazzUlbJ"
  ];
  changhwanKey = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHfLkUpccq8BL3E252Wi0qkdE2oQGSFxedK3jWNQUdMc"
  ];
in
{
  users.users = {
    dasol = {
      isNormalUser = true;
      home = "/home/dasol";
      inherit extraGroups;
      shell = "/run/current-system/sw/bin/bash";
      uid = 3000;
      allowedHosts = [ "psi" ];
      openssh.authorizedKeys.keys = dasolKey;
      expires = "2030-03-31";
    };
    hyeonah = {
      isNormalUser = true;
      home = "/home/hyeonah";
      inherit extraGroups;
      shell = "/run/current-system/sw/bin/bash";
      uid = 3001;
      allowedHosts = [ "psi" ];
      openssh.authorizedKeys.keys = hyeonahKey;
      expires = "2028-03-31";
    };
    saebom = {
      isNormalUser = true;
      home = "/home/saebom";
      inherit extraGroups;
      shell = "/run/current-system/sw/bin/bash";
      uid = 3002;
      allowedHosts = [ "psi" ];
      openssh.authorizedKeys.keys = saebomKey;
      expires = "2030-08-31";
    };
    yoojin = {
      isNormalUser = true;
      home = "/home/yoojin";
      inherit extraGroups;
      shell = "/run/current-system/sw/bin/bash";
      uid = 3003;
      allowedHosts = [ "psi" ];
      openssh.authorizedKeys.keys = yoojinKey;
      expires = "2030-08-31";
    };
    yujung = {
      isNormalUser = true;
      home = "/home/yujung";
      inherit extraGroups;
      shell = "/run/current-system/sw/bin/bash";
      uid = 3004;
      allowedHosts = [ "psi" ];
      openssh.authorizedKeys.keys = yujungKey;
      expires = "2030-08-31";
    };
    changhwan = {
      isNormalUser = true;
      home = "/home/changhwan";
      inherit extraGroups;
      shell = "/run/current-system/sw/bin/bash";
      uid = 3005;
      allowedHosts = [ "psi" ];
      openssh.authorizedKeys.keys = changhwanKey;
      expires = "2027-03-31";
    };
  };

  users.deletedUsers = [ ];
}
