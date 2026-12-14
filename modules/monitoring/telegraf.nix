{ inputs, ... }:
{
  imports = [ inputs.srvos.nixosModules.mixins-telegraf ];

  services.telegraf.extraConfig.inputs = {
    cpu = {
      percpu = false;
      totalcpu = true;
    };
    net = { };
  };

  networking.firewall.interfaces.wg-admin.allowedTCPPorts = [ 9273 ];
}
