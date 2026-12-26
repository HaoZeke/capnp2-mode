#!/usr/bin/env python3
"""Check org links, plain URLs, and the HTML export.

Pass --http to fetch remote links. Org 9.6.15 ends a plain link on a
non-punctuation character or on /. A plain URL that ends in ++ loses that
suffix in the HTML href. This script rejects that URL, an HTML anchor
followed by +, a site href with no file, and a relative link in site
markdown with no file.
"""

import html
import os
import re
import string
import subprocess
import sys

LINK = re.compile(r"\[\[([^\]]+)\](?:\[[^\]]*\])?\]")
CUSTOM_ID = re.compile(r":CUSTOM_ID:\s*(\S+)")
BLOCK = re.compile(
    r"^#\+BEGIN_(?:SRC|EXAMPLE|EXPORT|VERSE)[^\n]*\n.*?^#\+END_(?:SRC|EXAMPLE|EXPORT|VERSE)[^\n]*\n?",
    re.M | re.S | re.I,
)
BRACKET = re.compile(r"\[\[[^\]]+\](?:\[[^\]]*\])?\]")
PLAIN_URL = re.compile(r"https?://[^\s\[\]<>]+")
HREF = re.compile(r"""href\s*=\s*(['"])(.*?)\1""", re.I | re.S)
ID_ATTR = re.compile(r"""\bid\s*=\s*(['"])(.*?)\1""", re.I)
MD_LINK = re.compile(r"\[[^\]]*\]\(([^)]+)\)")
MD_AUTO = re.compile(r"<(https?://[^>\s]+)>")
DROPPED_PLUS = re.compile(r"</a>\++")
TRAILING_PUNCT = set(string.punctuation) - {"/"}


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


def _blank(match):
    return "".join("\n" if char == "\n" else " " for char in match.group(0))


def plain_url_errors(path, text):
    stripped = BLOCK.sub(_blank, text)
    stripped = BRACKET.sub(_blank, stripped)
    errors = []
    for match in PLAIN_URL.finditer(stripped):
        url = match.group(0)
        if url[-1] not in TRAILING_PUNCT:
            continue
        line = stripped.count("\n", 0, match.start()) + 1
        errors.append(
            f"{path}:{line} plain url ends with {url[-1]!r}, so the HTML href drops it: {url}"
        )
    return errors


def html_pages(root):
    site = os.path.join(root, "site")
    parity = os.path.join(root, "docs", "parity.html")
    if not os.path.isdir(site) or not os.path.isfile(parity):
        return None
    found = []
    for dirpath, _dirnames, filenames in os.walk(site):
        for name in filenames:
            if name.endswith(".html"):
                found.append(os.path.join(dirpath, name))
    found.append(parity)
    return found


def page_ids(path, cache):
    if path not in cache:
        text = open(path, encoding="utf-8").read()
        cache[path] = set(html.unescape(match.group(2)) for match in ID_ATTR.finditer(text))
    return cache[path]


def check_export(root, urls):
    pages = html_pages(root)
    if pages is None:
        return ["missing site/ or docs/parity.html; run make docs"], 0
    errors = []
    ids = {}
    for path in pages:
        text = open(path, encoding="utf-8").read()
        for match in DROPPED_PLUS.finditer(text):
            line = text.count("\n", 0, match.start()) + 1
            errors.append(f"{path}:{line} html anchor is followed by {match.group(0)[4:]!r}")
        for match in HREF.finditer(text):
            href = html.unescape(match.group(2))
            if href.startswith(("http://", "https://")):
                urls.append((path, href))
                continue
            if href.startswith(("mailto:", "javascript:")):
                continue
            path_part, _, frag = href.partition("#")
            if path_part == "":
                dest = path
            else:
                dest = os.path.normpath(os.path.join(os.path.dirname(path), path_part))
                if not os.path.isfile(dest):
                    errors.append(f"{path}: missing href {href}")
                    continue
            if frag and dest.endswith(".html") and frag not in page_ids(dest, ids):
                errors.append(f"{path}: missing fragment {href}")
    site = os.path.join(root, "site")
    for dirpath, _dirnames, filenames in os.walk(site):
        for name in filenames:
            if not name.endswith(".md"):
                continue
            md_path = os.path.join(dirpath, name)
            md_text = open(md_path, encoding="utf-8").read()
            for url in MD_LINK.findall(md_text):
                if url.startswith(("http://", "https://", "mailto:")):
                    urls.append((md_path, url))
                    continue
                if url.startswith("#"):
                    continue
                target = os.path.normpath(
                    os.path.join(os.path.dirname(md_path), url.split("#", 1)[0])
                )
                if not os.path.exists(target):
                    errors.append(f"{md_path}: missing markdown link {url}")
            for url in MD_AUTO.findall(md_text):
                urls.append((md_path, url))
    return errors, len(pages)


def fetch_status(url):
    last = "000"
    for attempt in range(4):
        result = subprocess.run(
            [
                "curl", "-sS", "-L", "--max-redirs", "5", "--max-time", "40",
                "-A", "capnp2-mode-link-check",
                "-o", "/dev/null", "-w", "%{http_code}", url,
            ],
            capture_output=True,
            text=True,
        )
        last = (result.stdout or "").strip() or "000"
        if result.returncode == 0 and last.isdigit() and 200 <= int(last) < 400:
            return None
        if last.isdigit() and int(last) < 500 and int(last) not in (408, 429):
            return last
        if attempt == 3:
            break
    return last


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
        errors.extend(plain_url_errors(path, text))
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
    org_remote = len(urls)
    html_errors, html_count = check_export(root, urls)
    errors.extend(html_errors)
    fetched = 0
    if check_http:
        seen = set()
        for path, url in urls:
            if url in seen:
                continue
            seen.add(url)
            fetched += 1
            status = fetch_status(url)
            if status is not None:
                errors.append(f"{path}: http {status} {url}")
    if errors:
        print("\n".join(errors))
        return 1
    http_note = f", {fetched} urls fetched" if check_http else ""
    print(
        f"links ok: {len(files)} org files, {org_remote} remote links, {html_count} html files{http_note}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
