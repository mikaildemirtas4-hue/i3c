#!/usr/bin/env python3
################################################################################
# Project      : I3C VIP
# File         : make_index.py
# Author       : Mikail Demirtaş
# Created      : 2026-12-22
# Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
# License      : Evaluation license, see LICENSE.md
# Description  : Hash list docs/do254/configuration_index.sha256: every
#                package file with its SHA-256.
#                Usage: make_index.py           write the list
#                       make_index.py --check   compare the files with the list
################################################################################
# Version  Date        Author               Change
# 1.0.0    2026-12-22  Mikail Demirtaş      First release
################################################################################

import argparse, hashlib, sys
from pathlib import Path

HOME = Path(__file__).resolve().parent.parent
INDEX = HOME / "docs/do254/configuration_index.sha256"
OWN = {INDEX, HOME / "docs/do254/09_configuration_index.docx"}
SKIP_DIRS = {"build", "__pycache__", ".git", "work"}
SKIP_SUFFIX = {".zip", ".log", ".vcd", ".pyc"}


def files():
    for f in sorted(HOME.rglob("*")):
        rel = f.relative_to(HOME)
        if f.is_file() and f not in OWN and not SKIP_DIRS & set(rel.parts) and f.suffix not in SKIP_SUFFIX:
            yield rel.as_posix(), f.stat().st_size, hashlib.sha256(f.read_bytes()).hexdigest()


def main():
    ap = argparse.ArgumentParser(description="Hash list of the package files")
    ap.add_argument("--check", action="store_true")
    now = {n: h for n, _, h in files()}
    if not ap.parse_args().check:
        INDEX.write_text("".join(f"{h}  {n}\n" for n, h in now.items()))
        print(f"{INDEX}: {len(now)} files")
        return 0
    old = {n: h for h, n in (x.split("  ", 1) for x in INDEX.read_text().splitlines())}
    diff = sorted(n for n in old.keys() | now.keys() if old.get(n) != now.get(n))
    for n in diff:
        print(("missing: " if n not in now else "not in index: " if n not in old else "changed: ") + n)
    print(f"{len(now)} files, {len(diff)} differences")
    return 1 if diff else 0


if __name__ == "__main__":
    sys.exit(main())
