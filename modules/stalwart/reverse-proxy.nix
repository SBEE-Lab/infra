let
  publicDomain = "stalwart.sjanglab.org";
  httpPort = 8082;
  acmeUnit = "acme-${publicDomain}.service";
in
{
  services.sbee.nginx.edgeVhosts.${publicDomain}.reloadServices = [ "stalwart.service" ];

  services.nginx.virtualHosts.${publicDomain} = {
    locations."/" = {
      proxyPass = "http://127.0.0.1:${toString httpPort}";
      proxyWebsockets = true;
      extraConfig = ''
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
      '';
    };
  };

  services.stalwart.credentials = {
    tls-cert = "/var/lib/acme/${publicDomain}/fullchain.pem";
    tls-key = "/var/lib/acme/${publicDomain}/key.pem";
  };

  systemd.services.stalwart = {
    wants = [ acmeUnit ];
    after = [ acmeUnit ];
  };
}
