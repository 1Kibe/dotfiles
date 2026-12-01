.pragma library

// The ink of a text on the lock and login screens, where it sits on a
// picture: the flavor's lightest or darkest tone, whichever reads better
// over the picture behind it (its darkest and lightest tones, `range`), and
// when neither reaches 4.5, a halo in the other tone glued to the letters,
// as faint as it can be. Plain JS: lock/Backdrop reads the picture.

var LEAST = 4.5

function channel(v) {
    v = v / 255
    return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
}
function rgb(hex) {
    return [1, 3, 5].map(i => parseInt(hex.substr(i, 2), 16))
}
function luminanceRgb(c) {
    return 0.2126 * channel(c[0]) + 0.7152 * channel(c[1]) + 0.0722 * channel(c[2])
}
function luminance(hex) {
    return luminanceRgb(rgb(hex))
}
function ratio(a, b) {
    const hi = Math.max(a, b), lo = Math.min(a, b)
    return (hi + 0.05) / (lo + 0.05)
}
// The text's contrast over the worst of the picture behind it
function worst(text, range) {
    return Math.min(ratio(text, range.lo), ratio(text, range.hi))
}
// A luminance back to a gray sRGB value (0..255)
function grayOf(l) {
    const v = l <= 0.0031308 ? 12.92 * l : 1.055 * Math.pow(l, 1 / 2.4) - 0.055
    return Math.max(0, Math.min(255, v * 255))
}
// The least halo opacity (in steps of 0.05) that brings the text to LEAST
// over the picture mixed with the halo (drawn over it, as the screen blends)
function haloAlpha(text, halo, range) {
    const t = luminance(text), h = rgb(halo)
    for (let a = 0.05; a < 1; a += 0.05) {
        let ok = true
        for (const l of [range.lo, range.hi]) {
            const g = grayOf(l)
            const mixed = luminanceRgb(h.map(c => c * a + g * (1 - a)))
            if (ratio(t, mixed) < LEAST)
                ok = false
        }
        if (ok)
            return Math.round(a * 100) / 100
    }
    return 1
}

// The ink: { text, halo, alpha } (alpha 0: no halo). `light` and `dark`:
// the flavor's two tones ("#rrggbb"); `range`: { lo, hi } luminances behind
// the text, or null when not known (no reading: light text with a full dark
// halo, the worst case covered)
function ink(light, dark, range) {
    if (range === null || typeof range !== "object" || !isFinite(range.lo) || !isFinite(range.hi))
        return { text: light, halo: dark, alpha: haloAlpha(light, dark, { lo: 1, hi: 1 }) }
    const wl = worst(luminance(light), range), wd = worst(luminance(dark), range)
    const text = wl >= wd ? light : dark
    const halo = wl >= wd ? dark : light
    if (Math.max(wl, wd) >= LEAST)
        return { text: text, halo: halo, alpha: 0 }
    return { text: text, halo: halo, alpha: haloAlpha(text, halo, range) }
}

// The two tones of a flavor from two of its colors: the lighter and the darker
function tones(a, b) {
    return luminance(a) >= luminance(b) ? { light: a, dark: b } : { light: b, dark: a }
}

// The darkest and lightest of a list of luminances (the worst pixel each
// way decides); null when empty
function spread(values) {
    if (!values || values.length === 0)
        return null
    let lo = 1, hi = 0
    for (const v of values) {
        lo = Math.min(lo, v)
        hi = Math.max(hi, v)
    }
    return { lo: lo, hi: hi }
}

