local nativeOpen = io.open
local status, connected
io.open = function(path, mode)
  if path == os.getenv('QS_RUN_DIR') .. '/display-mode.json' then
    return {read = function() return status end, close = function() end}
  elseif path == '/sys/class/drm/card0-HDMI-A-1/status' then
    return {read = function() return connected and 'connected\n' or 'disconnected\n' end, close = function() end}
  end
  return nativeOpen(path, mode)
end
for _, mode in ipairs({'extend','mirror','laptop','tv'}) do
  for _, plugged in ipairs({true,false}) do
    connected = plugged
    status = string.format('{"mode":"%s","connected":true,"connector":"card0-HDMI-A-1"}', mode)
    local monitors = {}
    hl = {monitor = function(m) monitors[m.output] = m end}
    dofile('serpantinum/monitors.lua')
    local laptop, hdmi = monitors['eDP-1'], monitors['HDMI-A-1']
    assert((laptop.disabled == true) == (mode == 'tv' and plugged))
    assert((hdmi.disabled == true) == (mode == 'laptop'))
    assert((hdmi.mirror == 'eDP-1') == (mode == 'mirror'))
  end
end
io.open = nativeOpen

local binds, calls, device = {}, {}, nil
local dispatchers = {__index = function(_, k) return function(arg) return {k, arg} end end}
local function group() return setmetatable({}, dispatchers) end
hl = {
  dsp = setmetatable({window = group(), workspace = group()}, dispatchers),
  gesture = function() end, exec_cmd = function() end,
  dispatch = function(action) table.insert(calls, action) end,
  get_devices = function() return {{type='pointer', name='imps/2-generic-wheel-mouse'}} end,
  device = function(spec) device = spec.enabled end,
  bind = function(key, action, options)
    assert(not binds[key], key)
    if key:match('Print$') then assert(not (options and options.locked)) end
    binds[key] = action
  end,
}
dofile('serpantinum/keybinds.lua')
for i = 1, 10 do
  for _, mod in ipairs({'', 'SHIFT + '}) do
    calls = {}
    binds['SUPER + ' .. mod .. (i % 10)]()
    assert(calls[1][1] == (mod == '' and 'focus' or 'move') and calls[1][2].workspace == i)
    assert(calls[2][2] == 'serpantinum:closePanels')
  end
end
binds['SUPER + F7']()
assert(device == false)
binds, device = {}, nil
dofile('serpantinum/keybinds.lua')
assert(device == false)
binds['SUPER + F7']()
assert(device == true)
