import QtQuick
import qs.theme
import "backdrop.js" as Ink

// What the lock and login screens' picture looks like behind each text, on
// this monitor: the same picture as lock/LockBackground, cropped the same
// way (PreserveAspectCrop), drawn into a small copy (Theme.lockProbeColumns
// wide) and read once. `range(item)`: the darkest and lightest tones behind
// an item, or null while not read. Nothing of what it reads is logged or
// written anywhere. A picture that fails to load or to draw within 2 s:
// `failed`, and the screens use the safe ink (light text, full dark halo).
// Put it under LockBackground (it is drawn, covered by the picture).
Item {
    id: root

    // Absolute path of the PNG, the same as LockBackground's; "" = none
    property string source: ""
    // A veil drawn over the picture on that screen (the login screen's), its
    // alpha in the color: read as the screen shows it
    property color veil: "transparent"
    property bool failed: false
    // The luminances of the small copy, row by row (null: not read)
    property var lums: null
    readonly property bool ready: lums !== null
    readonly property int cols: Theme.lockProbeColumns
    readonly property int rows: Math.max(1, Math.round(cols * height / Math.max(1, width)))

    readonly property string url: source !== "" ? `file://${source}` : ""
    onUrlChanged: {
        lums = null
        failed = false
        if (url !== "")
            canvas.loadImage(url)
    }
    onWidthChanged: canvas.requestPaint()
    onHeightChanged: canvas.requestPaint()
    onVeilChanged: canvas.requestPaint()

    // (only for the picture's size: decoded small)
    Image {
        id: picture
        visible: false
        source: root.url
        asynchronous: true
        cache: false
        sourceSize.width: root.cols * 4
        onStatusChanged: {
            if (status === Image.Ready)
                canvas.requestPaint()
            else if (status === Image.Error)
                root.failed = true
        }
    }

    Canvas {
        id: canvas
        width: root.cols
        height: root.rows
        renderStrategy: Canvas.Immediate
        onImageLoaded: requestPaint()
        Component.onCompleted: {
            if (root.url !== "")
                loadImage(root.url)
        }
        onPaint: {
            if (picture.status !== Image.Ready || !isImageLoaded(root.url) || root.width <= 0 || root.height <= 0)
                return
            const ctx = getContext("2d")
            // (the canvas's own copy of the file: its size, then the part of
            // it this screen shows, cropped to fill)
            const full = ctx.createImageData(root.url)
            const iw = full ? full.width : 0, ih = full ? full.height : 0
            if (iw <= 0 || ih <= 0) {
                root.failed = true
                return
            }
            const scale = Math.max(root.width / iw, root.height / ih)
            const sw = root.width / scale, sh = root.height / scale
            ctx.clearRect(0, 0, width, height)
            ctx.drawImage(root.url, (iw - sw) / 2, (ih - sh) / 2, sw, sh, 0, 0, width, height)
            const data = ctx.getImageData(0, 0, width, height).data
            const out = new Array(width * height)
            const va = root.veil.a, v = [root.veil.r * 255, root.veil.g * 255, root.veil.b * 255]
            for (let i = 0; i < out.length; i++)
                out[i] = Ink.luminanceRgb([0, 1, 2].map(k => data[i * 4 + k] * (1 - va) + v[k] * va))
            root.lums = out
        }
    }

    Timer {
        interval: 2000
        running: root.source !== "" && !root.ready && !root.failed
        onTriggered: root.failed = true
    }

    // A plain color as the screen shows it (under the veil): the range of a
    // screen with no picture
    function rangeOver(color) {
        const va = veil.a
        const l = Ink.luminanceRgb([color.r, color.g, color.b].map((c, k) => (c * (1 - va) + [veil.r, veil.g, veil.b][k] * va) * 255))
        return { lo: l, hi: l }
    }
    // The darkest and lightest tones behind `item` (in this item's
    // coordinates, the screen); null while not read
    function range(item) {
        if (!ready || item === null || item.width <= 0 || item.height <= 0)
            return null
        const p = item.mapToItem(root, 0, 0)
        const fx = cols / width, fy = rows / height
        // (a cell more around it: thin lines of the picture next to small
        // letters count too)
        const x0 = Math.max(0, Math.floor(p.x * fx) - 1), x1 = Math.min(cols - 1, Math.ceil((p.x + item.width) * fx) + 1)
        const y0 = Math.max(0, Math.floor(p.y * fy) - 1), y1 = Math.min(rows - 1, Math.ceil((p.y + item.height) * fy) + 1)
        const values = []
        for (let y = y0; y <= y1; y++)
            for (let x = x0; x <= x1; x++)
                values.push(lums[y * cols + x])
        return Ink.spread(values)
    }
}
