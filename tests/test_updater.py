import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[1] / "packages"))

from updater.__main__ import Package, run_custom_update  # noqa: E402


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


if __name__ == "__main__":
    unittest.main()
