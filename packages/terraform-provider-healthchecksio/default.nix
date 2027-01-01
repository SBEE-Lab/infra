{ terraform-providers }:
let
  version = "2.3.0";
in
terraform-providers.mkProvider {
  owner = "kristofferahl";
  repo = "terraform-provider-healthchecksio";
  rev = "v${version}";
  hash = "sha256-mR4mJiXF3YFY0DG9M9EjuR+V1cNTfvbY1gPL5A+V9T0=";
  vendorHash = "sha256-NauILuu4noOVZIBRfueFBx5Mx2sl7GGzyhL7254MndY=";
  spdx = "Apache-2.0";
  homepage = "https://registry.terraform.io/providers/kristofferahl/healthchecksio";
}
