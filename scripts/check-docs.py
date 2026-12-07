#!/usr/bin/env python3
"""Check documentation links, gallery assets, and the download version in the landing pages."""
from html.parser import HTMLParser
from pathlib import Path
import re
import sys
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / "docs"
VERSION = re.search(r"MARKETING_VERSION:\s*['\"]?([\d.]+)", (ROOT / "project.yml").read_text())[1]
errors = []


def check_url(source, url):
    url = url.strip()
    parsed = urlsplit(url)
    if parsed.scheme or parsed.netloc:
        if source.suffix == ".html" and "/releases/download/" in parsed.path:
            if f"/releases/download/v{VERSION}/" not in parsed.path:
                errors.append(f"{source.name}: stale download version {url}")
        return
    if parsed.path and not (source.parent / unquote(parsed.path)).exists():
        errors.append(f"{source.relative_to(ROOT)}: missing {url}")


class Links(HTMLParser):
    def __init__(self, source):
        super().__init__()
        self.source = source
        self.ids = set()
        self.anchors = []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if "id" in attrs:
            self.ids.add(attrs["id"])
        for key in ("href", "src", "data-image"):
            if attrs.get(key):
                check_url(self.source, attrs[key])
                if attrs[key].startswith("#"):
                    self.anchors.append(attrs[key][1:])


def main():
    files = [*ROOT.glob("*.md"), *DOCS.rglob("*.md"), *DOCS.glob("*.html")]
    for source in files:
        content = source.read_text()
        links = Links(source)
        links.feed(content)
        if source.suffix == ".md":
            content = re.sub(r"```.*?```", "", content, flags=re.S)
            for url in re.findall(r"\]\(([^\s)]+)\)", content):
                check_url(source, url)
        else:
            for anchor in links.anchors:
                if anchor not in links.ids:
                    errors.append(f"{source.name}: missing #{anchor}")
    badge = (DOCS / "images/release-badge.svg").read_text()
    if f">{VERSION}<" not in badge:
        errors.append("Release badge version differs from project.yml")
    if errors:
        sys.exit("\n".join(errors))
    print(f"Checked links in {len(files)} documents and pages for PhotoPick {VERSION}")


if __name__ == "__main__":
    main()
