.pragma library
.import "palettes.js" as Palettes
.import "../lock/backdrop.js" as Ink

// The materials a resolved theme can be given (Configurações → Temas → Material).
// "solid" leaves the theme as it is; "glass" keeps the theme and adds what the
// shell draws with (below); "oled" is a pure function of a dark flavor: true
// black where the screen is large and still, near-black steps with a touch of
// the theme's hue, text with a brightness ceiling and a contrast floor, and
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

// The bar's marks (an empty workspace, a ring's track, a separator): bg2
// moved off what they sit on until it is seen (`mark`), and a softer one
// (`markSoft`); fg4 where no tone of bg2's hue gets there
var MARK = 3.05
var MARK_SOFT = 1.8
function marks(roles, dark, range) {
    const at = least => {
        const s = Ink.shifted(roles.bg2.toLowerCase(), dark ? 1 : -1, least, range)
        return s !== null ? s.color : roles.fg4.toLowerCase()
    }
    return { mark: at(MARK), markSoft: at(MARK_SOFT) }
}
// The warning and alert arcs of a ring: yellow and red where they already
// stand off its track (markSoft) by RING, else moved away from it
var RING = 2.0
function rings(roles, named, dark) {
    const y = Palettes.luminance(roles.markSoft)
    const at = c => {
        const s = Ink.shifted(c.toLowerCase(), dark ? 1 : -1, RING, { lo: y, hi: y })
        return s !== null ? s.color : c.toLowerCase()
    }
    return { ringWarn: at(named.yellow), ringCrit: at(named.red) }
}
// What the bar is with no glass: its own color, whole (its opacity is left
// out, as for the bar's text)
function barRange(roles) {
    const y = Palettes.luminance(roles.bgHard)
    return { lo: y, hi: y }
}

// A resolved theme (Palettes.resolve) whose colors can all be worked on
function usable(r) {
    if (r === null || typeof r !== "object" || r.roles === null || typeof r.roles !== "object"
            || !Array.isArray(r.ansi) || r.ansi.length !== 8)
        return false
    return Palettes.ROLES.every(k => Palettes.isHex(r.roles[k])) && r.ansi.every(Palettes.isHex)
}

