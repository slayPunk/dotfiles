local function watchDisplays()
  hl.exec_cmd('python3 "$HOME/.local/share/serpantinum/current/src/scripts/display-mode.py" --watch')
end

hl.on("hyprland.start", function()
  hl.exec_cmd("$HOME/.local/bin/serpantinum-session")
  watchDisplays()
end)

-- A nonblocking process lock makes this safe after a manual restart or reload.
hl.on("config.reloaded", function()
  if hl.get_active_monitor() then watchDisplays() end
end)
