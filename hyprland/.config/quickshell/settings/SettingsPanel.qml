import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.theme
import qs.state
import qs.bar
import "ui"
import "../bar/glassshape.js" as Glass

// The settings (Super+S): drawn in the bar's own window (the frame, Bar.qml),
// on the screen's left edge from x = 0, from the bar down to the bottom. One
// shape with the bar: the bar first stretches its left end over its side gap to
// the screen's edge and squares that corner (edgeStep, read by Bar.qml), then
// the body slides out under it (progress); the only concave corner is where the
// body's right side meets the bar, and the bottom corners touch the screen's
// edge and stay square. One clock drives both (bar/EdgeTimeline); closing runs
// it backwards: the body goes back first, the bar rounds its corner at the end.
// Bar/SettingsZone keeps the windows out of its way.
//
// The frame always has the screen's height (Bar.qml), so opening and closing
// never resize it. Closing: the rows leave, then the panel slides back. Esc, X
// and Super+S close it; a click outside does not, so the windows beside it stay
// usable.
Item {
    id: root

    required property var frame            // the bar's window (Bar.qml)
    required property string monitorName

    readonly property bool open: ShellState.isOpen("settings", monitorName)

    property string page: "tema"
    readonly property bool overCapture: false

    // The timeline's clock (0 = closed, 1 = open); what the frame reads to
    // stretch the bar's left end (Bar.qml) and the body's own part
    // (0 = out of the screen, 1 = open; reduce motion: the fade)
    property alias u: timeline.u
    readonly property string edgeSide: "left"
    readonly property real edgeStep: timeline.barStep
    readonly property real edgeCorner: timeline.barCorner
    readonly property real progress: timeline.panelStep

    // What the frame reads (Bar.qml): its room under the bar and the
    // clickable pieces (body and concave corner; the bar's stretched end is
    // the frame's)
    readonly property real roomHeight: frame && frame.screen ? frame.screen.height - Theme.barHeight : Theme.panelRoom
    // With the bar on the bottom edge the body runs from the screen's top
    // down to the bar, mirrored (its concave corner at the bottom, by the bar)
    readonly property bool mirrored: Theme.barAtBottom
    readonly property real bodyY: mirrored ? 0 : Theme.barHeight
    readonly property Region maskRegion: Region {
        item: bodyArea
        Region { item: cornerArea }
    }

    parent: frame ? frame.panelLayer : null
    visible: false
    // The panel itself stays at the window's corner: only the slider inside
    // moves, so the clickable pieces below can follow the slide with their
    // own geometry (a Region does not see its item's parent moving)
    x: 0
    y: 0
    width: Theme.gap + shape.implicitWidth
    height: Theme.barHeight + root.roomHeight
    // Reduce motion fades instead of sliding
    opacity: Theme.reduceMotion ? progress : 1
    // Where the slider is: -its width (out of the screen) to 0 (open)
    readonly property real slide: Theme.reduceMotion ? 0 : Math.round(-shape.implicitWidth * (1 - progress))
    // How much of the body is on the screen
    readonly property real visibleWidth: Math.max(0, panelWidth + slide)

    // ── The glass (bar/FrameGlass) ──
    // Never seen through: its room is reserved (bar/SettingsZone), so only
    // the desktop is behind it; full of text, it asks for the denser look.
    // Reduce motion: its box comes and goes at once, the content fades
    readonly property bool glassSees: false
    readonly property real glassDense: Theme.reduceMotion ? (progress > 0 ? 1 : 0) : progress
    readonly property var glassBoxes: {
        const g = visible && frame ? frame.glass ?? null : null
        const right = Theme.reduceMotion ? (progress > 0 ? panelWidth : 0) : visibleWidth
        const box = g !== null ? Glass.edgeDrawer(g.measures, right, progress) : null
        return box !== null ? [box] : []
    }
    readonly property var glassRoom: ({ x: 0, y: 0, w: panelWidth, h: height })

    // The panel's width: wider while the theme editor is open (never more
    // than the screen has), animated like the drawers (the frame's shape
    // follows every frame)
    readonly property real screenRoom: frame ? frame.width - 2 * Theme.gap : Theme.settingsWideWidth
    // (the editor shows only on Temas: a flag left over never widens it)
    readonly property bool editing: ShellState.themeEditing && page === "temas"
    readonly property bool editorShown: editorLoader.status === Loader.Ready && editorLoader.active
    readonly property real wantWidth: editing ? Math.max(Theme.settingsWidth, Math.min(Theme.settingsWideWidth, screenRoom))
                                                              : Theme.settingsWidth
    // (the curve and the time picked by the direction when the move starts:
    // opening decelerates, closing accelerates)
    property real panelWidth: Theme.settingsWidth
    onWantWidthChanged: {
        widthMotion.stop()
        if (Theme.reduceMotion) {
            panelWidth = wantWidth
            return
        }
        const opening = wantWidth > panelWidth
        widthMotion.duration = Theme.dur(opening ? Theme.motionEdgeOpen : Theme.motionEdgeClose)
        widthMotion.easing.bezierCurve = opening ? Theme.curveDecel : Theme.curveAccel
        widthMotion.to = wantWidth
        widthMotion.start()
    }
    NumberAnimation {
        id: widthMotion
        target: root
        property: "panelWidth"
        easing.type: Easing.BezierSpline
    }

    // Back to the first page each time, unless a page was asked for (IPC
    // open(page) or a search)
    Connections {
        target: ShellState
        function onSettingsPageChanged() {
            if (ShellState.settingsPage !== "")
                root.page = ShellState.settingsPage
        }
    }

    onOpenChanged: {
        // However it closes (another panel, the IPC), the theme editor goes
        // with it: never open by itself the next time
        if (!open) {
            ShellState.themeEditing = false
            ShellState.themeEditId = ""
        }
        if (open) {
            if (!visible) {
                timeline.reset()
                page = ShellState.settingsPage !== "" ? ShellState.settingsPage : "tema"
                rail.hideAll()
                pageView.hideAll()
            }
            visible = true
            // A font or cursor installed since the last time shows up
            SystemLists.refresh()
            ShellState.settingsOn = monitorName
            frame.showPanel(root)
            timeline.open()
            rail.playIn()
            pageView.playIn(Theme.cascadeStart)
            content.forceActiveFocus()
        } else {
            if (visible) {
                rail.playOut()
                pageView.playOut()
                timeline.close()
            }
        }
    }

    function hidden() {
        // (the timeline is back at 0: this runs at its end)
        visible = false
        if (ShellState.settingsOn === monitorName)
            ShellState.settingsOn = ""
        frame.hidePanel(root)
    }

    // The rows start leaving first; then the timeline runs backwards
    EdgeTimeline {
        id: timeline
        closeDelay: Theme.cascadeOutItem
        onClosed: root.hidden()
    }

    // Mask pieces (see maskRegion): the visible part of the body and of the
    // concave corner, from the slide
    Item {
        id: bodyArea
        y: root.bodyY
        width: Math.max(0, root.panelWidth + root.slide)
        height: root.roomHeight
    }
    Item {
        id: cornerArea
        x: root.panelWidth + root.slide
        y: root.mirrored ? root.roomHeight - height : Theme.barHeight
        width: shape.flareReach
        height: width
    }

    // What slides: the body from the bar down (square at the bottom, the
    // concave corner only on the right, growing with the progress) and the
    // content
    Item {
        id: slider
        x: root.slide
        y: root.bodyY
        width: shape.implicitWidth
        height: root.roomHeight

        AttachedShape {
            id: shape
            edge: root.mirrored ? "bottom" : "top"
            flareLeft: false
            flareRight: true
            roundBottomLeft: false
            roundBottomRight: false
            // (on the screen's left edge, down to its far edge)
            leftOnEdge: true
            bottomOnEdge: true
            bodyWidth: root.panelWidth
            bodyHeight: root.roomHeight
            progress: root.progress
            unroll: false
            fill: Theme.faded(Theme.barFill, root.frame ? root.frame.glassShade ?? 0 : 0)
            width: implicitWidth
            height: implicitHeight
        }

        // The content: the rail on the left; the page's header and the
        // page on the right
        Item {
            id: content
            width: root.panelWidth
            height: root.roomHeight
            focus: true
            Keys.onEscapePressed: {
                // (the editor's color picker first, then the editor, then the panel)
                if (editorLoader.item && editorLoader.item.handleEscape())
                    return
                if (ShellState.themeEditing)
                    ShellState.themeEditing = false
                else
                    ShellState.close()
            }

            function show(p, card) {
                // (another page closes the theme editor: the panel narrows)
                if (p !== "temas")
                    ShellState.themeEditing = false
                if (p === root.page) {
                    if (card)
                        pageView.showCard(card)
                    return
                }
                pageView.leave(() => {
                    root.page = p
                    pageView.playIn(0)
                    if (card)
                        Qt.callLater(() => pageView.showCard(card))
                })
            }

            Rail {
                id: rail
                z: 2
                width: implicitWidth
                height: parent.height
                page: root.page
                onPicked: p => content.show(p, "")
            }
            Rectangle {
                x: rail.width
                y: 12
                width: 1
                height: parent.height - 24
                color: Theme.bg1
            }
            PageHeader {
                id: header
                x: rail.width + 1
                width: parent.width - x
                page: root.page
                visible: !root.editorShown
                onSearched: (p, card) => content.show(p, card)
            }
            SchemaPage {
                id: pageView
                x: rail.width + 1
                y: header.height
                width: parent.width - x
                height: parent.height - y
                page: root.page
                visible: !root.editorShown
            }
            // The theme editor, in place of the page while it is open
            Loader {
                id: editorLoader
                x: rail.width + 1
                width: parent.width - x
                height: parent.height
                active: root.editing
                // Built without holding the frames (the panel widens
                // meanwhile); the page stays until it is ready
                asynchronous: true
                source: active ? Qt.resolvedUrl("ThemeEditor.qml") : ""
            }
            Connections {
                target: editorLoader.item
                function onClosed() { ShellState.themeEditing = false }
            }
        }
    }
}
