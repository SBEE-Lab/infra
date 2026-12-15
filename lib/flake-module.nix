{ inputs, ... }:
{
  flake.lib.infra = {
    units = import ./units.nix;
    monitoring = import ./monitoring.nix {
      lib = inputs.nixpkgs.lib;
    };
  };
}
