import QtQuick
import Quickshell
import qs.theme
import qs.state
import qs.wallpaper
import "glassshape.js" as Glass

// The glass material of one frame (bar/Bar.qml): the bar and everything that
// hangs from it, as one piece (shaders/liquid.frag), over the frosted fills
// of the same shapes. Only made while that material is chosen. What is
// behind it is made again here, in the window's coordinates, into a texture:
// the desktop's picture. The boxes come from the frame and from each panel
// (glassBoxes, bar/glassshape.js).
//
// shade: 0 = the frosted fills alone, 1 = the glass alone; every fill of
// those shapes follows it (Theme.faded). Frosted while it cannot be drawn:
// no GPU, no compiled shader, no picture, more boxes than the shader takes,
// or a panel that needs to see what is behind it (glassSees: until the
// captures exist, none can), and at once while the screen is locked: the lock
// covers it, so nothing of it is drawn nor read there. Nothing moves by
// itself: the texture is read again only when something in it changes.
Item {
    id: root

    required property var frame
    readonly property string monitor: frame.monitorName

    // ── Whether it can be drawn ──
    // (the tests set gpu and shaderFailed: there is no GPU offscreen)
    property bool gpu: !GlassState.softwareGl
                       && (GraphicsInfo.api === GraphicsInfo.OpenGL || GraphicsInfo.api === GraphicsInfo.Vulkan)
    property bool shaderFailed: effect.status === ShaderEffect.Error
    // (GlassState.shader is only set after the compiled file passed its check)
    readonly property bool able: gpu && GlassState.shader !== "" && !shaderFailed
    // The desktop's picture on this screen, as it shows it
    readonly property var desktop: SwapState.wallpaperOn(frame.screen ? frame.screen.name : "")
    // The panels hanging now that need to see what is behind them: until the
    // captures exist none can, so the frame is frosted (the tests set it)
    property var needing: frame.shown.filter(p => p.glassSees === true)
    // (until the password is accepted: the bar is whole when the lock leaves)
    readonly property bool locked: LockState.locked && !LockState.unlocking
    readonly property string reason: !gpu ? "gpu" : !able ? "shader" : !picture.hasPicture ? "picture"
                                     : locked ? "locked" : boxes.length > Glass.MAX ? "boxes" : needing.length > 0 ? "windows" : ""
    property string lastReason: ""
    property real shade: 0
    onReasonChanged: follow()
    // At once under the frozen frame, under the lock and out of it, and when a
    // panel cannot be seen through: the picture never stands in for what is
    // behind it
    function follow() {
        const to = reason === "" ? 1 : 0
        const lock = reason === "locked" || lastReason === "locked"
        lastReason = reason
        fade.stop()
        if (SwapState.covering || lock || reason === "windows" || Theme.dur(Theme.animNormal) === 0) {
            shade = to
        } else {
            fade.to = to
            fade.restart()
        }
    }
    NumberAnimation {
        id: fade
        target: root
        property: "shade"
        duration: Theme.dur(Theme.animNormal)
        easing.type: Easing.OutCubic
    }
    // What the page says: only what does not pass by itself. The key used is
    // kept, so a screen whose name arrives late (or changes) is not left
    // registered under the old one
    readonly property string lasting: reason === "gpu" || reason === "shader" || reason === "picture" ? reason : ""
    property string reported: ""
    function say(reason) {
        if (reported !== "" && reported !== monitor)
            GlassState.report(reported, "")
        reported = monitor
        GlassState.report(monitor, reason)
    }
    onMonitorChanged: say(lasting)
    onLastingChanged: say(lasting)
    property bool warned: false
    onShaderFailedChanged: {
        if (shaderFailed && !warned) {
            warned = true
            console.warn("FrameGlass: o shader do vidro não carregou, fica o vidro fosco")
        }
    }
    // A change of profile waits for this picture too (state/SwapState), and
    // for GlassState to have read the shader's files
    readonly property bool settled: !gpu || (!GlassState.pending && (!able || picture.settled))
    // (the tests read these)
    readonly property alias textureItem: texture
    readonly property alias pictureItem: picture
    readonly property alias effectItem: effect
    property int refreshes: 0
    function refresh() {
        refreshes++
        texture.scheduleUpdate()
    }
    Component.onCompleted: {
        say(lasting)
        follow()
        SwapState.addWallpaper(root)
    }
    Component.onDestruction: {
        SwapState.removeWallpaper(root)
        GlassState.report(reported, "")
    }

    // ── Its outline ──
    readonly property real ratio: frame.devicePixelRatio > 0 ? frame.devicePixelRatio : 1
    // The bar's edge, measured from its own side of the screen (it slides out)
    readonly property real barEdge: frame.atBottom ? height - frame.barY : frame.barY + Theme.barHeight
    // What the panels' boxes are made with (glassshape.js m)
    readonly property var measures: ({
        width: width, height: height, barEdge: barEdge, gap: Theme.gap,
        barLeft: Glass.inset(Theme.gap, frame.edgeLeft), barRight: width - Glass.inset(Theme.gap, frame.edgeRight),
        radius: Theme.glassRadius, neck: Theme.glassNeck
    })
    readonly property var boxes: {
        let list = [Glass.bar(measures, frame.cornerLeft, frame.cornerRight)]
        for (const p of frame.shown)
            list = list.concat(p.glassBoxes ?? [])
        return frame.atBottom ? list.map(b => Glass.flip(b, height)) : list
    }
    readonly property var packed: Glass.pack(boxes)
    readonly property var view: Glass.bounds(boxes, 1, width, height, ratio)

    // ── Its look ──
    // How much of the panels' part is a panel full of text (the settings)
    readonly property real dense: Math.max(0, ...frame.shown.map(p => p.glassDense ?? 0))
    readonly property real blurBar: Theme.glassFrost * Theme.glassFrostRadius
    // The settings are blurred as the drawers are; what is stronger there is
    // the limit, and it is already the final one as soon as they open
    readonly property real blurPanel: blurBar
    readonly property real limitPanel: dense > 0 ? Theme.glassDenseLimit : Theme.glassLimit

    // ── What is behind it ──
    // The part of the window the glass reads: the bar's band and the whole
    // place of every panel showing (so it does not change while one opens; its
    // height rounded up to 128, because a panel's place follows its content as
    // it grows), with room around for the rim and the blur
    readonly property real reach: Glass.margin(Theme.glassIntensity, Math.max(Theme.glassRefractionBar, Theme.glassRefraction),
                                               Math.max(Theme.glassLipBar, Theme.glassLip), Theme.glassAberration, blurBar)
    readonly property rect region: {
        const list = [{ x: 0, y: 0, w: width, h: Theme.barHeight }]
        for (const p of frame.shown) {
            if (p.glassRoom)
                list.push(Object.assign({}, p.glassRoom, { h: Math.ceil(p.glassRoom.h / 128) * 128 }))
        }
        const r = Glass.bounds(frame.atBottom ? list.map(b => Glass.flip(b, height)) : list, reach, width, height, ratio)
        return Qt.rect(r.x, r.y, r.width, r.height)
    }
    onRegionChanged: refresh()
    // Where a window counts as behind a panel (the rules of the captures use
    // it): the places of the panels to see through, with what the rim and the
    // blur read round them, without the bar and without the rounding above
    readonly property var seen: needing.filter(p => p.glassRoom).map(p => {
        const r = frame.atBottom ? Glass.flip(p.glassRoom, height) : p.glassRoom
        return Glass.bounds([r], reach, width, height, ratio)
    })
    // The texture the glass reads: the captures' rewrite swaps only this one
    // (both textures use the same region)
    property var backdropTexture: texture

    // Inside a clip of no size, so nothing of it ever shows on the screen:
    // the clip hides it, not the texture (hideSource stays off, so a second
    // texture over this item can show it too)
    Item {
        width: 0
        height: 0
        clip: true

        Item {
            id: backdrop
            width: root.width
            height: root.height

            // The plain color the desktop has under its picture
            Rectangle {
                anchors.fill: parent
                color: Theme.bgDeep
                onColorChanged: root.refresh()
            }

            WallpaperSwap {
                id: picture
                anchors.fill: parent
                source: root.desktop ? root.desktop.picture : ""
                fill: root.desktop ? root.desktop.fill : "fill"
                instant: SwapState.covering || !hasPicture
                onSettledChanged: root.refresh()
            }
        }
    }

    ShaderEffectSource {
        id: texture
        visible: false
        sourceItem: root.able && !root.locked ? backdrop : null
        onSourceItemChanged: root.refresh()
        sourceRect: root.region
        hideSource: false
        // Live only while the desktop's picture changes
        live: !picture.settled
        mipmap: true
        smooth: true
        wrapMode: ShaderEffectSource.ClampToEdge
    }

    function quad(a) {
        return Qt.vector4d(a[0], a[1], a[2], a[3])
    }
    ShaderEffect {
        id: effect
        x: root.view.x
        y: root.view.y
        width: root.view.width
        height: root.view.height
        // (locked: not even the end of a fade that began for another reason)
        visible: root.able && !root.locked && root.shade > 0
        // Over the frosted fill, whole in the first half of shade
        opacity: Math.min(1, 2 * root.shade)
        fragmentShader: GlassState.shader

        property var source: root.backdropTexture
        property real pixelRatio: root.ratio
        property vector2d itemPos: Qt.vector2d(x, y)
        property vector2d itemSize: Qt.vector2d(width, height)
        property vector2d clipX: Qt.vector2d(root.measures.barLeft, root.measures.barRight)
        property vector4d srcRect: Qt.vector4d(root.region.x, root.region.y, Math.max(1, root.region.width),
                                               Math.max(1, root.region.height))
        property vector4d box0: root.quad(root.packed.boxes[0])
        property vector4d box1: root.quad(root.packed.boxes[1])
        property vector4d box2: root.quad(root.packed.boxes[2])
        property vector4d box3: root.quad(root.packed.boxes[3])
        property vector4d box4: root.quad(root.packed.boxes[4])
        property vector4d box5: root.quad(root.packed.boxes[5])
        property vector4d box6: root.quad(root.packed.boxes[6])
        property vector4d box7: root.quad(root.packed.boxes[7])
        property vector4d corner0: root.quad(root.packed.corners[0])
        property vector4d corner1: root.quad(root.packed.corners[1])
        property vector4d corner2: root.quad(root.packed.corners[2])
        property vector4d corner3: root.quad(root.packed.corners[3])
        property vector4d corner4: root.quad(root.packed.corners[4])
        property vector4d corner5: root.quad(root.packed.corners[5])
        property vector4d corner6: root.quad(root.packed.corners[6])
        property vector4d corner7: root.quad(root.packed.corners[7])
        property vector4d neckA: root.quad(root.packed.necks.slice(0, 4))
        property vector4d neckB: root.quad(root.packed.necks.slice(4, 8))
        property vector4d rimBar: Qt.vector4d(Theme.glassBezelBar, Theme.glassRefractionBar, Theme.glassLipBar,
                                              root.frame.atBottom ? root.height - root.barEdge : root.barEdge)
        property vector4d rimPanel: Qt.vector4d(Theme.glassBezel, Theme.glassRefraction, Theme.glassLip, Theme.glassBlend)
        property vector4d look: Qt.vector4d(Theme.glassIntensity, Theme.glassShine, Theme.glassAberration,
                                            root.frame.atBottom ? -1 : 1)
        property vector4d blurLimit: Qt.vector4d(root.blurBar, root.blurPanel, Theme.glassLimit, root.limitPanel)
        property color tint: Theme.glassTint
        property color ground: Theme.glassGround
        property color light: Theme.glassLight
        property real boxCount: root.packed.count
        property real side: Theme.dark ? 1 : -1
    }
}
