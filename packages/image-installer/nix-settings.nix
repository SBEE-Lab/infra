{
  nix.settings.connect-timeout = 5;

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  nix.settings.builders-use-substitutes = true;
}
