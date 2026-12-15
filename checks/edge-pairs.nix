{
  lib,
  runCommand,
  nixosConfigurations,
}:
let
  pairs =
    pick:
    lib.concatLists (
      lib.mapAttrsToList (
        host: system:
        lib.mapAttrsToList (domain: vhost: "${domain} on ${pick host vhost}") (
          lib.filterAttrs (_: vhost: pick host vhost != null) system.config.services.nginx.virtualHosts
        )
      ) nixosConfigurations
    );
  relayed = pairs (_: vhost: if vhost.edge != null then vhost.edge.backend else null);
  served = pairs (host: vhost: if vhost.fromEdge then host else null);
  report =
    lib.map (pair: "edge relays ${pair}, which has no fromEdge vhost for it") (
      lib.subtractLists served relayed
    )
    ++ lib.map (pair: "fromEdge vhost ${pair} is relayed by no edge vhost") (
      lib.subtractLists relayed served
    );
in
runCommand "edge-pairs" { } (
  if report == [ ] then
    "touch $out"
  else
    ''
      printf '%s\n' ${lib.escapeShellArgs report} >&2
      exit 1
    ''
)
