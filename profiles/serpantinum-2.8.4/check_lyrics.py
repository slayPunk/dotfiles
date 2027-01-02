#!/usr/bin/env python3
"""Replay synthetic positions through the old and new lyrics timers with Qt 6."""
from pathlib import Path
import os
import subprocess
import sys
import tempfile

with tempfile.TemporaryDirectory() as work:
    tmp = Path(work)
    for name, tree in zip(('Before', 'After'), sys.argv[1:], strict=True):
        src = (Path(tree) / 'src/quickshell/singletons/audio/Lyrics.qml').read_text()
        search = src[src.index('    function findLineIndex'):src.index('    function stopSearch')]
        clock = src[src.index('    property real polledPosition'):src.index('    Timer {\n        id: searchTimeoutTimer')]
        (tmp / (name + '.qml')).write_text('''import QtQuick
Item {
    id: root
    property bool hasLyrics: false
    property var lyrics: []
    property var _preparedWords: ({})
    property real currentPosition: 0
    property int subscribers: 1
    property bool isMediaActive: true
    property int broadcasts: 0
    property QtObject player: QtObject {
        property bool isPlaying: true
        property real position: 0
        onPositionChanged: root.broadcasts++
    }
    function tick(t) {
        player.position = t;
        let n = broadcasts;
        if (positionTimer.running) positionTimer.triggered();
        return [currentPosition, polledPosition, nextBoundaryTime, positionTimer.interval, broadcasts - n];
    }
''' + search + clock + '}\n')
    test = tmp / 'Test.qml'
    test.write_text('''import QtQuick
Item {
    Before { id: a }
    After { id: b }
    Component.onCompleted: Qt.callLater(check)
    function check() {
        for (let v of [a,b]) {
            v.lyrics = [{time:0.5, words:[{time:0.5},{time:0.75}]}, {time:2}, {time:3}];
            v.hasLyrics = true;
        }
        let ticks = 0, emitted = 0, gap = 0, fine = 0, interval = 25;
        let ms = 0, jumps = [0.4, 0.51, 2.5];
        while (ms < 3100 || jumps.length) {
            let t = ms < 3100 ? (ms += interval) / 1000 : jumps.shift();
            let x = a.tick(t), y = b.tick(t);
            emitted += y[4];
            gap += interval;
            if (interval === 25) fine++;
            if (x.slice(0,4).some((n,i) => n !== y[i]) || x[4] !== 1 || gap > 100 || (interval === 100 && !y[4])) {
                console.error(t,x,y); Qt.exit(1); return;
            }
            if (y[4]) gap = 0;
            interval = y[3];
            ticks++;
        }
        if (fine < 4 || emitted >= ticks) { Qt.exit(1); return; }
        b.player.isPlaying = false;
        if (b.tick(3)[1] !== 2.5) { Qt.exit(1); return; }
        b.player.isPlaying = true;
        b.noteSeek(1);
        if (b.tick(3)[1] !== 1 || b.tick(1.05)[1] !== 1.05) { Qt.exit(1); return; }
        b.subscribers = 0;
        if (b.tick(3)[1] !== 1.05) { Qt.exit(1); return; }
        console.log('Matching lyric ticks:', ticks, 'fine ticks:', fine, 'broadcasts:', ticks, '->', emitted, 'pause, seek and unsubscribe OK');
        Qt.quit();
    }
}
''')
    subprocess.run(['/usr/lib/qt6/bin/qml', str(test)], env=dict(os.environ, QT_QPA_PLATFORM='offscreen'), check=True, timeout=5)
