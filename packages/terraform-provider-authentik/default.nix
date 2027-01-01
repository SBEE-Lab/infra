{ terraform-providers }:
let
  version = "2026.8.2";
in
terraform-providers.mkProvider {
  owner = "goauthentik";
  repo = "terraform-provider-authentik";
  rev = "v${version}";
  hash = "sha256-vI1WO0jpMh2IkOBXGH/DpSZl4sf3p5E93aWZ3aGBm9I=";
  vendorHash = "sha256-dg745GGpMnHzxZN4jgLWHdQaZjpWfUu21bUneZ0dTqQ=";
  spdx = "GPL-3.0-only";
  homepage = "https://registry.terraform.io/providers/goauthentik/authentik";
}
