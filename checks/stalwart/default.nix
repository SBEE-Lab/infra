{ lib, pkgs, ... }:
let
  python = lib.getExe pkgs.python3;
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
    imports = [ ../../modules/stalwart/server.nix ];

    virtualisation.memorySize = 2048;

    services.stalwart = {
      credentials = {
        admin = "${adminPassword}";
        tls-cert = "${tls}/cert.pem";
        tls-key = "${tls}/key.pem";
        r2-access-key-id = "${pkgs.writeText "s3-access-key-id" s3AccessKey}";
        r2-secret-access-key = "${pkgs.writeText "s3-secret-access-key" s3SecretKey}";
        resend-api-key = "${pkgs.writeText "resend-api-key" "unused"}";
      };
      provision.singletons.BlobStore.region.url = lib.mkForce "http://127.0.0.1:9000";
    };

    services.rustfs = {
      enable = true;
      environmentFile = "${pkgs.writeText "rustfs.env" ''
        RUSTFS_ACCESS_KEY=${s3AccessKey}
        RUSTFS_SECRET_KEY=${s3SecretKey}
      ''}";
    };

    environment.systemPackages = [ pkgs.rustfs-cli ];
  };

  testScript = ''
    import json

    PROVISIONED = (
        "--singletons SystemSettings Http BlobStore MtaOutboundStrategy "
        "--objects Domain Certificate NetworkListener MtaRoute Tracer"
    )


    def client(arguments: str) -> dict:
        return json.loads(
            machine.succeed(f"${python} ${./client.py} --password-file ${adminPassword} {arguments}")
        )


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

    with subtest("T3: the admin opens a JMAP session"):
        assert client("session")["status"] == 200

    with subtest("T4: a blob written over JMAP lands in the S3 bucket"):
        stored = bucket_objects()
        written = client("blob")
        assert written["roundtrip"], written
        assert bucket_objects() > stored, stored
  '';
}
