"""Manage user-facing Keep a Changelog entries for releases and CI."""
import argparse
from pathlib import Path
import re
import subprocess
import sys

UNRELEASED_LABELS = ("未发布", "Unreleased")
DEFAULT_HEADER = (
    "# 更新日志\n\n"
    "本文件记录 Lyra 每个面向用户版本的主要变更，格式参考 "
    "[Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)。"
)
FALLBACK_NOTES = "### 维护\n\n- 日常维护与稳定性改进。"

INTERNAL_TYPES = frozenset({"chore", "docs", "style", "test", "ci", "build", "refactor"})
INTERNAL_SCOPES = frozenset({
    "ci", "test", "tests", "release", "docs", "readme",
    "build", "workflow", "lint", "style", "chore", "dev", "changelog",
})
SECTION_ORDER = ("破坏性变更", "新增", "优化", "修复", "回退")
TYPE_TO_SECTION = {
    "feat": "新增",
    "perf": "优化",
    "fix": "修复",
    "revert": "回退",
}

COMMIT_RE = re.compile(r"^(?P<type>[a-zA-Z]+)(?:\((?P<scope>[^)]+)\))?(?P<breaking>!)?:\s*(?P<desc>.+)$")
SECTION_RE = re.compile(r"^## \[([^\]]+)\]", re.MULTILINE)
LINK_DEF_RE = re.compile(r"^\[([^\]]+)\]:\s*(\S+)\s*$")


def normalize_tag(version_or_tag):
    raw = version_or_tag.strip()
    return raw if raw.startswith("v") else f"v{raw}"


def normalize_repo_url(remote_url):
    url = (remote_url or "").strip()
    if not url:
        return ""
    ssh_match = re.match(r"^git@([^:]+):(.+?)(?:\.git)?$", url)
    if ssh_match:
        return f"https://{ssh_match.group(1)}/{ssh_match.group(2)}"
    https_match = re.match(r"^(https?://.+?)(?:\.git)?/?$", url)
    if https_match:
        return https_match.group(1)
    return ""


def strip_reference_links(text):
    """Drop trailing Markdown reference link definitions from a section body."""
    lines = text.splitlines()
    end = len(lines)
    while end > 0:
        stripped = lines[end - 1].strip()
        if not stripped or LINK_DEF_RE.match(stripped):
            end -= 1
            continue
        break
    return "\n".join(lines[:end]).strip()


def split_reference_links(changelog):
    """Split a changelog into (body_without_links, [(label, url), ...])."""
    lines = changelog.splitlines()
    links = []
    end = len(lines)
    while end > 0:
        stripped = lines[end - 1].strip()
        if not stripped:
            end -= 1
            continue
        match = LINK_DEF_RE.match(stripped)
        if match:
            links.append((match.group(1), match.group(2)))
            end -= 1
            continue
        break
    links.reverse()
    return "\n".join(lines[:end]).rstrip(), links


def extract_section(changelog, labels):
    """Extract the body of the first section matching any label in `labels`."""
    body, _ = split_reference_links(changelog)
    matches = list(SECTION_RE.finditer(body))
    target_set = set(labels)
    for idx, match in enumerate(matches):
        if match.group(1) not in target_set:
            continue
        line_end = body.find("\n", match.end())
        if line_end == -1:
            return ""
        next_start = matches[idx + 1].start() if idx + 1 < len(matches) else len(body)
        return strip_reference_links(body[line_end + 1:next_start])
    return None


def extract_version_notes(changelog, version_or_tag):
    tag = normalize_tag(version_or_tag)
    notes = extract_section(changelog, (tag,))
    if notes is None:
        raise ValueError(f"Missing release notes for {tag}")
    if not notes:
        raise ValueError(f"Empty release notes for {tag}")
    return notes


def extract_unreleased_notes(changelog):
    notes = extract_section(changelog, UNRELEASED_LABELS)
    return notes or ""


def generate_notes_from_subjects(subjects):
    """Build concise, user-facing release notes from Conventional Commit subjects."""
    groups = {name: [] for name in SECTION_ORDER}
    for raw in subjects:
        subject = raw.strip()
        if not subject:
            continue
        match = COMMIT_RE.match(subject)
        if not match:
            continue
        commit_type = match.group("type").lower()
        scope = (match.group("scope") or "").strip().lower()
        breaking = bool(match.group("breaking"))
        desc = match.group("desc").strip()
        if not desc:
            continue
        if breaking:
            groups["破坏性变更"].append(f"- {desc}")
            continue
        if commit_type in INTERNAL_TYPES:
            continue
        if scope and scope in INTERNAL_SCOPES:
            continue
        section = TYPE_TO_SECTION.get(commit_type)
        if section:
            groups[section].append(f"- {desc}")

    blocks = []
    for heading in SECTION_ORDER:
        items = groups[heading]
        if items:
            blocks.append(f"### {heading}\n\n" + "\n".join(items))
    return "\n\n".join(blocks) if blocks else FALLBACK_NOTES


