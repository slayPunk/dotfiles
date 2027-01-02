#!/usr/bin/env python3
"""Preflight the overlay in a disposable copy. Never edit an active release or Git worktree."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

from release import digest, snapshot

profile = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('upstream', type=Path, help='clean Serpantinum source root, containing src/ and version.txt')
parser.add_argument('--output', type=Path, help='save the patched src/ in a NEW directory for review')
args = parser.parse_args()
metadata = json.loads((profile / 'source.json').read_text())
release = args.upstream.resolve()
version = (release / 'version.txt').read_text().strip()
if args.output is not None and (args.output.exists() or args.output.is_symlink()):
    parser.error('Output must not exist')
if not (release / 'src/quickshell/Shell.qml').is_file():
    parser.error('Missing src/quickshell/Shell.qml')
with tempfile.TemporaryDirectory() as work:
    stage = Path(work)
    shutil.copytree(release / 'src', stage / 'src', symlinks=True, ignore=shutil.ignore_patterns('__pycache__'))
    if version == metadata['version'] and digest(snapshot(release, None, ())) != metadata['upstream_src_sha256']:
        parser.error('Clean src checksum mismatch')
    cmd = ['git', '--no-pager', 'apply', '-p2', str(profile / 'serpantinum.patch')]
    subprocess.run(cmd + ['--check'], cwd=stage, check=True)
    subprocess.run(cmd, cwd=stage, check=True)
    if metadata.get('daemon_changes'):
        shutil.copytree(release / 'bin', stage / 'bin', symlinks=True)
        daemon_cmd = ['git', '--no-pager', 'apply', '-p2', str(profile / 'serpantinum-daemon.patch')]
        subprocess.run(daemon_cmd + ['--check'], cwd=stage, check=True)
        subprocess.run(daemon_cmd, cwd=stage, check=True)
        for filename, expected in metadata['daemon_changes'].items():
            file = stage / filename
            if version == metadata['version'] and hashlib.sha256(file.read_bytes()).hexdigest() != expected:
                raise SystemExit(f'Unexpected patched daemon: {filename}')
            subprocess.run(['bash', '-n', str(file)], check=True)
    for filename, digest in metadata['changes'].items():
        file = stage / filename
        if version == metadata['version'] and hashlib.sha256(file.read_bytes()).hexdigest() != digest:
            raise SystemExit(f'Unexpected patched content: {filename}')
        if file.suffix == '.qml':
            subprocess.run(['/usr/lib/qt6/bin/qmlformat', str(file)], stdout=subprocess.DEVNULL, check=True)
        elif file.suffix == '.py':
            compile(file.read_bytes(), filename, 'exec')
        elif file.suffix == '.json':
            json.loads(file.read_text())
    if args.output is not None:
        args.output.mkdir()
        shutil.copytree(stage / 'src', args.output / 'src', symlinks=True)
        if (stage / 'bin').exists():
            shutil.copytree(stage / 'bin', args.output / 'bin', symlinks=True)
        shutil.copy2(release / 'version.txt', args.output / 'version.txt')
    print(f'Patch and syntax checks passed for {version}. No installed files changed.')
    if version != metadata['version']:
        print('Different upstream version: review the changed features and run integration tests before deployment.')
