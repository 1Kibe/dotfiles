.pragma library
.import "palettes.js" as Palettes

// The materials a resolved theme can be given (Configurações → Temas → Material).
// "solid" leaves the theme as it is; "oled" is a pure function of a dark flavor:
// true black where the screen is large and still, near-black steps with a touch
// of the theme's hue, text with a brightness ceiling and a contrast floor, and
// the terminal's tones kept readable over black. Plain JS: read by
// state/SettingsApply, the editor, the theme grid and the tests. Nothing here
// reads text of a user: every input is a "#rrggbb" of a checked theme.

// HSL lightness of each step of the elevation ladder, whatever the theme's own
// brightness (a fixed ladder keeps the steps apart in every flavor)
var LADDER = { bg: 0.045, bg1: 0.085, bg2: 0.135, line: 0.16, highlight: 0.22 }
// The tint's saturation never goes past this (the hue is bg1's)
var SAT_MAX = 0.35
// Relative luminance of #e6e6e6: the brightest the text may be (never white)
var TEXT_Y_MAX = 0.7913
// The least contrast over bg2 of each text tone (the editor's minimums)
var MIN = { fg: 4.5, fg2: 4.5, text: 4.5, fg4: 3, gray: 2.2 }
// Over black: the terminal's ansi 1-6, its "white" (ansi 7), and gray (color8)
var ANSI_MIN = 3
var ANSI7_MIN = 4.5
var GRAY_TERMINAL_MIN = 3
var BLACK = "#000000"

function rgb(c) {
    return [1, 3, 5].map(i => parseInt(c.substr(i, 2), 16))
}
function hex(v) {
    return "#" + v.map(x => Math.max(0, Math.min(255, Math.round(x))).toString(16).padStart(2, "0")).join("")
}
function hsl(c) {
    const [r, g, b] = rgb(c).map(x => x / 255)
    const mx = Math.max(r, g, b), mn = Math.min(r, g, b), l = (mx + mn) / 2, d = mx - mn
    let h = 0, s = 0
    if (d > 0) {
        s = d / (1 - Math.abs(2 * l - 1))
        h = mx === r ? ((g - b) / d) % 6 : mx === g ? (b - r) / d + 2 : (r - g) / d + 4
        h = (h * 60 + 360) % 360
    }
    return { h: h, s: s, l: l }
}
function fromHsl(h, s, l) {
    const c = (1 - Math.abs(2 * l - 1)) * s
    const x = c * (1 - Math.abs((h / 60) % 2 - 1))
    const m = l - c / 2
    const [r, g, b] = h < 60 ? [c, x, 0] : h < 120 ? [x, c, 0] : h < 180 ? [0, c, x]
                    : h < 240 ? [0, x, c] : h < 300 ? [x, 0, c] : [c, 0, x]
    return hex([(r + m) * 255, (g + m) * 255, (b + m) * 255])
}
function scale(c, f) {
    return hex(rgb(c).map(x => x * f))
}
function toWhite(c, t) {
    return hex(rgb(c).map(x => x + (255 - x) * t))
}

// A set of tones scaled together (the same factor, 24 bisection steps) until the
// brightest is at most TEXT_Y_MAX: the hierarchy among them is kept
function capSet(colors) {
    const top = Math.max(...colors.map(Palettes.luminance))
    if (top <= TEXT_Y_MAX)
        return colors.slice()
    let lo = 0, hi = 1
    for (let i = 0; i < 24; i++) {
        const mid = (lo + hi) / 2
        if (Math.max(...colors.map(c => Palettes.luminance(scale(c, mid)))) > TEXT_Y_MAX)
            hi = mid
        else
            lo = mid
    }
    return colors.map(c => scale(c, lo))
}
// The tone mixed toward white until its contrast over `over` reaches `min`
function floorTo(c, over, min) {
    if (Palettes.contrast(c, over) >= min)
        return c
    let lo = 0, hi = 1
    for (let i = 0; i < 24; i++) {
        const mid = (lo + hi) / 2
        if (Palettes.contrast(toWhite(c, mid), over) >= min)
            hi = mid
        else
            lo = mid
    }
    return toWhite(c, hi)
}

