import json
import re
import subprocess
from pathlib import Path

from updater import read_srcs, update_srcs


def skopeo(command: str, *args: str) -> str:
    return subprocess.run(
        ["skopeo", command, "--no-creds", *args], stdout=subprocess.PIPE, text=True, check=True
    ).stdout


def main() -> None:
    pkg_dir = Path(__file__).parent
    image = read_srcs(pkg_dir)["url"]
    tags = json.loads(skopeo("list-tags", f"docker://{image}"))["Tags"]
    releases = [tag for tag in tags if re.fullmatch(r"\d+\.\d+\.\d+", tag)]
    version = max(releases, key=lambda tag: [int(part) for part in tag.split(".")])
    digest = skopeo("inspect", "--no-tags", "--format={{.Digest}}", f"docker://{image}:{version}")
    update_srcs(pkg_dir, version, image, digest.strip())
