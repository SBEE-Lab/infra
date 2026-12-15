{
  imports = [ ../acme ];

  services.nginx = {
    enable = true;
    recommendedTlsSettings = true;
    recommendedOptimisation = true;
    recommendedGzipSettings = true;
    commonHttpConfig = ''
      add_header Strict-Transport-Security "max-age=31536000" always;
    '';
  };

  sops.secrets.acme-sync-ssh-key = {
    sopsFile = ../acme/secrets.yaml;
    owner = "acme";
    mode = "0400";
  };

  networking.firewall.allowedTCPPorts = [
    80
    443
  ];
}
