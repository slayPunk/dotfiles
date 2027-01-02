import QtQuick
import qs.sdk
BarFace {
    id: root
    tooltip: "Audio Hub · профили звука"
    onClicked: root.togglePopup("audio")
    PluginIcon { text: "󰋋"; font.pixelSize: root.s(15) }
}
