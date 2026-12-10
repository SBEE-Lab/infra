{ config, ... }:
let
  url = "https://s3.sjanglab.org";
  issuer = "https://auth.sjanglab.org/application/o/rustfs/";
  dataDir = "/data/rustfs";
in
{
  imports = [ ./reverse-proxy.nix ];

  services.rustfs = {
    enable = true;
    environmentFile = config.sops.templates.rustfs-env.path;
    settings = {
      RUSTFS_VOLUMES = dataDir;
      RUSTFS_ADDRESS = "127.0.0.1:9000";
      RUSTFS_CONSOLE_ENABLE = "true";
      RUSTFS_CONSOLE_ADDRESS = "127.0.0.1:9001";
      RUSTFS_CHECK_UPDATE = "false";
      RUSTFS_BROWSER_REDIRECT_URL = url;
      RUSTFS_IDENTITY_OPENID_ENABLE_authentik = "on";
      RUSTFS_IDENTITY_OPENID_CONFIG_URL_authentik = issuer;
      RUSTFS_IDENTITY_OPENID_CLIENT_ID_authentik = "rustfs";
      RUSTFS_IDENTITY_OPENID_DISPLAY_NAME_authentik = "authentik";
      RUSTFS_IDENTITY_OPENID_SCOPES_authentik = "openid,profile,email,rustfs";
      RUSTFS_IDENTITY_OPENID_REDIRECT_URI_authentik = "${url}/rustfs/admin/v3/oidc/callback/authentik";
      RUSTFS_IDENTITY_OPENID_REDIRECT_URI_DYNAMIC_authentik = "off";
      # An empty groups claim falls back to "groups", which carries authentik group names.
      RUSTFS_IDENTITY_OPENID_CLAIM_NAME_authentik = "rustfs_policy";
      RUSTFS_IDENTITY_OPENID_GROUPS_CLAIM_authentik = "rustfs_policy";
    };
  };

  systemd.tmpfiles.settings."10-rustfs".${dataDir}.d.mode = "0700";
  systemd.services.rustfs.unitConfig.RequiresMountsFor = [ dataDir ];

  sops.secrets.rustfs-root-env.sopsFile = ./secrets.yaml;
  sops.secrets.rustfs-oidc-client-secret = {
    sopsFile = ../../terraform/authentik/rustfs-secrets.yaml;
    key = "RUSTFS_OIDC_CLIENT_SECRET";
  };
  sops.templates.rustfs-env = {
    restartUnits = [ "rustfs.service" ];
    content = ''
      ${config.sops.placeholder.rustfs-root-env}
      RUSTFS_IDENTITY_OPENID_CLIENT_SECRET_authentik=${config.sops.placeholder.rustfs-oidc-client-secret}
    '';
  };
}
