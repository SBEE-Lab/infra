{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  root = "/var/lib/harmonia-store";
  store = "local?root=${root}";
  roots = "${root}/nix/var/nix/gcroots/published";
  publish = pkgs.writeShellApplication {
    name = "publish-harmonia";
    runtimeInputs = [
      config.nix.package
      pkgs.coreutils
      pkgs.util-linux
    ];
    text = ''
      path=$(readlink -e "$1")
      exec 9<${root}
      flock --shared 9
      nix copy --no-check-sigs --to '${store}' "$path"
      mkdir -p ${roots}
      ln -sfnT "$path" "${roots}/''${path##*/}"
    '';
  };
in
{
  sops.secrets.niks3-signing-key.sopsFile = ../niks3/secrets.yaml;
  gatusCheck.push = [
    {
      name = "Harmonia";
      group = "cache";
      url = "http://${config.services.harmonia.cache.settings.bind}/nix-cache-info";
    }
  ];

  services.harmonia.cache = {
    enable = true;
    signKeyPaths = [ config.sops.secrets.niks3-signing-key.path ];
    settings = {
      bind = "127.0.0.1:5752";
      real_nix_store = "${root}/nix/store";
      nix_db_path = "${root}/nix/var/nix/db/db.sqlite";
    };
  };

  services.nginx.virtualHosts."cache.sjanglab.org".locations."/" = {
    proxyPass = "http://${config.services.harmonia.cache.settings.bind}";
    extraConfig = ''
      allow ${config.networking.sbee.hosts.eta.wg-admin};
      deny all;
      proxy_buffering off;
    '';
  };

  systemd.tmpfiles.rules = [ "d ${root} 0755 nixbot nixbot -" ];
  systemd.services.nixbot.serviceConfig.ReadWritePaths = [ root ];
  services.nixbot.postBuildSteps = lib.mkAfter [
    {
      name = "Publish to Harmonia";
      command = [
        (lib.getExe publish)
        (inputs.nixbot.lib.interpolate "%(prop:out_link)s")
      ];
      warnOnly = true;
    }
  ];

  systemd.services.harmonia-store-gc = {
    startAt = "05:15";
    serviceConfig = {
      Type = "oneshot";
      User = "nixbot";
    };
    path = [
      config.nix.package
      pkgs.findutils
      pkgs.util-linux
    ];
    script = ''
      exec 9<${root}
      flock --exclusive 9
      if test -d ${roots}; then
        find ${roots} -maxdepth 1 -type l -mmin +43200 -delete
        nix-store --store '${store}' --gc
      fi
    '';
  };
}
