{
  config,
  inputs,
  lib,
  ...
}:
let
  taps = (import inputs.dure { inherit lib; }).hosts.taps.nets.naru;
  port = toString 9273;
in
{
  imports = [ inputs.srvos.nixosModules.mixins-telegraf ];

  services.telegraf.extraConfig.inputs = {
    cpu = {
      percpu = false;
      totalcpu = true;
    };
    net = { };
    kernel.collect = [ "psi" ];
  };

  networking.firewall = {
    interfaces.wg-admin.allowedTCPPorts = [ 9273 ];

    extraInputRules = lib.mkIf config.networking.nftables.enable ''
      iifname "tinc.naru" ip saddr ${taps.ip4.addr} tcp dport ${port} accept
      iifname "tinc.naru" ip6 saddr ${taps.ip6.addr} tcp dport ${port} accept
    '';
    extraCommands = lib.mkIf (!config.networking.nftables.enable) ''
      iptables -A nixos-fw -i tinc.naru -s ${taps.ip4.addr} -p tcp --dport ${port} -j nixos-fw-accept
      ip6tables -A nixos-fw -i tinc.naru -s ${taps.ip6.addr} -p tcp --dport ${port} -j nixos-fw-accept
    '';
  };
}
