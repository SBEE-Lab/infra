{
  perSystem =
    {
      config,
      pkgs,
      ...
    }:
    {
      devShells.terraform = pkgs.mkShellNoCC {
        TG_NON_INTERACTIVE = "true";
        # Keep direnv and non-interactive commands on the same Nix provider set.
        TG_NO_AUTO_PROVIDER_CACHE_DIR = "1";
        TG_PROVIDER_CACHE = "false";
        TG_NO_AUTO_INIT = "false";
        INFRA_TERRAFORM_CACHE_KEY = builtins.baseNameOf config.packages.terraform;
        INFRA_TERRAFORM_GUARD = "${pkgs.writeShellScript "terraform-environment-guard" ''
          set -eu
          if [ "''${TG_TF_PATH:-}" != "${config.packages.terraform}/bin/tofu" ] ||
             [ ! -x "${config.packages.terraform}/bin/tofu" ]; then
            echo 'Use the Terraform devshell without overriding TG_TF_PATH.' >&2
            exit 1
          fi
          if [ -n "''${TF_PLUGIN_CACHE_DIR:-}" ] ||
             [ -n "''${TF_CLI_CONFIG_FILE:-}" ] ||
             [ "''${TG_PROVIDER_CACHE:-}" != false ] ||
             [ "''${TG_NO_AUTO_PROVIDER_CACHE_DIR:-}" != 1 ]; then
            echo 'External provider caches or CLI configuration are not supported.' >&2
            exit 1
          fi
          if [ "''${TG_NO_AUTO_INIT:-}" != false ] ||
             [ "''${INFRA_TERRAFORM_CACHE_KEY:-}" != "${builtins.baseNameOf config.packages.terraform}" ] ||
             [ -n "''${TG_DOWNLOAD_DIR:-}" ] ||
             [ -n "''${TF_DATA_DIR:-}" ]; then
            echo 'Use automatic init and the Nix-specific Terragrunt cache without overrides.' >&2
            exit 1
          fi
        ''}";

        packages = [
          pkgs.curl
          pkgs.jq
          pkgs.shellcheck
          pkgs.sops
          pkgs.terragrunt
          pkgs.vultr-cli
          pkgs.yq-go
          config.packages.terraform
        ];

        TG_TF_PATH = "${config.packages.terraform}/bin/tofu";
        TERRAGRUNT_TFPATH = "${config.packages.terraform}/bin/tofu";
      };
      packages = {
        terraform = pkgs.opentofu.withPlugins (p: [
          p.integrations_github
          p.vultr_vultr
          p.hashicorp_external
          p.carlpett_sops
          p.hashicorp_local
          p.hashicorp_null
          p.cloudflare_cloudflare
          p.aminueza_minio
          config.packages.terraform-provider-authentik
          config.packages.terraform-provider-healthchecksio
        ]);
      };
    };
}
