#!/usr/bin/env python3
"""Thief Movement installer for Thief: The Dark Project Remastered (Linux / Steam Deck, Proton).

  python3 install.py install   [GAME_DIR]
  python3 install.py uninstall [GAME_DIR]

Install:
  1. mods/movement.kpf          -> <game>/mods/, and kpf:/mods/movement added to mod_path in cam_mod.ini
  2. game/winmm.dll             -> <game>/   (refuses to replace a winmm.dll that isn't ours)
  3. game/ThiefMovement.ini     -> <game>/   (always overwritten: the shipped settings win)
  4. Proton prefix user.reg: "winmm"="native,builtin" for Thief1Remastered.exe only, so Wine loads our DLL.
Uninstall undoes all four. Same logic as install.ps1 (Windows, which needs no step 4).
Env: CAM_MOD_INI / USER_REG = paths override where cam_mod.ini / the prefix's user.reg are looked for.
"""
import os, re, shutil, subprocess, sys, time

MOD = 'movement'
NAME = 'Thief Movement'
APPID = '4200960'
GAME = 'Thief The Dark Project Remastered'
ENTRY = 'kpf:/mods/' + MOD
DLL = 'winmm.dll'
INI = 'ThiefMovement.ini'
MARK = b'Thief Movement'          # text inside our winmm.dll
HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(HERE)
KPF = os.path.join(TOP, 'mods', MOD + '.kpf')
PFX_REL = os.path.join('steamapps', 'compatdata', APPID, 'pfx')
INI_REL = os.path.join(PFX_REL, 'drive_c', 'users', 'steamuser',
                       'Saved Games', 'Nightdive Studios', 'Thief Remastered', 'cam_mod.ini')
REG_KEY = r'[Software\\Wine\\AppDefaults\\Thief1Remastered.exe\\DllOverrides]'
REG_VAL = '"winmm"="native,builtin"'


def fail(msg):
    print('ERROR: ' + msg)
    sys.exit(1)


def is_game(d):
    return bool(d) and os.path.isfile(os.path.join(d, 'base.kpf'))


def steam_libraries():
    home = os.path.expanduser('~')
    roots = [os.path.join(home, p) for p in (
        '.local/share/Steam', '.steam/steam', '.steam/root',
        '.var/app/com.valvesoftware.Steam/.local/share/Steam',
        'snap/steam/common/.local/share/Steam')]
    libs = []
    for r in roots:
        vdf = os.path.join(r, 'steamapps', 'libraryfolders.vdf')
        if os.path.isfile(vdf):
            libs.append(r)
            with open(vdf, encoding='utf-8', errors='replace') as f:
                libs += [m.replace('\\\\', '\\') for m in re.findall(r'"path"\s+"([^"]+)"', f.read())]
    out = []
    for l in libs:
        l = os.path.realpath(l)
        if l not in out:
            out.append(l)
    return out


def find_game(arg):
    if arg:
        if is_game(arg):
            return os.path.realpath(arg)
        fail('no base.kpf in "%s": that is not the game folder.' % arg)
    for lib in steam_libraries():
        g = os.path.join(lib, 'steamapps', 'common', GAME)
        if is_game(g):
            return g
    fail('game not found. Run again with the game folder, e.g.\n'
         '  ./install_linux.sh "/path/to/steamapps/common/%s"' % GAME)


def find_in_libs(game, rel):
    """Proton keeps the prefix in the same Steam library as the game (usually)."""
    lib = os.path.dirname(os.path.dirname(os.path.dirname(game)))
    cands = [os.path.join(lib, rel)] + [os.path.join(l, rel) for l in steam_libraries()]
    for c in cands:
        if os.path.exists(c):
            return c
    return cands[0]


def find_ini(game):
    return os.environ.get('CAM_MOD_INI') or find_in_libs(game, INI_REL)


def game_running():
    try:
        return subprocess.run(['pgrep', '-i', '^thief1remaster'], capture_output=True).returncode == 0
    except OSError:
        return False


def backup(path):
    bak = path + '.bak-' + MOD
    if not os.path.exists(bak):
        shutil.copy2(path, bak)


def read_text(path):
    with open(path, 'rb') as f:
        return f.read().decode('utf-8', errors='surrogateescape')


def write_text(path, text):
    tmp = path + '.tmp-' + MOD
    with open(tmp, 'wb') as f:
        f.write(text.encode('utf-8', errors='surrogateescape'))
    shutil.copymode(path, tmp)
    os.replace(tmp, path)


