#!/usr/bin/env python3
"""Exercise the local overlay without changing the running compositor or locking the screen."""
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from unittest.mock import patch

profile = Path(__file__).resolve().parent
hypr = profile / 'hypr'
tree = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else Path.home() / '.local/share/serpantinum/current'
scripts = tree / 'src/scripts'
sys.path.insert(0, str(scripts))

with tempfile.TemporaryDirectory() as directory:
    tmp = Path(directory)
    os.environ.update(HOME=directory, XDG_RUNTIME_DIR=directory, QS_RUN_DIR=directory, HYPRLAND_INSTANCE_SIGNATURE='test')
    (tmp / '.config/hypr').mkdir(parents=True)
    (tmp / 'hypr/test').mkdir(parents=True)
    spec = importlib.util.spec_from_file_location('display', scripts / 'display-mode.py')
    display = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(display)
    with patch.object(display, 'connector', return_value=None) as connector, patch.object(display, 'reload_config') as reload:
        display.apply('extend')
        reload.reset_mock()
        display.apply()
        connector.return_value = 'card0-HDMI-A-1'
        display.apply()
        reload.assert_not_called()
        display.apply('tv')
        connector.return_value = None
        assert not display.apply()['connected'] and reload.call_count == 2
        before = display.STATUS.read_bytes()
        reload.side_effect = [OSError('unavailable'), None]
        try:
            display.apply('mirror')
        except OSError:
            pass
        else:
            raise AssertionError('failed reload reported success')
        assert display.STATUS.read_bytes() == before and display.mode() == 'tv'
        assert not (display.STATE.parent / 'hyprland.conf').exists()
    subprocess.run(['lua', str(profile / 'check.lua')], cwd=hypr, check=True)

    main = tmp / '.local/share/serpantinum/current/src/quickshell/Shell.qml'
    main.parent.mkdir(parents=True)
    main.touch()
    for name, body in {'qs': 'exit "$IPC"', 'hyprctl': 'echo "{\\"locked\\":$LOCKED}"',
                       'hyprlock': 'echo fallback', 'sleep': ':'}.items():
        stub = tmp / name
        stub.write_text('#!/bin/sh\n' + body + '\n')
        stub.chmod(0o700)
    os.environ['PATH'] = directory + ':/usr/bin'
    for code, locked, expected in [('0', 'true', ''), ('1', 'false', 'fallback'), ('0', 'false', 'fallback')]:
        os.environ.update(IPC=code, LOCKED=locked)
        assert subprocess.check_output(['sh', str(hypr / 'scripts/lock.sh')], text=True).strip() == expected

for qml in ['overview/WorkspaceOverview.qml', 'syspanel/SystemPanelSliders.qml']:
    subprocess.run(['/usr/lib/qt6/bin/qmlformat', str(tree / 'src/quickshell' / qml)], stdout=subprocess.DEVNULL, check=True)
print('OK: display transitions, rollback, shortcuts, lock fallback, QML syntax')
