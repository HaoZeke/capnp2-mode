#!/usr/bin/env python3
"""Check relative links in the parity and security notes."""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]


def main() -> int:
    errors = []
    security = (ROOT / "SECURITY.md").read_text(encoding="utf-8")
    for url in re.findall(r"\[[^\]]*\]\(([^)]+)\)", security):
        if url.startswith("http://") or url.startswith("https://"):
            continue
        target = (ROOT / url).resolve()
        if not target.exists():
            errors.append(f"SECURITY.md -> {url}")
    parity = (ROOT / "docs" / "parity.org").read_text(encoding="utf-8")
    for url in re.findall(r"\[\[file:([^\]#]+)", parity):
        target = (ROOT / "docs" / url).resolve()
        if not target.exists():
            errors.append(f"docs/parity.org -> {url}")
    html = ROOT / "docs" / "parity.html"
    if not html.exists():
        errors.append("docs/parity.html is missing; run emacs -Q --batch -l docs/export.el")
    else:
        page = html.read_text(encoding="utf-8")
        if "AnyList" not in page:
            errors.append("docs/parity.html does not mention AnyList")
        if 'href="../SECURITY.md"' not in page and "SECURITY.md" not in page:
            errors.append("docs/parity.html does not link SECURITY.md")
    if errors:
        print("\n".join(errors))
        return 1
    print("links ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
