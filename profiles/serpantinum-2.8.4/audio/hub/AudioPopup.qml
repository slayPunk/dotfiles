import QtQuick
import QtQuick.Layouts
import qs.sdk

Popup {
    id: root
    readonly property var main: plugin ? plugin.main : null
    readonly property var snap: main ? main.snapshotData : ({})
    readonly property var pb: snap.playback || ({})
    readonly property var mic: snap.mic || ({})
    readonly property var peq: snap.peq || ({})
    readonly property var outputs: snap.outputs || []
    readonly property var streams: snap.streams || []
    property var expandedGroups: ({})
    readonly property var streamGroups: {
        const groups = new Map();
        for (const stream of streams) {
            const key = stream.group || stream.app;
            if (!groups.has(key)) groups.set(key, {key: key, app: stream.app, streams: []});
            groups.get(key).streams.push(stream);
        }
        return Array.from(groups.values());
    }
    function toggleGroup(key) {
        const next = Object.assign({}, expandedGroups);
        if (next[key]) delete next[key];
        else next[key] = true;
        expandedGroups = next;
    }
    function outputLabel(s) {
        if (s.name === "serpantinum_sink") return plugin.t("nativeEqOutput", "Serpantinum · built-in EQ");
        if (s.name === "ram_audio_peq" || s.name === "serpantinum_audio_hub_peq") return plugin.t("peqOutput", "Audio Hub · parametric EQ");
        return s.label;
    }
    function streamLabel(s) {
        const group = streamGroups.find(g => g.key === (s.group || s.app));
        const raw = s.detail || "";
        const numbered = /^audio stream #([0-9]+)$/i.exec(raw);
        let detail = numbered ? plugin.t("audioStream", "Audio stream") + " #" + numbered[1]
            : raw.toLowerCase() === "playback" ? plugin.t("playbackStream", "Playback")
            : raw || plugin.t("audioStream", "Audio stream");
        if (group && group.streams.filter(x => (x.detail || "") === raw).length > 1)
            detail += " · " + (group.streams.filter(x => (x.detail || "") === raw).findIndex(x => x.serial === s.serial) + 1);
        return detail;
    }
    function eqLabel(s) {
        const group = streamGroups.find(g => g.key === (s.group || s.app));
        return group && group.streams.length > 1 ? s.app + " · " + streamLabel(s) : s.app;
    }
    function groupAction(operation, members, value) {
        action(["group", operation, JSON.stringify(members.map(s => [s.id, s.serial])), value]);
    }
    readonly property string page: main ? main.selectedPage : "playback"
    readonly property bool busy: main ? main.busy : true
    readonly property var profiles: [
        {
            key: "flat",
            icon: "󰓃",
            name: plugin.t("flat", "Flat")
        },
        {
            key: "music",
            icon: "󰝚",
            name: plugin.t("music", "Music")
        },
        {
            key: "game",
            icon: "󰊖",
            name: plugin.t("game", "Game")
        },
        {
            key: "voice",
            icon: "󰍬",
            name: plugin.t("voice", "Voice")
        },
        {
            key: "night",
            icon: "󰖔",
            name: plugin.t("night", "Night")
        }
    ]
    readonly property var peqModes: [
        {key: "flat", icon: "󰓃", name: plugin.t("flat", "Flat")},
        {key: "headphones", icon: "󰋋", name: plugin.t("headphones", "Headphones")},
        {key: "speakers", icon: "󰓃", name: plugin.t("speakers", "Speakers")},
        {key: "music", icon: "󰝚", name: plugin.t("music", "Music")},
        {key: "cinema", icon: "󰎁", name: plugin.t("peqCinema", "Cinema")},
        {key: "game", icon: "󰊖", name: plugin.t("game", "Game")},
        {key: "voice", icon: "󰍬", name: plugin.t("voice", "Voice")},
        {key: "bass", icon: "󰕾", name: plugin.t("peqBass", "Bass")},
        {key: "night", icon: "󰖔", name: plugin.t("night", "Night")}
    ]
    property int bandIndex: 0
    property var draftBand: null
    property bool advancedEq: false
    property string eqStreamSerial: ""
    readonly property var eqBands: (peq.bands || []).map((b, i) => draftBand && draftBand.index === i ? draftBand.band : b)
    readonly property var eqOutput: outputs.find(o => o.name === "ram_audio_peq" || o.name === "serpantinum_audio_hub_peq")
    readonly property var eqStreams: streams.filter(item => !!item.serial)
    readonly property var eqStream: eqStreams.find(item => item.serial === eqStreamSerial) || eqStreams[0] || null
    readonly property int eqRoutedCount: eqOutput ? eqStreams.filter(item => item.sink === eqOutput.id).length : 0

    function editBand(index, freq, q, gain) {
        draftBand = {index: index, band: {freq: freq, q: q, gain: gain}};
        bandIndex = index;
    }
    function commitBand(index) {
        if (!draftBand || draftBand.index !== index) return;
        const b = draftBand.band;
        draftBand = null;
        action(["peq-band", index + 1, b.freq, b.q, b.gain]);
    }
    function freqLabel(f) {
        return f >= 1000 ? (Math.round(f / 100) / 10) + "k" : String(Math.round(f));
    }
    function gainLabel(g) {
        return (g > 0 ? "+" : "") + Number(g).toFixed(1);
    }

    property string lastBands: ""
    onPeqChanged: {
        const serial = JSON.stringify(peq.bands || []);
        if (serial !== lastBands) {
            lastBands = serial;
            if (page === "eq")
                Qt.callLater(() => root.loadBand(root.bandIndex));
        }
    }

    function luminance(c) {
        const channel = v => v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
        return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
    }
    function contrast(a, b) {
        const x = luminance(a), y = luminance(b);
        return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05);
    }
    function readable(preferred, background, fallback) {
        if (contrast(preferred, background) >= 4.5)
            return preferred;
        if (contrast(fallback, background) >= 4.5)
            return fallback;
        return luminance(background) > 0.179 ? Qt.rgba(0, 0, 0, 1) : Qt.rgba(1, 1, 1, 1);
    }
    readonly property color accentText: readable(plugin.theme.mauve, plugin.theme.surface0, plugin.theme.text)
    readonly property color warningText: readable(plugin.theme.red, plugin.theme.surface0, plugin.theme.text)

    function action(args) {
        if (main)
            main.request(args.map(String));
    }
    function selectPage(name) {
        if (main)
            main.selectedPage = name;
    }
    function activate(arg) {
        const tab = String(arg).trim().toLowerCase();
        if (["output", "outputs", "sink", "sinks", "playback"].includes(tab))
            selectPage("playback");
        else if (["input", "inputs", "source", "sources", "microphone"].includes(tab))
            selectPage("microphone");
        else if (["app", "apps", "stream", "streams", "mixer"].includes(tab))
            selectPage("mixer");
    }
    function profileName(key) {
        const p = profiles.find(x => x.key === key);
        return p ? p.name : "—";
    }
    function loadBand(index) {
        const bands = peq.bands || [];
        if (index < 0 || index >= bands.length)
            return;
        bandIndex = index;
        if (freqEdit)
            freqEdit.text = String(bands[index].freq);
        if (qEdit)
            qEdit.text = String(bands[index].q);
        if (gainEdit)
            gainEdit.text = String(bands[index].gain);
    }
    Binding {
        target: root.main
        property: "popupShown"
        value: root.shown
        when: root.main !== null
    }
    onPageChanged: if (page === "eq")
        Qt.callLater(() => root.loadBand(root.bandIndex))

    component Label: PluginText {
        textFormat: Text.PlainText
    }
    component Caption: Label {
        font.pixelSize: plugin.s(12)
        color: root.readable(plugin.theme.subtext0, plugin.theme.surface0, plugin.theme.text)
    }
    component Section: Label {
        font.bold: true
        font.pixelSize: plugin.s(13)
        Layout.fillWidth: true
    }
    component Action: PluginButton {
        Accessible.role: Accessible.Button
        Accessible.name: text || icon
        Rectangle {
            anchors.fill: parent
            visible: parent.activeFocus
            color: "transparent"
            radius: parent.cornerRadius
            border.width: Math.max(1, plugin.s(2))
            border.color: root.readable(plugin.theme.text, parent.accentColor, plugin.theme.base)
        }
    }
    component Tab: Action {
        required property string pageName
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        readonly property bool selected: root.page === pageName
        accentColor: selected ? plugin.theme.mauve : plugin.theme.surface0
        textColor: selected ? root.readable(plugin.theme.base, plugin.theme.mauve, plugin.theme.text) : plugin.theme.text
        horizontalPadding: plugin.s(8)
        onClicked: root.selectPage(pageName)
    }
    component VolumeControl: PluginSlider {
        id: volumeControl
        property real liveValue: 0
        property real pending: liveValue
        signal commitVolume(int amount)
        Rectangle {
            visible: parent.activeFocus
            anchors.fill: parent
            color: "transparent"
            radius: plugin.s(8)
            border.width: Math.max(1, plugin.s(2))
            border.color: plugin.theme.text
        }
        from: 0
        to: 150
        stepSize: 1
        value: liveValue
        onLiveValueChanged: if (!isDragging && !sendTimer.running)
            value = liveValue
        onMoved: function (v) {
            value = v;
            pending = v;
            if (!isDragging)
                sendTimer.restart();
        }
        onDragFinished: {
            sendTimer.stop();
            commitVolume(Math.round(pending));
        }
        Timer {
            id: sendTimer
            interval: 160
            repeat: false
            onTriggered: volumeControl.commitVolume(Math.round(volumeControl.pending))
        }
    }
    component Choice: Action {
        property bool selected: false
        accentColor: selected ? plugin.theme.surface2 : plugin.theme.surface0
        textColor: selected ? root.readable(plugin.theme.mauve, plugin.theme.surface2, plugin.theme.text) : plugin.theme.text
        horizontalPadding: plugin.s(8)
        Rectangle {
            visible: parent.selected
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            anchors.leftMargin: plugin.s(10)
            anchors.rightMargin: plugin.s(10)
            height: plugin.s(2)
            radius: plugin.s(1)
            color: plugin.theme.mauve
        }
    }
    component Picker: PluginDropdown {
        Rectangle {
            visible: parent.activeFocus
            anchors.fill: parent
            color: "transparent"
            radius: plugin.s(8)
            border.width: Math.max(1, plugin.s(2))
            border.color: plugin.theme.text
        }
    }
    component DevicePicker: Picker {
        plugin: root.plugin
        required property string kind
        required property var devices
        required property string activeName
        readonly property int activeIndex: devices.findIndex(d => d.name === activeName)
        readonly property var device: devices[activeIndex] || null
        Layout.fillWidth: true
        enabled: devices.length > 0 && !root.busy
        fontPixelSize: plugin.s(13)
        activeTextColor: root.readable(plugin.theme.base, accentColor, plugin.theme.text)
        placeholderText: !root.snap.rate && root.main && root.main.refreshing ? plugin.t("loading", "Loading…") : devices.length ? plugin.t("unavailable", "Unavailable") : plugin.t("noDevices", "No devices available")
        Accessible.role: Accessible.ComboBox
        Accessible.description: currentValue || placeholderText
        options: {
            const labels = [];
            for (const d of devices) {
                let label = d.label;
                if (label === "Speaker")
                    label = plugin.t("speakers", "Speakers");
                else if (label === "Digital Microphone")
                    label = plugin.t("builtInMic", "Built-in microphone");
                else if (label === "Stereo Microphone")
                    label = plugin.t("stereoMic", "Stereo microphone");
                let unique = label;
                for (let n = 2; labels.includes(unique); ++n)
                    unique = n + " · " + label;
                labels.push(unique);
            }
            return labels;
        }
        // Dropdown writes currentIndex itself. Only a PipeWire snapshot confirms a selection.
        Component.onCompleted: currentIndex = activeIndex
        onActiveIndexChanged: currentIndex = activeIndex
        onSelected: function (index) {
            const target = devices[index];
            currentIndex = activeIndex;
            if (target && target.name !== activeName)
                root.action([kind, target.name, target.serial]);
        }
        onClosed: currentIndex = activeIndex
        Keys.onDownPressed: {
            openPopup();
            currentIndex = Math.min(devices.length - 1, currentIndex + 1);
        }
        Keys.onUpPressed: {
            openPopup();
            currentIndex = Math.max(0, currentIndex - 1);
        }
        Keys.onReturnPressed: {
            if (isOpen) {
                selected(currentIndex, currentValue);
                closePopup();
            } else {
                openPopup();
            }
        }
    }
    component Stat: ColumnLayout {
        required property string title
        required property string number
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        spacing: plugin.s(3)
        Caption {
            text: parent.title
            Layout.fillWidth: true
        }
        Label {
            text: parent.number
            font.bold: true
            font.pixelSize: plugin.s(14)
            Layout.fillWidth: true
            elide: Text.ElideRight
        }
    }
    PluginCard {
        anchors.fill: parent
        baseColor: plugin.theme.base
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: plugin.s(14)
            spacing: plugin.s(10)
            RowLayout {
                Layout.fillWidth: true
                PluginIcon {
                    text: "󰋋"
                    font.pixelSize: plugin.s(23)
                    color: plugin.theme.mauve
                }
                Label {
                    text: plugin.t("name", "Audio Hub")
                    font.bold: true
                    font.pixelSize: plugin.s(19)
                    Layout.fillWidth: true
                }
                Caption {
                    text: root.busy ? plugin.t("loading", "Loading…") : (snap.rate ? "PipeWire" : "—")
                }
                Action {
                    icon: "󰑐"
                    Accessible.name: plugin.t("refresh", "Refresh")
                    enabled: !root.busy
                    onClicked: root.action(["status"])
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: plugin.s(4)
                Tab {
                    pageName: "playback"
                    text: plugin.t("playbackTab", "Sound")
                }
                Tab {
                    pageName: "microphone"
                    text: plugin.t("micTab", "Mic")
                }
                Tab {
                    pageName: "mixer"
                    text: plugin.t("mixerTab", "Mixer")
                }
                Tab {
                    pageName: "eq"
                    text: "EQ"
                }
            }
            StackLayout {
                id: stack
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: ["playback", "microphone", "mixer", "eq"].indexOf(root.page)
                Flickable {
                    id: soundScroll
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    contentHeight: soundContent.implicitHeight
                    ColumnLayout {
                        id: soundContent
                        width: soundScroll.width
                        spacing: plugin.s(8)
                        PluginCard {
                            Layout.fillWidth: true
                            Layout.preferredHeight: masterContent.implicitHeight + plugin.s(24)
                            ColumnLayout {
                                id: masterContent
                                anchors.fill: parent
                                anchors.margins: plugin.s(12)
                                spacing: plugin.s(7)
                                RowLayout {
                                    Layout.fillWidth: true
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: plugin.s(3)
                                        Caption {
                                            text: plugin.t("currentOutput", "Output device")
                                        }
                                        DevicePicker {
                                            kind: "sink"
                                            devices: snap.sinks || []
                                            activeName: snap.default || ""
                                            Accessible.name: plugin.t("currentOutput", "Output device")
                                        }
                                        Caption {
                                            text: (snap.codec ? snap.codec.toUpperCase() + " · " : "") + (snap.rate ? snap.rate / 1000 : "—") + plugin.t("unitKhz", " kHz")
                                        }
                                    }
                                    ColumnLayout {
                                        spacing: plugin.s(2)
                                        Label {
                                            text: (masterSlider.isDragging ? Math.round(masterSlider.value) : (root.main && root.main.masterIntent ? root.main.masterIntent.amount : (snap.volume ?? "—"))) + "%"
                                            font.pixelSize: plugin.s(34)
                                            font.bold: true
                                            color: masterSlider.value > 100 ? root.warningText : root.accentText
                                            horizontalAlignment: Text.AlignRight
                                            Layout.fillWidth: true
                                        }
                                        Caption {
                                            text: plugin.t("volumeLabel", "Volume")
                                            horizontalAlignment: Text.AlignRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    Action {
                                        text: "−"
                                        Accessible.name: plugin.t("volumeDown", "Decrease volume")
                                        enabled: !!snap.default && (!root.busy || !!(root.main && root.main.masterIntent))
                                        onClicked: root.main.requestMaster(snap.default, -5, true)
                                    }
                                    VolumeControl {
                                        id: masterSlider
                                        Layout.fillWidth: true
                                        liveValue: root.main && root.main.masterIntent ? root.main.masterIntent.amount : (snap.volume || 0)
                                        enabled: !!snap.default && !root.busy
                                        accentColor: value > 100 ? plugin.theme.red : plugin.theme.mauve
                                        Accessible.name: plugin.t("volumeLabel", "Volume")
                                        onCommitVolume: function (amount) {
                                            root.main.requestMaster(snap.default, amount, false);
                                        }
                                    }
                                    Action {
                                        text: "+"
                                        Accessible.name: plugin.t("volumeUp", "Increase volume")
                                        enabled: !!snap.default && (!root.busy || !!(root.main && root.main.masterIntent))
                                        onClicked: root.main.requestMaster(snap.default, 5, true)
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    Caption {
                                        text: "0%"
                                    }
                                    Item {
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 2
                                    }
                                    Caption {
                                        text: "100%"
                                        color: plugin.theme.text
                                    }
                                    Item {
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                    }
                                    Caption {
                                        text: "150%"
                                        color: root.warningText
                                    }
                                }
                                Caption {
                                    Layout.fillWidth: true
                                    visible: masterSlider.value > 100
                                    text: plugin.t("boostWarning", "Digital boost may distort")
                                    color: root.warningText
                                    wrapMode: Text.Wrap
                                }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Section {
                                text: plugin.t("profiles", "Profiles")
                            }
                            Choice {
                                selected: pb.auto === true
                                text: pb.auto ? plugin.t("autoSelected", "✓ Auto") : plugin.t("auto", "Auto")
                                enabled: pb.available !== false && !root.busy
                                onClicked: root.action(["auto", pb.auto ? "off" : "on"])
                            }
                        }
                        Caption {
                            Layout.fillWidth: true
                            visible: pb.available === false
                            text: pb.error || plugin.t("missingDsp", "Native DSP is unavailable")
                            wrapMode: Text.Wrap
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: plugin.s(5)
                            Repeater {
                                model: root.profiles.slice(0, 3)
                                Choice {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    icon: modelData.icon
                                    selected: pb.profile === modelData.key
                                    text: modelData.name
                                    enabled: pb.available !== false && !root.busy
                                    onClicked: root.action(["profile", modelData.key])
                                }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: plugin.s(5)
                            Repeater {
                                model: root.profiles.slice(3)
                                Choice {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    icon: modelData.icon
                                    selected: pb.profile === modelData.key
                                    text: modelData.name
                                    enabled: pb.available !== false && !root.busy
                                    onClicked: root.action(["profile", modelData.key])
                                }
                            }
                        }
                        Caption {
                            Layout.fillWidth: true
                            visible: !!pb.routing_warning
                            wrapMode: Text.Wrap
                            text: pb.routing_warning || ""
                        }
                        Section {
                            text: plugin.t("diagnostics", "Diagnostics")
                        }
                        PluginCard {
                            Layout.fillWidth: true
                            Layout.preferredHeight: diag.implicitHeight + plugin.s(20)
                            ColumnLayout {
                                id: diag
                                anchors.fill: parent
                                anchors.margins: plugin.s(10)
                                spacing: plugin.s(9)
                                RowLayout {
                                    Layout.fillWidth: true
                                    Stat {
                                        title: plugin.t("graphBuffer", "Graph buffer")
                                        number: (snap.buffer_ms ?? "—") + " ms"
                                    }
                                    Stat {
                                        title: plugin.t("quantumShort", "Quantum")
                                        number: String(snap.quantum ?? "—")
                                    }
                                    Stat {
                                        title: plugin.t("graphShort", "Errors")
                                        number: String(snap.graph_errors ?? "—")
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    Stat {
                                        title: "DSP"
                                        number: pb.dsp?.running ? plugin.t("running", "running") : plugin.t("inactive", "inactive")
                                    }
                                    Stat {
                                        title: plugin.t("processed", "Processed")
                                        number: String(pb.processed_streams ?? "—")
                                    }
                                    Stat {
                                        title: plugin.t("btShort", "BT warnings")
                                        number: String(snap.bt_warnings ?? "—")
                                    }
                                }
                                Caption {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    text: plugin.t("note", "Buffer time is calculated, not measured Bluetooth delay. Digital boost above 100% may distort.")
                                }
                            }
                        }
                    }
                }
                Flickable {
                    id: micScroll
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    contentHeight: micContent.implicitHeight
                    ColumnLayout {
                        id: micContent
                        width: micScroll.width
                        spacing: plugin.s(10)
                        PluginCard {
                            Layout.fillWidth: true
                            Layout.preferredHeight: micHero.implicitHeight + plugin.s(26)
                            ColumnLayout {
                                id: micHero
                                anchors.fill: parent
                                anchors.margins: plugin.s(13)
                                spacing: plugin.s(8)
                                Caption {
                                    text: plugin.t("currentInput", "Input device")
                                }
                                DevicePicker {
                                    id: sourcePicker
                                    kind: "source"
                                    devices: snap.sources || []
                                    activeName: snap.source || ""
                                    Accessible.name: plugin.t("currentInput", "Input device")
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    VolumeControl {
                                        id: inputSlider
                                        Layout.fillWidth: true
                                        to: 100
                                        liveValue: Math.min(100, snap.source_volume || 0)
                                        enabled: !!sourcePicker.device && !root.busy
                                        Accessible.name: plugin.t("inputVolume", "Microphone volume")
                                        property var editDevice: null
                                        onDragStarted: editDevice = sourcePicker.device
                                        onMoved: if (!isDragging)
                                            editDevice = sourcePicker.device
                                        onCommitVolume: function (amount) {
                                            const d = editDevice;
                                            if (d && d.name === sourcePicker.device?.name && d.serial === sourcePicker.device.serial)
                                                root.action(["input-volume", d.name, d.serial, amount]);
                                            else
                                                value = liveValue;
                                        }
                                    }
                                    Label {
                                        text: sourcePicker.device ? Math.round(inputSlider.value) + "%" : "—"
                                        font.bold: true
                                        color: root.accentText
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    PluginIcon {
                                        text: (mic.muted ?? snap.source_muted) ? "󰍭" : "󰍬"
                                        font.pixelSize: plugin.s(33)
                                        color: plugin.theme.mauve
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Caption {
                                            text: plugin.t("microphone", "Microphone")
                                        }
                                        Label {
                                            text: mic.available === false ? plugin.t("unavailable", "Unavailable") : (mic.mode === "clean" ? plugin.t("clean", "Clean voice") : mic.mode === "raw" ? plugin.t("raw", "Raw") : "—")
                                            font.bold: true
                                            font.pixelSize: plugin.s(20)
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                        }
                                    }
                                    Item {
                                        Layout.fillWidth: true
                                    }
                                    Action {
                                        text: (mic.muted ?? snap.source_muted) ? plugin.t("unmute", "Unmute") : plugin.t("mute", "Mute")
                                        enabled: !!sourcePicker.device && mic.available !== false && !root.busy
                                        onClicked: root.action(["micmute", "toggle"])
                                    }
                                }
                                Caption {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    text: !sourcePicker.device ? plugin.t("noDevices", "No devices available") : mic.available === false ? plugin.t("missingMic", "Microphone backend is unavailable") : (mic.muted ?? snap.source_muted) == null ? "—" : (mic.muted ?? snap.source_muted) ? plugin.t("micMuted", "Microphone is muted") : plugin.t("micEnabled", "Microphone is enabled")
                                }
                            }
                        }
                        Section {
                            text: plugin.t("processing", "Voice processing")
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Choice {
                                Layout.fillWidth: true
                                selected: mic.mode === "raw"
                                text: plugin.t("raw", "Raw")
                                enabled: mic.available !== false && !root.busy
                                onClicked: root.action(["mic", "raw"])
                            }
                            Choice {
                                Layout.fillWidth: true
                                selected: mic.mode === "clean"
                                text: plugin.t("clean", "Clean voice")
                                enabled: mic.available !== false && !root.busy
                                onClicked: root.action(["mic", "clean"])
                            }
                        }
                        PluginCard {
                            Layout.fillWidth: true
                            Layout.preferredHeight: features.implicitHeight + plugin.s(22)
                            ColumnLayout {
                                id: features
                                anchors.fill: parent
                                anchors.margins: plugin.s(11)
                                spacing: plugin.s(9)
                                Repeater {
                                    model: [
                                        {
                                            title: "RNNoise",
                                            detail: plugin.t("rnnoiseInfo", "Suppresses steady background noise.")
                                        },
                                        {
                                            title: plugin.t("gate", "Noise gate"),
                                            detail: plugin.t("gateInfo", "Reduces quiet noise between words.")
                                        },
                                        {
                                            title: plugin.t("compressor", "Compressor"),
                                            detail: plugin.t("compressorInfo", "Smooths loud voice peaks.")
                                        }
                                    ]
                                    ColumnLayout {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: plugin.s(3)
                                        Label {
                                            text: modelData.title
                                            font.bold: true
                                        }
                                        Caption {
                                            Layout.fillWidth: true
                                            text: modelData.detail
                                            wrapMode: Text.Wrap
                                        }
                                    }
                                }
                            }
                        }
                        Section {
                            text: "Bluetooth"
                        }
                        PluginCard {
                            Layout.fillWidth: true
                            Layout.preferredHeight: btContent.implicitHeight + plugin.s(22)
                            ColumnLayout {
                                id: btContent
                                anchors.fill: parent
                                anchors.margins: plugin.s(11)
                                spacing: plugin.s(5)
                                RowLayout {
                                    Layout.fillWidth: true
                                    Label {
                                        text: plugin.t("preserveBt", "Keep Bluetooth quality")
                                        Layout.fillWidth: true
                                        wrapMode: Text.Wrap
                                    }
                                    Choice {
                                        selected: mic.bt === true
                                        text: mic.bt ? plugin.t("btLocked", "✓ Locked") : plugin.t("autoHfp", "Auto HFP")
                                        enabled: mic.bt_available !== false && mic.available !== false && !root.busy
                                        onClicked: root.action(["bt", mic.bt ? "off" : "on"])
                                    }
                                }
                                Caption {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    text: plugin.t("btInfo", "Use a separate microphone to avoid switching Bluetooth to headset mode.")
                                }
                            }
                        }
                        Caption {
                            Layout.fillWidth: true
                            visible: mic.available === false
                            text: mic.error || plugin.t("missingMic", "Microphone backend is unavailable") + ((mic.missing || []).length ? "\n" + plugin.t("missingDependencies", "Missing dependencies:") + "\n" + mic.missing.join("\n") : "")
                            wrapMode: Text.Wrap
                        }
                    }
                }
                Flickable {
                    id: mixerScroll
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    contentHeight: mixerContent.implicitHeight
                    ColumnLayout {
                        id: mixerContent
                        width: mixerScroll.width
                        spacing: plugin.s(9)
                        PluginCard {
                            id: sfxCard
                            readonly property var settings: root.plugin?.shellSettings ?? null
                            readonly property bool muted: settings?.get("general.muteSfx", false) ?? false
                            Layout.fillWidth: true
                            Layout.preferredHeight: sfxFields.implicitHeight + plugin.s(22)
                            ColumnLayout {
                                id: sfxFields
                                anchors.fill: parent
                                anchors.margins: plugin.s(11)
                                spacing: plugin.s(7)
                                RowLayout {
                                    Layout.fillWidth: true
                                    PluginIcon {
                                        text: "󰂚"
                                        font.pixelSize: plugin.s(17)
                                        color: plugin.theme.mauve
                                    }
                                    Section {
                                        text: plugin.t("systemSounds", "System sounds")
                                    }
                                    Label {
                                        visible: !!sfxCard.settings
                                        text: Math.round(sfxSlider.value) + "%"
                                        font.bold: true
                                        color: root.accentText
                                    }
                                    Action {
                                        visible: !!sfxCard.settings
                                        icon: sfxCard.muted ? "󰖁" : "󰕾"
                                        Accessible.name: plugin.t("systemSounds", "System sounds") + ": " + (sfxCard.muted ? plugin.t("unmuteApp", "Unmute") : plugin.t("muteApp", "Mute"))
                                        onClicked: sfxCard.settings.set("general.muteSfx", !sfxCard.muted)
                                    }
                                }
                                VolumeControl {
                                    id: sfxSlider
                                    Layout.fillWidth: true
                                    visible: !!sfxCard.settings
                                    to: 100
                                    defaultValue: 100
                                    liveValue: sfxCard.settings?.get("general.sfxVolume", 100) ?? 100
                                    Accessible.name: plugin.t("systemSounds", "System sounds")
                                    onCommitVolume: function (amount) {
                                        if (sfxCard.settings)
                                            sfxCard.settings.set("general.sfxVolume", amount);
                                    }
                                }
                                Caption {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    text: !sfxCard.settings ? plugin.t("sfxPermission", "Allow shell settings access in the plugin settings.") : sfxCard.muted ? plugin.t("sfxMuted", "Serpantinum sounds are muted") : plugin.t("sfxInfo", "Serpantinum interface and notifications")
                                }
                            }
                        }
                        Section {
                            text: plugin.t("mixer", "Applications") + " · " + root.streamGroups.length
                        }
                        Caption {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: plugin.t("mixerHelp", "Adjust each app independently or choose another output.")
                        }
                        PluginCard {
                            Layout.fillWidth: true
                            Layout.preferredHeight: plugin.s(118)
                            visible: streams.length === 0
                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: plugin.s(8)
                                PluginIcon {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: "󰝚"
                                    font.pixelSize: plugin.s(30)
                                    color: plugin.theme.subtext0
                                }
                                Label {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: plugin.t("noStreams", "No playback streams")
                                }
                                Caption {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: plugin.t("startPlayback", "Play audio to adjust an app here.")
                                }
                            }
                        }
                        Repeater {
                            model: root.streamGroups
                            PluginCard {
                                id: appCard
                                required property var modelData
                                readonly property var members: modelData.streams
                                readonly property bool multiple: members.length > 1
                                readonly property bool expanded: !!root.expandedGroups[modelData.key]
                                readonly property bool canChange: members.every(s => !!s.serial) && !root.busy
                                readonly property int lowVolume: Math.min(...members.map(s => s.volume))
                                readonly property int highVolume: Math.max(...members.map(s => s.volume))
                                readonly property bool muted: members.every(s => s.muted)
                                readonly property bool mixedMute: !muted && members.some(s => s.muted)
                                readonly property bool sharedSink: members.every(s => s.sink === members[0].sink)
                                readonly property int sinkIndex: sharedSink ? root.outputs.findIndex(s => s.id === members[0].sink) : -1
                                Layout.fillWidth: true
                                Layout.preferredHeight: appFields.implicitHeight + plugin.s(22)
                                ColumnLayout {
                                    id: appFields
                                    anchors.fill: parent
                                    anchors.margins: plugin.s(11)
                                    spacing: plugin.s(8)
                                    RowLayout {
                                        Layout.fillWidth: true
                                        PluginIcon {
                                            text: appCard.members[0].event ? "󰂚" : appCard.modelData.key === "steam:webhelper" ? "󰓓" : appCard.modelData.app.toLowerCase() === "spotify" ? "󰓇" : String(appCard.members[0].binary || "").startsWith("wine") ? "󰊖" : "󰝚"
                                            font.pixelSize: plugin.s(19)
                                            color: plugin.theme.mauve
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: plugin.s(3)
                                            Label {
                                                Layout.fillWidth: true
                                                text: appCard.modelData.app
                                                font.bold: true
                                                elide: Text.ElideRight
                                            }
                                            Caption {
                                                Layout.fillWidth: true
                                                text: (appCard.members[0].event ? plugin.t("systemEvent", "System event") + " · " : appCard.modelData.key === "steam:webhelper" ? plugin.t("steamInterface", "Steam interface") + " · " : "") + (appCard.multiple ? plugin.t("streamsCount", "Streams: ") + appCard.members.length : root.streamLabel(appCard.members[0])) + (appCard.mixedMute ? " · " + plugin.t("mixedMuted", "Partly muted") : "")
                                                elide: Text.ElideRight
                                            }
                                        }
                                        Label {
                                            text: appCard.lowVolume === appCard.highVolume ? appCard.highVolume + "%" : appCard.lowVolume + "–" + appCard.highVolume + "%"
                                            font.bold: true
                                            color: appCard.highVolume > 100 ? root.warningText : root.accentText
                                        }
                                        Action {
                                            icon: appCard.muted ? "󰖁" : "󰕾"
                                            Accessible.name: appCard.modelData.app + ": " + (appCard.muted ? plugin.t("unmuteApp", "Unmute") : plugin.t("muteApp", "Mute"))
                                            enabled: appCard.canChange
                                            onClicked: root.groupAction("mute", appCard.members, appCard.muted ? "0" : "1")
                                        }
                                        Action {
                                            visible: appCard.multiple
                                            text: appCard.expanded ? plugin.t("hideStreams", "Hide") : plugin.t("showStreams", "Details")
                                            icon: appCard.expanded ? "󰅃" : "󰅀"
                                            onClicked: root.toggleGroup(appCard.modelData.key)
                                        }
                                    }
                                    VolumeControl {
                                        Layout.fillWidth: true
                                        liveValue: appCard.highVolume
                                        enabled: appCard.canChange
                                        Accessible.name: appCard.modelData.app + ": " + plugin.t("allStreamsVolume", "Set all stream volumes")
                                        onCommitVolume: amount => root.groupAction("volume", appCard.members, amount)
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Caption { text: plugin.t("mixerOutput", "Output") }
                                        Picker {
                                            Layout.fillWidth: true
                                            enabled: appCard.canChange
                                            options: root.outputs.map(s => root.outputLabel(s))
                                            currentIndex: appCard.sinkIndex
                                            placeholderText: plugin.t("mixedOutputs", "Different outputs")
                                            onSelected: function(index, v) {
                                                if (index >= 0 && index < root.outputs.length)
                                                    root.groupAction("route", appCard.members, root.outputs[index].name);
                                            }
                                        }
                                    }
                                    Caption {
                                        Layout.fillWidth: true
                                        visible: appCard.multiple && appCard.lowVolume !== appCard.highVolume
                                        text: plugin.t("mixedVolumeHint", "The slider sets one volume for all streams.")
                                        wrapMode: Text.Wrap
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        visible: appCard.expanded && appCard.multiple
                                        spacing: plugin.s(6)
                                        Repeater {
                                            model: appCard.expanded ? appCard.members : []
                                            PluginCard {
                                                id: channel
                                                required property var modelData
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: channelFields.implicitHeight + plugin.s(16)
                                                baseColor: plugin.theme.base
                                                ColumnLayout {
                                                    id: channelFields
                                                    anchors.fill: parent
                                                    anchors.margins: plugin.s(8)
                                                    spacing: plugin.s(5)
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Caption {
                                                            Layout.fillWidth: true
                                                            text: root.streamLabel(channel.modelData)
                                                            elide: Text.ElideRight
                                                        }
                                                        Label { text: channel.modelData.volume + "%" }
                                                        Action {
                                                            icon: channel.modelData.muted ? "󰖁" : "󰕾"
                                                            enabled: !!channel.modelData.serial && !root.busy
                                                            Accessible.name: root.streamLabel(channel.modelData)
                                                            onClicked: root.action(["mute", channel.modelData.id, channel.modelData.serial])
                                                        }
                                                    }
                                                    VolumeControl {
                                                        Layout.fillWidth: true
                                                        liveValue: channel.modelData.volume
                                                        enabled: !!channel.modelData.serial && !root.busy
                                                        onCommitVolume: amount => root.action(["volume", channel.modelData.id, channel.modelData.serial, amount])
                                                    }
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Caption { text: plugin.t("mixerOutput", "Output") }
                                                        Picker {
                                                            Layout.fillWidth: true
                                                            enabled: !!channel.modelData.serial && !root.busy
                                                            options: root.outputs.map(s => root.outputLabel(s))
                                                            currentIndex: root.outputs.findIndex(s => s.id === channel.modelData.sink)
                                                            onSelected: function(index, v) {
                                                                if (index >= 0 && index < root.outputs.length)
                                                                    root.action(["route", channel.modelData.id, channel.modelData.serial, root.outputs[index].name]);
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                Flickable {
                    id: eqScroll
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    contentHeight: eqContent.implicitHeight
                    ColumnLayout {
                        id: eqContent
                        width: eqScroll.width
                        spacing: plugin.s(9)
                        RowLayout {
                            Layout.fillWidth: true
                            Section {
                                text: plugin.t("peqTitle", "Parametric EQ")
                            }
                            Caption {
                                text: peq.enabled ? plugin.t("eqEnabled", "Enabled") : plugin.t("eqDisabled", "Disabled")
                                color: peq.enabled ? root.accentText : root.readable(plugin.theme.subtext0, plugin.theme.base, plugin.theme.text)
                            }
                            Choice {
                                selected: peq.enabled === true
                                text: peq.enabled ? plugin.t("disable", "Disable") : plugin.t("enable", "Enable")
                                enabled: peq.available !== false && !root.busy
                                onClicked: root.action(["peq", peq.enabled ? "off" : "on"])
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: plugin.s(5)
                            Picker {
                                Layout.fillWidth: true
                                options: root.eqStreams.map(item => root.eqLabel(item))
                                currentIndex: root.eqStream ? root.eqStreams.findIndex(item => item.serial === root.eqStream.serial) : -1
                                enabled: root.eqStreams.length > 0 && !root.busy
                                onSelected: function(index, v) {
                                    if (index >= 0 && index < root.eqStreams.length)
                                        root.eqStreamSerial = root.eqStreams[index].serial;
                                }
                            }
                            Action {
                                property bool routed: !!(root.eqStream && root.eqOutput && root.eqStream.sink === root.eqOutput.id)
                                text: routed ? plugin.t("peqDirect", "Direct") : plugin.t("peqConnect", "Connect EQ")
                                enabled: !root.busy && !!root.eqStream && peq.available !== false
                                onClicked: {
                                    const stream = root.eqStream;
                                    if (routed) {
                                        const original = stream.app === "Spotify" ? root.outputs.find(o => o.name === "serpantinum_sink") : null;
                                        root.action(["route", stream.id, stream.serial, original ? original.name : snap.default]);
                                    } else {
                                        root.action(["peq-route", stream.id, stream.serial]);
                                    }
                                }
                            }
                        }
                        Caption {
                            Layout.fillWidth: true
                            text: root.eqRoutedCount > 0 ? plugin.t("peqRouted", "Processed streams: ") + root.eqRoutedCount
                                : plugin.t("peqNoRoute", "No apps connected to EQ")
                            color: root.eqRoutedCount > 0 ? root.accentText : plugin.theme.subtext0
                        }
                        PluginCard {
                            Layout.fillWidth: true
                            Layout.preferredHeight: plugin.s(155)
                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: plugin.s(10)
                                spacing: plugin.s(4)
                                RowLayout {
                                    Layout.fillWidth: true
                                    Caption {
                                        Layout.fillWidth: true
                                        text: plugin.t("designResponse", "Designed response · dB")
                                    }
                                    Caption {
                                        text: plugin.t("headroom", "Headroom: ") + (peq.headroom_db ?? "—") + " dB"
                                    }
                                }
                                Canvas {
                                    id: curve
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    property var bands: root.eqBands
                                    property color lineColor: plugin.theme.mauve
                                    property color gridColor: plugin.theme.surface2
                                    property color labelColor: plugin.theme.subtext0
                                    property int dragIndex: -1
                                    property bool changed: false
                                    property int selectedBand: root.bandIndex
                                    function freqAt(x) {
                                        const t = Math.max(0, Math.min(1, (x - 27) / Math.max(1, width - 39)));
                                        return Math.round(20 * Math.pow(1000, t));
                                    }
                                    function gainAt(y) {
                                        const t = Math.max(0, Math.min(1, (y - 8) / Math.max(1, height - 29)));
                                        return Math.max(-12, Math.min(6, Math.round((upper - t * (upper-lower)) * 2) / 2));
                                    }
                                    function nearestBand(x, y) {
                                        let nearest = -1, distance = plugin.s(22);
                                        for (let i=0; i<bands.length; i++) {
                                            const d = Math.hypot(x-dx(bands[i].freq), y-dy(bands[i].gain));
                                            if (d < distance) { nearest=i; distance=d; }
                                        }
                                        return nearest;
                                    }
                                    onSelectedBandChanged: requestPaint()
                                    onBandsChanged: requestPaint()
                                    onLineColorChanged: requestPaint()
                                    onVisibleChanged: if (visible)
                                        requestPaint()
                                    onWidthChanged: requestPaint()
                                    onHeightChanged: requestPaint()
                                    function dx(f) {
                                        return 27 + (Math.log(f / 20) / Math.log(1000)) * (width - 39);
                                    }
                                    property real upper: 6
                                    property real lower: -18
                                    function dy(db) {
                                        return 8 + ((upper - db) / (upper - lower)) * (height - 29);
                                    }
                                    function response(f) {
                                        let db = 0, w = 2 * Math.PI * f / 48000, c = Math.cos(w), s = Math.sin(w);
                                        for (const b of bands) {
                                            const A = Math.pow(10, b.gain / 40), w0 = 2 * Math.PI * b.freq / 48000, a = Math.sin(w0) / (2 * b.q), b1 = -2 * Math.cos(w0);
                                            const n0 = 1 + a * A, n2 = 1 - a * A, d0 = 1 + a / A, d2 = 1 - a / A;
                                            const nr = n0 + b1 * c + n2 * Math.cos(2 * w), ni = -b1 * s - n2 * Math.sin(2 * w);
                                            const dr = d0 + b1 * c + d2 * Math.cos(2 * w), di = -b1 * s - d2 * Math.sin(2 * w);
                                            db += 10 * Math.log(Math.max(1e-12, (nr * nr + ni * ni) / Math.max(1e-12, dr * dr + di * di))) / Math.LN10;
                                        }
                                        return db;
                                    }
                                    onPaint: {
                                        const ctx = getContext("2d");
                                        ctx.reset();
                                        ctx.clearRect(0, 0, width, height);
                                        const samples = [];
                                        for (let i = 0; i < 241; i++)
                                            samples.push(response(20 * Math.pow(1000, i / 240)));
                                        const high = Math.max(6, Math.ceil(Math.max(...samples) / 6) * 6);
                                        const low = Math.min(-18, Math.floor(Math.min(...samples) / 6) * 6);
                                        if (dragIndex < 0 && upper !== high)
                                            upper = high;
                                        if (dragIndex < 0 && lower !== low)
                                            lower = low;
                                        ctx.font = String(Math.round(plugin.s(10))) + "px sans-serif";
                                        ctx.fillStyle = labelColor;
                                        ctx.strokeStyle = gridColor;
                                        ctx.lineWidth = 1;
                                        for (let v = upper; v >= lower; v -= ((upper - lower) > 48 ? 12 : 6)) {
                                            const y = dy(v);
                                            ctx.fillText(String(v), 0, y + 3);
                                            ctx.beginPath();
                                            ctx.moveTo(27, y);
                                            ctx.lineTo(width - 12, y);
                                            ctx.stroke();
                                        }
                                        for (const f of [20, 100, 1000, 10000, 20000]) {
                                            const x = dx(f);
                                            ctx.beginPath();
                                            ctx.moveTo(x, 8);
                                            ctx.lineTo(x, height - 21);
                                            ctx.stroke();
                                            ctx.fillText(f >= 1000 ? String(f / 1000) + "k" : String(f), Math.min(x - 4, width - 24), height - 4);
                                        }
                                        ctx.strokeStyle = lineColor;
                                        ctx.lineWidth = 2;
                                        ctx.beginPath();
                                        for (let i = 0; i < samples.length; i++) {
                                            const x = dx(20 * Math.pow(1000, i / 240)), y = dy(samples[i]);
                                            if (i === 0)
                                                ctx.moveTo(x, y);
                                            else
                                                ctx.lineTo(x, y);
                                        }
                                        ctx.stroke();
                                        for (let i = 0; i < bands.length; i++) {
                                            const x = dx(bands[i].freq), y = dy(bands[i].gain);
                                            ctx.beginPath();
                                            ctx.arc(x, y, i === selectedBand ? 6 : 4, 0, Math.PI * 2);
                                            ctx.fillStyle = lineColor;
                                            ctx.fill();
                                            ctx.lineWidth = 1;
                                            ctx.strokeStyle = plugin.theme.base;
                                            ctx.stroke();
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        enabled: !root.busy && peq.available !== false
                                        hoverEnabled: true
                                        preventStealing: true
                                        cursorShape: curve.dragIndex >= 0 ? Qt.ClosedHandCursor :
                                            curve.nearestBand(mouseX, mouseY) >= 0 ? Qt.OpenHandCursor : Qt.ArrowCursor
                                        onPressed: mouse => {
                                            curve.dragIndex = curve.nearestBand(mouse.x, mouse.y);
                                            curve.changed = false;
                                            if (curve.dragIndex < 0) { mouse.accepted = false; return; }
                                            root.loadBand(curve.dragIndex);
                                        }
                                        onPositionChanged: mouse => {
                                            if (!pressed || curve.dragIndex < 0) return;
                                            const b = (peq.bands || [])[curve.dragIndex];
                                            if (!b) return;
                                            root.editBand(curve.dragIndex, curve.freqAt(mouse.x), b.q, curve.gainAt(mouse.y));
                                            curve.changed = true;
                                        }
                                        onReleased: {
                                            const index = curve.dragIndex;
                                            curve.dragIndex = -1;
                                            if (curve.changed && index >= 0) root.commitBand(index);
                                            curve.requestPaint();
                                        }
                                        onCanceled: {
                                            root.draftBand = null;
                                            curve.dragIndex = -1;
                                            curve.requestPaint();
                                        }
                                    }
                                }
                            }
                        }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 3
                            columnSpacing: plugin.s(5)
                            rowSpacing: plugin.s(5)
                            Repeater {
                                model: root.peqModes
                                delegate: Choice {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    icon: modelData.icon
                                    text: modelData.name
                                    selected: peq.preset === modelData.key
                                    enabled: peq.available !== false && !root.busy
                                    onClicked: root.action(["peq-preset", modelData.key])
                                }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: plugin.s(6)
                            Section {
                                Layout.fillWidth: true
                                text: plugin.t("peqAdjust", "Fine tuning")
                            }
                            Choice {
                                icon: "󰒓"
                                text: plugin.t("peqCustom", "Custom")
                                selected: peq.preset === "custom"
                                enabled: peq.available !== false && !root.busy
                                onClicked: root.action(["peq-preset", "custom"])
                            }
                        }
                        PluginCard {
                            Layout.fillWidth: true
                            Layout.preferredHeight: plugin.s(126)
                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: plugin.s(8)
                                spacing: plugin.s(5)
                                uniformCellSizes: true
                                Repeater {
                                    model: peq.bands || []
                                    delegate: ColumnLayout {
                                        id: fader
                                        required property var modelData
                                        required property int index
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        spacing: plugin.s(4)
                                        Label {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignHCenter
                                            text: root.gainLabel((root.eqBands[fader.index] || fader.modelData).gain)
                                            font.bold: true
                                            color: root.bandIndex === fader.index ? root.accentText : plugin.theme.text
                                        }
                                        PluginSlider {
                                            id: gainSlider
                                            Layout.alignment: Qt.AlignHCenter
                                            Layout.preferredWidth: plugin.s(18)
                                            Layout.preferredHeight: plugin.s(67)
                                            vertical: true
                                            from: -12
                                            to: 6
                                            stepSize: 0.5
                                            showValueBubble: false
                                            property real liveGain: fader.modelData.gain
                                            value: liveGain
                                            onLiveGainChanged: if (!isDragging) value = liveGain
                                            enabled: peq.available !== false && !root.busy
                                            onMoved: function(v) {
                                                value = v;
                                                root.editBand(fader.index, fader.modelData.freq, fader.modelData.q, v);
                                            }
                                            onDragFinished: root.commitBand(fader.index)
                                            Accessible.name: root.freqLabel(fader.modelData.freq) + " Hz"
                                        }
                                        Caption {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignHCenter
                                            text: root.freqLabel(fader.modelData.freq) + " Hz"
                                        }
                                    }
                                }
                            }
                        }
                        Choice {
                            Layout.fillWidth: true
                            selected: root.advancedEq
                            text: root.advancedEq ? plugin.t("peqHideAdvanced", "Hide precise settings") : plugin.t("peqAdvanced", "Precise settings · Freq / Q / dB")
                            icon: root.advancedEq ? "󰅃" : "󰅀"
                            onClicked: root.advancedEq = !root.advancedEq
                        }
                        PluginCard {
                            Layout.fillWidth: true
                            visible: root.advancedEq
                            Layout.preferredHeight: bandFields.implicitHeight + plugin.s(20)
                            ColumnLayout {
                                id: bandFields
                                anchors.fill: parent
                                anchors.margins: plugin.s(10)
                                spacing: plugin.s(8)
                                Picker {
                                    Layout.fillWidth: true
                                    options: (peq.bands || []).map((b, i) => plugin.t("band", "Band ") + (i + 1) + " · " + b.freq + plugin.t("hzQ", " Hz · Q ") + b.q + " · " + b.gain + plugin.t("db", " dB"))
                                    currentIndex: root.bandIndex
                                    onSelected: function (index, v) {
                                        root.loadBand(index);
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Caption {
                                            text: plugin.t("frequency", "Frequency (Hz)")
                                        }
                                        PluginInput {
                                            id: freqEdit
                                            Layout.fillWidth: true
                                            placeholderText: "1000"
                                        }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Caption {
                                            text: "Q"
                                        }
                                        PluginInput {
                                            id: qEdit
                                            Layout.fillWidth: true
                                            placeholderText: "1.0"
                                        }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Caption {
                                            text: plugin.t("gain", "Gain (dB)")
                                        }
                                        PluginInput {
                                            id: gainEdit
                                            Layout.fillWidth: true
                                            placeholderText: "0"
                                        }
                                    }
                                }
                                Action {
                                    Layout.fillWidth: true
                                    text: plugin.t("peqSaveCustom", "Save custom")
                                    enabled: peq.available !== false && !root.busy && Number(freqEdit.text) >= 20 && Number(freqEdit.text) <= 20000 && Number(qEdit.text) >= 0.2 && Number(qEdit.text) <= 10 && gainEdit.text.trim() !== "" && Number(gainEdit.text) >= -12 && Number(gainEdit.text) <= 6
                                    onClicked: root.action(["peq-band", root.bandIndex + 1, freqEdit.text, qEdit.text, gainEdit.text])
                                }
                            }
                        }
                        Caption {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: plugin.t("peqHelp", "Choose a starter preset. Route an app to the parametric EQ in the mixer.")
                        }
                        Caption {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: plugin.t("peqMeasured", "Response is the designed filter curve, not a measured device response.")
                        }
                        Caption {
                            Layout.fillWidth: true
                            visible: peq.error !== undefined && !!peq.error
                            wrapMode: Text.Wrap
                            text: peq.error || ""
                        }
                    }
                }
            }
            Label {
                Layout.fillWidth: true
                visible: !!(main && main.error)
                color: plugin.theme.red
                wrapMode: Text.Wrap
                text: main ? main.error : ""
                maximumLineCount: 3
                elide: Text.ElideRight
            }
        }
    }
}
