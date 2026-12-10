#!/usr/bin/env python3
"""Pack src/ into a stored (uncompressed) zip: python3 tools_pack.py OUT.kpf"""
import os, sys, zipfile
out = sys.argv[1]
src = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'src')
with zipfile.ZipFile(out, 'w', zipfile.ZIP_STORED) as z:
    for root, _, files in os.walk(src):
        for f in sorted(files):
            p = os.path.join(root, f)
            z.write(p, os.path.relpath(p, src).replace(os.sep, '/'))
