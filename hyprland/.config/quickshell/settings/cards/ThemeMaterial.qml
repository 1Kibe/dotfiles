import QtQuick
import qs.theme
import qs.state
import "../ui"

// Configurações → Temas → Material: Sólido, OLED (the glass one comes later). The change
// goes through the same frozen-frame swap as the flavor; nothing changes with
// the screen locked. A choice of OLED in a light flavor stays stored and says
// it is not in use; a gtk.css of the user's own, which the shell never
// touches, is said once.
Item {
    id: root

    implicitHeight: column.implicitHeight

    Column {
        id: column
        width: parent.width
        spacing: 8

        MaterialPicker {
            width: parent.width
            value: SettingsStore.values.material ?? "solid"
            idle: SettingsApply.oledIdle
            onPicked: v => {
                if (LockState.locked || LockState.wanted || v === SettingsStore.values.material)
                    return
                SwapState.run(() => SettingsStore.set("material", v), { fromCursor: true })
            }
        }
        Text {
            visible: Theme.oled
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            color: Theme.fg4
            font.family: Theme.fontPanels
            font.pointSize: Theme.fontSize - 2
            text: "Apps GTK já abertos só mudam quando reabertos."
        }
        Text {
            visible: SettingsApply.gtkForeign
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            color: Theme.yellow
            font.family: Theme.fontPanels
            font.pointSize: Theme.fontSize - 2
            text: "Há um gtk.css seu em ~/.config: o shell não mexe nele, então os apps GTK não ficam pretos."
        }
    }
}
