{
  config,
  lib,
  pkgs,
  ...
}:
let
  namespace = "flux-system";
  secretName = "sbee-flux-github-app";
  appId = 5708978;

  install = pkgs.runCommand "flux-install.yaml" { nativeBuildInputs = [ pkgs.fluxcd ]; } ''
    HOME=$TMPDIR flux install --export \
      --components=source-controller,kustomize-controller,helm-controller > "$out"
  '';

  publishSecret = pkgs.writeShellApplication {
    name = "flux-github-app-secret";
    runtimeInputs = [
      pkgs.jq
      config.services.k3s.package
    ];
    text = ''
      # Client-side apply and k3s manifests copy the whole Secret into an annotation.
      if ! jq -n --arg id ${toString appId} --rawfile key ${config.sops.secrets.flux-github-app-key.path} '{
        apiVersion: "v1",
        kind: "Secret",
        type: "Opaque",
        metadata: { name: "${secretName}", namespace: "${namespace}" },
        stringData: {
          githubAppID: $id,
          githubAppInstallationOwner: "SBEE-Lab",
          githubAppPrivateKey: $key
        }
      }' | k3s kubectl apply --server-side --field-manager=infra -f - >/dev/null 2>&1; then
        echo "failed to publish the Flux GitHub App Secret" >&2
        exit 1
      fi
    '';
  };
in
{
  services.k3s.manifests = {
    flux-install.source = install;
    flux-sync.content = [
      {
        apiVersion = "source.toolkit.fluxcd.io/v1";
        kind = "GitRepository";
        metadata = {
          name = "helm";
          inherit namespace;
        };
        spec = {
          interval = "1m";
          url = "https://github.com/SBEE-Lab/helm";
          ref.branch = "main";
          provider = "github";
          secretRef.name = secretName;
        };
      }
      {
        apiVersion = "kustomize.toolkit.fluxcd.io/v1";
        kind = "Kustomization";
        metadata = {
          name = "psi";
          inherit namespace;
        };
        spec = {
          interval = "10m";
          sourceRef = {
            kind = "GitRepository";
            name = "helm";
          };
          path = "./releases/psi";
          prune = true;
          timeout = "5m";
        };
      }
    ];
  };

  # The model releases mount these as PersistentVolumes, which do not create a missing directory.
  systemd.tmpfiles.rules = [
    "d /workspace/shared/huggingface 0755 root root -"
    "d /var/cache/vllm 0755 root root -"
  ];

  sops.secrets.flux-github-app-key.restartUnits = [ "flux-github-app-secret.service" ];

  systemd.services.flux-github-app-secret = {
    description = "Publish the Flux GitHub App Secret";
    wantedBy = [ "multi-user.target" ];
    requires = [ "k3s.service" ];
    after = [ "k3s.service" ];
    # k3s can report ready before it applies the manifest that creates the namespace.
    startLimitIntervalSec = 0;
    environment.KUBECONFIG = "/etc/rancher/k3s/k3s.yaml";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      Restart = "on-failure";
      RestartSec = "10s";
      TimeoutStartSec = "60s";
      ExecStart = lib.getExe publishSecret;
    };
  };
}
