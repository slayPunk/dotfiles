"""Read-only checks for the local versioned Serpantinum deployment."""
import hashlib
import json
import os
from pathlib import Path
import re
import stat

PROFILE = Path(__file__).resolve().parent
INSTALL = (Path.home() / '.local/share/serpantinum').resolve()
VERSION = '2.7.4'


def digest(files):
    # Same serialization as deploy-local's content-derived commit ID.
    return hashlib.sha256(json.dumps(files, sort_keys=True).encode()).hexdigest()


def regular(path):
    if not stat.S_ISREG(path.lstat().st_mode):
        raise ValueError(f'Expected a regular file: {path}')
    return path.read_bytes()


def snapshot(root, stage, allowed):
    """Hash the entire src tree, staging only the bytes eligible for the patch."""
    if regular(root / 'version.txt') != (VERSION + '\n').encode():
        raise ValueError(f'Expected Serpantinum {VERSION} in {root}')
    files = {}

    def visit(path):
        mode = path.lstat().st_mode
        key = str(path.relative_to(root))
        if stat.S_ISDIR(mode):
            if path.name != '__pycache__':
                for child in path.iterdir():
                    visit(child)
        elif key == 'src/version.txt':
            if not stat.S_ISLNK(mode) or os.readlink(path) != '../version.txt':
                raise ValueError(f'Expected {path} -> ../version.txt')
            files[key] = {'symlink': '../version.txt'}
        elif stat.S_ISREG(mode):
            data = path.read_bytes()
            perm = '755' if mode & stat.S_IXUSR else '644'
            files[key] = {'mode': perm, 'sha256': hashlib.sha256(data).hexdigest(), 'size': len(data)}
            if key in allowed and stage is not None:
                dest = stage / key
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(data)
                dest.chmod(int(perm, 8))
        else:
            raise ValueError(f'Unexpected file or link: {path}')

    visit(root / 'src')
    return files


def active_release(profile):
    current = INSTALL / 'current'
    target = os.readlink(current)
    live = INSTALL / target
    if not re.fullmatch(r'versions/2\.7\.4-[0-9a-f]{12}', target) or live.resolve(strict=True) != live:
        raise ValueError(f'Unexpected current target: {target}')
    manifest = json.loads(regular(live / '.manifest.json'))
    files = manifest['files']
    build = digest(files)[:40]
    if (profile['version'] != VERSION or manifest['name'] != 'serpantinum' or manifest['version'] != VERSION
            or manifest['commit'] != build or live.name != f'{VERSION}-{build[:12]}'):
        raise ValueError('Inconsistent version or local build ID')

    # deploy-local stores libexec separately from the content-addressed files map.
    for key, entry in files.items():
        if key.startswith('src/'):
            continue
        path = live / key
        if not path.is_relative_to(live) or path.resolve(strict=True) != path:
            raise ValueError(f'Unexpected path in manifest: {key}')
        if (hashlib.sha256(regular(path)).hexdigest() != entry['sha256']
                or bool(path.stat().st_mode & stat.S_IXUSR) != (entry['mode'] == '755')):
            raise ValueError(f'File differs from manifest: {key}')
    for name, expected in profile['libexec_sha256'].items():
        path = live / 'libexec' / name
        if path.resolve(strict=True) != path or not os.access(path, os.X_OK) or hashlib.sha256(regular(path)).hexdigest() != expected:
            raise ValueError(f'Unexpected daemon: {name}')
    return live, build, files
