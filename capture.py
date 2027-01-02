#!/usr/bin/env python3
"""Back up managed desktop files privately; never populate the Git worktree."""
import argparse
import hashlib
import json
from pathlib import Path
import stat
import tempfile

HOME = Path.home().resolve()
REPO = Path(__file__).resolve().parent
PROFILE = REPO / 'profiles/serpantinum-2.8.4'
STATE = HOME / '.local/state/desktop-config'
COLORS = '.config/hypr/matugen-colors.conf'
OVERRIDES = '.config/hypr/serpantinum/window-overrides.lua'
SETTINGS = '.config/serpantinum/settings.json'
WINDOWS = '.config/serpantinum/windows.json'
WIDGETS = '.local/state/serpantinum/widgets/eDP-1/layout.json'


def config(names):
    return {'.config/' + name: name for name in names}


DESKTOP = config(['hypr/hyprlock.conf', 'hypr/xdph.conf', 'hypr/scripts/lock.sh',
                  'xdg-desktop-portal/portals.conf', 'xdg-desktop-portal/hyprland-portals.conf'])
DESKTOP.update({'.local/bin/' + name: name for name in ('hyprland-hotkeys', 'serpantinum-session', 'ram-audio-mic')})
DESKTOP.update(config(['hypr/serpantinum/' + name + '.lua' for name in
                       ('autostart', 'env', 'keybinds', 'low-load', 'monitors', 'settings', 'variables', 'windowrules')]))
APPS = config(['kitty/kitty.conf', 'kitty/themes/serpantinum.conf', 'cava/config',
               'cava/themes/serpantinum', 'fastfetch/config.jsonc'])
APPS['.zshrc'] = 'zshrc'
AUDIO = {'.local/bin/' + name: name for name in ('ram-audio-peq', 'ram-audio-playback')}
AUDIO.update({'.config/systemd/user/' + name: 'audio/' + name for name in
              ('ram-audio-mic.service', 'ram-audio-peq.service', 'ram-audio-playback.service')})
AUDIO['.config/ram-audio-mic/clean.conf'] = 'audio/clean.conf'
AUDIO.update({'.local/share/ram-audio-hub/' + name: 'audio/hub/' + name for name in
              ('serpantinum-plugin.json', 'Main.qml', 'BarAudio.qml', 'LauncherEntry.qml', 'AudioPopup.qml', 'control.py',
               'i18n/en.json', 'i18n/ru.json')})
APPEARANCE = {name: name.removeprefix('.config/') for name in (SETTINGS, WINDOWS, OVERRIDES)}
MAIN = config(['hypr/hyprland.lua'])
ALL = DESKTOP | MAIN | APPS | AUDIO | APPEARANCE | {WIDGETS: 'serpantinum/widgets.json'}


def check_path(path):
    if path.resolve() != path or path.is_symlink():
        raise ValueError(f'Refusing symlink: {path}')


def read(path):
    check_path(path)
    try:
        info = path.lstat()
    except FileNotFoundError:
        return None
    if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
        raise ValueError(f'Expected an unshared regular file: {path}')
    return path.read_bytes(), stat.S_IMODE(info.st_mode)


def git_root(path):
    marker = path / '.git'
    # An empty ~/.git directory is not a repository. Keep refusing worktree
    # pointer files, links, nonempty metadata directories and bare repositories.
    if marker.is_symlink() or marker.exists() and (not marker.is_dir() or any(marker.iterdir())):
        return True
    return (path / 'HEAD').is_file() and (path / 'objects').is_dir()


def backup(files):
    check_path(STATE)
    if any(git_root(p) or p == REPO for p in (STATE, *STATE.parents)):
        raise ValueError('Private backups must be outside Git')
    STATE.mkdir(mode=0o700, parents=True, exist_ok=True)
    root = Path(tempfile.mkdtemp(prefix='snapshot-', dir=STATE))
    sums, missing = [], []
    for name, old in files.items():
        if old is None:
            missing.append(name)
            continue
        data, mode = old
        dest = root / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
        dest.chmod(mode & 0o777)
        if read(dest) != old:
            raise ValueError(f'Backup verification failed: {name}')
        sums.append(f'{hashlib.sha256(data).hexdigest()}  {name}\n')
    (root / 'SHA256SUMS').write_text(''.join(sums))
    (root / 'missing.json').write_text(json.dumps(missing, indent=2) + '\n')
    print(f'Backup: {root} ({len(sums)} files, {len(missing)} absent)', flush=True)
    return root


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.parse_args()
    try:
        names = [*ALL, COLORS, '.config/hypr/display-mode.json']
        backup({name: read(HOME / name) for name in names})
    except (OSError, ValueError) as error:
        parser.error(str(error))
