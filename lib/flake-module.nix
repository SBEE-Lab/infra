{ inputs, ... }:
{
  flake.lib.sbee = {
    units = import ./units.nix;
    monitoring = import ./monitoring.nix {
      lib = inputs.nixpkgs.lib;
    };
  };
}
