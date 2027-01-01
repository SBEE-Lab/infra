{ self, ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      self',
      ...
    }:
    {
      packages = {
        agentgateway = pkgs.callPackage ./agentgateway { };
        infra-alert-bridge = pkgs.callPackage ./infra-alert-bridge { };
        nvidia-device-plugin = pkgs.callPackage ./nvidia-device-plugin { };
        slack-cli = pkgs.callPackage ./slack-cli { buildGoModule = pkgs.buildGo127Module; };
        slack-group-sync = pkgs.callPackage ./slack-group-sync { };
        terraform-provider-authentik = pkgs.callPackage ./terraform-provider-authentik { };
        terraform-provider-healthchecksio = pkgs.callPackage ./terraform-provider-healthchecksio { };
        updater = pkgs.callPackage ./updater { };
        zui = pkgs.callPackage ./zui { };
        zot = pkgs.callPackage ./zot { inherit (self'.packages) zui; };
      }
      // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        installer = pkgs.callPackage ./image-installer { inherit pkgs self; };
      };
    };
}