def edit_mod_path(ini, add):
    """Add (or remove) our entry on the mod_path line. Returns False if there is no such line."""
    data = read_text(ini)
    lines = data.splitlines(keepends=True)
    for i, line in enumerate(lines):
        m = re.match(r'^(\s*mod_path\s+)(.*?)(\s*)$', line, re.S)
        if not m or line.lstrip().startswith(';'):
            continue
        parts = [p for p in m.group(2).split('+') if p and p.strip().lower() != ENTRY.lower()]
        if add:
            parts = parts + [ENTRY]
        if parts:
            lines[i] = m.group(1) + '+'.join(parts) + m.group(3)
        else:
            lines[i] = ';' + line  # nothing left on it: comment it out rather than leave it empty
        new = ''.join(lines)
        if new != data:
            backup(ini)
            write_text(ini, new)
        print('mod_path is now: ' + lines[i].strip())
        return True
    return False


def edit_override(reg, add):
    """Set (or remove) "winmm"="native,builtin" for Thief1Remastered.exe in the prefix's user.reg."""
    data = read_text(reg)
    nl = '\r\n' if '\r\n' in data else '\n'
    lines = data.splitlines(keepends=True)
    start = next((i for i, l in enumerate(lines) if l.startswith(REG_KEY + ' ') or l.rstrip() == REG_KEY), None)
    if start is None:
        if not add:
            return
        if not data.endswith(nl):
            data += nl
        new = data + nl + '%s %d%s%s%s' % (REG_KEY, int(time.time()), nl, REG_VAL, nl)
    else:
        end = start + 1
        while end < len(lines) and not lines[end].startswith('['):
            end += 1
        body = [l for l in lines[start + 1:end] if not l.lower().startswith('"winmm"=')]
        if add:
            # after the #time line(s), before the trailing blank line
            k = 0
            while k < len(body) and body[k].startswith('#'):
                k += 1
            body.insert(k, REG_VAL + nl)
        new = ''.join(lines[:start + 1] + body + lines[end:])
    if new != data:
        backup(reg)
        write_text(reg, new)
    print('Proton: winmm override %s (%s)' % ('set' if add else 'removed', reg))


def ours(path):
    with open(path, 'rb') as f:
        return MARK in f.read()


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else 'install'
    if mode not in ('install', 'uninstall'):
        fail('usage: install.py install|uninstall [GAME_DIR]')
    game = find_game(sys.argv[2] if len(sys.argv) > 2 else '')
    print('%s: game folder %s' % (NAME, game))
    if game_running():
        fail('the game is running. Quit it first, then run this again.')
    ini = find_ini(game)
    reg = os.environ.get('USER_REG') or os.path.join(find_in_libs(game, PFX_REL), 'user.reg')
    mods = os.path.join(game, 'mods')
    dll = os.path.join(game, DLL)

    if mode == 'install':
        for f in (KPF, os.path.join(TOP, 'game', DLL), os.path.join(TOP, 'game', INI)):
            if not os.path.isfile(f):
                fail('%s is missing next to this installer (unpack the whole zip).' % f)
        if os.path.isfile(dll) and not ours(dll):
            fail('%s already exists and is not Thief Movement\'s (another mod?). Not replacing it.' % dll)
        if not os.path.isfile(ini):
            fail('cam_mod.ini not found (looked for %s).\n'
                 'Start the game once, quit it, and run this again.' % ini)
        if not os.path.isfile(reg):
            fail('Proton prefix not found (looked for %s).\nStart the game once, quit it, and run this again.' % reg)
        os.makedirs(mods, exist_ok=True)
        shutil.copyfile(KPF, os.path.join(mods, MOD + '.kpf'))
        print('copied %s.kpf to %s' % (MOD, mods))
        shutil.copyfile(os.path.join(TOP, 'game', DLL), dll)
        shutil.copyfile(os.path.join(TOP, 'game', INI), os.path.join(game, INI))
        print('copied %s and %s to %s' % (DLL, INI, game))
        if not edit_mod_path(ini, True):
            fail('no mod_path line in %s.\nStart the game once, open Extras > Mods, quit, and run '
                 'this again.' % ini)
        edit_override(reg, True)
        print('Done. %s is installed.' % NAME)
    else:
        if os.path.isfile(ini):
            edit_mod_path(ini, False)
        if os.path.isfile(reg):
            edit_override(reg, False)
        for f in (os.path.join(mods, MOD + '.kpf'), os.path.join(game, INI)):
            if os.path.isfile(f):
                os.remove(f)
                print('removed ' + f)
        if os.path.isfile(dll):
            if ours(dll):
                os.remove(dll)
                print('removed ' + dll)
            else:
                print('left %s alone: it is not Thief Movement\'s' % dll)
        print('Done. %s is uninstalled.' % NAME)


if __name__ == '__main__':
    main()
