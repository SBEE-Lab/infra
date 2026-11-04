{ inputs, self, ... }:
{
  imports = [
    ../modules/sops/checks.nix
  ];

  flake.herculesCI = import ./effects.nix { inherit inputs self; };

  perSystem =
    {
      self',
      system,
      lib,
      pkgs,
      ...
    }:
    let
      packages = lib.mapAttrs' (n: lib.nameValuePair "package-${n}") self'.packages;
      devShells = lib.mapAttrs' (n: lib.nameValuePair "devShell-${n}") self'.devShells;
      nixosMachines = lib.optionalAttrs (system == "x86_64-linux") (
        lib.mapAttrs' (name: lib.nameValuePair "nixos-${name}") (
          lib.mapAttrs (_: config: config.config.system.build.toplevel) self.nixosConfigurations
        )
        // {
          edge-pairs = pkgs.callPackage ./edge-pairs.nix { inherit (self) nixosConfigurations; };
        }
      );
      nixosModules = lib.optionalAttrs (system == "x86_64-linux") (
        lib.mapAttrs'
          (
            name: _:
            lib.nameValuePair "nixosModule-${name}" (
              self.nixosConfigurations.eta.pkgs.testers.runNixOSTest ../modules/${name}/test
            )
          )
          (
            lib.filterAttrs (name: _: builtins.pathExists ../modules/${name}/test) (builtins.readDir ../modules)
          )
      );
    in
    {
      treefmt = {
        flakeCheck = true;
      };
      checks = {
        inherit (self') formatter;
      }
      // nixosMachines
      // nixosModules
      // packages
      // devShells;
    };
}
