{ config, ... }:
{
  # TLS termination and client authentication stay on psi. Eta only makes the
  # NATed builder reachable while forwarding over wg-admin.
  services.nginx.streamConfig = ''
    upstream nix_grpc_psi {
      server ${config.networking.sbee.hosts.psi.wg-admin}:50051;
    }

    server {
      listen 50051;
      proxy_connect_timeout 5s;
      proxy_timeout 24h;
      proxy_socket_keepalive on;
      proxy_pass nix_grpc_psi;
    }
  '';

  networking.firewall.allowedTCPPorts = [ 50051 ];
}
