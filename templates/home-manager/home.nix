# docs: find home manager options here:
# https://nix-community.github.io/home-manager/options.html
{
  pkgs,
  username,
  ...
}:
{
  config = {
    home.packages = with pkgs; [
      uutils-coreutils-noprefix
      htop
      btop
      tmux
      git
      gh
      rsync
      wget
      curl
      ripgrep
      fd
      jq
      dust
      ncdu
      tree
    ];

    programs.direnv = {
      enable = true;
      nix-direnv.enable = true;
    };

    programs.zsh.enable = true;

    nix.package = pkgs.nix;
    nix.settings.extra-experimental-features = [
      "nix-command"
      "flakes"
    ];

    home.stateVersion = "25.11";
    home.username = username;
    home.homeDirectory = "/home/${username}";
    xdg.cacheHome = "/scratch/${username}/.cache";
    xdg.stateHome = "/scratch/${username}/.local/share";
  };
}
