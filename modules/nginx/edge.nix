{ config, lib, ... }:
let
  inherit (config.networking) firewall;
  listeners = lib.map (
    match:
    let
      words = lib.splitString " " (builtins.head match);
    in
    {
      port = lib.toInt (lib.last (lib.splitString ":" (builtins.head words)));
      protocol = if lib.elem "udp" words then "UDP" else "TCP";
    }
  ) (lib.filter lib.isList (builtins.split "listen +([^;]+);" config.services.nginx.streamConfig));
  openPorts =
    protocol:
    lib.concatMap (rules: rules."allowed${protocol}Ports") (
      [ firewall ] ++ lib.attrValues firewall.interfaces
    );
in
{
  imports = [ ../acme ];

  assertions = lib.map (listener: {
    assertion = lib.elem listener.port (openPorts listener.protocol);
    message = "nginx stream listens on ${listener.protocol} ${toString listener.port}, which the firewall does not open";
  }) listeners;

  services.nginx = {
    enable = true;
    recommendedTlsSettings = true;
    recommendedOptimisation = true;
    recommendedGzipSettings = true;
    commonHttpConfig = ''
      add_header Strict-Transport-Security "max-age=31536000" always;
    '';
  };

  sops.secrets.acme-sync-ssh-key = {
    sopsFile = ../acme/secrets.yaml;
    owner = "acme";
    mode = "0400";
  };

  networking.firewall.allowedTCPPorts = [
    80
    443
  ];
}
