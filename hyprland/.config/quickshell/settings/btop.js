.pragma library

// btop's colors from the shell's theme: ~/.config/btop/themes/dotfiles.theme,
// the color_theme of btop.conf (btop reads it when it opens; a missing one
// leaves its default colors). Plain JS: read by the shell (state/SettingsApply)
// and by the tests.

// btop key -> Theme role. Graphs go green -> yellow -> red, titles in the
// accent's light tone, boxes and lines in a discreet line color (bg2 without
// the OLED material); the background is the terminal's (theme_background =
// false in btop.conf).
var ROLES = [
    ["main_bg", "bgHard"],
    ["main_fg", "fg"],
    ["title", "accentLight"],
    ["hi_fg", "yellow"],
    ["selected_bg", "highlight"],
    ["selected_fg", "fg"],
    ["inactive_fg", "gray"],
    ["graph_text", "fg4"],
    ["meter_bg", "bg1"],
    ["proc_misc", "aqua"],
    ["cpu_box", "line"],
    ["mem_box", "line"],
    ["net_box", "line"],
    ["proc_box", "line"],
    ["div_line", "line"],
    ["temp_start", "green"],
    ["temp_mid", "yellow"],
    ["temp_end", "red"],
    ["cpu_start", "green"],
    ["cpu_mid", "yellow"],
    ["cpu_end", "red"],
    ["free_start", "aqua"],
    ["free_mid", "aqua"],
    ["free_end", "green"],
    ["cached_start", "blue"],
    ["cached_mid", "blue"],
    ["cached_end", "aqua"],
    ["available_start", "yellow"],
    ["available_mid", "yellow"],
    ["available_end", "orange"],
    ["used_start", "orange"],
    ["used_mid", "red"],
    ["used_end", "red"],
    ["download_start", "blue"],
    ["download_mid", "aqua"],
    ["download_end", "green"],
    ["upload_start", "purple"],
    ["upload_mid", "red"],
    ["upload_end", "orange"],
    ["process_start", "green"],
    ["process_mid", "yellow"],
    ["process_end", "red"]
]

// Only a plain "#rrggbb" (what a QML color with full alpha prints) goes into
// the file: any other value of a role throws, and nothing is written
function hex(value) {
    const s = String(value)
    if (!/^#[0-9a-f]{6}$/.test(s))
        throw new Error("btop: cor inválida")
    return s
}

// theme: the Theme's colors by role (anything String() turns into "#rrggbb")
function themeText(theme) {
    let text = "# Written by the shell from its theme; rewritten at every change.\n"
    for (const [key, role] of ROLES)
        text += `theme[${key}]="${hex(theme[role])}"\n`
    return text
}
