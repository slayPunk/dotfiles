hl.window_rule({
  name = "suppress-maximize-events", match = { class = ".*" }, suppress_event = "maximize",
})
hl.window_rule({
  name = "fix-xwayland-drags",
  match = { class = "^$", title = "^$", xwayland = true, float = true, fullscreen = false, pin = false },
  no_focus = true,
})

-- Fullscreen rendering for Assetto Corsa; CM keeps its normal window.
hl.window_rule({
  name = "assetto-corsa-fullscreen",
  match = { class = "^steam_app_244210$", title = "^Assetto Corsa$" },
  fullscreen = true,
})

-- ChatGPT pet: its transparent floating Wayland overlay must remain transparent.
hl.window_rule({
  name = "chatgpt-pet-overlay",
  match = { class = "^chatgpt$", title = "^ChatGPT$", float = true, xwayland = false },
  no_blur = true,
  no_glow = true,
  no_shadow = true,
  no_dim = true,
  rounding = 0,
  border_size = 0,
})

-- GAMMA uses the full monitor, with the mode's temporary adaptive sync.
hl.window_rule({
  name = "gamma-fullscreen",
  match = { class = "^steam_app_default$", title = "^S[.]T[.]A[.]L[.]K[.]E[.]R[.]: Anomaly$" },
  fullscreen = true,
})

-- Read-only shortcut reference is an independent floating dialog.
hl.window_rule({
  name = "hotkey-reference",
  match = { class = "^hyprland-hotkeys$" },
  float = true,
  center = true,
})
