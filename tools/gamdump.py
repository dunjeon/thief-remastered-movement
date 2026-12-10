import sys, struct
# Dump names, archetype chains, links and properties from a Dark gamesys/mission.
# Usage: gamdump.py dark.gam find REGEX | links L$Name | prop P$Name [REGEX]
import re, os
# Needs a Dark tag-file reader module `tagfile` (read(path) -> (header, chunks)); set TAGFILE_DIR to its folder.
sys.path.insert(0, os.environ.get('TAGFILE_DIR', '.'))
import tagfile
_, ch = tagfile.read(sys.argv[1])
C = {c[0]: c[3] for c in ch}
def props(name):
    d = C[name]; out = {}; o = 0
    while o + 8 <= len(d):
        oid, sz = struct.unpack_from('<iI', d, o); out[oid] = d[o+8:o+8+sz]; o += 8 + sz
    return out
def links(name):
    d = C[name]; return [struct.unpack_from('<Iii', d, o) for o in range(0, len(d) - 13, 14)]
names = {k: v[4:].split(b'\0')[0].decode('latin1') for k, v in props('P$SymName').items()}
parent = {s: t for _, s, t in links('L$MetaProp') if s < 0 and t < 0}
def chain(o):
    r = []
    while o in names and len(r) < 20:
        r.append(names[o]); o = parent.get(o, 0)
    return ' > '.join(r)
cmd = sys.argv[2]
if cmd == 'find':
    pass
    for k, v in sorted(names.items()):
        if re.search(sys.argv[3], v, re.I): print(k, chain(k))
elif cmd == 'links':
    for i, s, t in links(sys.argv[3]): print(names.get(s, s), '->', names.get(t, t))
elif cmd == 'prop':
    for k, v in props(sys.argv[3]).items():
        if len(sys.argv) < 5 or __import__('re').search(sys.argv[4], names.get(k, str(k)), re.I):
            print(k, names.get(k, k), len(v), v.hex(), [round(x, 3) for x in struct.unpack_from('<%df' % (len(v)//4), v)])
