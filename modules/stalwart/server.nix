{ pkgs, ... }:
let
  hostname = "stalwart.sjanglab.org";
  httpPort = 8082;
  variant = type: value: { "@type" = type; } // value;
  credential = name: variant "File" { filePath = "/run/credentials/stalwart.service/${name}"; };
  manual = variant "Manual" { };
  listener = name: protocol: bind: implicitTls: {
    inherit
      name
      protocol
      bind
      implicitTls
      ;
  };
in
{
  services.stalwart = {
    enable = true;
    stateVersion = "25.05";
    # provision.nix from NixOS/nixpkgs#552103 reads package.src, which the stalwart_1 wrapper from #590402 drops.
    package = pkgs.stalwart_1.override { withBundledSpamFilter = true; } // {
      inherit (pkgs.stalwart_1.unwrapped) src;
    };
    url = "https://${hostname}";
    admin = {
      enable = true;
      username = "admin";
    };

    settings = {
      "@type" = "PostgreSql";
      host = "/run/postgresql";
      database = "stalwart-mail";
      authUsername = "stalwart-mail";
      authSecret = variant "None" { };
      poolMaxConnections = 3;
    };

    provision = {
      enable = true;
      urls = [ "http://127.0.0.1:${toString httpPort}" ];
      timeout = 300;

      singletons = {
        SystemSettings = {
          defaultHostname = hostname;
          defaultDomainId = "#sjanglab";
        };
        Http.clientIpSource = "xForwardedFor";
        BlobStore = variant "S3" {
          bucket = "stalwart-mail-blobs";
          region = variant "Custom" {
            region = "auto";
            url = "https://0572d3fa726276fa78f433d5ba90048e.r2.cloudflarestorage.com";
          };
          accessKeyId = credential "r2-access-key-id";
          secretKey = credential "r2-secret-access-key";
        };
        MtaOutboundStrategy.route = {
          match = [
            {
              "if" = "is_local_domain(rcpt_domain)";
              "then" = "'local'";
            }
          ];
          "else" = "'resend'";
        };
      };

      objects = {
        Domain = {
          reconcile = true;
          match = [ "name" ];
          objects.sjanglab = {
            name = "sjanglab.org";
            certificateManagement = manual;
            dnsManagement = manual;
            dkimManagement = manual;
          };
        };
        Certificate = {
          reconcile = true;
          match = [ "certificate" ];
          objects.acme = {
            certificate = credential "tls-cert";
            privateKey = credential "tls-key";
          };
        };
        NetworkListener = {
          reconcile = true;
          match = [ "name" ];
          objects = {
            smtp = listener "smtp" "smtp" [ "[::]:25" ] false;
            submissions = listener "submissions" "smtp" [ "[::]:465" ] true;
            submission = listener "submission" "smtp" [ "[::]:587" ] false;
            imaps = listener "imaps" "imap" [ "[::]:993" ] true;
            sieve = listener "sieve" "manageSieve" [ "[::]:4190" ] false;
            http = listener "http" "http" [ "127.0.0.1:${toString httpPort}" ] false;
          };
        };
        MtaRoute = {
          reconcile = true;
          match = [ "name" ];
          objects = {
            local = variant "Local" { name = "local"; };
            resend = variant "Relay" {
              name = "resend";
              host = "smtp.resend.com";
              port = 465;
              implicitTls = true;
              authUsername = "resend";
              authSecret = credential "resend-api-key";
            };
          };
        };
        # Shared mailboxes exist before anyone is a member, so their addresses never bounce.
        # Accounts are matched, not reconciled: reconciling would delete the accounts logins create.
        Account = {
          reconcile = false;
          match = [
            "name"
            "domainId"
          ];
          objects = {
            group-infra = variant "Group" {
              name = "infra";
              domainId = "#sjanglab";
              description = "Server notices, DMARC reports, postmaster and abuse";
              aliases =
                map
                  (name: {
                    inherit name;
                    domainId = "#sjanglab";
                  })
                  [
                    "postmaster"
                    "abuse"
                  ];
            };
            group-orders = variant "Group" {
              name = "orders";
              domainId = "#sjanglab";
              description = "Quotes, order confirmations and shipping from vendors";
            };
            group-receipts = variant "Group" {
              name = "receipts";
              domainId = "#sjanglab";
              description = "Receipts and invoices for Paperless";
            };
          };
        };
        Tracer = {
          reconcile = true;
          match = [ "@type" ];
          objects.journal = variant "Journal" { };
        };
      };
    };
  };

  services.postgresql = {
    enable = true;
    ensureDatabases = [ "stalwart-mail" ];
    ensureUsers = [
      {
        name = "stalwart-mail";
        ensureDBOwnership = true;
      }
    ];
  };

  networking.firewall.allowedTCPPorts = [
    25
    465
    587
    993
    4190
  ];

  systemd.services.stalwart = {
    after = [ "postgresql.target" ];
    requires = [ "postgresql.target" ];
  };
}
