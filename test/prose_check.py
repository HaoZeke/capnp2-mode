#!/usr/bin/env python3
"""Reject banned prose in the parity and security notes."""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
FILES = [ROOT / "SECURITY.md", ROOT / "docs" / "parity.org"]
BANNED = re.compile(r"\b(simply|easy|easily|quickly)\b", re.IGNORECASE)
DASHES = ("\u2014", "\u2013")


def main() -> int:
    errors = []
    for path in FILES:
        text = path.read_text(encoding="utf-8")
        for dash in DASHES:
            if dash in text:
                errors.append(f"{path.relative_to(ROOT)} contains a dash character {dash!r}")
        for match in BANNED.finditer(text):
            line = text.count("\n", 0, match.start()) + 1
            errors.append(
                f"{path.relative_to(ROOT)}:{line} contains {match.group(0)!r}"
            )
    if errors:
        print("\n".join(errors))
        return 1
    print("prose ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