// ── Alerts keep their hue (the red of a wrong password, the yellow of Caps
// Lock): a darker or lighter tone of the same color, in OKLCH (as
// theme/palettes.js deepen), the smaller change that reaches `least` over
// the picture behind; when neither does (a picture both dark and light
// behind), the one that reads better, with a halo in the flavor's other
// tone ──
function srgbToLinear(v) {
    return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
}
function linearToSrgb(v) {
    return v <= 0.0031308 ? 12.92 * v : 1.055 * Math.pow(v, 1 / 2.4) - 0.055
}
function toOklch(hex) {
    const [r, g, b] = rgb(hex).map(v => srgbToLinear(v / 255))
    const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    const L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
    const A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
    const B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    return [L, Math.sqrt(A * A + B * B), Math.atan2(B, A)]
}
function fromOklch(L, C, H) {
    const A = C * Math.cos(H), B = C * Math.sin(H)
    const l = Math.pow(L + 0.3963377774 * A + 0.2158037573 * B, 3)
    const m = Math.pow(L - 0.1055613458 * A - 0.0638541728 * B, 3)
    const s = Math.pow(L - 0.0894841775 * A - 1.2914855480 * B, 3)
    const c = [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
               -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
               -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s]
    if (c.some(v => v < -0.0005 || v > 1.0005))
        return null
    return "#" + c.map(v => Math.round(Math.min(1, Math.max(0, linearToSrgb(Math.min(1, Math.max(0, v))))) * 255)
                          .toString(16).padStart(2, "0")).join("")
}
// The same hue at lightness L (the chroma lowered only to stay in sRGB)
function atLightness(L, C0, H) {
    let C = C0, c = fromOklch(L, C, H)
    while (c === null && C > 0) {
        C = Math.max(0, C - 0.01)
        c = fromOklch(L, C, H)
    }
    return c
}
// Toward dark (dir -1) or light (+1) until it reaches `least`: { color, step } or null
function shifted(hex, dir, least, range) {
    const [L0, C0, H] = toOklch(hex)
    for (let k = 0; k <= 100; k++) {
        const L = L0 + dir * k * 0.01
        if (L < 0 || L > 1)
            break
        const c = atLightness(L, C0, H)
        if (c !== null && worst(luminance(c), range) >= least)
            return { color: c, step: k }
    }
    return null
}
function alert(hex, range, least, light, dark) {
    least = least || LEAST
    if (range === null || typeof range !== "object" || !isFinite(range.lo) || !isFinite(range.hi))
        range = { lo: 0, hi: 1 }
    const d = shifted(hex, -1, least, range), l = shifted(hex, 1, least, range)
    if (d !== null || l !== null) {
        const pick = d === null ? l : l === null ? d : (d.step <= l.step ? d : l)
        return { text: pick.color, halo: pick === l ? dark : light, alpha: 0 }
    }
    // Neither: the deep tone of the hue with a halo in the flavor's light
    // tone, or the light tone of the hue with a halo in the dark one; the one
    // that reaches `least` with less halo (a flavor's light tone can be too
    // dim for the deep red, Solarized's), else the one that reads better
    const [L0, C0, H] = toOklch(hex)
    const options = [{ text: atLightness(0.32, C0, H), halo: light }, { text: atLightness(0.9, C0, H), halo: dark }]
        .map(o => Object.assign(o, { alpha: haloAlphaFor(o.text, o.halo, range, least) }))
        .map(o => Object.assign(o, { reach: haloed(o.text, o.halo, o.alpha, range) }))
    const ok = options.filter(o => o.reach >= least).sort((x, y) => x.alpha - y.alpha)
    const best = ok.length > 0 ? ok[0] : options.sort((x, y) => y.reach - x.reach)[0]
    return { text: best.text, halo: best.halo, alpha: best.alpha }
}
// The text's worst contrast over the picture with the halo laid over it
function haloed(text, halo, alpha, range) {
    const t = luminance(text), h = rgb(halo)
    return Math.min(...[range.lo, range.hi].map(l => {
        const g = grayOf(l)
        return ratio(t, luminanceRgb(h.map(c => c * alpha + g * (1 - alpha))))
    }))
}
// haloAlpha with another target (the large icons: 3)
function haloAlphaFor(text, halo, range, least) {
    const t = luminance(text), h = rgb(halo)
    for (let a = 0.05; a < 1; a += 0.05) {
        let ok = true
        for (const l of [range.lo, range.hi]) {
            const g = grayOf(l)
            if (ratio(t, luminanceRgb(h.map(c => c * a + g * (1 - a)))) < least)
                ok = false
        }
        if (ok)
            return Math.round(a * 100) / 100
    }
    return 1
}
