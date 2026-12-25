-- Only read data here: switching outputs must never rewrite Lua source.
local function read(path)
  local file = io.open(path, "r")
  if not file then return "" end
  local data = file:read("*a")
  file:close()
  return data or ""
end

local runtime = os.getenv("QS_RUN_DIR") or ((os.getenv("XDG_RUNTIME_DIR") or "") .. "/serpantinum")
local status = read(runtime .. "/display-mode.json")
local modeKey = '"mode"%s*:%s*"(%a+)"'
local mode = status:match(modeKey) or read(os.getenv("HOME") .. "/.config/hypr/display-mode.json"):match(modeKey) or "mirror"
local laptop = { output = "eDP-1", mode = "1920x1200@165", position = "0x0", scale = 1.0 }
local hdmi = { output = "HDMI-A-1", mode = "preferred", position = "auto-right", scale = 1.0, mirror = "" }

-- Never turn off the laptop on the strength of a stale status file alone.
local connector = status:match('"connector"%s*:%s*"(card%d+%-HDMI%-A%-1)"')
if mode == "tv" and connector and read("/sys/class/drm/" .. connector .. "/status"):match("^connected") then
  laptop = { output = "eDP-1", disabled = true }
elseif mode == "laptop" then
  hdmi = { output = "HDMI-A-1", disabled = true }
elseif mode == "mirror" then
  hdmi.mirror = "eDP-1"
end

hl.monitor(laptop)
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1.0 })
hl.monitor(hdmi)
