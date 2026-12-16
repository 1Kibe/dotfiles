pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.theme
import "../settings/appearance.js" as Appearance
import "../theme/palettes.js" as Palettes
import "../theme/materials.js" as Materials
import "../settings/serialize.js" as Serialize
import "../settings/schema.js" as Schema
import "../settings/kitty.js" as Kitty
import "../settings/btop.js" as Btop
import "../settings/rofi.js" as Rofi
import "../settings/mpv.js" as Mpv
import "../settings/swayimg.js" as Swayimg
import "../settings/input.js" as Input
import "../settings/lazygit.js" as Lazygit
import "../settings/gtkcss.js" as Gtkcss
import "../settings/gestures.js" as Gestures
import "../settings/validate.js" as Validate
import "../settings/gitwrite.js" as GitWrite

// Takes each new choice of SettingsStore where it goes: inside the shell,
// the Theme's motion; out of it, later, the generated Hyprland files
// (~/.config/hypr/dotfiles_settings.lua), hypridle, xdg-mime,
// localectl, sysfs. Each area comes with its own task; this is
// the frame they hang on: a handler per key, and `failed` with a short
// fixed message in pt-BR, after which the page shows the value as it was.
Singleton {
    id: root

    readonly property string hyprFile: `${Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config"}/hypr/dotfiles_settings.lua`

    signal failed(string key, string message)

    // key -> function(value): set by the areas as they are added
    property var handlers: ({})

    Connections {
        target: SettingsStore
        function onChanged(key) {
            const handler = root.handlers[key]
            if (handler)
                handler(SettingsStore.get(key))
        }
    }

    // Inside the shell: the motion of the Theme (which imports nothing, so
    // the login screen can use it alone)
    function applyMotion() {
        if (!SettingsStore.ready)
            return
        Theme.speed = SettingsStore.get("animSpeed")
        Theme.reduceMotion = SettingsStore.get("reduceMotion") === true
    }
    Connections {
        target: SettingsStore
        function onReadyChanged() {
            root.applyMotion()
            root.applyAppearance()
            root.applyClipboard()
            root.applyGit()
        }
        function onValuesChanged() {
            root.applyMotion()
            root.applyAppearance()
            root.applyClipboard()
        }
        // The cursor of the apps already running (dotfiles_settings.lua covers the
        // ones started later)
        function onChanged(key) {
            if (key === "cursorTheme" || key === "cursorSize")
                root.applyCursor()
            if (key === "codeProfiles" || key === "codeFolders")
                root.applyGit()
        }
    }
    // The machine's lists, once read (each list comes before its flag)
    Connections {
        target: SystemLists
        function onFontsReadChanged() { root.applyAppearance() }
        function onMonoReadChanged() { root.applyAppearance() }
        function onCursorsReadChanged() { root.applyAppearance() }
        function onLayoutsReadChanged() { root.applyAppearance() }
    }
    // The repo's themes, once read, and the owner's own (read, saved or
    // removed)
    Connections {
        target: ThemeCatalog
        function onReadyChanged() { root.applyAppearance() }
        function onOwnReadChanged() { root.applyAppearance() }
        function onOwnFoundChanged() { root.applyAppearance() }
    }
    Component.onCompleted: {
        applyMotion()
        applyAppearance()
        // The git files follow the settings even with the page closed (and
        // when the store was ready before this singleton)
        applyGit()
        // Configurações → Energia lives in its own singleton: load it
        EnergyApply.applyIdle()
        // So do Apps padrão and Iniciar com o sistema (their data files follow
        // the settings even with the page closed)
        void AppsState.scanned
        // So do the removable drives (their watcher runs from the start)
        void DrivesState.drives
    }

    // ── Aparência (T4) ──

    // The Theme's own palette, for the accent (settings/appearance.js)
    function palette() {
        return { red: String(Theme.red), green: String(Theme.green), yellow: String(Theme.yellow),
                 blue: String(Theme.blue), purple: String(Theme.purple), aqua: String(Theme.aqua),
                 orange: String(Theme.orange) }
    }

    // The chosen theme and flavor, resolved with the accent (a theme the
    // catalog does not have falls on the repo's default; the flavor on the
    // theme's first): every color "#rrggbb", or null while the catalog reads
    function themeColors(v) {
        // (a theme of the owner's own waits for those to be read, at most
        // 5 s: never the repo's default first and the chosen one after)
        if (!ThemeCatalog.ready || (ThemeCatalog.isOwnTheme(v.theme) && !ThemeCatalog.ownRead))
            return null
        const theme = ThemeCatalog.get(v.theme) ?? ThemeCatalog.get(SettingsStore.defaults.theme)
        if (theme === null)
            return null
        const glass = v.material === "glass"
            ? { color: v.glassColor, strength: v.glassStrength, other: Palettes.opposite(theme, v.flavor, v.accent) } : undefined
        return Materials.applyMaterial(Palettes.resolve(theme, v.flavor, v.accent), v.material, glass)
    }
    // The accent an option gives with the chosen theme and flavor (the
    // accent's color dots): the theme's own pair for "padrao"
    function accentOf(name) {
        // (no material changes the accent: only the theme's colors are asked for)
        const v = Object.assign({}, SettingsStore.values, { accent: name, material: "solid" })
        const c = themeColors(v)
        return c !== null ? c.accent : Appearance.accentPair(name, palette()).accent
    }
    // Its colors into the Theme's roles, named colors and terminal tones
    function writeTheme(c) {
        // (the shell's own colors with the glass; the theme's with the others)
        const s = c.shell ?? c
        for (const role of Palettes.ROLES)
            Theme[role] = s.roles[role]
        for (const name of Palettes.NAMED)
            Theme[name] = s.named[name]
        for (let i = 0; i < 8; i++)
            Theme["ansi" + i] = c.ansi[i]
        Theme.mark = s.roles.mark
        Theme.markSoft = s.roles.markSoft
        Theme.ringWarn = s.roles.ringWarn
        Theme.ringCrit = s.roles.ringCrit
        Theme.accent = s.accent
        Theme.accentLight = s.accentLight
        Theme.onAccent = s.onAccent
        Theme.onAccentLight = s.onAccentLight
        // The material's roles (today's roles with "solid") and whether it is on
        Theme.line = c.line
        Theme.highlight = c.highlight
        Theme.rowFill = c.rowFill
        Theme.oled = Materials.isOled(c)
        Theme.dark = c.shell ? c.shell.dark : c.escuro !== false
        syntaxTheme = c.syntaxTheme
        // The glass: every value first, then the switch (bar/FrameGlass is
        // made as it goes on)
        if (c.glass) {
            Theme.glassTint = Qt.alpha(Qt.color(c.glass.tint), c.glass.strength)
            Theme.glassGround = c.glass.ground
            Theme.glassLight = c.glass.light
            Theme.glassLimit = c.glass.limit
            Theme.glassDenseLimit = c.glass.dense
        }
        Theme.glass = c.material.id === "glass"
    }
    // delta's syntax theme of the flavor (checked again by lazygit.js)
    property string syntaxTheme: "gruvbox-dark"
    // The material OLED is chosen but not in use (a light flavor): the page says so
    // and the choice stays stored (set by applyAppearance from the colors it applies)
    property bool oledIdle: false

    // The store's choices into the Theme (a font this machine does not have
    // keeps the default), then the Hyprland file
    function applyAppearance() {
        if (!SettingsStore.ready)
            return
        const v = SettingsStore.values
        const colors = themeColors(v)
        // (no theme read yet: the accent over the Theme's own colors)
        const pair = colors !== null ? { accent: colors.accent, light: colors.accentLight }
                                     : Appearance.accentPair(v.accent, palette())
        Theme.glassIntensity = v.glassIntensity
        Theme.glassFrost = v.glassFrost
        Theme.glassShine = v.glassShine
        Theme.glassAberration = v.glassAberration
        if (colors !== null) {
            writeTheme(colors)
            oledIdle = SettingsStore.get("material") === "oled" && !Materials.isOled(colors)
            applyGtk(colors)
            applyGtkCss(colors)
            // Kitty's, btop's, lazygit's and rofi's colors, the accent
            // among them: only from a theme read (before, they would get the
            // repo's default and then the chosen one; with no catalog at all
            // the files stay as they were)
            applyKitty(colors)
            applyBtop(colors)
            applyLazygit(colors)
            applyRofi(colors)
            applyMpv(colors)
            applySwayimg(colors)
        } else {
            Theme.accent = pair.accent
            Theme.accentLight = pair.light
            Theme.onAccent = Theme.onAccentLight = Theme.bgHard
        }
        // (held whole while the OLED is on; the stored value comes back after it)
        Theme.barOpacity = Theme.oled ? 1 : v.barOpacity
        Theme.barHeight = v.barHeight
        moveBar(v.barPosition === "bottom")
        Theme.radius = v.radius
        Theme.textScale = Appearance.textScale(v.textScale)
        Theme.font = SystemLists.usable("fonts", v.fontUi) ? v.fontUi : SettingsStore.defaults.fontUi
        Theme.monoFont = SystemLists.usable("monoFonts", v.fontMono) ? v.fontMono : SettingsStore.defaults.fontMono
        // The panels' font: the choice, else the default, else the interface's
        Theme.fontPanels = SystemLists.usable("fonts", v.fontPanels) ? v.fontPanels
                         : SystemLists.usable("fonts", SettingsStore.defaults.fontPanels) ? SettingsStore.defaults.fontPanels
                         : Theme.font
        // The Hyprland file only once the cursor themes, the keyboard layouts
        // and the themes are known: before, it would come out without those
        // lines and be written twice (two reloads) at every start
        if (!SystemLists.cursorsRead || !SystemLists.layoutsRead || !ThemeCatalog.ready)
            return
        let text = ""
        try {
            // (the theme's surfaces only once a theme is read: before, look.lua's)
            text = Appearance.hyprLua(v, pair, SystemLists.has("cursorThemes", v.cursorTheme), Serialize.luaValue,
                                      colors !== null ? { bg2: colors.line, bgDeep: colors.roles.bgDeep,
                                                          oled: Materials.isOled(colors) } : undefined)
                   + areasLua(v)
        } catch (e) {
            failed("accent", "Não deu para aplicar no Hyprland")
            return
        }
        // Teclado e mouse (settings/input.js): a value that does not pass
        // leaves the whole file as it was. The layout only when it is in
        // the system's list (Hyprland takes any name and silently keeps the
        // old keymap); out of it, it is never applied
        try {
            const layout = SystemLists.has("layouts", v.kbLayout) ? v.kbLayout : ""
            text += Input.inputLua(v, Schema.KEYS, Serialize.luaValue, layout)
        } catch (e) {
            failed("repeatRate", "Não deu para aplicar o teclado e o mouse no Hyprland")
            return
        }
        // A change elsewhere (or the store reading back its own write) that
        // leaves the text as it is does not push the write further away
        if (text === hyprWanted)
            return
        hyprWanted = text
        hyprPending = true
        hyprTimer.restart()
    }

    // Áreas de trabalho (modules/areas.lua reads the global): the mode and
    // each screen's place, the pairs checked again (AreasState.parse) and
    // written through the serializer
    function areasLua(v) {
        const pos = AreasState.parse(String(v.monitorPositions))
        const pairs = Object.keys(pos).map(n => `[${Serialize.luaValue(n)}] = ${Serialize.luaValue(pos[n])}`)
        return "-- Áreas de trabalho (Configurações → Monitores): read by modules/areas.lua\n"
               + `dotfiles_areas = { together = ${Serialize.luaValue(v.areasTogether !== false)}, positions = { ${pairs.join(", ")} } }\n`
    }

    // The bar's edge (Configurações → Barra → Posição): at the first read it
    // just takes it; a change slides the bar out through its edge, flips the
    // edge while it is out of sight, and slides it in through the other one
    // (reduce motion: a fade, Bar.qml)
    property bool barEdgeKnown: false
    property bool barWanted: false
    function moveBar(bottom) {
        barWanted = bottom
        if (!barEdgeKnown) {
            barEdgeKnown = true
            Theme.barAtBottom = bottom
            return
        }
        if (bottom !== Theme.barAtBottom && !barMove.running)
            barMove.restart()
    }
    SequentialAnimation {
        id: barMove
        NumberAnimation {
            target: Theme
            property: "barOut"
            to: 1
            duration: Theme.dur(Theme.animNormal)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.curveAccel
        }
        ScriptAction { script: Theme.barAtBottom = root.barWanted }
        NumberAnimation {
            target: Theme
            property: "barOut"
            to: 0
            duration: Theme.dur(Theme.motionPanelOpen)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.curveDecel
        }
        // A change asked while it moved
        ScriptAction {
            script: {
                if (root.barWanted !== Theme.barAtBottom)
                    Qt.callLater(() => barMove.restart())
            }
        }
    }

    // ~/.config/hypr/dotfiles_settings.lua (read by hyprland.lua before local.lua):
    // written only when its text changes, half a second after the last
    // change (a slider being dragged is one write, one reload), then
    // Hyprland reads its configuration again. With the session locked
    // nothing is written or reloaded: the unlock writes what is waiting.
    // The folder is the repo's (stow); the file is in its .gitignore.
    property string hyprWanted: ""
    // A new Hyprland text is wanted and not yet saved (or refused); hyprQuiet: it
    // has been saved for 150 ms, the time Hyprland takes to read it and repaint
    // (SwapState waits for it when a change turns the OLED material on or off)
    property bool hyprPending: false
    property bool hyprQuiet: true
    onHyprPendingChanged: {
        hyprQuiet = false
        if (!hyprPending)
            hyprQuietTimer.restart()
        else
            hyprQuietTimer.stop()
    }
    Timer {
        id: hyprQuietTimer
        interval: 150
        onTriggered: root.hyprQuiet = true
    }
    // While a frozen frame covers the screen the file is written at once, so the
    // shadows, the windows' opacity and the borders change under the frame and
    // not after it leaves; otherwise the slider's debounce
    readonly property int hyprDelay: SwapState.covering ? 0 : 500
    property bool hyprLoaded: false
    readonly property bool locked: LockState.locked || LockState.wanted
    onLockedChanged: {
        if (!locked) {
            hyprTimer.restart()
            gesturesTimer.restart()
            writeBtop()
            writeLazygit()
            writeKitty()
            writeRofi()
            writeMpv()
            writeSwayimg()
            applyCursor()
            applyGtk(themeColors(SettingsStore.values))
            writeGtkCss()
        }
    }
    Timer {
        id: hyprTimer
        interval: root.hyprDelay
        onTriggered: root.writeHypr()
    }
    function writeHypr() {
        if (!hyprLoaded || hyprWanted === "" || locked)
            return
        if (hyprView.text() === hyprWanted) {
            hyprPending = false
            return
        }
        // The write follows a link: the file must be missing or a plain file
        // (settings/serialize.js writeCheck), else nothing is written
        if (hyprStat.running) {
            hyprStatAgain = true
            return
        }
        hyprStat.running = true
    }
    property bool hyprStatAgain: false
    Process {
        id: hyprStat
        command: Serialize.writeCheck(root.hyprFile)
        // Ten seconds at most: a check that hangs is stopped and counts as a
        // refusal whatever it answers then (a program may catch the signal
        // and exit 0), so the next change can still be written. Only a normal
        // exit counts (status 0, QProcess's NormalExit: the enum is not
        // reachable from QML)
        property bool timedOut: false
        onRunningChanged: {
            if (running) {
                timedOut = false
                hyprStatLimit.restart()
            } else {
                hyprStatLimit.stop()
            }
        }
        onExited: (code, status) => {
            if (timedOut || status !== 0 || !Serialize.mayWrite(code)) {
                root.hyprPending = false
                root.failed("accent", "O arquivo de configurações do Hyprland é um link ou não pôde ser conferido: nada foi gravado")
            }
            else if (hyprView.text() !== root.hyprWanted && !root.locked)
                hyprView.setText(root.hyprWanted)
            if (root.hyprStatAgain) {
                root.hyprStatAgain = false
                root.writeHypr()
            }
        }
    }
    Timer {
        id: hyprStatLimit
        interval: 10000
        onTriggered: {
            hyprStat.timedOut = true
            hyprStat.running = false
        }
    }
    FileView {
        id: hyprView
        path: root.hyprFile
        printErrors: false
        atomicWrites: true
        onLoaded: {
            root.hyprLoaded = true
            root.writeHypr()
        }
        onLoadFailed: {
            root.hyprLoaded = true
            root.writeHypr()
        }
        onSaved: {
            root.hyprPending = false
            Quickshell.execDetached(["hyprctl", "reload"])
        }
        onSaveFailed: {
            root.hyprPending = false
            root.failed("accent", "Não deu para salvar a configuração do Hyprland")
        }
    }

    // ── Gestos (settings/gestures.js) ──
    // ~/.config/hypr/dotfiles_gestures.lua (read by modules/keybinds.lua, in
    // the repo's .gitignore): data only, every name checked again before it
    // is written. Written like dotfiles_settings.lua: only when its text
    // changes, half a second after the last change, never with the session
    // locked, only over a plain file or none; then Hyprland reads its
    // configuration again.
    readonly property string gesturesFile: `${Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config"}/hypr/dotfiles_gestures.lua`
    readonly property string gesturesWanted: gesturesLua(SettingsStore.ready, SettingsStore.values)
    function gesturesLua(ready, values) {
        if (!ready)
            return ""
        try {
            return Gestures.dataLua(Schema.KEYS, values, Validate.validate, Serialize.luaValue)
        } catch (e) {
            return ""
        }
    }
    onGesturesWantedChanged: gesturesTimer.restart()
    property bool gesturesLoaded: false
    Timer {
        id: gesturesTimer
        interval: 500
        onTriggered: root.writeGestures()
    }
    function writeGestures() {
        if (!gesturesLoaded || gesturesWanted === "" || locked)
            return
        if (gesturesView.text() === gesturesWanted)
            return
        if (gesturesStat.running) {
            gesturesStatAgain = true
            return
        }
        gesturesStat.running = true
    }
    property bool gesturesStatAgain: false
    Process {
        id: gesturesStat
        command: Serialize.writeCheck(root.gesturesFile)
        // The same limit and refusal as hyprStat above
        property bool timedOut: false
        onRunningChanged: {
            if (running) {
                timedOut = false
                gesturesStatLimit.restart()
            } else {
                gesturesStatLimit.stop()
            }
        }
        onExited: (code, status) => {
            if (timedOut || status !== 0 || !Serialize.mayWrite(code))
                root.failed("gestures3", "O arquivo dos gestos é um link ou não pôde ser conferido: nada foi gravado")
            else if (gesturesView.text() !== root.gesturesWanted && !root.locked)
                gesturesView.setText(root.gesturesWanted)
            if (root.gesturesStatAgain) {
                root.gesturesStatAgain = false
                root.writeGestures()
            }
        }
    }
    Timer {
        id: gesturesStatLimit
        interval: 10000
        onTriggered: {
            gesturesStat.timedOut = true
            gesturesStat.running = false
        }
    }
    FileView {
        id: gesturesView
        path: root.gesturesFile
        printErrors: false
        atomicWrites: true
        onLoaded: {
            root.gesturesLoaded = true
            root.writeGestures()
        }
        onLoadFailed: {
            root.gesturesLoaded = true
            root.writeGestures()
        }
        onSaved: Quickshell.execDetached(["hyprctl", "reload"])
        onSaveFailed: root.failed("gestures3", "Não deu para salvar os gestos")
    }

    // ── Code accounts (settings/gitaccounts.js, gitwrite.js) ──
    // ~/.config/git/contas.conf and contas/p1.conf … p8.conf, which the
    // ~/.gitconfig's block (install.sh) includes: written by a fixed script
    // that checks the folders and the profiles' keys, has git read each new
    // text and replaces a file only when it changed. The texts go by its
    // input, so no name or e-mail is ever an argument; its error output is
    // kept here and dropped, never left for the log
    // Always ~/.config/git: the folder the ~/.gitconfig's include names
    // (not git's own XDG one, which can be elsewhere)
    readonly property string gitDir: `${Quickshell.env("HOME")}/.config/git`
    property string gitInput: ""
    property bool gitAgain: false
    function applyGit() {
        if (!SettingsStore.ready)
            return
        if (gitWrite.running) {
            gitAgain = true
            return
        }
        try {
            gitInput = GitWrite.input(JSON.parse(SettingsStore.get("codeProfiles")), JSON.parse(SettingsStore.get("codeFolders")),
                                      Quickshell.env("HOME"))
        } catch (e) {
            failed("codeProfiles", "Não deu para montar os arquivos do git")
            return
        }
        gitWrite.stdinEnabled = true
        gitWrite.running = true
    }
    Process {
        id: gitWrite
        command: ["bash", "-c", GitWrite.SCRIPT, "bash", root.gitDir, Quickshell.shellPath(".")]
        stdout: StdioCollector {
            id: gitWriteOut
        }
        stderr: StdioCollector {}
        onRunningChanged: {
            if (running) {
                write(root.gitInput)
                stdinEnabled = false
            }
        }
        onExited: code => {
            root.gitInput = ""
            if (code !== 0 || gitWriteOut.text.trim() !== "ok")
                root.failed("codeProfiles", "Não deu para gravar os arquivos do git: os de antes ficaram")
            if (root.gitAgain) {
                root.gitAgain = false
                root.applyGit()
            }
        }
    }

    // ── rofi's colors (settings/rofi.js) ──
    // ~/.config/rofi/cores.rasi, imported at the end of config.rasi: written
    // like Kitty's cores.conf (only when the text changes, atomic, only into
    // rofi's own folder after the same check). rofi reads it when it opens
    readonly property string rofiDir: `${Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config"}/rofi`
    property string rofiWanted: ""
    property bool rofiLoaded: false
    property bool rofiAgain: false
    function applyRofi(colors) {
        try {
            rofiWanted = Rofi.rofiRasi(Object.assign({}, colors.roles, colors.named,
                                                     { ansi1: colors.ansi[1], ansi3: colors.ansi[3] }), colors.escuro)
        } catch (e) {
            return
        }
        writeRofi()
    }
    function writeRofi() {
        if (!rofiLoaded || locked || rofiWanted === "" || rofiView.text() === rofiWanted)
            return
        if (rofiCheck.running) {
            rofiAgain = true
            return
        }
        rofiCheck.running = true
    }
    Process {
        id: rofiCheck
        command: ["sh", "-c", root.configDirScript, "sh", root.rofiDir, Quickshell.shellPath("."), "common/.config/rofi", ""]
        stdout: StdioCollector {
            id: rofiCheckOut
        }
        onExited: code => {
            if (code === 0 && !root.locked && rofiCheckOut.text.trim() === "ok" && rofiView.text() !== root.rofiWanted)
                rofiView.setText(root.rofiWanted)
            if (root.rofiAgain) {
                root.rofiAgain = false
                root.writeRofi()
            }
        }
    }
    FileView {
        id: rofiView
        path: root.rofiDir + "/cores.rasi"
        printErrors: false
        atomicWrites: true
        onLoaded: {
            root.rofiLoaded = true
            root.writeRofi()
        }
        onLoadFailed: {
            root.rofiLoaded = true
            root.writeRofi()
        }
    }

    // ── mpv's colors (settings/mpv.js) ──
    // ~/.config/mpv/cores.conf, included at the end of mpv.conf: written like
    // rofi's. mpv reads it when a video opens
    readonly property string mpvDir: `${Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config"}/mpv`
    property string mpvWanted: ""
    property bool mpvLoaded: false
    property bool mpvAgain: false
    function applyMpv(colors) {
        try {
            mpvWanted = Mpv.mpvConf(Object.assign({}, colors.roles, colors.named))
        } catch (e) {
            return
        }
        writeMpv()
    }
    function writeMpv() {
        if (!mpvLoaded || locked || mpvWanted === "" || mpvView.text() === mpvWanted)
            return
        if (mpvCheck.running) {
            mpvAgain = true
            return
        }
        mpvCheck.running = true
    }
    Process {
        id: mpvCheck
        command: ["sh", "-c", root.configDirScript, "sh", root.mpvDir, Quickshell.shellPath("."), "common/.config/mpv", ""]
        stdout: StdioCollector {
            id: mpvCheckOut
        }
        onExited: code => {
            if (code === 0 && !root.locked && mpvCheckOut.text.trim() === "ok" && mpvView.text() !== root.mpvWanted)
                mpvView.setText(root.mpvWanted)
            if (root.mpvAgain) {
                root.mpvAgain = false
                root.writeMpv()
            }
        }
    }
    FileView {
        id: mpvView
        path: root.mpvDir + "/cores.conf"
        printErrors: false
        atomicWrites: true
        onLoaded: {
            root.mpvLoaded = true
            root.writeMpv()
        }
        onLoadFailed: {
            root.mpvLoaded = true
            root.writeMpv()
        }
    }

    // ── swayimg's colors (settings/swayimg.js) ──
    // ~/.config/swayimg/cores.txt, data that init.lua reads line by line:
    // written like rofi's (its folder is stow's link to this repo's
    // hyprland/.config/swayimg). swayimg reads it when it opens
    readonly property string swayimgDir: `${Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config"}/swayimg`
    property string swayimgWanted: ""
    property bool swayimgLoaded: false
    property bool swayimgAgain: false
    function applySwayimg(colors) {
        try {
            swayimgWanted = Swayimg.swayimgColors(Object.assign({}, colors.roles, colors.named,
                                                                { accentLight: colors.accentLight }))
        } catch (e) {
            return
        }
        writeSwayimg()
    }
    function writeSwayimg() {
        if (!swayimgLoaded || locked || swayimgWanted === "" || swayimgView.text() === swayimgWanted)
            return
        if (swayimgCheck.running) {
            swayimgAgain = true
            return
        }
        swayimgCheck.running = true
    }
    Process {
        id: swayimgCheck
        command: ["sh", "-c", root.configDirScript, "sh", root.swayimgDir, Quickshell.shellPath("."), "hyprland/.config/swayimg", ""]
        stdout: StdioCollector {
            id: swayimgCheckOut
        }
        onExited: code => {
            if (code === 0 && !root.locked && swayimgCheckOut.text.trim() === "ok" && swayimgView.text() !== root.swayimgWanted)
                swayimgView.setText(root.swayimgWanted)
            if (root.swayimgAgain) {
                root.swayimgAgain = false
                root.writeSwayimg()
            }
        }
    }
    FileView {
        id: swayimgView
        path: root.swayimgDir + "/cores.txt"
        printErrors: false
        atomicWrites: true
        onLoaded: {
            root.swayimgLoaded = true
            root.writeSwayimg()
        }
        onLoadFailed: {
            root.swayimgLoaded = true
            root.writeSwayimg()
        }
    }

    // ── Kitty's colors (settings/kitty.js) ──
    // ~/.config/kitty/cores.conf, included at the end of kitty.conf: written
    // only when its text changes, in one step (atomic write). Kitty reads
    // it again by itself: its auto_reload_config also follows the included
    // files, renamed over or created after it started, so no signal is
    // sent.
    readonly property string kittyDir: `${Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config"}/kitty`
    readonly property string kittyFile: `${kittyDir}/cores.conf`
    property string kittyWanted: ""
    property bool kittyLoaded: false
    function applyKitty(colors) {
        const r = colors.roles, n = colors.named, a = colors.ansi
        // (a color that does not pass keeps the file as it was)
        try {
            kittyWanted = Kitty.colorsConf({
                bgHard: r.bgHard, fg: r.fg, bg2: r.bg2, highlight: colors.highlight, gray: r.gray, red: n.red,
                green: n.green, yellow: n.yellow, blue: n.blue, purple: n.purple, aqua: n.aqua,
                orange: n.orange, accentLight: colors.accentLight,
                ansi0: a[0], ansi1: a[1], ansi2: a[2], ansi3: a[3], ansi4: a[4], ansi5: a[5], ansi6: a[6], ansi7: a[7]
            })
        } catch (e) {
            return
        }
        writeKitty()
    }
    function writeKitty() {
        // Never with the screen locked (written again at unlocking)
        if (!kittyLoaded || locked || kittyWanted === "" || kittyView.text() === kittyWanted)
            return
        if (kittyCheck.running) {
            kittyAgain = true
            return
        }
        kittyCheck.running = true
    }
    // The FileView would make a missing folder: a theme file is written
    // only when the app's folder is already there, as the user's own folder
    // or as stow's link to this repo's common/.config/<app> (the shell's
    // folder is the repo's hyprland/.config/quickshell). Without the app,
    // or with a link to anywhere else, nothing is written. $4: a subfolder
    // that, when there, must be a real folder (never a link).
    property bool kittyAgain: false
    readonly property string configDirScript:
        'd=$1; q=$2; rel=$3; sub=$4\n'
        + '[ -d "$d" ] || exit 1\n'
        + 'if [ -L "$d" ]; then\n'
        + '  r=$(readlink -f -- "$q/../../..") && t=$(readlink -f -- "$d") || exit 1\n'
        + '  [ "$t" = "$r/$rel" ] || exit 1\n'
        + 'fi\n'
        + 'if [ -n "$sub" ] && { [ -e "$d/$sub" ] || [ -L "$d/$sub" ]; }; then\n'
        + '  [ -d "$d/$sub" ] && [ ! -L "$d/$sub" ] || exit 1\n'
        + 'fi\n'
        + 'echo ok'
    Process {
        id: kittyCheck
        command: ["sh", "-c", root.configDirScript, "sh", root.kittyDir, Quickshell.shellPath("."), "common/.config/kitty", ""]
        stdout: StdioCollector {
            id: kittyCheckOut
        }
        onExited: code => {
            // (the screen may have locked while the check ran)
            if (code === 0 && !root.locked && kittyCheckOut.text.trim() === "ok" && kittyView.text() !== root.kittyWanted)
                kittyView.setText(root.kittyWanted)
            if (root.kittyAgain) {
                root.kittyAgain = false
                root.writeKitty()
            }
        }
    }
    FileView {
        id: kittyView
        path: root.kittyFile
        printErrors: false
        atomicWrites: true
        onLoaded: {
            root.kittyLoaded = true
            root.writeKitty()
        }
        onLoadFailed: {
            root.kittyLoaded = true
            root.writeKitty()
        }
    }

    // ── btop's colors (settings/btop.js) ──
    // ~/.config/btop/themes/dotfiles.theme, the color_theme of btop.conf:
    // written like Kitty's cores.conf (only when its text changes, atomic,
    // after the same folder check; the themes subfolder is made by the
    // FileView inside a checked btop folder). btop reads it when it opens.
    readonly property string btopDir: `${Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config"}/btop`
    readonly property string btopFile: `${btopDir}/themes/dotfiles.theme`
    property string btopWanted: ""
    property bool btopLoaded: false
    property bool btopAgain: false
    function applyBtop(colors) {
        const r = colors.roles, n = colors.named
        // (a color that does not pass keeps the file as it was)
        try {
            btopWanted = Btop.themeText({
                bgHard: r.bgHard, bg1: r.bg1, bg2: r.bg2, line: colors.line, highlight: colors.highlight,
                fg: r.fg, fg4: r.fg4, gray: r.gray,
                red: n.red, green: n.green, yellow: n.yellow, orange: n.orange, blue: n.blue,
                purple: n.purple, aqua: n.aqua, accentLight: colors.accentLight
            })
        } catch (e) {
            return
        }
        writeBtop()
    }
    function writeBtop() {
        // Never with the screen locked (the write waits for the next change)
        if (!btopLoaded || locked || btopWanted === "" || btopView.text() === btopWanted)
            return
        if (btopCheck.running) {
            btopAgain = true
            return
        }
        btopCheck.running = true
    }
    Process {
        id: btopCheck
        command: ["sh", "-c", root.configDirScript, "sh", root.btopDir, Quickshell.shellPath("."), "common/.config/btop", "themes"]
        stdout: StdioCollector {
            id: btopCheckOut
        }
        onExited: code => {
            if (code === 0 && !root.locked && btopCheckOut.text.trim() === "ok" && btopView.text() !== root.btopWanted)
                btopView.setText(root.btopWanted)
            if (root.btopAgain) {
                root.btopAgain = false
                root.writeBtop()
            }
        }
    }
    FileView {
        id: btopView
        path: root.btopFile
        printErrors: false
        atomicWrites: true
        onLoaded: {
            root.btopLoaded = true
            root.writeBtop()
        }
        onLoadFailed: {
            root.btopLoaded = true
            root.writeBtop()
        }
    }

    // ── lazygit's and delta's colors (settings/lazygit.js) ──
    // ~/.config/lazygit/tema.yml (read after the repo's config.yml) and
    // delta.gitconfig (lazygit's diff renderer points delta at it), written
    // like Kitty's cores.conf: only when the text changes, atomic, and only
    // into lazygit's own folder after the same check (stow's link to the
    // repo's common/.config/lazygit, or the user's folder). lazygit reads
    // them when it opens.
    readonly property string lazygitDir: `${Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config"}/lazygit`
    property string lazygitTheme: ""
    property string lazygitDelta: ""
    property bool lazygitThemeLoaded: false
    property bool lazygitDeltaLoaded: false
    property bool lazygitAgain: false
    function applyLazygit(colors) {
        const r = colors.roles, n = colors.named
        const own = {
            bgHard: r.bgHard, bg1: r.bg1, bg2: r.bg2, fg: r.fg, line: colors.line, rowFill: colors.rowFill,
            gray: r.gray, red: n.red, green: n.green, yellow: n.yellow, blue: n.blue, aqua: n.aqua,
            accentLight: colors.accentLight
        }
        try {
            lazygitTheme = Lazygit.themeYaml(own)
            lazygitDelta = Lazygit.deltaConf(own, syntaxTheme)
        } catch (e) {
            return
        }
        writeLazygit()
    }
    function writeLazygit() {
        // Never with the screen locked (written again at unlocking)
        if (!lazygitThemeLoaded || !lazygitDeltaLoaded || locked || lazygitTheme === "" || lazygitDelta === "")
            return
        if (lazygitThemeView.text() === lazygitTheme && lazygitDeltaView.text() === lazygitDelta)
            return
        if (lazygitCheck.running) {
            lazygitAgain = true
            return
        }
        lazygitCheck.running = true
    }
    Process {
        id: lazygitCheck
        command: ["sh", "-c", root.configDirScript, "sh", root.lazygitDir, Quickshell.shellPath("."), "common/.config/lazygit", ""]
        stdout: StdioCollector {
            id: lazygitCheckOut
        }
        onExited: code => {
            if (code === 0 && !root.locked && lazygitCheckOut.text.trim() === "ok") {
                if (lazygitThemeView.text() !== root.lazygitTheme)
                    lazygitThemeView.setText(root.lazygitTheme)
                if (lazygitDeltaView.text() !== root.lazygitDelta)
                    lazygitDeltaView.setText(root.lazygitDelta)
            }
            if (root.lazygitAgain) {
                root.lazygitAgain = false
                root.writeLazygit()
            }
        }
    }
    FileView {
        id: lazygitThemeView
        path: `${root.lazygitDir}/tema.yml`
        printErrors: false
        atomicWrites: true
        onLoaded: {
            root.lazygitThemeLoaded = true
            root.writeLazygit()
        }
        onLoadFailed: {
            root.lazygitThemeLoaded = true
            root.writeLazygit()
        }
    }
    FileView {
        id: lazygitDeltaView
        path: `${root.lazygitDir}/delta.gitconfig`
        printErrors: false
        atomicWrites: true
        onLoaded: {
            root.lazygitDeltaLoaded = true
            root.writeLazygit()
        }
        onLoadFailed: {
            root.lazygitDeltaLoaded = true
            root.writeLazygit()
        }
    }

    // ── The clipboard history's size (Configurações → Captura e clipboard) ──
    // cliphist reads ~/.config/cliphist/config ("max-items N"): a number of
    // the schema only, written when it changes; the folder is made 700 first
    readonly property string cliphistDir: `${Quickshell.env("HOME")}/.config/cliphist`
    property string cliphistWanted: ""
    function applyClipboard() {
        if (!SettingsStore.ready)
            return
        const n = SettingsStore.get("clipHistory")
        if (!Number.isInteger(n) || n < 20 || n > 500)
            return
        const text = `max-items ${n}\n`
        if (text === cliphistWanted)
            return
        cliphistWanted = text
        Quickshell.execDetached(["mkdir", "-p", "-m", "700", "--", cliphistDir])
        cliphistTimer.restart()
    }
    Timer {
        id: cliphistTimer
        interval: 300
        onTriggered: {
            if (cliphistView.text() !== root.cliphistWanted)
                cliphistView.setText(root.cliphistWanted)
        }
    }
    FileView {
        id: cliphistView
        path: `${root.cliphistDir}/config`
        printErrors: false
        atomicWrites: true
        // The folder may not be there yet the first time: once more, later
        onSaveFailed: cliphistRetry.restart()
    }
    Timer {
        id: cliphistRetry
        interval: 1000
        onTriggered: cliphistView.setText(root.cliphistWanted)
    }

    // The cursor now: Hyprland's and the GTK apps'. Only a theme this machine
    // has (SystemLists) and a size of the schema; argument lists only
    // ── GTK by the flavor ──
    // The three GTK settings as they are now (read once at the start), and
    // set only where the flavor's differs: opening the shell writes nothing
    // when the machine already has them; never with the screen locked
    // (what was set is read back before it counts: a gsettings that failed
    // is tried again at the next change)
    property var gtkNow: ({})
    property bool gtkRead: false
    property bool gtkAgain: false
    function applyGtk(colors) {
        if (!gtkRead || locked || colors === null)
            return
        if (gtkWriter.running || gtkReader.running) {
            gtkAgain = true
            return
        }
        const want = Appearance.gtkLook(colors.escuro)
        const pairs = Object.keys(want).filter(k => gtkNow[k] !== want[k]).map(k => k + "=" + want[k])
        if (pairs.length === 0)
            return
        gtkWriter.command = ["sh", "-c", 'for kv; do gsettings set org.gnome.desktop.interface "${kv%%=*}" "${kv#*=}"; done',
                             "sh"].concat(pairs)
        gtkWriter.running = true
    }
    Process {
        id: gtkWriter
        onExited: gtkReader.running = true
    }
    Process {
        id: gtkReader
        running: true
        command: ["sh", "-c", "for k in gtk-theme color-scheme icon-theme; do printf '%s=' \"$k\"; gsettings get org.gnome.desktop.interface \"$k\"; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const now = {}
                for (const line of text.split("\n")) {
                    const m = /^(gtk-theme|color-scheme|icon-theme)='([A-Za-z0-9-]*)'$/.exec(line.trim())
                    if (m)
                        now[m[1]] = m[2]
                }
                root.gtkNow = now
                // (the first read applies the flavor; a read after a write
                // only when something changed meanwhile, never in a loop)
                const first = !root.gtkRead
                root.gtkRead = true
                if (first || root.gtkAgain) {
                    root.gtkAgain = false
                    root.applyGtk(root.themeColors(SettingsStore.values))
                }
            }
        }
    }

    // ── GTK's colors for the OLED material (settings/gtkcss.js) ──
    // gtk-4.0/gtk.css and gtk-3.0/gtk.css under the config home, one after the
    // other by a fixed script that checks the folder, never touches a file that is
    // not the shell's own (gtkForeign says one was found) and writes only when the
    // text changes. GTK reads them when an app opens: apps already open do not
    // change. Never with the screen locked (written again at unlocking).
    readonly property string gtkConfigHome: Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config"
    property var gtkJobs: []
    property int gtkIndex: 0
    property string gtkText: ""
    property bool gtkForeign: false
    property bool gtkSawForeign: false
    property bool gtkCssAgain: false
    function applyGtkCss(colors) {
        if (colors === null)
            return
        const active = Materials.isOled(colors)
        try {
            const c = { bgHard: colors.roles.bgHard, bg1: colors.roles.bg1, fg: colors.roles.fg, line: colors.line }
            gtkJobs = Gtkcss.FILES.map(f => ({ dir: `${gtkConfigHome}/${f.dir}`, rel: f.rel, active: active,
                                               text: active ? Gtkcss.cssText(c, f.kind) : Gtkcss.markerOnly() }))
        } catch (e) {
            return
        }
        writeGtkCss()
    }
    function writeGtkCss() {
        if (locked || gtkJobs.length === 0)
            return
        if (gtkCss.running) {
            gtkCssAgain = true
            return
        }
        gtkIndex = 0
        gtkSawForeign = false
        gtkRun()
    }
    function gtkRun() {
        const job = gtkJobs[gtkIndex]
        gtkText = job.text
        gtkCss.command = ["sh", "-c", Gtkcss.SCRIPT, "sh", job.dir, Quickshell.shellPath("."), job.rel,
                          job.active ? "1" : "0", Gtkcss.MARKER]
        gtkCss.stdinEnabled = true
        gtkCss.running = true
    }
    Process {
        id: gtkCss
        // The text goes in by stdin, never as an argument; its error output is
        // dropped, never left for the log
        stderr: StdioCollector {}
        onRunningChanged: {
            if (running) {
                write(root.gtkText)
                stdinEnabled = false
            }
        }
        onExited: code => {
            if (code === 20)
                root.gtkSawForeign = true
            else if (code !== 0 && code !== 21)
                root.failed("material", "Não deu para gravar as cores do GTK")
            if (root.gtkIndex + 1 < root.gtkJobs.length && !root.locked) {
                root.gtkIndex += 1
                root.gtkRun()
                return
            }
            root.gtkForeign = root.gtkSawForeign
            if (root.gtkCssAgain) {
                root.gtkCssAgain = false
                root.writeGtkCss()
            }
        }
    }

    function applyCursor() {
        // (with the screen locked it waits: applied again at unlocking)
        if (locked)
            return
        const theme = SettingsStore.get("cursorTheme")
        const size = SettingsStore.get("cursorSize")
        if (!SystemLists.has("cursorThemes", theme) || !Schema.KEYS.cursorSize.options.some(o => o.value === size))
            return
        Quickshell.execDetached(["hyprctl", "setcursor", theme, String(size)])
        Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.interface", "cursor-theme", theme])
        Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.interface", "cursor-size", String(size)])
    }
}
