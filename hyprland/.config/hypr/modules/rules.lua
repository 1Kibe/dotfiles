-- Windows that float: tools opened by keybinds, dialogs and pickers.
hl.window_rule({
  name = "float-btop",
  match = { class = "^(btop)$" },
  float = true,
  size = { "monitor_w * 0.6", "monitor_h * 0.65" },
  center = true,
})
hl.window_rule({
  name = "float-hypr-atalhos",
  match = { class = "^(hypr-atalhos)$" },
  float = true,
  size = { "monitor_w * 0.55", "monitor_h * 0.75" },
  center = true,
})
-- The system's file chooser (the portal's, for any app: the wallpaper's
-- Escolher arquivo… among them): floating in the middle, not the whole screen
hl.window_rule({
  name = "float-file-chooser",
  match = { class = "^(xdg-desktop-portal-gtk)$" },
  float = true,
  size = { "monitor_w * 0.6", "monitor_h * 0.7" },
  center = true,
})
hl.window_rule({
  name = "float-qalculate",
  match = { class = "^(qalculate-gtk)$" },
  float = true,
  center = true,
})
-- The control center's terminal (hypr-atualizar, hypr-tailscale): its own
-- special workspace, shown over the current one on the focused monitor,
-- never in a numbered workspace; it goes away with the window.
hl.window_rule({
  name = "central-terminal",
  match = { class = "^(qs-central)$" },
  workspace = "special:central",
  float = true,
  size = { "monitor_w * 0.55", "monitor_h * 0.6" },
  center = true,
})
hl.window_rule({
  name = "float-nmtui",
  match = { class = "^(nmtui)$" },
  float = true,
  size = { "monitor_w * 0.5", "monitor_h * 0.6" },
  center = true,
})
hl.window_rule({
  name = "float-bluetui",
  match = { class = "^(bluetui)$" },
  float = true,
  size = { "monitor_w * 0.5", "monitor_h * 0.6" },
  center = true,
})
hl.window_rule({
  name = "float-nm-connection-editor",
  match = { class = "^(nm-connection-editor)$" },
  float = true,
  size = { "monitor_w * 0.6", "monitor_h * 0.7" },
  center = true,
})
hl.window_rule({
  name = "float-polkit",
  match = { class = "^(hyprpolkitagent)$" },
  float = true,
  center = true,
})
hl.window_rule({
  name = "float-file-picker",
  match = { class = "^(xdg-desktop-portal-gtk)$" },
  float = true,
  center = true,
})
hl.window_rule({
  name = "float-pavucontrol",
  match = { class = "^(org.pulseaudio.pavucontrol)$" },
  float = true,
})

-- From Hyprland's example config: apps can't maximize themselves (tiling
-- decides), and XWayland drag helpers don't take focus
hl.window_rule({
  name = "suppress-maximize-events",
  match = { class = ".*" },
  suppress_event = "maximize",
})
hl.window_rule({
  name = "fix-xwayland-drags",
  match = { class = "^$", title = "^$", xwayland = true, float = true, fullscreen = false, pin = false },
  no_focus = true,
})

-- Glass bar: Hyprland blurs what is behind the Quickshell bar and its
-- tooltips; fully transparent pixels between the islands stay sharp.
hl.layer_rule({
  name = "glass-quickshell-bar",
  match = { namespace = "^(quickshell-bar)$" },
  blur = true,
  blur_popups = true,
  ignore_alpha = 0.1,
  -- The frame grows and shrinks with its panels and animates them itself;
  -- Hyprland's layer animation would stretch the bar over that
  no_anim = true,
})
-- Screen capture: its own animations only. Without this, Hyprland's fade
-- of the closing countdown could still be on screen when the frame is taken
hl.layer_rule({
  name = "capture-no-anim",
  match = { namespace = "^(quickshell-capture.*)$" },
  no_anim = true,
})

-- The frozen frame of a change of profile or theme (wallpaper/SwapFrames):
-- its own transition only; Hyprland's fade would show the frame arriving
hl.layer_rule({
  name = "swap-no-anim",
  match = { namespace = "^(quickshell-swap)$" },
  no_anim = true,
})

-- Super+T's carousel (profiles/ProfileOverlay): the desktop blurred behind
-- its dark veil, its own fade only; its notice, its own fade only
hl.layer_rule({
  name = "profiles-blur",
  match = { namespace = "^(quickshell-profiles)$" },
  blur = true,
  no_anim = true,
})
hl.layer_rule({
  name = "profiles-toast-no-anim",
  match = { namespace = "^(quickshell-profiles-toast)$" },
  no_anim = true,
})

-- The volume and brightness notice (osd/Osd.qml): its own fade only
hl.layer_rule({
  name = "osd-no-anim",
  match = { namespace = "^(quickshell-osd)$" },
  no_anim = true,
})

-- The Quickshell wallpaper (wallpaper/Wallpaper.qml) is just there: no
-- slide or fade when the session starts or a monitor is plugged in
hl.layer_rule({
  name = "wallpaper-no-anim",
  match = { namespace = "^(quickshell-wallpaper)$" },
  no_anim = true,
})
