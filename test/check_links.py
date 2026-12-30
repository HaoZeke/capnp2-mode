#!/usr/bin/env python3
"""Check relative links in the markdown files."""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
FILES = ["SECURITY.md", "CHANGELOG.md"]


def main() -> int:
    errors = []
    for name in FILES:
        text = (ROOT / name).read_text(encoding="utf-8")
        for url in re.findall(r"\[[^\]]*\]\(([^)]+)\)", text):
            if url.startswith(("http://", "https://")):
                continue
            if not (ROOT / url.split("#")[0]).exists():
                errors.append(f"{name} -> {url}")
    if errors:
        print("\n".join(errors))
        return 1
    print("links ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
