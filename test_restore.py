"""Exercise the CLI in an isolated HOME with a miniature versioned installation."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import capture
import restore
import release


class RestoreTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.repo = self.home / 'repo'
        self.profile = self.repo / capture.PROFILE.relative_to(capture.REPO)
        shutil.copytree(capture.PROFILE, self.profile)
        for name in ('capture.py', 'restore.py'):
            shutil.copyfile(capture.REPO / name, self.repo / name)
        install = self.home / '.local/share/serpantinum'
        tree = install / 'versions/staging'
        (tree / 'src').mkdir(parents=True)
        (tree / 'src/example').write_text('test')
        (tree / 'version.txt').write_text('2.8.4\n')
        files = release.snapshot(tree, None, ())
        for name in ('serpantinum', 'serpantinumd'):
            files['bin/' + name] = dict(sha256=hashlib.sha256(b'').hexdigest(), mode='755', size=0)
        build = release.digest(files)[:40]
        (tree / '.manifest.json').write_text(json.dumps(dict(name='serpantinum', version='2.8.4', commit=build, files=files)))
        self.live = tree.rename(tree.with_name('2.8.4-' + build[:12]))
        (install / 'current').symlink_to(self.live.relative_to(install))
        (self.profile / 'source.json').write_text(json.dumps(dict(version='2.8.4', build=build, libexec_sha256={})))
        (self.live / 'bin').mkdir()
        (self.home / '.local/bin').mkdir()
        for name in ('serpantinum', 'serpantinumd'):
            binary = self.live / 'bin' / name
            binary.touch(mode=0o700)
            (self.home / '.local/bin' / name).symlink_to(install / 'current/bin' / name)
        self.settings = self.home / capture.SETTINGS
        self.settings.parent.mkdir(parents=True)
        self.settings.write_text('{"general":{"location":"private","autoUpdate":true},"notifications":{"soundFile":"private"}}')
        self.hypr = self.home / '.config/hypr'
        self.hypr.mkdir()
        colors = ['wallpaper', 'background', 'foreground', 'color1', 'color2', 'color6', 'color15']
        (self.home / capture.COLORS).write_text(''.join(f'${key} = value\n' for key in colors))
        (self.hypr / 'display-mode.json').write_text('local')
        self.state = self.home / '.local/state/desktop-config'

    def cli(self, *args, fail=False, script='restore.py'):
        result = subprocess.run([sys.executable, '-B', self.repo / script, *args], env=dict(os.environ, HOME=str(self.home)),
                                capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode, 2 if fail else 0, result.stderr)
        return result.stdout + result.stderr

    def test_roundtrip(self):
        args = ('--settings', '--widgets', '--apps', '--audio')
        before = self.settings.read_bytes()
        self.assertIn('Preview', self.cli(*args))
        self.assertFalse(self.state.exists())
        self.assertEqual(before, self.settings.read_bytes())
        self.cli('--apply', *args)
        backup, = self.state.iterdir()
        self.assertEqual(backup.stat().st_mode & 0o777, 0o700)
        self.assertEqual((backup / capture.SETTINGS).read_bytes(), before)
        self.assertIn('.zshrc', json.loads((backup / 'missing.json').read_text()))
        subprocess.run(['sha256sum', '-c', 'SHA256SUMS'], check=True, cwd=backup)
        current = json.loads(self.settings.read_text())
        self.assertEqual(current['general']['location'], 'private')
        self.assertEqual(current['notifications']['soundFile'], 'private')
        self.assertTrue(current['general']['autoUpdate'])
        self.assertIn('theme', current)
        self.assertEqual((self.hypr / 'display-mode.json').read_text(), 'local')
        self.assertTrue(os.access(self.home / '.local/bin/serpantinum-session', os.X_OK))
        for name, saved in capture.AUDIO.items():
            self.assertEqual((self.home / name).read_bytes(), (self.profile / saved).read_bytes())
        self.assertFalse((self.home / '.config/systemd/user/default.target.wants').exists())
        self.assertIn('Already up to date', self.cli('--apply', *args))
        self.assertEqual(list(self.state.iterdir()), [backup])
        self.cli(script='capture.py')
        full, = set(self.state.iterdir()) - {backup}
        self.assertEqual((full / capture.SETTINGS).read_bytes(), self.settings.read_bytes())
        self.assertEqual((full / '.config/hypr/display-mode.json').read_text(), 'local')

    def test_clean_settings(self):
        self.settings.unlink()
        self.cli('--settings', '--apply')
        self.assertFalse(json.loads(self.settings.read_text())['general']['autoUpdate'])
        self.assertFalse((self.home / '.zshrc').exists())
        self.assertFalse((self.home / capture.WIDGETS).exists())
        self.assertTrue(os.access(self.home / '.local/bin/ram-audio-mic', os.X_OK))
        self.assertFalse(any((self.home / name).exists() for name in capture.AUDIO))

    def test_backup_git_boundary(self):
        marker = self.home / '.git'
        marker.mkdir()
        self.cli(script='capture.py')
        snapshots = set(self.state.iterdir())
        (marker / 'HEAD').write_text('ref: refs/heads/main\n')
        self.assertIn('outside Git', self.cli(script='capture.py', fail=True))
        self.assertEqual(set(self.state.iterdir()), snapshots)
        marker.rename(self.home / 'metadata')
        marker.write_text('gitdir: metadata\n')
        self.assertIn('outside Git', self.cli(script='capture.py', fail=True))

    def test_refusals_before_writes(self):
        def refused(message):
            self.assertIn(message, self.cli('--settings', '--apply', fail=True))
            self.assertFalse(self.state.exists())
            self.assertFalse((self.hypr / 'xdph.conf').exists())
        link = self.hypr / 'scripts'
        link.symlink_to(self.home)
        refused('symlink')
        link.unlink()
        link = self.hypr / 'hyprlock.conf'
        link.hardlink_to(self.settings)
        refused('regular file')
        link.unlink()
        windows = self.home / capture.WINDOWS
        windows.write_text('{"version":2,"overrides":{"animationSpeed":55}}')
        refused('Additional window overrides')
        windows.unlink()
        launcher = self.live / 'bin/serpantinum'
        launcher.write_text('broken')
        refused('manifest')
        launcher.write_text('')
        self.settings.write_text('{"general":false}')
        refused('incompatible settings')
        (self.live / 'src/example').write_text('tampered')
        refused('manifest')
        (self.live / 'version.txt').write_text('2.8.0\n')
        refused('Expected Serpantinum')

    def test_rollback(self):
        files = {'.zshrc': (None, (b'new', 0o600)), capture.SETTINGS: (capture.read(self.settings), (b'{}', 0o600)),
                 capture.WINDOWS: (None, (b'{}', 0o600))}
        replace = restore.replace

        def fail_last(path, data):
            if path == self.home / capture.WINDOWS:
                raise OSError('simulated failure')
            replace(path, data)

        with patch.object(restore, 'HOME', self.home), patch.object(capture, 'STATE', self.state), \
             patch.object(restore, 'preflight'), patch.object(restore, 'replace', fail_last):
            with self.assertRaisesRegex(OSError, 'simulated failure'):
                restore.apply(files)
        for name, (original, _) in files.items():
            self.assertEqual(capture.read(self.home / name), original)


if __name__ == '__main__':
    unittest.main()
