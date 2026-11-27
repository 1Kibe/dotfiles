import QtQuick
import Quickshell
import qs.theme

// Big clock and the long date in pt-BR ("domingo, 9 de novembro"). Shared
// with the login screen: no session state. `ink`: over a picture, the
// color and halo lock/backdrop.js picks ({ text, halo, alpha }); null: the
// theme's text.
Column {
    id: root
    spacing: 4
    property var ink: null

    // Ticks on the minute: no seconds are shown
    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    HaloText {
        anchors.horizontalCenter: parent.horizontalCenter
        text: clock.date.toLocaleString(Theme.locale, "HH:mm")
        color: root.ink ? root.ink.text : Theme.text
        haloColor: root.ink ? root.ink.halo : Theme.bgHard
        haloAlpha: root.ink ? root.ink.alpha : 0
        font.family: Theme.font
        font.pixelSize: Theme.lockClockSize
        font.weight: Font.Light
    }

    HaloText {
        anchors.horizontalCenter: parent.horizontalCenter
        text: clock.date.toLocaleString(Theme.locale, "dddd, d 'de' MMMM")
        color: root.ink ? root.ink.text : Theme.text
        haloColor: root.ink ? root.ink.halo : Theme.bgHard
        haloAlpha: root.ink ? root.ink.alpha : 0
        // (over a picture, at full strength: it has to read)
        opacity: root.ink ? 1 : 0.85
        font.family: Theme.font
        font.pixelSize: Theme.lockDateSize
    }
}