// The theme as it is, plus the three roles the generators ask for (today's
// roles), the bar's marks and what the material did
function plain(r, info) {
    const roles = Object.assign({}, r.roles, marks(r.roles, r.escuro !== false, barRange(r.roles)))
    Object.assign(roles, rings(roles, r.named, r.escuro !== false))
    return Object.assign({}, r, { roles: roles, line: r.roles.bg2, highlight: r.roles.bg2, rowFill: r.roles.bg1, material: info })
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
    Object.assign(roles, marks(roles, true, barRange(roles)))
    Object.assign(roles, rings(roles, f.named, true))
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

// ── Glass ──
// Behind text the glass is never lighter than `limit` with light ink, nor
// darker with dark ink (relative luminance; the shader adds `ground` until it
// holds); `dense` is the same for a panel full of text (the settings), and
// `ground` the farthest the ground's own luminance may be toward it
var GLASS = {
    dark: { limit: 0.05, dense: 0.035, ground: 0.03 },
    light: { limit: 0.6, dense: 0.67, ground: 0.72 }
}
// The hover veil over the glass (Theme.veil), and what every ink reaches over
// both, measured on grays: a little over 4.5, for the colored ones
var GLASS_VEIL = 0.10
var GLASS_INK = 4.6
// The veils that add up in the settings: a group at rest (Theme.groupFill), its
// row and a button in it, both under the mouse. Only `text` is measured over
// the three: it is the ink of that third layer, and the others would fade
var VEILS = { group: 0.05, row: GLASS_VEIL, button: GLASS_VEIL }
var GLASS_STACK = 1 - (1 - VEILS.group) * (1 - VEILS.row) * (1 - VEILS.button)
// The glass's colors and the strength each one starts with
var GLASS_COLORS = ["auto", "dark", "light", "accent", "clear"]
var GLASS_START = { auto: 0.15, dark: 0.15, light: 0.45, accent: 0.3, clear: 0 }

function blend(a, b, t) {
    const pb = rgb(b)
    return hex(rgb(a).map((x, i) => x + (pb[i] - x) * t))
}
function grayAt(y) {
    const v = Ink.grayOf(y)
    return hex([v, v, v])
}
// Whether the ink over the glass is the light one: the color decides it
// ("dark", "light"); with any other color, the flavor
function glassDark(color, escuro) {
    return color === "dark" ? true : color === "light" ? false : escuro !== false
}
// A flavor turned to the other tone, for a theme that has none of it: steps
// of its own hue at fixed lightness, its own tones as the ink
function turned(f, dark) {
    const tint = hsl(f.roles.bg1)
    const sat = Math.min(tint.s, dark ? SAT_MAX : 0.25)
    const at = dark ? { bgDeep: 0.06, bgHard: 0.09, bg: 0.13, bg1: 0.19, bg2: 0.26 }
                    : { bgDeep: 0.84, bgHard: 0.92, bg: 0.95, bg1: 0.87, bg2: 0.79 }
    const roles = {}
    for (const k of Object.keys(at))
        roles[k] = fromHsl(tint.h, sat, at[k])
    const ink = dark ? f.roles.bg : f.roles.bgHard
    roles.fg = roles.text = ink
    roles.fg2 = blend(ink, roles.bg, 0.12)
    roles.fg4 = blend(ink, roles.bg, 0.25)
    roles.gray = blend(ink, roles.bg, 0.35)
    return Object.assign({}, f, { roles: roles, escuro: dark, onAccent: Palettes.textOn(f.accent, roles),
                                  onAccentLight: Palettes.textOn(f.accentLight, roles) })
}
// The tone itself where it already reads over `range`, else the same hue
// lighter (light ink) or darker (dark ink), no more than needed
function inkOn(c, dark, range) {
    if (Ink.worst(Ink.luminance(c), range) >= GLASS_INK)
        return c
    const s = Ink.shifted(c, dark ? 1 : -1, GLASS_INK, range)
    return s !== null ? s.color : dark ? "#ffffff" : "#000000"
}
// The ground: the flavor's own, moved toward black (white) while it is past
// what the limit needs (a theme of the owner's own may be)
function groundOf(c, dark, most) {
    let g = c.toLowerCase()
    for (let t = 0.05; t <= 1 && (dark ? Palettes.luminance(g) > most : Palettes.luminance(g) < most); t += 0.05)
        g = blend(c, dark ? "#000000" : "#ffffff", t)
    return g
}

// The glass: the theme's own colors stay for everything outside the shell;
// `shell` is what the shell itself draws with (the tone of the glass's color,
// inks that read over it), `glass` what the shader is given.
// options: { color, strength (0-1), other: the theme's flavor of the other tone, resolved, or null }
function glass(f, options) {
    const o = options !== null && typeof options === "object" ? options : {}
    const color = GLASS_COLORS.includes(o.color) ? o.color : "auto"
    const strength = typeof o.strength === "number" && o.strength >= 0 && o.strength <= 1 ? o.strength : GLASS_START[color]
    const dark = glassDark(color, f.escuro)
    const base = dark === (f.escuro !== false) ? f
               : usable(o.other) && (o.other.escuro !== false) === dark ? o.other : turned(f, dark)
    const b = dark ? GLASS.dark : GLASS.light
    const ground = groundOf(dark ? base.roles.bgHard : base.roles.bg, dark, b.ground)
    // The worst the ink sits on: the limit under the hover veil, which is made
    // of fg as it ends up
    const over = ink => {
        const y = Palettes.luminance(blend(grayAt(b.limit), ink, GLASS_VEIL))
        return dark ? { lo: 0, hi: Math.max(b.limit, y) } : { lo: Math.min(b.limit, y), hi: 1 }
    }
    const range = over(inkOn(base.roles.fg.toLowerCase(), dark, over(dark ? "#ffffff" : "#000000")))
    const roles = {}
    for (const k of Palettes.ROLES)
        roles[k] = ["fg", "fg2", "fg4", "text", "gray"].includes(k) ? inkOn(base.roles[k].toLowerCase(), dark, range)
                                                                    : base.roles[k].toLowerCase()
    const deep = Palettes.luminance(blend(grayAt(b.dense), roles.fg, GLASS_STACK))
    roles.text = inkOn(base.roles.text.toLowerCase(), dark, dark ? { lo: 0, hi: Math.max(range.hi, deep) }
                                                                 : { lo: Math.min(range.lo, deep), hi: 1 })
    Object.assign(roles, marks(roles, dark, range))
    const named = {}
    for (const k of Palettes.NAMED)
        named[k] = inkOn(base.named[k].toLowerCase(), dark, range)
    Object.assign(roles, rings(roles, named, dark))
    const accentLight = inkOn(base.accentLight.toLowerCase(), dark, range)
    return Object.assign(plain(f, { id: "glass", active: true, reason: "" }), {
        shell: { roles: roles, named: named, accent: base.accent, accentLight: accentLight, dark: dark,
                 onAccent: base.onAccent, onAccentLight: dark ? base.onAccentLight : Palettes.textOn(accentLight, roles) },
        glass: { tint: color === "accent" ? base.accent.toLowerCase() : ground, strength: color === "clear" ? 0 : strength,
                 ground: ground, light: dark ? roles.fg : roles.bg, limit: b.limit, dense: b.dense }
    })
}

// A resolved theme given a material: "oled" (an active one only in a dark
// flavor), "glass" (with its options, see glass above) or anything else,
// which is "solid" (today's colors untouched). Never changes its input; null
// for an input that cannot be worked on. Result: the resolved theme plus
// line (separator and thin border), highlight (selection) and rowFill (a
// chosen row), and material: { id, active, reason } (reason "claro": the
// OLED was asked for in a light flavor and is not used)
function applyMaterial(resolved, material, options) {
    if (!usable(resolved))
        return null
    if (material === "glass")
        return glass(resolved, options)
    if (material !== "oled")
        return plain(resolved, { id: "solid", active: false, reason: "" })
    // (light only when it says so: the rest of the shell takes a theme without
    // the key as dark, Theme.dark = escuro !== false)
    if (resolved.escuro === false)
        return plain(resolved, { id: "oled", active: false, reason: "claro" })
    return oled(resolved)
}

// Whether the OLED is in use in a result of applyMaterial ("active" alone
// is also true for the glass)
function isOled(c) {
    return c !== null && typeof c === "object" && c.material.id === "oled" && c.material.active === true
}
