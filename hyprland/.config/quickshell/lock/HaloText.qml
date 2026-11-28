import QtQuick
import qs.theme

// A text of the lock and login screens that sits on the picture: in the ink
// lock/backdrop.js picks (the flavor's lighter or darker tone), with a soft
// halo in the other tone glued to the letters when the picture behind is
// too close to it: copies of the text around it, out to Theme.lockHaloRadius
// (the software renderer has no blur). haloAlpha 0: no copies at all.
Item {
    id: root

    property alias text: main.text
    property alias font: main.font
    property alias horizontalAlignment: main.horizontalAlignment
    property alias elide: main.elide
    property alias wrapMode: main.wrapMode
    property color color: Theme.text
    property color haloColor: Theme.bgHard
    property real haloAlpha: 0

    implicitWidth: main.implicitWidth
    implicitHeight: main.implicitHeight

    // Twelve directions on two rings: the halo reaches the outer ring with a
    // single layer and grows denser toward the letters
    readonly property var offsets: {
        const out = []
        const r = Theme.lockHaloRadius
        for (const k of [r / 2, r])
            for (let i = 0; i < 12; i++) {
                const a = i * Math.PI / 6
                out.push([Math.round(Math.cos(a) * k * 10) / 10, Math.round(Math.sin(a) * k * 10) / 10])
            }
        return out
    }

    Repeater {
        model: root.haloAlpha > 0 ? root.offsets : []
        Text {
            required property var modelData
            x: modelData[0]
            y: modelData[1]
            width: main.width
            height: main.height
            text: main.text
            textFormat: Text.PlainText
            font: main.font
            elide: main.elide
            wrapMode: main.wrapMode
            horizontalAlignment: main.horizontalAlignment
            color: Theme.alpha(root.haloColor, root.haloAlpha)
        }
    }

    Text {
        id: main
        width: root.width
        height: root.height
        textFormat: Text.PlainText
        color: root.color
    }
}
