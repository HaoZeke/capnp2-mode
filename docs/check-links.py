#!/usr/bin/env python3
"""Check org file links and custom-id targets. Pass --http to HEAD remote links."""

import os
import re
import subprocess
import sys

LINK = re.compile(r"\[\[([^\]]+)\](?:\[[^\]]*\])?\]")
CUSTOM_ID = re.compile(r":CUSTOM_ID:\s*(\S+)")


def org_files(root):
    found = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in (".git", "site")]
        for name in filenames:
            if name.endswith(".org"):
                found.append(os.path.join(dirpath, name))
    return found


def ids_in(path):
    text = open(path, encoding="utf-8").read()
    return set(CUSTOM_ID.findall(text)), text


def main():
    root = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 and not sys.argv[1].startswith("-") else ".")
    check_http = "--http" in sys.argv
    errors = []
    urls = []
    files = org_files(root)
    id_map = {}
    text_map = {}
    for path in files:
        ids, text = ids_in(path)
        id_map[path] = ids
        text_map[path] = text
    for path in files:
        for match in LINK.finditer(text_map[path]):
            raw = match.group(1)
            if raw.startswith("file:"):
                body = raw[5:]
                file_part, _, search = body.partition("::")
                dest = os.path.normpath(os.path.join(os.path.dirname(path), file_part))
                if not os.path.exists(dest):
                    errors.append(f"{path}: missing file {file_part}")
                    continue
                if search.startswith("#"):
                    target_ids = id_map.get(dest)
                    if target_ids is None and dest.endswith(".org"):
                        target_ids, _ = ids_in(dest)
                    if target_ids is not None and search[1:] not in target_ids:
                        errors.append(f"{path}: missing id {search} in {file_part}")
            elif raw.startswith("#"):
                if raw[1:] not in id_map[path]:
                    errors.append(f"{path}: missing id {raw}")
            elif raw.startswith("http://") or raw.startswith("https://"):
                urls.append((path, raw))
            else:
                errors.append(f"{path}: unhandled link {raw}")
    if check_http:
        for path, url in urls:
            ok = False
            last = 1
            for _ in range(4):
                result = subprocess.run(
                    [
                        "curl", "-fsL", "--max-redirs", "5", "--max-time", "40",
                        "-o", "/dev/null", url,
                    ],
                )
                last = result.returncode
                if result.returncode == 0:
                    ok = True
                    break
            if not ok:
                errors.append(f"{path}: http {last} {url}")
    if errors:
        print("\n".join(errors))
        return 1
    print(f"links ok: {len(files)} org files, {len(urls)} remote links")
    return 0


if __name__ == "__main__":
    sys.exit(main())
