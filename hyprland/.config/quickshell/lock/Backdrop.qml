import QtQuick
import qs.theme
import "backdrop.js" as Ink

// What the lock and login screens' picture looks like behind each text, on
// this monitor: lock/LockBackground (`target`) as it is on the screen,
// grabbed small (Theme.lockProbeColumns wide: the file is never opened or
// decoded again here) and read once it shows. `range(item)`: the darkest
// and lightest tones behind an item, or null while not read. Nothing of
// what it reads is logged or written anywhere. A grab that does not come
// within 2 s: `failed`, and the screens use the safe ink (light text, full
// dark halo); a later grab clears it.
Item {
    id: root

    // The LockBackground to read (its picture shown: `target.shown`)
    property Item target: null
    readonly property bool shown: target !== null && target.shown === true
    // A veil drawn over the picture on that screen (the login screen's), its
    // alpha in the color: read as the screen shows it
    property color veil: "transparent"
    property bool failed: false
    // The luminances of the small copy, row by row (null: not read)
    property var lums: null
    readonly property bool ready: lums !== null
    readonly property int cols: Theme.lockProbeColumns
    // (no size yet: nothing to read)
    readonly property int rows: width > 0 && height > 0 ? Math.max(1, Math.round(cols * height / width)) : 0
    // The grab being read (its url, only in memory)
    property string grabbed: ""

    onShownChanged: read()
    onRowsChanged: read()
    onVeilChanged: canvas.requestPaint()

    // A fresh grab of what the target shows, small
    function read() {
        lums = null
        if (!shown || rows <= 0)
            return
        failed = false
        limit.restart()
        const size = Qt.size(cols, rows)
        // (after the picture's first frame: its pixels are on the screen)
        Qt.callLater(() => {
            if (!root.shown || root.target === null)
                return
            root.target.grabToImage(result => {
                if (root.grabbed !== "")
                    canvas.unloadImage(root.grabbed)
                root.grabbed = result.url
                canvas.loadImage(result.url)
                // (a grab is in memory: loaded at once, no imageLoaded signal)
                if (canvas.isImageLoaded(result.url))
                    canvas.requestPaint()
            }, size)
        })
    }

    Canvas {
        id: canvas
        width: root.rows > 0 ? root.cols : 0
        height: root.rows
        renderStrategy: Canvas.Immediate
        onImageLoaded: requestPaint()
        onPaint: {
            if (root.grabbed === "" || !isImageLoaded(root.grabbed) || width <= 0 || height <= 0)
                return
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.drawImage(root.grabbed, 0, 0, width, height)
            const data = ctx.getImageData(0, 0, width, height).data
            const out = new Array(width * height)
            const va = root.veil.a, v = [root.veil.r * 255, root.veil.g * 255, root.veil.b * 255]
            for (let i = 0; i < out.length; i++)
                out[i] = Ink.luminanceRgb([0, 1, 2].map(k => data[i * 4 + k] * (1 - va) + v[k] * va))
            limit.stop()
            root.failed = false
            root.lums = out
        }
    }

    Timer {
        id: limit
        interval: 2000
        onTriggered: {
            if (!root.ready)
                root.failed = true
        }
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
        if (!ready || rows <= 0 || item === null || item.width <= 0 || item.height <= 0)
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
