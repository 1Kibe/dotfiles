import QtQuick
import QtQuick.Layouts
import qs.theme
import qs.state
import "ui"
import "schema.js" as Schema
import "format.js" as Format

// One row of a settings page (SchemaPage): one key, or a pair of keys (a
// control each, centered under the group's columns). The dot and
// "Alterado · padrão …" show while any of them differs from its default; a
// file name pattern shows the name it gives now. A key the material OLED
// holds (forcedBy) is out of reach while it is on.
OptionRow {
    id: row

    property var keys: []
    readonly property var spec: Schema.KEYS[keys[0]]
    function valueOf(k) {
        return SettingsStore.ready ? SettingsStore.values[k] : Schema.KEYS[k].def
    }
    readonly property var value: valueOf(keys[0])
    readonly property var changedKeys: keys.filter(k => JSON.stringify(valueOf(k)) !== JSON.stringify(Schema.KEYS[k].def))
    // The material OLED holds this key off (barOpacity, blur): the control is out
    // of reach, the row says why, and the value shown is the stored one
    readonly property bool forced: spec.forcedBy === "oled" && Theme.oled

    label: spec.label
    changed: !forced && changedKeys.length > 0
    defaultText: keys.map(k => Format.value(Schema.KEYS[k], Schema.KEYS[k].def)).join(" / ")
    // A file name pattern shows the name it gives now
    desc: forced ? (spec.forcedText || "")
          : spec.preview === "fileName" && typeof value === "string" && value !== ""
            ? `Fica assim: ${Qt.formatDateTime(new Date(), value)}.png` : (spec.desc || "")

    RowLayout {
        spacing: 12
        enabled: !row.forced
        opacity: row.forced ? 0.5 : 1
        Repeater {
            model: row.keys
            // A pair: each control centered in its column's width
            Item {
                required property string modelData
                Layout.preferredWidth: row.keys.length > 1 ? Theme.dropdownPairWidth : control.implicitWidth
                implicitHeight: control.implicitHeight
                KeyControl {
                    id: control
                    key: parent.modelData
                    narrow: row.keys.length > 1
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.horizontalCenter: row.keys.length > 1 ? parent.horizontalCenter : undefined
                    width: Math.min(implicitWidth, parent.width)
                }
            }
        }
    }
}
