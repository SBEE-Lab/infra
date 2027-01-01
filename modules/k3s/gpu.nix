{
  config,
  lib,
  pkgs,
  ...
}:
let
  # k3s adds the nvidia-cdi handler when it finds this binary name on PATH (pkg/agent/containerd/runtimes.go).
  toolkitTools = pkgs.runCommand "k3s-nvidia-cdi-runtime" { } ''
    mkdir -p "$out/bin"
    ln -s ${pkgs.nvidia-container-toolkit.tools}/bin/nvidia-container-runtime.cdi "$out/bin/"
  '';
  cdiGenerator = "nvidia-container-toolkit-cdi-generator.service";
  runtimeClass = "nvidia-cdi";
  requestsGpu = ''
    (object.spec.containers + (has(object.spec.initContainers) ? object.spec.initContainers : []))
      .exists(c, has(c.resources) && has(c.resources.limits) && 'nvidia.com/gpu' in c.resources.limits)
  '';
in
{
  config = lib.mkIf config.hardware.nvidia-container-toolkit.enable {
    systemd.services.k3s = {
      path = [ toolkitTools ];
      after = [ cdiGenerator ];
      wants = [ cdiGenerator ];
    };

    services.k3s.autoDeployCharts.nvidia-device-plugin = {
      repo = "https://nvidia.github.io/k8s-device-plugin/stable";
      name = "nvidia-device-plugin";
      version = "0.20.1";
      hash = "sha256-twUULwOsF5Br/PrOkxni97mlcNKvfwTyMlJyPOLAu44=";
      targetNamespace = "kube-system";
      values = {
        runtimeClassName = runtimeClass;
        # The chart's default affinity requires node labels that k3s does not set.
        affinity = null;
        tolerations = [
          {
            key = "nvidia.com/gpu";
            operator = "Exists";
            effect = "NoSchedule";
          }
        ];
        deviceIDStrategy = "index";
        config.map.default = builtins.toJSON {
          version = "v1";
          sharing.timeSlicing.resources = [
            {
              name = "nvidia.com/gpu";
              replicas = 48;
            }
          ];
        };
        image.tag = "v0.20.1@sha256:27c1b2553a690ca3d29889dcd61df97525d46f58272c0be8dc63c2b18f120075";
      };
    };

    services.k3s.manifests.nvidia-gpu-policy.content = [
      {
        apiVersion = "node.k8s.io/v1";
        kind = "RuntimeClass";
        metadata.name = runtimeClass;
        handler = runtimeClass;
      }
      # kubeswap has no option to set a runtime class on the pods it creates.
      {
        apiVersion = "admissionregistration.k8s.io/v1";
        kind = "MutatingAdmissionPolicy";
        metadata.name = "gpu-pods-default-${runtimeClass}";
        spec = {
          failurePolicy = "Fail";
          reinvocationPolicy = "Never";
          matchConstraints.resourceRules = [
            {
              apiGroups = [ "" ];
              apiVersions = [ "v1" ];
              operations = [ "CREATE" ];
              resources = [ "pods" ];
            }
          ];
          matchConditions = [
            {
              name = "requests-gpu-without-runtime-class";
              expression = "!has(object.spec.runtimeClassName) && ${requestsGpu}";
            }
          ];
          mutations = [
            {
              patchType = "ApplyConfiguration";
              applyConfiguration.expression = ''Object{spec: Object.spec{runtimeClassName: "${runtimeClass}"}}'';
            }
          ];
        };
      }
      {
        apiVersion = "admissionregistration.k8s.io/v1";
        kind = "MutatingAdmissionPolicyBinding";
        metadata.name = "gpu-pods-default-${runtimeClass}";
        spec.policyName = "gpu-pods-default-${runtimeClass}";
      }
      {
        apiVersion = "admissionregistration.k8s.io/v1";
        kind = "ValidatingAdmissionPolicy";
        metadata.name = "gpu-pods-use-${runtimeClass}";
        spec = {
          failurePolicy = "Fail";
          matchConstraints.resourceRules = [
            {
              apiGroups = [ "" ];
              apiVersions = [ "v1" ];
              operations = [
                "CREATE"
                "UPDATE"
              ];
              resources = [ "pods" ];
            }
          ];
          validations = [
            {
              expression = "!(${requestsGpu}) || (has(object.spec.runtimeClassName) && object.spec.runtimeClassName == '${runtimeClass}')";
              message = "pods requesting nvidia.com/gpu must set runtimeClassName: ${runtimeClass}";
            }
          ];
        };
      }
      {
        apiVersion = "admissionregistration.k8s.io/v1";
        kind = "ValidatingAdmissionPolicyBinding";
        metadata.name = "gpu-pods-use-${runtimeClass}";
        spec = {
          policyName = "gpu-pods-use-${runtimeClass}";
          validationActions = [ "Deny" ];
        };
      }
    ];
  };
}
