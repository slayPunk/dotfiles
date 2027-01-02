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
                refreshing = false;
                busy = false;
                if (pendingAction) {
                    const next = pendingAction;
                    pendingAction = null;
                    request(next);
                }
            }
        }, {
            timeout: 22000
        });
        if (!ok) {
            busy = false;
            refreshing = false;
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
