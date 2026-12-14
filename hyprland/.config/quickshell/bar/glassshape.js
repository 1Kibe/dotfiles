.pragma library
.import "pileshape.js" as Pile

// The glass's outline as boxes (shaders/liquid.frag joins them): the bar, the
// panels that hang from it and the notifications' pile. Plain JS: read by
// bar/FrameGlass, by each panel (its glassBoxes) and by the tests. A box is
// { x, y, w, h, tl, tr, br, bl, neck }: its place, its corners' radii and how
// widely it joins the ones before it. Coordinates are the frame's with the
// bar on top; flip() mirrors them for the bar on the bottom edge.
//
// m, the measures: { width, height (the window's), barEdge (the bar's edge),
// barLeft, barRight (its ends), gap, radius, neck }.

// The boxes the shader takes; with more than these the frame shows the
// frosted fill
var MAX = 8
// How far a side on the screen's edge goes past it, so no rim runs along it:
// more than the widest rim (Theme.glassBezel)
var OUT = 64

function clamp01(v) {
    return Math.max(0, Math.min(1, v))
}

// An end of the bar as far as it is from its own side of the screen: the
// side gap, closing as a drawer of that edge opens (`step`, Bar.edgeLeft),
// then past the edge
function inset(gap, step) {
    return gap * (1 - step) - OUT * clamp01(step * 5 - 4)
}

// The bar: no side on the screen's edge it sits on, its own corners away
// from it; `slide`: how far out of the screen it is (m.barEdge follows it)
function bar(m, cornerLeft, cornerRight) {
    return { x: m.barLeft, y: -OUT, w: m.barRight - m.barLeft, h: OUT + m.barEdge,
             tl: 0, tr: 0, br: cornerRight, bl: cornerLeft, neck: 0 }
}

// A panel that unrolls from the bar. p: { left, right (its sides), reach (how
// far past the bar's edge it is now), grow (0-1: what its neck follows, full
// at 0.3), edgeLeft, edgeRight, edgeFar (that side on the screen's own edge) }.
// It starts where the bar does, so the bar's edge is not an edge inside it;
// the neck never goes past the bar's end
function drawer(m, p) {
    if (!(p.reach >= 0.5))
        return null
    const r = Math.min(m.radius, p.reach / 2)
    const roomLeft = p.edgeLeft || p.left - m.barLeft < 0.5 ? m.neck : p.left - m.barLeft
    const roomRight = p.edgeRight || m.barRight - p.right < 0.5 ? m.neck : m.barRight - p.right
    const x0 = p.edgeLeft ? -OUT : p.left
    const x1 = p.edgeRight ? m.width + OUT : p.right
    return { x: x0, y: -OUT, w: x1 - x0, h: OUT + m.barEdge + p.reach + (p.edgeFar ? OUT : 0), tl: 0, tr: 0,
             br: p.edgeRight || p.edgeFar ? 0 : r, bl: p.edgeLeft || p.edgeFar ? 0 : r,
             neck: Math.max(0, Math.min(m.neck, roomLeft, roomRight)) * clamp01(p.grow / 0.3) }
}

// The settings: a panel of the screen's left edge, as tall as the screen,
// whose right side is at `right` now
function edgeDrawer(m, right, grow) {
    if (!(right >= 0.5))
        return null
    return { x: -OUT, y: -OUT, w: OUT + right, h: m.height + 2 * OUT, tl: 0, tr: 0, br: 0, bl: 0,
             neck: Math.max(0, Math.min(m.neck, m.barRight - right)) * clamp01(grow / 0.3) }
}

// The notifications' pile on the screen's right edge, from its rows as they
// are now ({ x, y, h }, bar/pileshape.js): neighbours with the same side are
// one box; of two that differ, the narrower goes half into the wider, so
// what they share is not an edge, and they join over the step between them.
// The first one, when it starts on the bar, starts where the bar does; grow
// (0-1): its neck with the bar
function pile(m, rows, grow) {
    const out = []
    Pile.columns(rows, m.width).forEach((col, c) => {
        const list = []
        for (const r of col) {
            const last = list[list.length - 1]
            if (last && Math.abs(last.x - r.x) < 0.5)
                last.h = r.y + r.h - last.y
            else
                list.push({ x: r.x, y: r.y, h: r.h })
        }
        list.forEach((r, i) => {
            const above = list[i - 1] || null
            const below = list[i + 1] || null
            const onBar = c === 0 && i === 0 && Math.abs(r.y - m.barEdge) < 0.5
            const round = Math.min(m.radius, r.h / 2, (m.width - r.x) / 2)
            const step = above ? Math.abs(above.x - r.x) : 0
            const top = onBar ? -OUT : above && above.x < r.x ? above.y + above.h / 2 : r.y
            const bottom = below && below.x < r.x ? below.y + below.h / 2 : r.y + r.h
            out.push({
                x: r.x, y: top, w: m.width + OUT - r.x, h: bottom - top, tr: 0, br: 0,
                tl: onBar || (above && above.x < r.x) ? 0 : above ? Math.min(round, step) : round,
                bl: below && below.x < r.x ? 0 : below ? Math.min(round, below.x - r.x) : round,
                neck: onBar ? Math.max(0, Math.min(m.neck, r.x - m.barLeft, m.width - r.x)) * clamp01(grow)
                    : above ? Math.min(m.neck / 2, step, above.h / 2, r.h / 2) : 0
            })
        })
    })
    return out
}

// A box of the bar on top as it is with the bar on the bottom edge
function flip(b, height) {
    return Object.assign({}, b, { y: height - (b.y + b.h), tl: b.bl, tr: b.br, br: b.tr, bl: b.tl })
}

// The smallest rectangle round boxes ({ x, y, w, h }), `margin` wider, inside
// the window and on whole screen pixels
function bounds(list, margin, width, height, ratio) {
    if (list.length === 0)
        return { x: 0, y: 0, width: 0, height: 0 }
    const down = v => Math.floor(v * ratio + 1e-4) / ratio
    const up = v => Math.ceil(v * ratio - 1e-4) / ratio
    const x0 = Math.max(0, down(Math.min(...list.map(b => b.x)) - margin))
    const y0 = Math.max(0, down(Math.min(...list.map(b => b.y)) - margin))
    const x1 = Math.min(width, up(Math.max(...list.map(b => b.x + b.w)) + margin))
    const y1 = Math.min(height, up(Math.max(...list.map(b => b.y + b.h)) + margin))
    return { x: x0, y: y0, width: Math.max(0, x1 - x0), height: Math.max(0, y1 - y0) }
}

// How far outside itself the glass reads: the rim's reach, split by the
// colors, and the blur (pull, lip and blur: the largest of the two looks)
function margin(intensity, pull, lip, aberration, blur) {
    return Math.ceil(intensity * (pull + lip) * (1 + aberration) + blur + 2)
}

// The boxes as the shader takes them: [x, y, w, h], [tl, tr, br, bl] and the
// necks, always MAX long (the rest are zeros and not read)
function pack(list) {
    const boxes = [], corners = [], necks = []
    for (let i = 0; i < MAX; i++) {
        const b = list[i]
        boxes.push(b ? [b.x, b.y, b.w, b.h] : [0, 0, 0, 0])
        corners.push(b ? [b.tl, b.tr, b.br, b.bl] : [0, 0, 0, 0])
        necks.push(b ? b.neck : 0)
    }
    return { count: Math.min(list.length, MAX), boxes: boxes, corners: corners, necks: necks }
}
