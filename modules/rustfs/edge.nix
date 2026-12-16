_:
let
  domain = "s3.sjanglab.org";
in
{
  imports = [
    ../gatus/check.nix
    ../monitoring/audit/nginx-access-logs.nix
  ];

  infra.nginxAccessLogs.services.${domain} = "rustfs";

  services.nginx = {
    commonHttpConfig = ''
      map $http_host $rustfs_host {
        default "";
        ${domain} ${domain};
        ${domain}:443 ${domain}:443;
      }
      limit_conn_zone $binary_remote_addr zone=rustfs_per_ip:10m;
    '';

    virtualHosts.${domain} = {
      edge.backend = "psi";
      extraConfig = ''
        add_header Strict-Transport-Security "max-age=31536000" always;
        access_log /var/log/nginx/access-audit/rustfs.log nginx_access_json;
        client_header_timeout 15s;
        limit_conn rustfs_per_ip 50;
        limit_conn_status 429;
        if ($rustfs_host = "") { return 400; }
      '';

      # SigV4 signs the path and Host; the map passes only this name's Host through.
      locations."/" = {
        recommendedProxySettings = false;
        extraConfig = ''
          client_max_body_size 0;
          client_body_timeout 300s;
          send_timeout 300s;
          proxy_send_timeout 1800s;
          proxy_read_timeout 1800s;
          proxy_request_buffering off;
          proxy_buffering off;

          proxy_http_version 1.1;
          proxy_set_header Connection "";
          proxy_set_header Host $rustfs_host;
          proxy_set_header X-Real-IP $remote_addr;
          proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
          proxy_set_header X-Forwarded-Proto $scheme;
          proxy_connect_timeout 5s;
        '';
      };
    };
  };

  gatusCheck.pull = [
    {
      name = "RustFS";
      url = "https://${domain}/health";
      group = "storage";
      conditions = [
        "[STATUS] == 200"
      ];
    }
  ];
}
