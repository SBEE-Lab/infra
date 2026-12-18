{ lib, pkgs, ... }:
let
  python = lib.getExe pkgs.python3;
  idpPython = pkgs.python3.withPackages (ps: [
    ps.cryptography
    ps.pyjwt
  ]);
  idpPort = 9100;
  hostname = "stalwart.sjanglab.org";
  adminPassword = pkgs.writeText "stalwart-admin-password" "test-admin-password";
  s3AccessKey = "BKIKJAA5BMMU2RHO6IBB";
  s3SecretKey = "V7f1CwQqAcwo80UEIJEjc5gVQUSSx5ohQ9GSrr12";
  tls = pkgs.runCommand "stalwart-test-tls" { nativeBuildInputs = [ pkgs.openssl ]; } ''
    mkdir $out
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 3650 \
      -subj /CN=${hostname} -addext subjectAltName=DNS:${hostname} \
      -keyout $out/key.pem -out $out/cert.pem
  '';
  bulwarkSecrets = pkgs.runCommand "bulwark-test-secrets" { nativeBuildInputs = [ pkgs.openssl ]; } ''
    mkdir $out
    openssl genpkey -algorithm ed25519 -out $out/bulwark-plugin-signing-key
    openssl pkey -in $out/bulwark-plugin-signing-key -pubout -out $out/plugin-signing-key.pub
    openssl rand -hex 32 > $out/bulwark-session-secret
    echo test-client-secret > $out/bulwark-oidc-client-secret
  '';
  bootstrap = pkgs.writeText "bootstrap.conf" ''
    [Service]
    Environment=STALWART_RECOVERY_MODE=true
    Environment=STALWART_RECOVERY_MODE_BIND=127.0.0.1
    Environment=STALWART_RECOVERY_MODE_PORT=8082
  '';
