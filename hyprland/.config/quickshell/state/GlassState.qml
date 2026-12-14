pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// What the glass material needs once for every screen (bar/FrameGlass): the
// compiled shader, whether this session draws without a GPU, and why a
// screen shows the frosted fill instead, for the page. It writes nothing; the
// one process it runs is the fixed check of the compiled file (below).
//
// The shader is shaders/liquid.frag, compiled by install.sh into a file that
// carries the source's own hash in its name. The hash only names the version
// of the source: it does not prove what is inside the compiled file, which is
// why the file is checked before the shader is given it. Without it, or with
// any doubt, the glass stays frosted.
Singleton {
    id: root

    readonly property string folder: Quickshell.shellPath("shaders")
    // The source's hash, the first 12 hex digits of its md5 ("": not read)
    property string build: ""
    // The compiled shader (a file URL), or "" while there is none
    property string shader: ""
    // Whether the source was read (or could not be), and whether the compiled
    // file was checked, in any outcome: until both, the glass cannot say
    // whether it can be drawn, and a change of profile waits for it
    property bool sourceRead: false
    property bool fileChecked: false
    readonly property bool pending: !sourceRead || (build !== "" && !fileChecked)

    // Drawing on the CPU (how the VM can run): the glass would be drawn far
    // too slowly. LIBGL_ALWAYS_SOFTWARE counts with any value but empty, 0,
    // false, no or off; so does a software driver named by GALLIUM_DRIVER or
    // MESA_LOADER_DRIVER_OVERRIDE. DOTFILES_GLASS_SOFTWARE, exactly "1", draws
    // it anyway, only to look at it: it never comes from a profile, an IPC, the
    // settings or local.lua.example
    readonly property bool softwareGl: {
        const flag = (Quickshell.env("LIBGL_ALWAYS_SOFTWARE") ?? "").toLowerCase()
        const named = v => ["llvmpipe", "softpipe", "swrast", "lavapipe"].includes((v ?? "").toLowerCase())
        const on = !["", "0", "false", "no", "off"].includes(flag)
            || named(Quickshell.env("GALLIUM_DRIVER")) || named(Quickshell.env("MESA_LOADER_DRIVER_OVERRIDE"))
        return on && Quickshell.env("DOTFILES_GLASS_SOFTWARE") !== "1"
    }

    function fileUrl(path) {
        return "file://" + path.split("/").map(encodeURIComponent).join("/")
    }
    FileView {
        path: `${root.folder}/liquid.frag`
        printErrors: false
        onLoaded: {
            root.build = Qt.md5(text()).slice(0, 12)
            root.sourceRead = true
        }
        onLoadFailed: root.sourceRead = true
    }
    FileView {
        id: compiled
        path: root.build === "" ? "" : `${root.folder}/liquid.${root.build}.frag.qsb`
        printErrors: false
        onLoaded: root.check(path)
        onLoadFailed: {
            root.fileChecked = true
            if (root.build !== "")
                console.warn("GlassState: o shader do vidro não está compilado (./install.sh link), fica o vidro fosco")
        }
    }

    // The compiled file as the shader takes it: an ordinary file (not a link),
    // the user's own, not writable by the group or others, up to 1 MiB. A fixed
    // list of arguments, no shell; any doubt, or no answer in a second, leaves
    // the glass frosted. The shader is only set after this passes
    function check(path) {
        inspect.expected = path
        inspect.command = ["/usr/bin/find", path, "-maxdepth", "0", "-type", "f", "-user", Quickshell.env("USER") ?? "",
                           "!", "-perm", "/022", "-size", "-1048577c", "-print"]
        limit.restart()
        inspect.running = true
    }
    Process {
        id: inspect
        property string expected: ""
        stdout: StdioCollector {
            onStreamFinished: {
                // (an answer that comes after the limit is not used)
                if (!limit.running)
                    return
                limit.stop()
                if (text === inspect.expected + "\n" && root.shader === "")
                    root.shader = root.fileUrl(inspect.expected)
                root.fileChecked = true
            }
        }
    }
    Timer {
        id: limit
        interval: 1000
        onTriggered: {
            inspect.running = false
            root.fileChecked = true
        }
    }

    // ── Why a screen is frosted ("gpu", "shader" or "picture"; "": it is not) ──
    property var reasons: ({})
    function report(monitor, reason) {
        if (monitor === "" || (reasons[monitor] ?? "") === reason)
            return
        const m = Object.assign({}, reasons)
        if (reason !== "")
            m[monitor] = reason
        else
            delete m[monitor]
        reasons = m
    }
    // The first that applies to any screen, in this order
    readonly property string reason: {
        const all = Object.keys(reasons).map(k => reasons[k])
        return ["gpu", "shader", "picture"].find(r => all.includes(r)) ?? ""
    }
}
