_final: prev: {
  # Held at 1.2.4 while the 1.x module (NixOS/nixpkgs#552103) is unmerged; the store defaults come from NixOS/nixpkgs#590402.
  stalwart_1_2 = prev.callPackage ./stalwart.nix { withBundledSpamFilter = true; };
}
