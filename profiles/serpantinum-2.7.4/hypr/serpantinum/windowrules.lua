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
