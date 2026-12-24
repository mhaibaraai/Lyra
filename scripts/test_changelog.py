from pathlib import Path
import tempfile
import unittest

import changelog


SAMPLE_CHANGELOG = """# 更新日志

本文件记录 Lyra 每个面向用户版本的主要变更。

## [未发布]

### 新增

- **新歌词源**：支持双语逐字歌词。

## [v0.2.0] - 2026-12-17

### 新增

- 支持应用内自动更新。

## [v0.1.0] - 2026-12-17

### 新增

- 首个公开版本。

[未发布]: https://github.com/mhaibaraai/Lyra/compare/v0.2.0...HEAD
[v0.2.0]: https://github.com/mhaibaraai/Lyra/compare/v0.1.0...v0.2.0
[v0.1.0]: https://github.com/mhaibaraai/Lyra/releases/tag/v0.1.0
"""


class ChangelogTests(unittest.TestCase):
    def test_generate_notes_filters_engineering_commits_and_drops_hashes(self):
        subjects = [
            "feat(lyrics): 新增 Apple Music 歌词源",
            "perf(ui): 优化歌词滚动流畅度",
            "fix(search): 修复手动搜词无结果",
            "fix(ci): 修复工作流 YAML 语法",
            "fix(test): 修复单元测试超时",
            "fix(release): 修复发版脚本路径",
            "docs(readme): 更新截图",
            "chore(license): 新增 MIT 协议",
            "style(search): 调整换行格式",
            "refactor(engine): 拆分内部状态机",
            "feat(api)!: 移除旧版配置格式",
        ]
        notes = changelog.generate_notes_from_subjects(subjects)
        self.assertEqual(
            notes,
            "### 破坏性变更\n\n"
            "- 移除旧版配置格式\n\n"
            "### 新增\n\n"
            "- 新增 Apple Music 歌词源\n\n"
            "### 优化\n\n"
            "- 优化歌词滚动流畅度\n\n"
            "### 修复\n\n"
            "- 修复手动搜词无结果",
        )

    def test_generate_notes_falls_back_when_no_user_facing_commits(self):
        subjects = [
            "docs(readme): 更新文档",
            "chore(release): 发布 v0.3.1",
            "fix(ci): 修复工作流",
        ]
        self.assertEqual(changelog.generate_notes_from_subjects(subjects), changelog.FALLBACK_NOTES)

    def test_extract_version_and_unreleased_strip_reference_links(self):
        self.assertEqual(
            changelog.extract_unreleased_notes(SAMPLE_CHANGELOG),
            "### 新增\n\n- **新歌词源**：支持双语逐字歌词。",
        )
        self.assertEqual(
            changelog.extract_version_notes(SAMPLE_CHANGELOG, "0.2.0"),
            "### 新增\n\n- 支持应用内自动更新。",
        )
        self.assertEqual(
            changelog.extract_version_notes(SAMPLE_CHANGELOG, "v0.1.0"),
            "### 新增\n\n- 首个公开版本。",
        )

    def test_apply_release_promotes_unreleased_and_updates_links(self):
        updated = changelog.apply_release(
            SAMPLE_CHANGELOG,
            "0.3.0",
            "2026-12-24",
            "### 新增\n\n- **新歌词源**：支持双语逐字歌词。",
            prev_tag="v0.2.0",
            repo_url="git@github.com:mhaibaraai/Lyra.git",
        )
        self.assertEqual(changelog.extract_unreleased_notes(updated), "")
        self.assertEqual(
            changelog.extract_version_notes(updated, "0.3.0"),
            "### 新增\n\n- **新歌词源**：支持双语逐字歌词。",
        )
        self.assertIn("[未发布]: https://github.com/mhaibaraai/Lyra/compare/v0.3.0...HEAD", updated)
        self.assertIn("[v0.3.0]: https://github.com/mhaibaraai/Lyra/compare/v0.2.0...v0.3.0", updated)
        self.assertIn("[v0.2.0]: https://github.com/mhaibaraai/Lyra/compare/v0.1.0...v0.2.0", updated)

    def test_apply_release_creates_fresh_changelog_for_initial_release(self):
        updated = changelog.apply_release(
            "",
            "0.1.0",
            "2026-12-17",
            "### 新增\n\n- 首个公开版本。",
            repo_url="https://github.com/mhaibaraai/Lyra.git",
        )
        self.assertIn("## [未发布]", updated)
        self.assertIn("## [v0.1.0] - 2026-12-17", updated)
        self.assertIn("[未发布]: https://github.com/mhaibaraai/Lyra/compare/v0.1.0...HEAD", updated)
        self.assertIn("[v0.1.0]: https://github.com/mhaibaraai/Lyra/releases/tag/v0.1.0", updated)

    def test_cli_draft_and_apply_roundtrip(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            cl_path = tmp_dir / "CHANGELOG.md"
            cl_path.write_text(SAMPLE_CHANGELOG, encoding="utf-8")
            notes_path = tmp_dir / "notes.md"
            source_path = tmp_dir / "source.txt"

            notes = changelog.extract_unreleased_notes(cl_path.read_text(encoding="utf-8"))
            notes_path.write_text(notes, encoding="utf-8")

            self.assertEqual(
                changelog.main([
                    "draft",
                    "--changelog", str(cl_path),
                    "--source-file", str(source_path),
                ]),
                0,
            )
            self.assertEqual(source_path.read_text(encoding="utf-8"), "unreleased")

            self.assertEqual(
                changelog.main([
                    "apply",
                    "--changelog", str(cl_path),
                    "--version", "0.3.0",
                    "--date", "2026-12-24",
                    "--notes-file", str(notes_path),
                    "--prev-tag", "v0.2.0",
                ]),
                0,
            )
            applied = cl_path.read_text(encoding="utf-8")
            self.assertEqual(changelog.extract_unreleased_notes(applied), "")
            self.assertEqual(changelog.extract_version_notes(applied, "v0.3.0"), notes)

    def test_repo_changelog_parses_all_released_versions(self):
        repo_changelog = Path("CHANGELOG.md").read_text(encoding="utf-8")
        for version in ("0.3.1", "0.3.0", "0.2.1", "0.2.0", "0.1.0"):
            notes = changelog.extract_version_notes(repo_changelog, version)
            self.assertTrue(notes)
            self.assertNotIn("https://github.com/", notes)


if __name__ == "__main__":
    unittest.main()
