# Nixbot reverse proxy/TLS endpoint on psi.
# eta provides public ingress; this vhost is the wg-admin upstream.
let
  nixbotDomain = "nixbot.sjanglab.org";
in
{
  imports = [ ../gatus/check.nix ];

  gatusCheck.push = [
    {
      name = "Nixbot";
      group = "ci";
      systemdService = "nixbot.service";
    }
  ];

  services.nginx.enable = true;

  services.nginx.virtualHosts.${nixbotDomain}.fromEdge = true;
}
