import QtQuick
import qs.sdk

PluginMain {
    id: root
    property var snapshotData: ({
            playback: {},
            mic: {},
            streams: [],
            outputs: [],
            sinks: [],
            sources: []
        })
    property bool busy: false
    property bool refreshing: false
    property var pendingAction: null
    property var masterIntent: null
    function requestMaster(target, value, relative) {
        if (!target || target !== snapshotData.default || (busy && !masterIntent)) return
        const base = masterIntent && masterIntent.target === target ? masterIntent.amount : Number(snapshotData.volume || 0)
        masterIntent = {target:target, amount:Math.max(0, Math.min(150, Math.round(relative ? base + value : value)))}
        flushMaster()
    }
    function flushMaster() {
        if (!masterIntent || busy || refreshing) return
        if (!plugin || !plugin.permissions.has("exec") || masterIntent.target !== snapshotData.default) {
            masterIntent = null
            return
        }
        request(["master", masterIntent.target, String(masterIntent.amount)])
    }
    property string error: ""
    property bool popupShown: false
    property string selectedPage: "playback"
    function request(args) {
        if (!plugin || busy)
            return;
        const polling = args[0] === "status";
        if (refreshing) {
            if (!polling) {
                pendingAction = args;
                busy = true;
            }
            return;
        }
        refreshing = polling;
        busy = !polling;
        const ok = plugin.exec(["python3", plugin.path + "/control.py"].concat(args), (code, out, err) => {
            try {
                const state = JSON.parse(out);
                if (code !== 0 || state.error) {
                    error = state.error || plugin.t("failed", "Command failed");
                    return;
                }
                // Keep unchanged list objects; a status refresh must not close an open route menu.
                for (const key of ["streams", "outputs", "sinks", "sources", "playback", "mic", "peq"]) {
                    if (JSON.stringify(state[key]) === JSON.stringify(snapshotData[key]))
                        state[key] = snapshotData[key];
                }
                snapshotData = state;
                error = "";
            } catch (e) {
                error = plugin.t("noResponse", "No response from the audio system");
            } finally {
                if (masterIntent && (error || masterIntent.target !== snapshotData.default ||
                    (args[0] === "master" && masterIntent.target === args[1] && masterIntent.amount === Number(args[2]))))
                    masterIntent = null
                refreshing = false;
                busy = false;
                if (pendingAction) {
                    const next = pendingAction;
                    pendingAction = null;
                    request(next);
                } else flushMaster();
            }
        }, {
            timeout: 22000
        });
        if (!ok) {
            busy = false;
            refreshing = false;
            masterIntent = null;
            error = plugin.t("permission", "Allow command execution in plugin settings");
        }
    }
    Timer {
        interval: 3000
        running: root.popupShown
        repeat: true
        onTriggered: root.request(["status"])
    }
    onPopupShownChanged: if (popupShown)
        request(["status"])
    Ipc {
        function status(): string {
            return JSON.stringify(root.snapshotData);
        }
        function refresh() {
            root.request(["status"]);
        }
        function page(name: string) {
            if (["playback", "microphone", "mixer", "eq"].includes(name)) {
                root.selectedPage = name;
                plugin.popups.open("audio");
            }
        }
        function profile(name: string) {
            root.request(["profile", name]);
        }
        function autoMode(mode: string) {
            root.request(["auto", mode]);
        }
        function micMode(mode: string) {
            root.request(["mic", mode]);
        }
    }
}
