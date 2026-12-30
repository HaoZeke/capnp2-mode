#!/usr/bin/env python3
"""Run every sh source block in the org docs from the repository root.

When EMACS names an Emacs other than the one on PATH, blocks that call
emacs run that one.
"""

import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

BLOCK = re.compile(r"^#\+BEGIN_SRC sh\n(.*?)^#\+END_SRC\n", re.M | re.S)


def main():
    root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    files = [root / "readme.org", *sorted((root / "docs").glob("*.org"))]
    failed = 0
    ran = 0
    env = dict(os.environ)
    shim = tempfile.TemporaryDirectory()
    emacs = shutil.which(os.environ.get("EMACS", "emacs"))
    if emacs:
        os.symlink(emacs, os.path.join(shim.name, "emacs"))
        env["PATH"] = shim.name + os.pathsep + env.get("PATH", "")
    for org in files:
        blocks = BLOCK.findall(org.read_text(encoding="utf-8"))
        for index, block in enumerate(blocks, 1):
            ran += 1
            print(f"== {org.relative_to(root)} block {index}", flush=True)
            result = subprocess.run(
                ["bash", "-euo", "pipefail", "-c", block],
                cwd=root,
                env=env,
            )
            if result.returncode != 0:
                print(f"FAIL {org.name} block {index} status {result.returncode}")
                failed += 1
    if failed:
        return 1
    print(f"examples ok: {ran} blocks")
    return 0


if __name__ == "__main__":
    sys.exit(main())
