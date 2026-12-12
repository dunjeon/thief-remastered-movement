#!/usr/bin/env python3
"""Make byte-pattern signatures (dll/sigs.h) for the Thief Movement DLL.

Each signature is one whole engine function, disassembled from the exe with llvm-objdump. Every
rel32 call/jump target and RIP-relative displacement becomes a wildcard, so a rebuilt exe whose
function is otherwise unchanged still matches. Named "picks" say which instruction's target the DLL
reads from a match (a called function, a global, a constant).

Usage: tools/mksig.py <Thief1Remastered.exe> > dll/sigs.h   (dev time only; the DLL never needs this)
"""
import re, struct, subprocess, sys, os

OD = os.path.expanduser("~/.local/opt/llvm-mingw-20261117-ucrt-ubuntu-22.04-x86_64/bin/llvm-objdump")
BASE = 0x140000000

# Addresses are for exe 1.1.7352 (the patterns also match 1.1.7314).
# name: (function start VA, {pick name: instruction VA})
FUNCS = {
    "JUMP_CB": (0x140498CA0, {"INPUT_OFF": 0x140498CA4, "FLAGS_FN": 0x140498CD9, "TERRAIN": 0x140498CEA,
                              "STATE": 0x140498CF1, "OBJECT": 0x140498CFE, "CLIMB": 0x140498D07,
                              "MANTLE": 0x140498D10, "STRENGTH": 0x140498D19, "JUMP_FN": 0x140498D21}),
    "JUMPBLOCK_CB": (0x140448570, {"INPUT_OFF": 0x14044858C, "STATE": 0x140448768, "TERRAIN": 0x140448773,
                                   "OBJECT": 0x14044877C, "CLIMB": 0x140448785, "MANTLE": 0x14044878E,
                                   "STRENGTH": 0x140448797, "JUMP_FN": 0x14044879F}),
    "FLAGS_FN": (0x140497750, {"PLAYER_ID": 0x140497756, "PHYS_TABLE": 0x14049777E}),
    "JUMP_FN": (0x14051AEF0, {"PLAYER_ID": 0x14051AF01, "CONTACT_FN": 0x14051AF52, "TRYGRAB": 0x14051B19A}),
    "TRYGRAB": (0x1404DFBA0, {"PHYS_TABLE": 0x1404DFBD2, "ATTACH": 0x1404DFDF4, "PLAYER_ID": 0x1404DFDF9,
                              "GET_MODEL": 0x1404DFE10, "PLAYER_MODEL_G": 0x1404DFE15,
                              "CLIMB_CTL": 0x1404DFF2A, "STATE": 0x1404DFF31, "CLIMB_CTL_VAL": 0x1404DFF38,
                              "CTL_FN": 0x1404DFF47, "MODE_FN": 0x1404DFF60, "MODE7_FN": 0x1404DFF6E,
                              "CLIMB_INFO": 0x1404DFF76, "CLIMB_INFO_VAL": 0x1404DFF80,
                              "PUSH_K5": 0x1404E004B, "PUSH_K01": 0x1404E0069, "SET_VEL": 0x1404E00DB}),
    "SET_VEL": (0x1404FA660, {}),
    "GET_MODEL": (0x140040440, {"PHYS_TABLE": 0x140040449, "LOOKUP": 0x140040458, "PHYS_TABLE2": 0x140040477}),
    "LOOKUP": (0x140040390, {}),
    "ATTACH": (0x1404E85A0, {}),
    "CTL_FN": (0x1405074B0, {}),
    "MODE_FN": (0x1401A3400, {"SET_CTL": 0x1401A3536}),
    "SET_CTL": (0x1405170A0, {}),
    "OBJ_FACING": (0x1402ECD00, {"OBJ_SVC": 0x1402ECE26}, 0x1402ECEC0),   # next function follows without padding
    "MODE7_FN": (0x1401A3120, {}),
    "CONTACT_FN": (0x14051A600, {}),
}

LINE = re.compile(r"^\s*([0-9a-f]+):\s+((?:[0-9a-f]{2} )+)\s*(.*)$")

