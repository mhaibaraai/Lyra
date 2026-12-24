"""Create a signed Sparkle feed from a verified previous release and the packaged app."""
import html
import os
from pathlib import Path
import plistlib
import re
import subprocess
import xml.etree.ElementTree as ET
import zipfile

NS = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", NS)
SIGN = ".build/artifacts/sparkle/Sparkle/bin/sign_update"
FEED_SUFFIX = "latest/download/appcast.xml"
LINK_DEF_RE = re.compile(r"^\[[^\]]+\]:\s*\S+\s*$")
INLINE_CODE_RE = re.compile(r"`([^`]+)`")
BOLD_RE = re.compile(r"\*\*([^*]+)\*\*")


def sign(*args):
    key = os.environ.get("SPARKLE_PRIVATE_KEY")
    if os.environ.get("GITHUB_ACTIONS") and not key:
        raise ValueError("Missing SPARKLE_PRIVATE_KEY")
    source = ["--ed-key-file", "-"] if key else ["--account", "app.lyra.Lyra"]
    return subprocess.run([SIGN, *source, *args], input=key, text=True, stdout=subprocess.PIPE,
                          check=True, timeout=60).stdout.strip()


def extract_notes(changelog, version):
    marker = f"## [v{version}]"
    if marker not in changelog:
        raise ValueError(f"Missing release notes for v{version}")
    section = changelog.split(marker, 1)[1].split("\n## [", 1)[0]
    lines = section.partition("\n")[2].splitlines()
    end = len(lines)
    while end > 0:
        stripped = lines[end - 1].strip()
        if not stripped or LINK_DEF_RE.match(stripped):
            end -= 1
            continue
        break
    notes = "\n".join(lines[:end]).strip()
    if not notes:
        raise ValueError(f"Empty release notes for v{version}")
    return notes


def render_inline_html(text):
    escaped = html.escape(text)
    escaped = INLINE_CODE_RE.sub(r"<code>\1</code>", escaped)
    return BOLD_RE.sub(r"<strong>\1</strong>", escaped)


def render_notes_html(notes):
    parts = []
    in_list = False
    for raw_line in notes.splitlines():
        line = raw_line.strip()
        if not line:
            if in_list:
                parts.append("</ul>")
                in_list = False
            continue
        if line.startswith("### "):
            if in_list:
                parts.append("</ul>")
                in_list = False
            parts.append(f"<h3>{render_inline_html(line[4:].strip())}</h3>")
        elif line.startswith("- "):
            if not in_list:
                parts.append("<ul>")
                in_list = True
            parts.append(f"<li>{render_inline_html(line[2:].strip())}</li>")
        else:
            if in_list:
                parts.append("</ul>")
                in_list = False
            parts.append(f"<p>{render_inline_html(line)}</p>")
    if in_list:
        parts.append("</ul>")
    return "\n".join(parts)


def make_feed(info, archive, signature, notes, previous):
    build = int(info["CFBundleVersion"])
    version = info["CFBundleShortVersionString"]
    feed_url = info["SUFeedURL"]
    if not feed_url.endswith(FEED_SUFFIX):
        raise ValueError(f"SUFeedURL must end with {FEED_SUFFIX}")
    base = feed_url.removesuffix(FEED_SUFFIX)
    if previous is None:
        root = ET.fromstring('<rss version="2.0"><channel><title>Lyra</title></channel></rss>')
    else:
        root = ET.parse(previous).getroot()
    channel = root.find("channel")
    old = [int(item.findtext(f"{{{NS}}}version")) for item in channel.findall("item")]
    if build <= max(old, default=1):
        raise ValueError("Increase CFBundleVersion before releasing")
    item = ET.Element("item")
    first_item = next((i for i, child in enumerate(channel) if child.tag == "item"), len(channel))
    channel.insert(first_item, item)
    ET.SubElement(item, "title").text = f"Lyra {version}"
    ET.SubElement(item, "description").text = render_notes_html(notes)
    for name, value in (("version", str(build)), ("shortVersionString", version),
                        ("minimumSystemVersion", info["LSMinimumSystemVersion"])):
        ET.SubElement(item, f"{{{NS}}}{name}").text = value
    ET.SubElement(item, "enclosure", {
        "url": f"{base}download/v{version}/{archive.name}",
        "length": str(archive.stat().st_size), "type": "application/octet-stream",
        f"{{{NS}}}edSignature": signature,
    })
    return ET.ElementTree(root)


def main():
    info = plistlib.loads(Path("Resources/Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    archive = Path(f"build/Lyra-{version}-macOS-universal.zip")
    with zipfile.ZipFile(archive) as package:
        if plistlib.loads(package.read("Lyra.app/Contents/Info.plist")) != info:
            raise ValueError("Archive metadata differs from Resources/Info.plist")
    notes = extract_notes(Path("CHANGELOG.md").read_text(encoding="utf-8"), version)
    previous = None
    if os.environ["PREVIOUS_TAG"] != "v0.1.0":
        previous = Path("build/previous.xml")
        sign("--verify", previous)
    signature = sign("-p", archive)
    sign("--verify", archive, signature)
    subprocess.run(["swift", "scripts/verify-update.swift", archive, signature, info["SUPublicEDKey"]],
                   timeout=90, check=True)
    feed = Path("build/appcast.xml")
    make_feed(info, archive, signature, notes, previous).write(feed, encoding="utf-8", xml_declaration=True)
    sign(feed)
    sign("--verify", feed)


if __name__ == "__main__":
    main()
