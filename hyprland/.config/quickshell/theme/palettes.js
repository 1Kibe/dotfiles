.pragma library
.import "../settings/appearance.js" as Appearance

// The themes (themes/<id>.json) checked and turned into the Theme's colors.
// Plain JS: read by state/ThemeCatalog, the generators and the tests. A
// theme is data only: every color "#rrggbb", every id and label by a fixed
// pattern; a key nobody knows is dropped and never reaches the result.

// A theme's id (also its file name)
var THEME_NAME = /^[a-z0-9][a-z0-9-]{0,31}$/
// The four fixed flavors (each theme fills the ones its palette has)
var FLAVORS = ["dark", "darkHard", "darkSoft", "light", "lightHard", "lightSoft"]
// A place is dark or light by its name: the file's escuro must say the same
// (GTK and the icons follow it)
function darkPlace(id) {
    return id.startsWith("dark")
}
// A flavor's label: the palette's own name for it, short plain text
// (Latin letters with accents; never × or ÷)
var LABEL = /^[A-Za-z0-9À-ÖØ-öø-ÿ][A-Za-z0-9À-ÖØ-öø-ÿ '()-]{0,23}$/
// The Theme's roles and named colors
var ROLES = ["bgDeep", "bgHard", "bg", "bg1", "bg2", "fg", "fg2", "fg4", "text", "gray"]
var NAMED = ["yellow", "orange", "red", "green", "aqua", "blue", "purple"]
// A theme's name and license: short plain text
var TEXT = /^[A-Za-z0-9À-ÖØ-öø-ÿ][A-Za-z0-9À-ÖØ-öø-ÿ .'()+-]{0,39}$/
// delta's syntax theme: a name of this fixed list only (delta --list-syntax-themes);
// anything else is base16, which follows the terminal's colors
var SYNTAX_THEMES = ["1337", "Catppuccin Frappe", "Catppuccin Latte", "Catppuccin Macchiato", "Catppuccin Mocha",
                     "Coldark-Cold", "Coldark-Dark", "DarkNeon", "Dracula", "GitHub", "Monokai Extended",
                     "Monokai Extended Bright", "Monokai Extended Light", "Monokai Extended Origin", "Nord",
                     "OneHalfDark", "OneHalfLight", "Solarized (dark)", "Solarized (light)", "Sublime Snazzy",
                     "TwoDark", "Visual Studio Dark+", "ansi", "base16", "base16-256", "gruvbox-dark",
                     "gruvbox-light", "zenburn"]

function isHex(c) {
    return typeof c === "string" && /^#[0-9a-fA-F]{6}$/.test(c)
}
function own(o, k) {
    return o !== null && typeof o === "object" && Object.prototype.hasOwnProperty.call(o, k)
}
// The syntax theme of a flavor: a name of the list, or base16
function syntaxTheme(name) {
    return typeof name === "string" && SYNTAX_THEMES.includes(name) ? name : "base16"
}

// A set of named colors, all present and "#rrggbb" (lower case), or null
function colors(o, names) {
    if (o === null || typeof o !== "object" || Array.isArray(o))
        return null
    const out = {}
    for (const k of names) {
        if (!own(o, k) || !isHex(o[k]))
            return null
        out[k] = o[k].toLowerCase()
    }
    return out
}
function flavor(f) {
    if (f === null || typeof f !== "object" || Array.isArray(f))
        return null
    if (!own(f, "rotulo") || typeof f.rotulo !== "string" || !LABEL.test(f.rotulo))
        return null
    if (!own(f, "escuro") || typeof f.escuro !== "boolean")
        return null
    const roles = colors(f.papeis, ROLES)
    const named = colors(f.nomeadas, NAMED)
    if (roles === null || named === null || !own(f, "ansi") || !Array.isArray(f.ansi) || f.ansi.length !== 8
            || !f.ansi.every(isHex))
        return null
    // (a flavor's own default accent: the light ones have it, the theme's
    // being a color of its dark palette)
    let destaque = null
    if (own(f, "destaque")) {
        const d = f.destaque
        if (d === null || typeof d !== "object" || !own(d, "accent") || !own(d, "light") || !isHex(d.accent) || !isHex(d.light))
            return null
        destaque = { accent: d.accent.toLowerCase(), light: d.light.toLowerCase() }
    }
    const out = { rotulo: f.rotulo, escuro: f.escuro, syntaxTheme: syntaxTheme(f.syntaxTheme), papeis: roles, nomeadas: named,
                  ansi: f.ansi.map(c => c.toLowerCase()) }
    if (destaque !== null)
        out.destaque = destaque
    return out
}

// The file's object checked: { ok, theme }. Only the known keys come out
function validateTheme(obj) {
    const no = { ok: false, theme: null }
    if (obj === null || typeof obj !== "object" || Array.isArray(obj))
        return no
    if (!own(obj, "versao") || obj.versao !== 1)
        return no
    if (!own(obj, "id") || typeof obj.id !== "string" || !THEME_NAME.test(obj.id))
        return no
    if (!own(obj, "nome") || typeof obj.nome !== "string" || !TEXT.test(obj.nome))
        return no
    if (!own(obj, "licenca") || typeof obj.licenca !== "string" || !TEXT.test(obj.licenca))
        return no
    const accent = obj.destaquePadrao
    if (!own(obj, "destaquePadrao") || !own(accent, "accent") || !own(accent, "light") || !isHex(accent.accent)
            || !isHex(accent.light))
        return no
    if (!own(obj, "sabores") || obj.sabores === null || typeof obj.sabores !== "object" || Array.isArray(obj.sabores))
        return no
    const sabores = {}
    for (const id of FLAVORS) {
        if (!own(obj.sabores, id))
            continue
        const f = flavor(obj.sabores[id])
        if (f === null || f.escuro !== darkPlace(id))
            return no
        sabores[id] = f
    }
    if (Object.keys(sabores).length === 0)
        return no
    return { ok: true, theme: { versao: 1, id: obj.id, nome: obj.nome, licenca: obj.licenca,
                                destaquePadrao: { accent: accent.accent.toLowerCase(), light: accent.light.toLowerCase() },
                                sabores: sabores } }
}

// The flavors a theme has, in the fixed order: [{ id, rotulo }]
function flavors(theme) {
    if (!theme || !theme.sabores)
        return []
    return FLAVORS.filter(id => own(theme.sabores, id)).map(id => ({ id: id, rotulo: theme.sabores[id].rotulo }))
}

// A checked theme, a flavor and an accent id turned into the Theme's
// values (all "#rrggbb"). An unknown flavor: the theme's first one.
// "padrao": the theme's own pair; a named color: that color and its light
// tone (appearance.js accentPair, the same as before themes)
function resolve(theme, flavorId, accentId) {
    if (!theme || !theme.sabores)
        return null
    const id = own(theme.sabores, flavorId) ? flavorId : FLAVORS.find(f => own(theme.sabores, f))
    const f = theme.sabores[id]
    const base = f.destaque || theme.destaquePadrao
    const pair = accentId === "padrao" || !NAMED.includes(accentId)
                 ? { accent: base.accent, light: base.light }
                 : Appearance.accentPair(accentId, f.nomeadas)
    // On a light flavor the accent's strong tone is the same color darker
    // (toward white it would vanish on the light background), measured
    // against the darker of bg and bgHard: readable as text on both, and
    // bgHard readable on it (a button filled with it)
    const r = f.papeis
    const light = f.escuro === false
    if (light && !(accentId === "padrao" && f.destaque))
        pair.light = deepen(pair.accent, darker(r.bg, r.bgHard), 4.5)
    return { flavor: id, roles: Object.assign({}, r), named: Object.assign({}, f.nomeadas), ansi: f.ansi.slice(),
             accent: pair.accent, accentLight: pair.light, escuro: f.escuro, syntaxTheme: f.syntaxTheme,
             onAccent: light ? textOn(pair.accent, r) : r.bgHard,
             onAccentLight: light ? textOn(pair.light, r) : r.bgHard }
}

// The theme's flavor of the other tone, resolved with the same accent: the
// place of the same strength first ("darkHard" → "lightHard"), then the plain
// one, then any of that tone; null when the theme has none
function opposite(theme, flavorId, accentId) {
    const has = flavors(theme).map(f => f.id)
    if (has.length === 0)
        return null
    const here = has.includes(flavorId) ? flavorId : has[0]
    const from = darkPlace(here) ? "dark" : "light"
    const to = darkPlace(here) ? "light" : "dark"
    const id = [here.replace(from, to), to].concat(has).find(x => has.includes(x) && x.startsWith(to))
    return id === undefined ? null : resolve(theme, id, accentId)
}

// The text over a fill of a light flavor: bgHard or fg, whichever reads
// better; when neither reaches 4.5, a dark tone of the fill's own color, if
// that reads better still (the fill itself stays as it is)
function textOn(fill, r) {
    const best = contrast(r.bgHard, fill) >= contrast(r.fg, fill) ? r.bgHard : r.fg
    if (contrast(best, fill) >= 4.5)
        return best
    // (over a fill this dark not even black reaches 4.5: the darkest tone
    // that still keeps a trace of the hue)
    const deep = deepen(fill, fill, Math.min(4.5, contrast("#000000", fill) * 0.97))
    return contrast(deep, fill) > contrast(best, fill) ? deep : best
}
function darker(a, b) {
    return luminance(a) < luminance(b) ? a : b
}

// ── A darker tone of the same color (the light flavors): in OKLCH the hue
// kept, the lightness lowered until the contrast with `against` reaches
// `least` (the chroma lowered only to stay in sRGB). The same as
// tools/gerar-temas.py deepen() ──
function srgbToLinear(v) {
    return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
}
function linearToSrgb(v) {
    return v <= 0.0031308 ? 12.92 * v : 1.055 * Math.pow(v, 1 / 2.4) - 0.055
}
function toOklch(hex) {
    const [r, g, b] = [1, 3, 5].map(i => srgbToLinear(parseInt(hex.substr(i, 2), 16) / 255))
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
    const rgb = [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                 -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                 -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s]
    if (rgb.some(v => v < -0.0005 || v > 1.0005))
        return null
    return "#" + rgb.map(v => Math.round(Math.min(1, Math.max(0, linearToSrgb(Math.min(1, Math.max(0, v))))) * 255)
                                .toString(16).padStart(2, "0")).join("")
}
function deepen(hex, against, least) {
    if (contrast(hex, against) >= least)
        return hex.toLowerCase()
    const [L0, C0, H] = toOklch(hex)
    for (let L = L0; L >= 0; L -= 0.005) {
        let C = C0, c = fromOklch(L, C, H)
        while (c === null && C > 0) {
            C = Math.max(0, C - 0.005)
            c = fromOklch(L, C, H)
        }
        if (c !== null && contrast(c, against) >= least)
            return c
    }
    // (not even black reaches it: no palette has such a pair today)
    console.warn(`palettes: nenhum tom de ${hex} alcança ${least} sobre ${against}`)
    return "#000000"
}

// WCAG contrast ratio of two "#rrggbb"
function luminance(c) {
    const v = [1, 3, 5].map(i => parseInt(c.substr(i, 2), 16) / 255)
                       .map(x => x <= 0.03928 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4))
    return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2]
}
function contrast(a, b) {
    const la = luminance(a)
    const lb = luminance(b)
    return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05)
}
