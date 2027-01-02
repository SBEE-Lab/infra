import importlib.util
import sys
import tempfile
import unittest
from pathlib import Path
from types import ModuleType

PACKAGES = Path(__file__).parents[1] / "packages"
sys.path.insert(0, str(PACKAGES))

from updater.__main__ import Package, run_custom_update  # noqa: E402


def load_update_script(package: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(
        f"update_{package}", PACKAGES / package / "update.py"
    )
    assert spec is not None
    assert spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class CustomUpdateTest(unittest.TestCase):
    def run_script(self, script: str) -> bool:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            (path / "update.py").write_text(script)
            return run_custom_update(Package(name="example", method="custom", path=path))

    def test_raising_script_is_a_failed_update(self) -> None:
        self.assertFalse(self.run_script("def main():\n    raise RuntimeError('no network')\n"))

    def test_returning_script_is_a_successful_update(self) -> None:
        self.assertTrue(self.run_script("def main():\n    pass\n"))


class AuthentikProviderVersionTest(unittest.TestCase):
    TAGS = "\n".join(
        f"0000\trefs/tags/{tag}"
        for tag in ("v2026.8.2", "v2026.8.10", "v2026.11.0", "v2026.11.1-rc1", "v2027.2.0")
    )

    def newest(self, server: str) -> str:
        return load_update_script("terraform-provider-authentik").newest_for(server, self.TAGS)

    def test_takes_the_newest_patch_of_the_server_series(self) -> None:
        self.assertEqual(self.newest("2026.8.7"), "2026.8.10")

    def test_ignores_later_series_and_prereleases(self) -> None:
        self.assertEqual(self.newest("2026.11.1"), "2026.11.0")

    def test_keeps_the_previous_series_until_the_provider_follows(self) -> None:
        self.assertEqual(self.newest("2026.12.0"), "2026.11.0")


if __name__ == "__main__":
    unittest.main()
