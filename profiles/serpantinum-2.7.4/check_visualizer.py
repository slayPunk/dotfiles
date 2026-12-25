#!/usr/bin/env python3
"""Compare two Serpantinum Visualizer.qml implementations with Qt, without starting a shell."""
from pathlib import Path
import os
import subprocess
import sys
import tempfile

source = 'src/quickshell/reusables/media/Visualizer.qml'
original, candidate = map(Path, sys.argv[1:])
with tempfile.TemporaryDirectory() as work:
    tmp = Path(work)
    for name, tree in [('Before', original), ('After', candidate)]:
        code = (tree / source).read_text().replace('import "../../"', '')
        code = code.replace('Spectrum.', 'spectrum.').replace('ThemeBackend.mauve', '"red"')
        code = code.replace('Caching.serpantinumDir', '"' + str(original.resolve() / 'src') + '"')
        (tmp / (name + '.qml')).write_text(code)
    test = tmp / 'Test.qml'
    test.write_text('''import QtQuick
Item {
    QtObject { id: spectrum; property int barCount: 64; property var barLevels: [] }
    Before { id: a; active: true }
    After { id: b; active: true }
    function run(v, frames) {
        let t = Date.now();
        for (let i = 0; i < frames; i++) v.computeTargets();
        return Date.now() - t;
    }
    Component.onCompleted: Qt.callLater(check)
    function check() {
        let levels = Array.from({length:64}, (_, i) => ((i * 37) % 65) / 64);
        let cases = 0;
        for (let mode = 0; mode < 16; mode++) {
            for (let v of [a,b]) {
                v.mirrored = !!(mode & 1); v.continuous = !!(mode & 2);
                v.ringRadius = (mode & 4) ? 80 : 0; v.interpolate = !!(mode & 8);
            }
            for (let src of [levels, [], Array(64).fill(0)]) {
                spectrum.barLevels = src;
                for (let n = 1; n <= 129; n++) {
                    a.count = b.count = n;
                    let x = a.targets, y = b.targets;
                    if (x.length !== y.length || x.some((val,i) => val !== y[i])) {
                        console.error('Mismatch', mode, n, src.length); Qt.exit(1); return;
                    }
                    cases++;
                }
            }
        }
        console.log('Identical target vectors:', cases);
        for (let size of [64, 32, 1, 64]) {
            spectrum.barCount = size;
            spectrum.barLevels = levels.slice(0, size);
            for (let n of [96, 17, 128, 2]) {
                for (let v of [a,b]) {
                    v.visible = false; v.active = false; v.count = n;
                    if (v.targets.some(x => x !== 0)) { Qt.exit(1); return; }
                    v.visible = true; v.active = true; v.ringRadius = 0;
                }
                if (a.targets.some((x,i) => x !== b.targets[i])) { Qt.exit(1); return; }
            }
        }
        b.continuous = false;
        if (b.targets[0] === 0 || b.sourceMap.length !== 1) { Qt.exit(1); return; }
        spectrum.barLevels = levels;
        for (let v of [a,b]) { v.mirrored = true; v.continuous = false; v.ringRadius = 0; v.interpolate = true; }
        for (let n of [96,40]) {
            a.count = b.count = n; run(a,1000); run(b,1000);
            for (let j = 0; j < 3; j++) {
                let a1 = run(a,10000), b1 = run(b,10000), b2 = run(b,10000), a2 = run(a,10000);
                console.log(n, 'bars, 20000 computeTargets() calls, ms before/after:', a1+a2, b1+b2);
            }
        }
        Qt.quit();
    }
}
''')
    subprocess.run(['/usr/lib/qt6/bin/qml', str(test)], env=dict(os.environ, QT_QPA_PLATFORM='offscreen'), check=True, timeout=30)
