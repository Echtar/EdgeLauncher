#!/usr/bin/env python3
"""Insert EdgeLauncher's settings schema into jinsb's Prefs.m.

Usage: apply_prefs_schema.py <path-to-Prefs.m> <path-to-Prefs-schema-block.txt>

Idempotent: if EdgeLauncher is already in the file, nothing changes.
The block is inserted right before the @"Themes" entry of the Schema() dictionary.
Exits non-zero if the anchor is not found, so a changed upstream file fails loudly
instead of silently building without a settings page.
"""
import pathlib
import sys

prefs_path = pathlib.Path(sys.argv[1])
block_path = pathlib.Path(sys.argv[2])

prefs = prefs_path.read_text()
block = block_path.read_text().rstrip("\n") + "\n"

if '@"EdgeLauncher"' in prefs:
    print("EdgeLauncher schema already present, nothing to do")
    sys.exit(0)

anchor = '        @"Themes": @['
if anchor not in prefs:
    print("ERROR: anchor not found in Prefs.m - upstream file may have changed")
    print("Insert jinsb/Prefs-schema-block.txt into Schema() by hand instead")
    sys.exit(1)

prefs_path.write_text(prefs.replace(anchor, block + anchor, 1))
print("EdgeLauncher schema inserted into", prefs_path)
