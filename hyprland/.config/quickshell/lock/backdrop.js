.pragma library

// The ink of a text on the lock and login screens, where it sits on a
// picture: the flavor's lightest or darkest tone, whichever reads better
// over the picture behind it (its darkest and lightest tones, `range`), and
// when neither reaches 4.5, a halo in the other tone glued to the letters,
// as faint as it can be. Plain JS: lock/Backdrop reads the picture, the
// tests call it too.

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
