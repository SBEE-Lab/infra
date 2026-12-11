# Nixbot CI service (deployed on psi)
{
  config,
  inputs,
  ...
}:
let
  nixbotDomain = "nixbot.sjanglab.org";
in
{
  imports = [
    inputs.nixbot.nixosModules.nixbot
  ];

  services.nixbot = {
    enable = true;
    domain = nixbotDomain;
    # Public traffic terminates on eta first, then reaches psi's nginx over
    # wg-admin. Generate external URLs with the public HTTPS scheme.
    useHTTPS = true;

    buildSystems = [ "x86_64-linux" ];
    evalWorkerCount = 8;
    evalMaxMemorySize = 8192;
    buildConcurrency = 48;
    # Large Rust crates link silently for over 20 minutes.
    buildMaxSilentTime = 60 * 60;

    # Keep buildbot-era check names so existing branch protection rules match.
    statusContextPrefix = "buildbot";

    github = {
      enable = true;
      appId = 2388926;
      appSecretKeyFile = config.sops.secrets.github-app-private-key.path;
      webhookSecretFile = config.sops.secrets.github-webhook-secret.path;
      oauthId = "Iv23liVojH0Fo2OIQ24f";
      oauthSecretFile = config.sops.secrets.github-oauth-secret.path;
      topic = "build-with-buildbot";
      userAllowlist = [ "SBEE-Lab" ];
    };

    admins = [ "github:mulatta" ];

    outputsPath = "/var/www/buildbot/nix-outputs/";
  };

  sops.secrets = {
    github-app-private-key = {
      sopsFile = ./secrets.yaml;
      owner = "nixbot";
      mode = "0400";
    };
    github-webhook-secret = {
      sopsFile = ./secrets.yaml;
      owner = "nixbot";
    };
    github-oauth-secret = {
      sopsFile = ./secrets.yaml;
      owner = "nixbot";
    };
  };
}
