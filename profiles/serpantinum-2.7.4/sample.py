#!/usr/bin/env python3
"""Sample desktop processes for 10 seconds. CPU is expressed per logical core."""
from collections import defaultdict
import os
from pathlib import Path
import time


def sample():
    data = {}
    for proc in Path('/proc').glob('[0-9]*'):
        try:
            if proc.stat().st_uid != os.getuid():
                continue
            name = (proc / 'comm').read_text().strip()
            if name == 'python3' and b'/display-mode.py\0--watch' in (proc / 'cmdline').read_bytes():
                name = 'HDMI'
            if name not in {'HDMI', 'Hyprland', 'quickshell', 'qs', 'wl-paste'} and not name.startswith('serpantinum'):
                continue
            fields = (proc / 'stat').read_text().rsplit(')', 1)[1].split()
            ticks = int(fields[11]) + int(fields[12])
            pss = next(int(line.split()[1]) for line in (proc / 'smaps_rollup').read_text().splitlines() if line.startswith('Pss:'))
            data[name, proc.name, fields[19]] = (ticks, pss)
        except (OSError, StopIteration, IndexError):
            continue
    return data


start = time.monotonic()
before = sample()
time.sleep(10)
after = sample()
elapsed = time.monotonic() - start
groups = defaultdict(lambda: [0, 0, 0])
for key in before.keys() & after.keys():
    totals = groups[key[0]]
    totals[0] += 1
    totals[1] += 100 * (after[key][0] - before[key][0]) / (os.sysconf('SC_CLK_TCK') * elapsed)
    totals[2] += after[key][1] / 1024
for name, (count, cpu, memory) in sorted(groups.items()):
    print(f'{name:17s} x{count:2d}  CPU {cpu:5.1f}%  PSS {memory:6.1f} MiB')
