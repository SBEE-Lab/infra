import re
from pathlib import Path
from urllib.request import urlopen

from updater import nix_update


def main() -> None:
    zot = Path(__file__).parent
    nix_update(zot, "--use-github-releases")

    version = re.findall(r'\bversion = "([^"]+)"', (zot / "default.nix").read_text())[0]
    url = f"https://raw.githubusercontent.com/project-zot/zot/v{version}/Makefile"
    with urlopen(url) as response:
        makefile = response.read().decode()
    zui_version = re.findall(r"^ZUI_VERSION := (commit-\w+)$", makefile, re.MULTILINE)[0]
    nix_update(zot.parent / "zui", f"--version={zui_version}")
