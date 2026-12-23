import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


class RenderCaskTests(unittest.TestCase):
    SAMPLE_SHA256 = "500917632a828a8bbca7e84880c581ce388f02202c1a58d47cda34b3dd38228f"

    def render(self, version="0.2.0", sha256=SAMPLE_SHA256, repo=None):
        cmd = ["bash", "scripts/render-cask.sh", version, sha256]
        if repo is not None:
            cmd.append(repo)
        return subprocess.run(
            cmd,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            check=True,
            timeout=30,
        ).stdout

    def test_uses_symbol_format_for_macos_dependency(self):
        output = self.render()
        self.assertIn("depends_on macos: :sonoma", output)
        self.assertIsNone(
            re.search(r'depends_on\s+macos:\s*["\']', output),
            "depends_on macos must use symbol syntax instead of deprecated string comparison format",
        )

    def test_rendered_cask_has_valid_ruby_syntax(self):
        ruby = shutil.which("ruby")
        if ruby is None:
            self.skipTest("ruby is not installed")
        output = self.render()
        with tempfile.TemporaryDirectory() as tmpdir:
            cask_path = Path(tmpdir) / "lyra.rb"
            cask_path.write_text(output, encoding="utf-8")
            result = subprocess.run(
                [ruby, "-c", str(cask_path)],
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                timeout=30,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
