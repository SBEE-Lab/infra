import json
import re
import subprocess
from pathlib import Path

from updater import nix_update

REPOSITORY = "https://github.com/goauthentik/terraform-provider-authentik"


def newest_for(server: str, tags: str) -> str:
    """Provider 2026.8.x is tested against server 2026.8.x and is released after it."""
    series = [int(part) for part in server.split(".")[:2]]
    versions = re.findall(r"refs/tags/v(\d+)\.(\d+)\.(\d+)$", tags, re.MULTILINE)
    candidates = [[int(part) for part in version] for version in versions]
    newest = max(version for version in candidates if version[:2] <= series)
    return ".".join(str(part) for part in newest)


def main() -> None:
    pkg_dir = Path(__file__).parent
    lock = json.loads((pkg_dir.parent.parent / "flake.lock").read_text())
    server = lock["nodes"]["authentik-src"]["original"]["ref"].removeprefix("version/")
    tags = subprocess.run(
        ["git", "ls-remote", "--tags", REPOSITORY], stdout=subprocess.PIPE, text=True, check=True
    ).stdout
    nix_update(
        pkg_dir,
        f"--version={newest_for(server, tags)}",
        "--override-filename=packages/terraform-provider-authentik/default.nix",
    )
