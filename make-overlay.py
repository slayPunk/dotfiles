#!/usr/bin/env python3
"""Rebuild the Serpantinum 2.7.4 profile from the active local deployment, without installing it."""
import argparse
import json
import os
from pathlib import Path
import sys
import subprocess
import tempfile

REPO = Path(__file__).resolve().parent
sys.path.insert(0, str(REPO / 'profiles/serpantinum-2.7.4'))
from release import INSTALL, PROFILE, active_release, digest, regular, snapshot


def make_patch(work, paths):
    # Keep profile order (including later additions), independent of user Git settings.
    env = {'PATH': os.defpath, 'GIT_CONFIG_NOSYSTEM': '1', 'GIT_CONFIG_GLOBAL': os.devnull,
           'GIT_CEILING_DIRECTORIES': str(work.parent)}
    patch = bytearray()
    for key in paths:
        before = Path('official') / key
        result = subprocess.run(['git', '--no-pager', 'diff', '--no-index', '--binary', '--',
                                 before if (work / before).exists() else os.devnull, Path('build') / key],
                                cwd=work, env=env, stdout=subprocess.PIPE)
        if result.returncode != 1 or not result.stdout:
            raise ValueError(f'Cannot generate diff for {key}')
        patch.extend(result.stdout)
    return patch


def export(base, output):
    base = base.resolve(strict=True)
    output = output.parent.resolve(strict=True) / output.name
    if os.path.lexists(output):
        raise ValueError(f'Output already exists: {output}')
    for parent in output.parents:
        bare = (parent / 'HEAD').is_file() and (parent / 'objects').is_dir()
        if bare or os.path.lexists(parent / '.git') or parent in (REPO, INSTALL, base):
            raise ValueError('Output must be outside Git, the installation and the base')

    profile = json.loads(regular(PROFILE / 'source.json'))
    allowed = profile['changes']
    live, build, files = active_release(profile)

    with tempfile.TemporaryDirectory(dir='/tmp') as tmp:
        work = Path(tmp)
        before = snapshot(base, work / 'official', allowed)
        if digest(before) != profile['upstream_src_sha256']:
            raise ValueError('Clean src checksum mismatch')
        after = snapshot(live, work / 'build', allowed)
        if after != {k: v for k, v in files.items() if k.startswith('src/')}:
            raise ValueError('Installed src differs from its manifest')
        changed = {k for k in before.keys() | after.keys() if before.get(k) != after.get(k)}
        unexpected = (changed ^ allowed.keys()) | (before.keys() - after.keys())
        if unexpected:
            raise ValueError(f'Unexpected changes: {sorted(unexpected)}')
        profile['build'] = build
        profile['changes'] = {k: after[k]['sha256'] for k in allowed}
        patch = make_patch(work, allowed)

    if (INSTALL / 'current').resolve(strict=True) != live:
        raise ValueError('Active release changed during export')
    output.mkdir(mode=0o700)
    with (output / 'serpantinum.patch').open('xb') as f:
        f.write(patch)
    with (output / 'source.json').open('x', encoding='utf-8') as f:
        f.write(json.dumps(profile, indent=2) + '\n')
    print(f'Exported {live.name} to {output}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('upstream', type=Path, help='clean source root containing src/ and version.txt')
    parser.add_argument('--output', type=Path, required=True, help='NEW directory outside Git')
    args = parser.parse_args()
    try:
        export(args.upstream, args.output)
    except (OSError, ValueError, KeyError, TypeError) as error:
        parser.error(str(error))