// A resolved theme (Palettes.resolve) whose colors can all be worked on
function usable(r) {
    if (r === null || typeof r !== "object" || r.roles === null || typeof r.roles !== "object"
            || !Array.isArray(r.ansi) || r.ansi.length !== 8)
        return false
    return Palettes.ROLES.every(k => Palettes.isHex(r.roles[k])) && r.ansi.every(Palettes.isHex)
}

// The theme as it is, plus the three roles the generators ask for (today's
// roles) and what the material did
function plain(r, info) {
    return Object.assign({}, r, { line: r.roles.bg2, highlight: r.roles.bg2, rowFill: r.roles.bg1, material: info })
}

// The OLED material of a dark flavor
function oled(f) {
    const tint = hsl(f.roles.bg1)
    const sat = Math.min(tint.s, SAT_MAX)
    const own = { bg: true, bg1: true, bg2: true }
    // One hue for every step; a step is never lighter than the theme's own role
    const step = k => fromHsl(tint.h, sat, own[k] === true ? Math.min(LADDER[k], hsl(f.roles[k]).l) : LADDER[k])
    const roles = {}
    for (const k of Palettes.ROLES)
        roles[k] = f.roles[k].toLowerCase()
    roles.bgDeep = BLACK
    roles.bgHard = BLACK
    roles.bg = step("bg")
    roles.bg1 = step("bg1")
    roles.bg2 = step("bg2")
    const text = capSet([roles.fg, roles.fg2, roles.text])
    roles.fg = floorTo(text[0], roles.bg2, MIN.fg)
    roles.fg2 = floorTo(text[1], roles.bg2, MIN.fg2)
    roles.text = floorTo(text[2], roles.bg2, MIN.text)
    roles.fg4 = floorTo(f.roles.fg4.toLowerCase(), roles.bg2, MIN.fg4)
    roles.gray = floorTo(floorTo(f.roles.gray.toLowerCase(), roles.bg2, MIN.gray), BLACK, GRAY_TERMINAL_MIN)
    const ansi = f.ansi.map(c => c.toLowerCase())
    ansi[0] = BLACK
    for (let i = 1; i <= 6; i++)
        ansi[i] = floorTo(ansi[i], BLACK, ANSI_MIN)
    ansi[7] = floorTo(capSet([ansi[7]])[0], BLACK, ANSI7_MIN)
    const highlight = step("highlight")
    // (the text over the accent is the flavor's bgHard in a dark flavor:
    // the new one, black)
    return Object.assign({}, f, {
        roles: roles, named: Object.assign({}, f.named), ansi: ansi,
        line: step("line"), highlight: highlight, rowFill: highlight,
        onAccent: BLACK, onAccentLight: BLACK,
        material: { id: "oled", active: true, reason: "" }
    })
}

// A resolved theme given a material: "oled" (an active one only in a dark
// flavor) or anything else, which is "solid" (today's colors untouched).
// Never changes its input; null for an input that cannot be worked on.
// Result: the resolved theme plus line (separator and thin border), highlight
// (selection) and rowFill (a chosen row), and material: { id, active, reason }
// (reason "claro": the OLED was asked for in a light flavor and is not used)
function applyMaterial(resolved, material) {
    if (!usable(resolved))
        return null
    if (material !== "oled")
        return plain(resolved, { id: "solid", active: false, reason: "" })
    // (light only when it says so: the rest of the shell takes a theme without
    // the key as dark, Theme.dark = escuro !== false)
    if (resolved.escuro === false)
        return plain(resolved, { id: "oled", active: false, reason: "claro" })
    return oled(resolved)
}