def read_git_subjects(from_tag=""):
    cmd = ["git", "log", "--no-merges", "--pretty=tformat:%s"]
    if from_tag:
        cmd.insert(2, f"{from_tag}..HEAD")
    result = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, check=True, timeout=30)
    return result.stdout.splitlines()


def apply_release(changelog, version_or_tag, release_date, notes, prev_tag="", repo_url=""):
    """Insert a new release section under `## [未发布]` and refresh reference links."""
    tag = normalize_tag(version_or_tag)
    clean_notes = notes.strip()
    if not clean_notes:
        raise ValueError("Release notes must not be empty")

    body, links = split_reference_links(changelog) if changelog.strip() else ("", [])
    matches = list(SECTION_RE.finditer(body))

    if matches:
        preamble = body[:matches[0].start()].rstrip()
        first_label = matches[0].group(1)
        if first_label in UNRELEASED_LABELS:
            unreleased_label = first_label
            rest = body[matches[1].start():].lstrip() if len(matches) > 1 else ""
        else:
            unreleased_label = UNRELEASED_LABELS[0]
            rest = body[matches[0].start():].lstrip()
    else:
        preamble = body.strip() or DEFAULT_HEADER
        unreleased_label = UNRELEASED_LABELS[0]
        rest = ""

    parts = [
        preamble or DEFAULT_HEADER,
        f"## [{unreleased_label}]",
        f"## [{tag}] - {release_date}\n\n{clean_notes}",
    ]
    if rest:
        parts.append(rest)
    updated_body = "\n\n".join(parts)

    normalized_repo = normalize_repo_url(repo_url)
    if not normalized_repo and links:
        sample_url = links[0][1]
        for marker in ("/compare/", "/releases/tag/"):
            if marker in sample_url:
                normalized_repo = sample_url.split(marker, 1)[0]
                break

    if normalized_repo:
        link_map = {label: url for label, url in links}
        existing_order = [label for label, _ in links if label not in (*UNRELEASED_LABELS, tag)]
        new_links = [(unreleased_label, f"{normalized_repo}/compare/{tag}...HEAD")]
        if prev_tag:
            prev = normalize_tag(prev_tag)
            new_links.append((tag, f"{normalized_repo}/compare/{prev}...{tag}"))
        else:
            new_links.append((tag, f"{normalized_repo}/releases/tag/{tag}"))
        for label in existing_order:
            new_links.append((label, link_map[label]))
        links = new_links

    if links:
        link_lines = "\n".join(f"[{label}]: {url}" for label, url in links)
        return f"{updated_body}\n\n{link_lines}\n"
    return f"{updated_body}\n"


def main(argv=None):
    parser = argparse.ArgumentParser(description="Manage Lyra CHANGELOG.md")
    sub = parser.add_subparsers(dest="command", required=True)

    draft_cmd = sub.add_parser("draft", help="Print release notes draft from Unreleased or git log")
    draft_cmd.add_argument("--changelog", default="CHANGELOG.md")
    draft_cmd.add_argument("--from-tag", default="")
    draft_cmd.add_argument("--source-file", default="", help="Write draft origin label to this file")

    apply_cmd = sub.add_parser("apply", help="Update CHANGELOG.md for a new release")
    apply_cmd.add_argument("--changelog", default="CHANGELOG.md")
    apply_cmd.add_argument("--version", required=True)
    apply_cmd.add_argument("--date", required=True)
    apply_cmd.add_argument("--notes-file", required=True)
    apply_cmd.add_argument("--prev-tag", default="")
    apply_cmd.add_argument("--repo-url", default="")

    extract_cmd = sub.add_parser("extract", help="Extract notes for a released version")
    extract_cmd.add_argument("version")
    extract_cmd.add_argument("--changelog", default="CHANGELOG.md")

    args = parser.parse_args(argv)

    if args.command == "draft":
        changelog_path = Path(args.changelog)
        existing = changelog_path.read_text(encoding="utf-8") if changelog_path.exists() else ""
        unreleased = extract_unreleased_notes(existing)
        if unreleased:
            source = "unreleased"
            notes = unreleased
        else:
            source = "git"
            notes = generate_notes_from_subjects(read_git_subjects(args.from_tag))
        if args.source_file:
            Path(args.source_file).write_text(source, encoding="utf-8")
        print(notes)
        return 0

    if args.command == "apply":
        changelog_path = Path(args.changelog)
        existing = changelog_path.read_text(encoding="utf-8") if changelog_path.exists() else ""
        notes = Path(args.notes_file).read_text(encoding="utf-8")
        updated = apply_release(
            existing,
            args.version,
            args.date,
            notes,
            prev_tag=args.prev_tag,
            repo_url=args.repo_url,
        )
        changelog_path.write_text(updated, encoding="utf-8")
        return 0

    if args.command == "extract":
        changelog_path = Path(args.changelog)
        if not changelog_path.exists():
            raise FileNotFoundError(f"Changelog not found: {changelog_path}")
        print(extract_version_notes(changelog_path.read_text(encoding="utf-8"), args.version))
        return 0

    return 2


if __name__ == "__main__":
    sys.exit(main())
