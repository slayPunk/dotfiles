#!/usr/bin/env python3
"""Preview the Serpantinum desktop profile. Write user files only with --apply."""
import argparse
import json
import os
from pathlib import Path
import sys
import tempfile

from capture import (ALL, APPEARANCE, APPS, AUDIO, COLORS, DESKTOP, HOME, MAIN, OVERRIDES,
                     PROFILE, SETTINGS, WIDGETS, WINDOWS, backup, read)

sys.path.insert(0, str(PROFILE))
from release import active_release, snapshot


def preflight():
    profile = json.loads((PROFILE / 'source.json').read_text())
    live, build, files = active_release(profile)
    if build != profile['build']:
        raise ValueError('Different build; prepare and verify the matching local overlay first')
    if snapshot(live, None, ()) != {k: v for k, v in files.items() if k.startswith('src/')}:
        raise ValueError('Installed src differs from its manifest')
    for name in ('serpantinum', 'serpantinumd'):
        command = HOME / '.local/bin' / name
        if command.resolve(strict=True) != live / 'bin' / name or not os.access(command, os.X_OK):
            raise ValueError(f'Check Serpantinum launcher: {command}')
    colors = read(HOME / COLORS)
    variables = set()
    for line in colors[0].decode().splitlines() if colors else ():
        key, _, value = line.partition('=')
        if value.strip():
            variables.add(key.strip())
    if not {'$wallpaper', '$background', '$foreground', '$color1', '$color2', '$color6', '$color15'} <= variables:
        raise ValueError(f'Generate {COLORS} with Matugen before restoring hyprlock')
    if read(HOME / '.config/hypr/hyprland.conf') is not None:
        raise ValueError('Review the existing hyprland.conf before switching to Lua')


def merge(current, saved):
    if not isinstance(current, dict) or not isinstance(saved, dict):
        raise ValueError('Expected JSON objects, refusing to replace incompatible settings')
    for key, value in saved.items():
        if isinstance(value, dict):
            merge(current.setdefault(key, {}), value)
        else:
            current[key] = value


def desired(name, old):
    source = PROFILE / ALL[name]
    saved = read(source)
    if saved is None:
        raise ValueError(f'Missing profile file: {source}')
    data, mode = saved
    if name in ('.config/kitty/kitty.conf', '.config/cava/config', '.config/hypr/hyprlock.conf') and old:
        if [s.rstrip() for s in data.rstrip().splitlines()] == [s.rstrip() for s in old[0].rstrip().splitlines()]:
            return old
    if name in (SETTINGS, WINDOWS, WIDGETS):
        value = json.loads(data)
        current = json.loads(old[0]) if old else None
        if name != WIDGETS:
            if not old:
                current = {}
            elif name == WINDOWS and (not isinstance(current, dict) or current.get('version') != value['version']):
                raise ValueError('Incompatible windows.json version')
            if name == WINDOWS:
                overrides = current.get('overrides', {})
                if not isinstance(overrides, dict) or overrides.keys() - value['overrides'].keys():
                    raise ValueError('Additional window overrides would disagree with Lua; review windows.json')
            merge(current, value)
            if name == SETTINGS:
                # Upstream defaults to automatic updates, which would drop this local patch.
                current['general'].setdefault('autoUpdate', False)
            value = current
        elif not isinstance(value, list) or (old and not isinstance(current, list)):
            raise ValueError('Expected a widget list')
        if old and value == json.loads(old[0]):
            return old
        data = (json.dumps(value, ensure_ascii=False, indent=2) + '\n').encode()
    # Git tracks executability, but not private permission bits such as 0600.
    permissions = old[1] & 0o777 if old else 0o600
    if mode & 0o100:
        permissions |= 0o100
    return data, permissions


def replace(path, value):
    if value is None:
        path.unlink()
        return
    data, mode = value
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=path.parent) as tmp:
        staged = Path(tmp) / 'file'
        staged.write_bytes(data)
        staged.chmod(mode)
        os.replace(staged, path)


def apply(changes):
    backup({name: old for name, (old, new) in changes.items()})
    preflight()
    written = []
    try:
        for name, (old, new) in changes.items():
            path = HOME / name
            if read(path) != old:
                raise ValueError(f'File changed during restore: {name}')
            replace(path, new)
            written.append(name)
    except BaseException:
        for name in reversed(written):
            old, new = changes[name]
            path = HOME / name
            try:
                if read(path) != new:
                    raise ValueError('modified concurrently')
                replace(path, old)
            except (OSError, ValueError) as error:
                print(f'Check backup for {name}: {error}', file=sys.stderr)
        raise


def main(args):
    preflight()
    names = list(DESKTOP)
    if args.apps:
        names.extend(APPS)
    if args.audio:
        names.extend(AUDIO)
    if args.settings:
        names.extend(APPEARANCE)
    elif read(HOME / OVERRIDES) is None or read(HOME / SETTINGS) is None:
        raise ValueError('Missing window-overrides.lua or settings.json: use --settings for a fresh profile')
    if args.widgets:
        names.append(WIDGETS)
    names.extend(MAIN)
    changes = {}
    for name in names:
        old = read(HOME / name)
        new = desired(name, old)
        if old != new:
            changes[name] = old, new
            print('replace' if old else 'create', name)
    if not changes:
        print('Already up to date.')
    elif not args.apply:
        print('Preview only. Use --apply to write these files.')
    else:
        apply(changes)
        print('Restored. No explicit session reload requested.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apply', action='store_true', help='back up and apply the previewed changes')
    parser.add_argument('--audio', action='store_true', help='restore Audio Hub files without starting or enabling services')
    parser.add_argument('--apps', action='store_true', help='replace Kitty, Cava, Fastfetch and .zshrc')
    parser.add_argument('--settings', action='store_true', help='merge appearance settings and restore window overrides')
    parser.add_argument('--widgets', action='store_true', help='replace the eDP-1 widget layout')
    try:
        main(parser.parse_args())
    except (OSError, ValueError, KeyError, TypeError) as error:
        parser.error(str(error))
