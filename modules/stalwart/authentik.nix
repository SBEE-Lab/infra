{
  services.stalwart.provision = {
    singletons.Authentication.directoryId = "#authentik";
    objects.Directory = {
      reconcile = true;
      match = [ "@type" ];
      objects.authentik = {
        "@type" = "Oidc";
        description = "Authentik";
        issuerUrl = "https://auth.sjanglab.org/application/o/bulwark/";
        claimUsername = "mail_name";
        claimGroups = "mail_groups";
        usernameDomain = "sjanglab.org";
        acceptedAudiences = [ "bulwark" ];
        opaqueTokenValidation = "none";
        unscopedTokens = "reject";
      };
    };
  };

  # Stalwart opens the OIDC directory only at start and on reload, retrying discovery for 30 seconds.
  systemd.services.stalwart.after = [ "authentik.service" ];
}
