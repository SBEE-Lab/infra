{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib.infra.monitoring) mkSystemdJobSpec;

  biodbDatabases = {
    blast-nr.enable = true;
    blast-nt.enable = true;
    blast-swissprot.enable = true;
    uniref90.enable = true;
    uniref100.enable = true;
    pdb.enable = true;
    pdb-mmcif.enable = true;
    rnacentral.enable = true;
    pfam.enable = true;
    rfam.enable = true;
  };

in
{
  imports = [
    ../modules/nix-grpc-store.nix
    ../modules/tribuchet
    ../modules/disko/xfs-root.nix
    ../modules/disko/xfs-mdadm.nix
    ../modules/disko/xfs-project-quota.nix
    ../modules/nvidia.nix
    ../modules/k3s
    ../modules/k3s/flux.nix
    ../modules/buildbot/database.nix
    ../modules/buildbot/master.nix
    ../modules/buildbot/reverse-proxy.nix
    ../modules/monitoring/vector
    ../modules/monitoring/exporters/systemd-status.nix
    ../modules/backup/borg.nix
    ../modules/harmonia
    ../modules/container-registry
    ../modules/rustfs
    ../modules/vllm
    ../modules/agentgateway
    ../modules/biodb
    ../modules/biodb/databases.nix
  ];

  disko.rootDisk = "/dev/disk/by-id/nvme-Samsung_SSD_990_PRO_4TB_S7DPNU0Y404280K";

  disko.xfsMdadm = {
    enable = true;
    arrays = {
      workspace = {
        # SSD RAID0 for workspace (16TB total)
        level = 0;
        disks.ssd1 = "/dev/disk/by-id/nvme-Samsung_SSD_9100_PRO_8TB_S7YHNJ0YA05025J";
        disks.ssd2 = "/dev/disk/by-id/nvme-Samsung_SSD_9100_PRO_8TB_S7YHNJ0YA02750H";
        mountpoint = "/workspace";
        extraXfsOptions = [
          "allocsize=16m"
          "pquota"
        ];
      };
      data = {
        # HDD RAID1 for data (30TB usable)
        level = 1;
        disks.hdd1 = "/dev/disk/by-id/ata-ST30000NT011-3V2103_K1S0HG8X";
        disks.hdd2 = "/dev/disk/by-id/ata-ST30000NT011-3V2103_K1S0H1A7";
        mountpoint = "/data";
        extraXfsOptions = [
          "largeio"
          "allocsize=64m"
          "filestreams"
        ];
      };
    };
  };

  disko.xfsProjectQuotas = {
    enable = true;
    filesystems."/workspace".projects.k3s-containerd = {
      id = 1002;
      path = "/workspace/.system/k3s-containerd";
      blockHardLimit = "2t";
    };
    filesystems."/".projects.blobs = {
      id = 1001;
      path = "/blobs";
      blockHardLimit = "200g";
    };
  };

  services.k3s.extraKubeletConfig.systemReserved = {
    cpu = "24";
    memory = "96Gi";
  };

  fileSystems."/var/lib/rancher/k3s/agent/containerd" = {
    device = "/workspace/.system/k3s-containerd";
    fsType = "none";
    options = [ "bind" ];
    depends = [ "/workspace" ];
  };
  systemd.tmpfiles.rules = [
    "d /workspace/.system 0700 root root -"
    "d /workspace/.system/k3s-containerd 0700 root root -"
  ];
  systemd.services.k3s = {
    requires = [ "xfs-project-quota-workspace.service" ];
    after = [ "xfs-project-quota-workspace.service" ];
    unitConfig.RequiresMountsFor = [ "/var/lib/rancher/k3s/agent/containerd" ];
  };
  systemd.services.xfs-project-quota-workspace.unitConfig.RequiresMountsFor = [ "/workspace" ];

  services.fstrim.enable = true;

  services.agentgateway.enable = true;

  networking.hostName = "psi";

  nix.settings.narinfo-cache-negative-ttl = 24 * 60 * 60;

  # Avoid repeating cold binary-cache misses between daily Nixbot builds.
  sops.secrets.github-actions-runner-token = {
    mode = "0400";
    restartUnits = [ "github-runner-release-runner.service" ];
  };

  services.github-runners.release-runner = {
    enable = true;
    url = "https://github.com/SBEE-Lab";
    name = "release-runner";
    runnerGroup = "release-runner";
    tokenFile = config.sops.secrets.github-actions-runner-token.path;
    tokenType = "access";
    replace = true;
    ephemeral = false;
    extraLabels = [
      "psi"
      "gpu"
      "trusted-release"
      "container-release"
    ];
    extraPackages = with pkgs; [
      buildkit
      curl
      docker-buildx
      docker-client
      jq
      skopeo
      syft
      zstd
    ];
    extraEnvironment = {
      DOCKER_BUILDKIT = "1";
      DOCKER_HOST = "unix:///run/docker.sock";
      DOCKER_CLI_PLUGIN_EXTRA_DIRS = "${pkgs.docker-buildx}/libexec/docker/cli-plugins";
    };
    serviceOverrides = {
      PrivateUsers = false;
      SupplementaryGroups = [ "docker" ];
      # Docker socket access is equivalent to root on psi. Restrict this runner
      # group to trusted release workflows and never run fork or PR code here.
    };
  };

  systemd.services.github-runner-release-runner = {
    requires = [ "docker.service" ];
    after = [ "docker.service" ];
  };

  infra.systemdStatusExporter = {
    enable = true;
    units = map (
      name:
      mkSystemdJobSpec {
        unit = "biodb-${name}.service";
        jobClass = "biodb";
        triggerKind = "manual";
        alertEnabled = false;
      }
    ) (builtins.attrNames biodbDatabases);
  };

  services.biodb = {
    enable = true;
    root = "/data/databases";

    databases = biodbDatabases;
  };

  services.prometheus.exporters.nvidia-gpu = {
    enable = true;
    listenAddress = config.infra.currentHost.wg-admin;
    port = 9835;
    extraFlags = [ "--no-shutdown-on-error" ];
  };

  networking.firewall = {
    interfaces."wg-admin".allowedTCPPorts = [
      config.services.prometheus.exporters.nvidia-gpu.port
    ];
  };

  programs.singularity = {
    enable = true;
    package = pkgs.apptainer;
  };

  system.stateVersion = "25.05";
}