def disasm(start, end=None):
    out = subprocess.run([OD, "-d", f"--start-address={start:#x}", f"--stop-address={start + 0x2000:#x}", EXE],
                         capture_output=True, text=True, check=True).stdout
    insns = []
    for ln in out.splitlines():
        m = LINE.match(ln)
        if not m:
            continue
        ip = int(m.group(1), 16)
        bs = bytes.fromhex(m.group(2).replace(" ", ""))
        text = m.group(3)
        if insns and ip != insns[-1][0] + len(insns[-1][1]):   # objdump splits long byte runs over lines
            continue
        if text.startswith("int3") and insns:                  # padding after the function: done
            break
        if end is not None and ip >= end:
            break
        insns.append((ip, bs, text))
    return insns

def target_of(text):
    m = re.search(r"# (0x[0-9a-f]+)", text)                    # rip-relative operand
    if m:
        return int(m.group(1), 16)
    m = re.match(r"(call|j[a-z]+)\w*\s+(0x[0-9a-f]+)", text)    # direct call / jump
    if m:
        return int(m.group(2), 16)
    return None

def image_size():
    with open(EXE, "rb") as f:
        d = f.read(0x400)
    pe = struct.unpack_from("<I", d, 0x3C)[0]
    return struct.unpack_from("<I", d, pe + 24 + 56)[0]            # OptionalHeader.SizeOfImage

def sig(name, start, picks, end=None):
    insns = disasm(start, end)
    pat, mask, rel = bytearray(), bytearray(), {}
    tables = []
    for ip, bs, text in insns:
        off = ip - start
        m = bytearray([1] * len(bs))
        t = target_of(text)
        if t is not None:
            rel32 = t - (ip + len(bs))
            d = struct.pack("<i", rel32) if -2**31 <= rel32 < 2**31 else b"\xff" * 5
            i = bs.find(d)
            if i > 0 and len(bs) - i >= 4:
                m[i:i + 4] = b"\0\0\0\0"
                rel[ip] = (off + i, off + len(bs))
        # Image-base-relative operand, e.g. 0xf76ff4(%rsi,%r13) with r13 = image base: the
        # displacement is an RVA (a table in .data, a jump table) that moves with every build.
        for dm in re.finditer(r"(?<![$\w])(0x[0-9a-f]+)\(%", text):
            v = int(dm.group(1), 16)
            if 0x1000 <= v < IMAGE_SIZE:
                i = bs.rfind(struct.pack("<I", v))
                if i > 0:
                    m[i:i + 4] = b"\0\0\0\0"
                    if BASE + v > start:
                        tables.append(BASE + v)
        pat += bs
        mask += m
    # Switch jump tables placed after the code: 4-byte RVAs of code in this function.
    for tva in tables:
        o = tva - start
        while 0 <= o and o + 4 <= len(pat):
            v = struct.unpack_from("<I", pat, o)[0]
            if not (start <= BASE + v < start + len(pat)):
                break
            mask[o:o + 4] = b"\0\0\0\0"
            o += 4
    out = []
    for p, va in picks.items():
        if va not in rel:
            sys.exit(f"{name}.{p}: no rel32 at {va:#x}")
        out.append((p, *rel[va]))
    return pat, mask, out

EXE = sys.argv[1]
IMAGE_SIZE = image_size()
print("// Generated by tools/mksig.py from Thief1Remastered.exe 1.1.7352 (also matches 1.1.7314). Do not edit.")
print("// Each pattern is a whole engine function; 0x100 in a pattern = wildcard (an address, RVA or jump table).")
print("#pragma once")
print("#include <stdint.h>")
print("struct SigPick { const char *name; uint16_t dispOfs, endOfs; };")
print("struct Sig { const char *name; uint16_t len; const uint16_t *pat; const SigPick *picks; int nPicks; };")
for name, (start, picks, *end) in FUNCS.items():
    pat, mask, out = sig(name, start, picks, *end)
    vals = [b if k else 0x100 for b, k in zip(pat, mask)]
    print(f"static const uint16_t PAT_{name}[{len(vals)}] = {{")
    for i in range(0, len(vals), 16):
        print("    " + ",".join(f"0x{v:03X}" for v in vals[i:i + 16]) + ",")
    print("};")
    if out:
        print(f"static const SigPick PICK_{name}[] = {{" + ", ".join(f'{{"{p}",{a},{b}}}' for p, a, b in out) + "};")
    print(f'static const Sig SIG_{name} = {{"{name}", {len(vals)}, PAT_{name}, '
          + (f"PICK_{name}, {len(out)}" if out else "nullptr, 0") + "};")
