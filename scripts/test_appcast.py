import plistlib
from pathlib import Path
import subprocess
import tempfile
import unittest

from appcast import NS, extract_notes, make_feed, render_notes_html


class FeedTests(unittest.TestCase):
    def setUp(self):
        self.info = plistlib.loads(Path("Resources/Info.plist").read_bytes())
        self.info.update(CFBundleVersion="2", CFBundleShortVersionString="0.1.1")
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.archive = Path(directory.name) / "Lyra-0.1.1-macOS-universal.zip"
        self.archive.write_bytes(b"archive")
        self.previous = self.archive.with_suffix(".xml")

    def feed(self, previous=None):
        return make_feed(self.info, self.archive, "signature", "### 新增\n\n- <script>&", previous)

    def test_signed_feed_configuration(self):
        for key in ("SURequireSignedFeed", "SUVerifyUpdateBeforeExtraction"):
            self.assertIs(self.info[key], True)
        self.assertEqual(self.info["SUScheduledCheckInterval"], 86400)
        self.assertFalse(self.info["SUAutomaticallyUpdate"])

    def test_artifact_metadata(self):
        item = self.feed().find("channel/item")
        enclosure = item.find("enclosure")
        self.assertEqual(enclosure.get("length"), "7")
        self.assertEqual(enclosure.get(f"{{{NS}}}edSignature"), "signature")
        self.assertEqual(enclosure.get("url"),
                         "https://github.com/mhaibaraai/Lyra/releases/download/v0.1.1/" + self.archive.name)
        description = item.findtext("description")
        self.assertIn("<h3>新增</h3>", description)
        self.assertIn("<ul>\n<li>&lt;script&gt;&amp;</li>\n</ul>", description)
        self.assertNotIn("<script>", description)

    def test_history_and_build_order(self):
        self.feed().write(self.previous)
        for build in ("1", "2"):
            self.info["CFBundleVersion"] = build
            with self.assertRaisesRegex(ValueError, "CFBundleVersion"):
                self.feed(self.previous)
        self.info.update(CFBundleVersion="3", CFBundleShortVersionString="0.1.2")
        self.archive = self.archive.with_name("Lyra-0.1.2-macOS-universal.zip")
        self.archive.touch()
        items = self.feed(self.previous).findall("channel/item")
        self.assertEqual([i.findtext(f"{{{NS}}}version") for i in items], ["3", "2"])

    def test_invalid_feed_url_rejected(self):
        self.info["SUFeedURL"] = "https://example.com/appcast.xml"
        with self.assertRaisesRegex(ValueError, "SUFeedURL"):
            self.feed()

    def test_extract_notes_and_render_html(self):
        changelog = (
            "# 更新日志\n\n"
            "## [v0.2.0] - 2026-12-18\n\n"
            "### 新增\n\n"
            "- **自动更新**：支持 `Sparkle 2` 一键升级\n\n"
            "说明段落\n\n"
            "## [v0.1.0] - 2026-12-17\n\n"
            "- 初始版本\n\n"
            "[v0.2.0]: https://github.com/mhaibaraai/Lyra/compare/v0.1.0...v0.2.0\n"
            "[v0.1.0]: https://github.com/mhaibaraai/Lyra/releases/tag/v0.1.0\n"
        )
        notes = extract_notes(changelog, "0.2.0")
        self.assertEqual(notes, "### 新增\n\n- **自动更新**：支持 `Sparkle 2` 一键升级\n\n说明段落")
        self.assertEqual(
            render_notes_html(notes),
            "<h3>新增</h3>\n<ul>\n<li><strong>自动更新</strong>：支持 <code>Sparkle 2</code> 一键升级</li>\n</ul>\n<p>说明段落</p>",
        )
        self.assertEqual(extract_notes(changelog, "0.1.0"), "- 初始版本")
        with self.assertRaisesRegex(ValueError, "Missing release notes"):
            extract_notes(changelog, "9.9.9")
        with self.assertRaisesRegex(ValueError, "Empty release notes"):
            extract_notes("## [v0.3.0] - 2026-12-19\n\n## [v0.2.0] - 2026-12-18\n- x\n", "0.3.0")

    def test_verify_update_script_validates_ed25519_signature(self):
        keygen = (
            "import CryptoKit\n"
            "import Foundation\n"
            "let key = Curve25519.Signing.PrivateKey()\n"
            "let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))\n"
            "let sig = try key.signature(for: data).base64EncodedString()\n"
            "let pub = key.publicKey.rawRepresentation.base64EncodedString()\n"
            "print(sig)\nprint(pub)\n"
        )
        generated = subprocess.run(
            ["swift", "-", str(self.archive)],
            input=keygen, text=True, stdout=subprocess.PIPE, check=True, timeout=90,
        ).stdout.strip().splitlines()
        signature, public_key = generated[0], generated[1]

        subprocess.run(
            ["swift", "scripts/verify-update.swift", str(self.archive), signature, public_key],
            check=True, timeout=90,
        )
        self.archive.write_bytes(b"tampered")
        bad = subprocess.run(
            ["swift", "scripts/verify-update.swift", str(self.archive), signature, public_key],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=90,
        )
        self.assertNotEqual(bad.returncode, 0)
