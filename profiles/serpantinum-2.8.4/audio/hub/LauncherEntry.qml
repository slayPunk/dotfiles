import QtQuick
import qs.sdk
LauncherProvider {
    function query(text) { return /audio|звук|микрофон|^$/i.test(text) ? [{id:"open",title:"Audio Hub",subtitle:"Профили звука и микрофона"}] : [] }
    function activate(item) { plugin.popups.open("audio"); return true }
}
