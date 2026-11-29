import QtQuick
import QtQuick.Shapes
import qs.theme
import "../theme/corners.js" as Corners

// The shape of a panel that hangs from the bar: the body, the concave corners
// where its sides meet the bar's edge and, optionally, a strip beside the bar
// up to the screen's top edge (the settings panel, which starts at x = 0
// while the bar keeps its side gap). One single path, so nothing inside it
// can show a seam; the only seam is the bar's edge, on a whole pixel.
//
// Corners: concave where a side meets the bar (flareLeft/flareRight), none on
// a side that continues the bar's end or touches the screen edge; the loose
// bottom corners rounded, or square on the screen's bottom edge. Every
// rounded corner is a continuous one (theme/corners.js): it reaches
// (1 + Theme.cornerSmoothing) × the radius along each side.
//
// The body unrolls from the bar as `progress` goes from 0 to 1: the visible
// height follows the progress and the concave corners grow during its first
// 30%, so a corner never shows without the panel under it.
//
// Island (islandWidth > 0, the music panel): the shape also takes the
// center island's box, from the screen's top edge down to the bar's edge,
// so island and panel are one piece. The island's own rounded bottom corners
// straighten during the first 15% of the progress, then inner corners grow
// where its sides meet the panel's top (15% to 30%): the panel's color runs
// into the bar there, like the concave corners.
//
// Coordinates are the bar-on-top ones; edge "bottom" mirrors the drawing
// (the panel opens upwards from the bar's top edge). bodyX, junctionY,
// visibleHeight, flareReach and bottomReach tell the window where the body
// and the corners are, for its content and mask.
Item {
    id: root

    property string edge: "top"           // the side of the screen the bar is on
    property bool flareLeft: true
    property bool flareRight: true
    property bool roundBottomLeft: true
    property bool roundBottomRight: true
    property real stripWidth: 0           // > 0: strip up to the screen's top on the left (no left flare then)
    property real stripHeight: 0          // its height: the bar's height
    property real islandX: 0              // the island's left edge, in this shape's coordinates
    property real islandWidth: 0          // > 0: island mode (the music panel)
    property real islandHeight: 0         // the bar's height: the island's box above the bar's edge
    property real islandRadius: 0         // the island's own bottom corners while closed
    // The body's sides that lie on the screen's own edge (a drawer of the right
    // edge, the settings on the left, a body down to the far edge): the thin
    // border of the OLED material leaves them out
    property bool leftOnEdge: false
    property bool rightOnEdge: false
    property bool bottomOnEdge: false
    // The seam itself on the screen's edge (a panel that grows from it, the
    // capture's annotation bar): the concave corners' curves, which end along
    // the seam, are left out of the thin border too
    property bool junctionOnEdge: false
    property real bodyWidth: 0
    property real bodyHeight: 0
    property real progress: 0             // 0 = closed, 1 = open
    // false: the body is always whole (the settings panel slides in from the
    // side instead of unrolling); only the concave corners follow progress
    property bool unroll: true
    property real radius: Theme.radius
    property real smoothing: Theme.cornerSmoothing
    property color fill: Theme.barFill

    readonly property bool hasStrip: stripWidth > 0
    readonly property bool hasIsland: islandWidth > 0 && !hasStrip
    // Room for a concave corner at its full size, on each side that has one,
    // in whole pixels so the window's edges stay on the pixel grid
    readonly property real fullReach: Math.ceil(Corners.reach(radius, smoothing))
    readonly property real bodyX: (flareLeft && !hasStrip) ? fullReach : 0
    readonly property real junctionY: hasStrip ? stripHeight : hasIsland ? islandHeight : 0
    readonly property real visibleHeight: unroll ? bodyHeight * Math.max(0, Math.min(1, progress)) : bodyHeight
    // The concave corners' radius now, and how far they reach
    // The concave corners grow over the first 30% of this (the progress, or
    // the edge timeline's even time for a drawer of a screen edge)
    property real cornerProgress: progress
    readonly property real flare: radius * Math.max(0, Math.min(1, cornerProgress / 0.3))
    readonly property real flareReach: Corners.reach(flare, smoothing)
    // Bottom corners: never more than half the visible height
    readonly property real bottomRadius: Math.min(radius, visibleHeight / 2 / (1 + smoothing))
    readonly property real bottomReach: Corners.reach(bottomRadius, smoothing)
    // Island mode: its rounded bottom corners straighten (0–15%), then the
    // inner corners grow (15–30%)
    readonly property real islandCorner: islandRadius * Math.max(0, 1 - progress / 0.15)
    readonly property real innerRadius: radius * Math.max(0, Math.min(1, (progress - 0.15) / 0.15))

    implicitWidth: bodyX + bodyWidth + (flareRight ? fullReach : 0)
    implicitHeight: junctionY + bodyHeight

    // The outline as an SVG path, rebuilt when a size changes
    readonly property string outline: {
        const s = smoothing
        const j = junctionY
        const h = visibleHeight
        const xl = bodyX
        const xr = bodyX + bodyWidth
        const fl = (flareLeft && !hasStrip) ? flare : 0
        const fr = flareRight ? flare : 0
        const bl = roundBottomLeft ? bottomRadius : 0
        const br = roundBottomRight ? bottomRadius : 0
        const il = islandX
        const ir = islandX + islandWidth
        const ic = islandCorner
        const ii = innerRadius
        let d = hasStrip
            // along the screen's top, then down beside the bar's end
            ? `M 0 0 L ${stripWidth} 0 L ${stripWidth} ${j} `
            : hasIsland
            // along the screen's top over the island, down its right side to
            // the bar's edge: its own rounded corner, or an inner corner
            // running into the panel's top
            ? `M ${il} 0 L ${ir} 0 `
              + (ic > 0 ? Corners.corner(ir, j, 0, 1, -1, 0, ic, s)
                 : ii > 0 ? Corners.corner(ir, j, 0, 1, 1, 0, ii, s)
                 : `L ${ir} ${j} `)
            : `M ${xl - Corners.reach(fl, s)} ${j} `
        // along the bar's edge into the right side (concave), down, the
        // bottom-right corner, along the bottom, the bottom-left corner
        d += Corners.corner(xr, j, -1, 0, 0, 1, fr, s)
        d += Corners.corner(xr, j + h, 0, 1, -1, 0, br, s)
        d += Corners.corner(xl, j + h, -1, 0, 0, -1, bl, s)
        // up the left side: to the top (strip) or the left concave corner
        d += hasStrip ? "L 0 0 " : Corners.corner(xl, j, 0, -1, -1, 0, fl, s)
        // island: along the bar's edge to the island, then up its left side
        // (the mirror of the right one) back to the start
        if (hasIsland)
            d += ic > 0 ? Corners.corner(il, j, -1, 0, 0, -1, ic, s)
                 : ii > 0 ? Corners.corner(il, j, 1, 0, 0, -1, ii, s)
                 : `L ${il} ${j} `
        return d + "Z"
    }
    // The exposed edge of the shape as an open path, for the thin border of the
    // OLED material: the body without the seam where it meets the bar (the first
    // side of the closed outline), so no line crosses the junction. Nothing while
    // the body is not visible. A side on the screen's own edge is left out too
    // (leftOnEdge, rightOnEdge, bottomOnEdge; a strip's left side), the line
    // starting again past it. Half a pixel inside the body: a 1 px line centered
    // on the fill's edge would spread over two pixels at half its color
    readonly property string line: {
        if (visibleHeight < 1)
            return ""
        const s = smoothing
        const j = junctionY
        const h = visibleHeight - 0.5
        const xl = bodyX + 0.5
        const xr = bodyX + bodyWidth - 0.5
        const fl = (flareLeft && !hasStrip) ? flare : 0
        const fr = flareRight ? flare : 0
        const bl = roundBottomLeft ? bottomRadius : 0
        const br = roundBottomRight ? bottomRadius : 0
        const skipLeft = leftOnEdge || hasStrip
        // Each piece begins with the side that leads into its corner ("L …"):
        // a side left out starts the next piece where it ends instead ("M …").
        // With the bottom on the screen's edge the sides run straight to it,
        // without the bottom corners (their curves would run along the edge)
        const from = piece => piece.replace(/^L /, "M ")
        const n = v => String(Math.round(v * 1000) / 1000)
        const edgeY = j + visibleHeight
        // up the left side into the left concave corner (or to where it begins)
        const up = junctionOnEdge ? `L ${n(xl)} ${n(j + Corners.reach(fl, s))} ` : Corners.corner(xl, j, 0, -1, -1, 0, fl, s)
        let d = ""
        if (!rightOnEdge) {
            // the right concave corner, from its far end on the bar's edge (or,
            // with the seam on the screen's edge, the side from where it ends)
            d += junctionOnEdge ? `M ${n(xr)} ${n(j + Corners.reach(fr, s))} ` : from(Corners.corner(xr, j, -1, 0, 0, 1, fr, s))
            // down the right side: into the bottom-right corner, or to the edge
            d += bottomOnEdge ? `L ${n(xr)} ${n(edgeY)} ` : Corners.corner(xr, j + h, 0, 1, -1, 0, br, s)
        } else if (!bottomOnEdge) {
            // the bottom starts on the screen's edge
            d += from(Corners.corner(xr, j + h, 0, 1, -1, 0, br, s))
        }
        if (!bottomOnEdge) {
            // along the bottom into the bottom-left corner, then up the left side
            d += Corners.corner(xl, j + h, -1, 0, 0, -1, bl, s)
            if (!skipLeft)
                d += up
        } else if (!skipLeft) {
            // up the left side from the screen's edge
            d += `M ${n(xl)} ${n(edgeY)} ` + up
        }
        return d
    }

    Shape {
        id: shape
        anchors.fill: parent
        visible: root.visibleHeight > 0
        // Smooth curves on the GPU; the software renderer (offscreen tests)
        // takes its own path
        preferredRendererType: Shape.CurveRenderer
        transform: Scale {
            origin.y: root.height / 2
            yScale: root.edge === "bottom" ? -1 : 1
        }

        ShapePath {
            fillColor: root.fill
            strokeWidth: -1
            PathSvg { path: root.outline }
        }
        ShapePath {
            fillColor: "transparent"
            strokeColor: Theme.line
            strokeWidth: Theme.panelLineWidth > 0 ? Theme.panelLineWidth : -1
            capStyle: ShapePath.FlatCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: root.line }
        }
    }
}