in
{
  name = "stalwart";

  nodes.machine = {
    imports = [
      ../server.nix
      ../authentik.nix
      ../../bulwark
      {
        options.services.nginx.virtualHosts = lib.mkOption {
          type = lib.types.attrsOf (
            lib.types.submodule {
              options.edge = lib.mkOption {
                type = lib.types.nullOr (lib.types.attrsOf lib.types.anything);
                default = null;
              };
            }
          );
        };
        options.sops.secrets = lib.mkOption {
          type = lib.types.attrsOf (
            lib.types.submodule (
              { name, ... }:
              {
                freeformType = lib.types.attrsOf lib.types.anything;
                options.path = lib.mkOption {
                  type = lib.types.str;
                  default = "${bulwarkSecrets}/${name}";
                };
              }
            )
          );
        };
      }
    ];

    virtualisation.memorySize = 3072;

    services.bulwark.settings.oauth = {
      issuerUrl = lib.mkForce "http://127.0.0.1:${toString idpPort}/application/o/bulwark/";
      allowPrivateEndpoints = true;
    };

    services.nginx = {
      enable = true;
      virtualHosts."mail.sjanglab.org" = {
        addSSL = true;
        sslCertificate = "${tls}/cert.pem";
        sslCertificateKey = "${tls}/key.pem";
      };
    };

    services.stalwart = {
      credentials = {
        admin = "${adminPassword}";
        tls-cert = "${tls}/cert.pem";
        tls-key = "${tls}/key.pem";
        r2-access-key-id = "${pkgs.writeText "s3-access-key-id" s3AccessKey}";
        r2-secret-access-key = "${pkgs.writeText "s3-secret-access-key" s3SecretKey}";
        resend-api-key = "${pkgs.writeText "resend-api-key" "unused"}";
      };
      provision = {
        singletons.BlobStore.region.url = lib.mkForce "http://127.0.0.1:9000";
        objects.Directory.objects.authentik.issuerUrl =
          lib.mkForce "http://127.0.0.1:${toString idpPort}/application/o/bulwark/";
      };
    };

    systemd.services.fake-idp = {
      wantedBy = [ "multi-user.target" ];
      before = [ "stalwart.service" ];
      serviceConfig.ExecStart = lib.escapeShellArgs [
        "${idpPython}/bin/python3"
        "${./idp.py}"
        "--port"
        (toString idpPort)
        "--slug"
        "bulwark"
        "--client-id"
        "bulwark"
      ];
    };

    systemd.services.stalwart = {
      wants = [ "fake-idp.service" ];
      after = [ "fake-idp.service" ];
    };

    services.rustfs = {
      enable = true;
      environmentFile = "${pkgs.writeText "rustfs.env" ''
        RUSTFS_ACCESS_KEY=${s3AccessKey}
        RUSTFS_SECRET_KEY=${s3SecretKey}
      ''}";
    };

    environment.systemPackages = [ pkgs.rustfs-cli ];

    # The VM has no DNS; without a resolver that answers at once, every SPF, DMARC and
    # spam filter lookup in a delivery waits out its timeout.
    services.dnsmasq = {
      enable = true;
      resolveLocalQueries = true;
      settings.no-resolv = true;
    };
  };

  testScript = ''
    import json
    import shlex

    PROVISIONED = (
        "--singletons SystemSettings Http BlobStore MtaOutboundStrategy Authentication "
        "--objects Domain Certificate NetworkListener MtaRoute Tracer Directory Account"
    )
    MAIL = "urn:ietf:params:oauth:scope:mail"
    WEBMAIL = " ".join(
        [
            "openid email profile",
            MAIL,
            "urn:ietf:params:oauth:scope:contacts",
            "urn:ietf:params:oauth:scope:calendars",
            "urn:ietf:params:oauth:scope:files",
            "urn:stalwart:oauth:scope:security",
        ]
    )


    def cli(arguments: str) -> dict:
        return json.loads(machine.succeed(f"${python} ${./client.py} {arguments}"))


    def client(arguments: str) -> dict:
        return cli(f"--password-file ${adminPassword} {arguments}")


    def bearer(token: str, arguments: str) -> dict:
        return cli(f"--token {token} {arguments}")


    def mint(expires_in: int = 300, **claims: object) -> str:
        if "mail_name" in claims:
            claims.setdefault("mail_groups", [])
        return cli(f"mint --expires-in={expires_in} {shlex.quote(json.dumps(claims))}")["token"]


    def idp_calls(endpoint: str) -> int:
        return cli("idp-stats").get(endpoint, 0)


    def bucket_objects() -> int:
        listing = json.loads(
            machine.succeed("rc --json object list --recursive --summarize s3/stalwart-mail-blobs")
        )
        return listing["summary"]["total_objects"]


    start_all()
    machine.wait_for_unit("rustfs.service")
    machine.wait_for_open_port(9000)
    machine.succeed("rc alias set s3 http://127.0.0.1:9000 ${s3AccessKey} ${s3SecretKey}")
    machine.succeed("rc bucket create s3/stalwart-mail-blobs")
    machine.wait_for_unit("fake-idp.service")
    machine.wait_for_open_port(${toString idpPort}, "127.0.0.1")
    machine.wait_for_unit("stalwart.service")

    with subtest("T0: an empty database is provisioned in recovery mode"):
        machine.succeed("systemctl stop stalwart.service")
        machine.succeed("runuser -u postgres -- dropdb stalwart-mail")
        machine.succeed("systemctl restart postgresql-setup.service")
        machine.succeed(
            "install -D -m 0644 ${bootstrap} /run/systemd/system/stalwart.service.d/bootstrap.conf"
        )
        machine.succeed("systemctl daemon-reload")
        machine.succeed("systemctl start stalwart-provision.service")
        machine.succeed("rm /run/systemd/system/stalwart.service.d/bootstrap.conf")
        machine.succeed("systemctl daemon-reload")
        machine.succeed("systemctl restart stalwart.service")
        for port in [25, 465, 587, 993, 4190, 8082]:
            machine.wait_for_open_port(port)

    with subtest("T0: a second provisioning run changes nothing"):
        before = client(f"registry {PROVISIONED}")
        machine.succeed("systemctl start stalwart-provision.service")
        after = client(f"registry {PROVISIONED}")
        assert before == after, (before, after)

    with subtest("T1: sjanglab.org is the only domain"):
        domains = client("registry --objects Domain")["Domain"]
        assert [domain["name"] for domain in domains] == ["sjanglab.org"], domains

    with subtest("T2: an unknown local recipient is rejected"):
        reply = client("rcpt nobody@sjanglab.org")
        assert "${hostname}" in reply["banner"], reply
        assert reply["rcpt"][0] == 550, reply

    with subtest("T3: the fallback admin opens a JMAP session with the OIDC directory active"):
        assert client("session")["status"] == 200

    with subtest("T4: a blob written over JMAP lands in the S3 bucket"):
        stored = bucket_objects()
        written = client("blob")
        assert written["roundtrip"], written
        assert bucket_objects() > stored, stored

    with subtest("T5: an authentik token opens the account <username>@sjanglab.org"):
        token = mint(
            mail_name="alice",
            email="alice@example.com",
            groups=["sjanglab-admins"],
            scope=f"openid email profile {MAIL}",
        )
        reply = bearer(token, "session")
        assert reply["status"] == 200, reply
        accounts = client("registry --objects Account")["Account"]
        users = [a["emailAddress"] for a in accounts if a["@type"] == "User"]
        assert users == ["alice@sjanglab.org"], accounts
        jwks_after_first_login = idp_calls("jwks")

    with subtest("T6: a token issued to another client is rejected"):
        token = mint(
            mail_name="alice", scope=f"openid {MAIL}", aud="other-app", azp="other-app"
        )
        assert bearer(token, "session")["status"] == 401

    with subtest("T7: an expired token is rejected"):
        token = mint(expires_in=-3600, mail_name="alice", scope=f"openid {MAIL}")
        assert bearer(token, "session")["status"] == 401

    with subtest("T8: a token without a mail scope is rejected"):
        token = mint(mail_name="alice", scope="openid email profile")
        assert bearer(token, "session")["status"] == 401

    with subtest("T9: token logins create no domain"):
        domains = client("registry --objects Domain")["Domain"]
        assert [domain["name"] for domain in domains] == ["sjanglab.org"], domains

    with subtest("perf: 50 bearer requests reach the IdP for neither userinfo nor keys"):
        claims = shlex.quote(json.dumps({"mail_name": "alice", "mail_groups": [], "scope": WEBMAIL}))
        userinfo_before = idp_calls("userinfo")
        statuses = cli(f"bench --count 50 {claims}")["statuses"]
        userinfo = idp_calls("userinfo") - userinfo_before
        jwks = idp_calls("jwks") - jwks_after_first_login
        print(f"MEASURE userinfo_calls_per_50_jmap_requests={userinfo} jwks_fetches={jwks}")
        assert statuses == [200] * 50, statuses
        assert userinfo == 0, userinfo
        assert jwks <= 1, jwks

    with subtest("perf: a token without mail_name is counted at userinfo"):
        userinfo_before = idp_calls("userinfo")
        token = mint(sub="bob", scope=f"openid {MAIL}")
        assert bearer(token, "session")["status"] == 200
        assert idp_calls("userinfo") - userinfo_before == 1

    with subtest("T14: a user whose email local part another user shares gets no mailbox"):
        token = mint(sub="kim", email="kim@gmail.com", shared_local_part=True, scope=f"openid email {MAIL}")
        assert bearer(token, "session")["status"] == 401
        accounts = client("registry --objects Account")["Account"]
        assert not any(a["emailAddress"].startswith("kim@") for a in accounts), accounts
        domains = client("registry --objects Domain")["Domain"]
        assert [domain["name"] for domain in domains] == ["sjanglab.org"], domains

    with subtest("T10: an app password made with a webmail token logs in to IMAP and SMTP"):
        mail_only = mint(mail_name="alice", scope=f"openid {MAIL}")
        refused = bearer(mail_only, "app-password-create")
        assert "secret" not in refused, refused
        webmail = mint(mail_name="alice", scope=WEBMAIL)
        created = bearer(webmail, "app-password-create")
        assert created.get("secret", "").startswith("app_"), created
        secret = shlex.quote(created["secret"])
        assert cli(f"imap-login alice@sjanglab.org {secret}")["ok"]
        assert cli(f"smtp-login alice@sjanglab.org {secret}")["ok"]

    with subtest("T11: a deleted app password no longer logs in"):
        assert bearer(webmail, f"app-password-destroy {created['id']}")["destroyed"]
        assert not cli(f"imap-login alice@sjanglab.org {secret}")["ok"]

    with subtest("T13: a password that is not an app password does not log in"):
        assert not cli("imap-login alice@sjanglab.org not-an-app-password")["ok"]

    with subtest("T12: disabling the account stops its app passwords"):
        webmail = mint(mail_name="alice", scope=WEBMAIL)
        secret = shlex.quote(bearer(webmail, "app-password-create")["secret"])
        assert cli(f"imap-login alice@sjanglab.org {secret}")["ok"]
        disabled = client("disable alice@sjanglab.org")
        assert disabled["updated"], disabled
        assert not cli(f"imap-login alice@sjanglab.org {secret}")["ok"]

    with subtest("T15: shared mailboxes take mail before they have members"):
        for address in ["infra", "orders", "receipts", "postmaster", "abuse"]:
            reply = client(f"rcpt {address}@sjanglab.org")
            assert reply["rcpt"][0] == 250, (address, reply)
        for address in ["postmaster", "receipts"]:
            machine.wait_until_succeeds(
                f"${python} ${./client.py} deliver {address}@sjanglab.org"
                " | grep -q '\"refused\": \\[\\]'",
                timeout=120,
            )

    with subtest("T16: a member named in mail_groups opens the shared mailbox"):
        member = mint(mail_name="dave", mail_groups=["infra"], scope=WEBMAIL)
        machine.wait_until_succeeds(
            f"${python} ${./client.py} --token {member} count infra@sjanglab.org"
            " | grep -q '\"total\": 1'",
            timeout=60,
        )
        assert not bearer(member, "count receipts@sjanglab.org")["visible"]

    with subtest("T17: logins do not duplicate the shared mailboxes"):
        groups = [
            account["name"]
            for account in client("registry --objects Account")["Account"]
            if account["@type"] == "Group"
        ]
        assert sorted(groups) == ["infra", "orders", "receipts"], groups

    with subtest("T18: a token without the group takes the mailbox away"):
        former = mint(mail_name="dave", mail_groups=[], scope=WEBMAIL)
        assert not bearer(former, "count infra@sjanglab.org")["visible"]

    with subtest("B1: Bulwark starts with its plugins signed and turned on"):
        machine.wait_for_unit("bulwark.service")
        machine.wait_for_open_port(3000, "::1")
        plugins = machine.succeed("ls /var/lib/bulwark/admin/plugins/*.js").split()
        assert len(plugins) == 2, plugins
        for plugin in plugins:
            machine.succeed(
                f"base64 -d {plugin[:-3]}.sig > /tmp/plugin.sig && "
                f"${lib.getExe pkgs.openssl} pkeyutl -verify -pubin "
                f"-inkey ${bulwarkSecrets}/plugin-signing-key.pub -rawin -in {plugin} -sigfile /tmp/plugin.sig"
            )
        policy = json.loads(machine.succeed("cat /var/lib/bulwark/admin/policy.json"))
        assert policy["features"]["pluginsEnabled"], policy

    with subtest("B2: the webmail asks Authentik for the scopes Stalwart needs"):
        config = json.loads(
            machine.succeed(
                "curl -sfk --resolve mail.sjanglab.org:443:127.0.0.1 https://mail.sjanglab.org/api/config"
            )
        )
        wanted = set(WEBMAIL.split()) | {"offline_access"}
        assert wanted <= set(config["oauthScopes"].split()), config

    with subtest("B3: the JMAP session reaches Stalwart on the webmail origin"):
        token = mint(mail_name="carol", scope=WEBMAIL)
        # Stalwart refuses a loopback client address in X-Forwarded-For.
        address = machine.succeed("ip -4 -o addr show eth1 | awk '{print $4}' | cut -d/ -f1").strip()
        session = machine.succeed(
            f"curl -sfk --resolve mail.sjanglab.org:443:{address} "
            f"-H 'Authorization: Bearer {token}' https://mail.sjanglab.org/.well-known/jmap"
        )
        assert "https://mail.sjanglab.org/" in session, session
        assert "stalwart.sjanglab.org" not in session, session
  '';
}
