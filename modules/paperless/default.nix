{
  config,
  lib,
  pkgs,
  ...
}:
let
  domain = "paperless.sjanglab.org";
  certDir = "/var/lib/acme/${domain}";
  certUser = "acme-sync-paperless";
  socialAccountProviders = {
    openid_connect = {
      OAUTH_PKCE_ENABLED = true;
      APPS = [
        {
          # Authentik registers /accounts/oidc/authentik/login/callback/ for this client.
          provider_id = "authentik";
          name = "Authentik";
          client_id = "paperless";
          secret = config.sops.placeholder.paperless-oidc-client-secret;
          settings.server_url = "https://auth.sjanglab.org/application/o/paperless/.well-known/openid-configuration";
        }
      ];
    };
  };
in
{
  imports = [
    ../acme/sync.nix
    ../gatus/check.nix
  ];

  gatusCheck.push = [
    {
      name = "Paperless";
      group = "apps";
      url = "https://${domain}/accounts/login/";
    }
  ];

  acmeSyncer.mkReceiver = [
    {
      inherit domain;
      user = certUser;
    }
  ];

  services.paperless = {
    enable = true;
    inherit domain;
    configureNginx = true;
    database.createLocally = true;
    configureTika = true;
    # A kor+eng subset rebuilds tesseract, ocrmypdf and paperless-ngx instead of using the binary cache.
    tesseractLanguages = null;
    passwordFile = config.sops.secrets.paperless-admin-password.path;
    environmentFile = config.sops.templates.paperless-env.path;
    settings = {
      PAPERLESS_OCR_LANGUAGE = "kor+eng";
      # Tesseract otherwise splits Hangul syllables into separate words.
      PAPERLESS_OCR_USER_ARGS = builtins.toJSON {
        tesseract_config = [ "${pkgs.writeText "tesseract-hangul.cfg" "preserve_interword_spaces 1\n"}" ];
      };
      PAPERLESS_FILENAME_FORMAT = "{{ document_type }}/{{ created }} {{ correspondent }} {{ title }}";
      PAPERLESS_APPS = "allauth.socialaccount.providers.openid_connect";
      PAPERLESS_DISABLE_REGULAR_LOGIN = true;
      PAPERLESS_REDIRECT_LOGIN_TO_SSO = true;
      PAPERLESS_SOCIAL_AUTO_SIGNUP = true;
      PAPERLESS_SOCIAL_ACCOUNT_SYNC_GROUPS = true;
      PAPERLESS_SOCIAL_ACCOUNT_SYNC_SUPERUSER_GROUP = "sjanglab-admins";
    };
  };

  services.nginx.virtualHosts.${domain} = {
    sslCertificate = "${certDir}/fullchain.pem";
    sslCertificateKey = "${certDir}/key.pem";
    extraConfig = ''
      access_log /var/log/nginx/access-audit/paperless.log nginx_access_json;
      client_max_body_size 256M;
    '';
  };

  # eta pushes the real certificate only after this host has created the receiving account.
  systemd.services.paperless-cert-placeholder = {
    wantedBy = [ "nginx.service" ];
    before = [ "nginx.service" ];
    unitConfig.ConditionPathExists = "!${certDir}/fullchain.pem";
    serviceConfig = {
      Type = "oneshot";
      User = certUser;
      Group = certUser;
      UMask = "0027";
    };
    script = ''
      ${lib.getExe pkgs.openssl} req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 \
        -nodes -days 7 -subj /CN=${domain} \
        -keyout ${certDir}/key.pem -out ${certDir}/fullchain.pem
    '';
  };

  networking.firewall.interfaces = {
    wg-admin.allowedTCPPorts = [ 443 ];
    tailscale0.allowedTCPPorts = [ 443 ];
  };

  sops.secrets.paperless-secret-key.sopsFile = ./secrets.yaml;
  sops.secrets.paperless-admin-password = {
    sopsFile = ./secrets.yaml;
    restartUnits = [ "paperless-scheduler.service" ];
  };
  sops.secrets.paperless-oidc-client-secret = {
    sopsFile = ../../terraform/authentik/paperless-secrets.yaml;
    key = "PAPERLESS_OIDC_CLIENT_SECRET";
  };
  sops.templates.paperless-env = {
    owner = config.services.paperless.user;
    content = ''
      PAPERLESS_SECRET_KEY=${config.sops.placeholder.paperless-secret-key}
      PAPERLESS_SOCIALACCOUNT_PROVIDERS='${builtins.toJSON socialAccountProviders}'
    '';
    restartUnits = [
      "paperless-scheduler.service"
      "paperless-task-queue.service"
      "paperless-consumer.service"
      "paperless-web.service"
    ];
  };
}
