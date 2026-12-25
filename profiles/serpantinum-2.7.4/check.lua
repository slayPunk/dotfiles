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

-- Each possible combination must round-trip, including previously disabled effects.
local names = {'blur','glow','shadow','wobble'}
local state
hl.get_config = function(key) return state[key] end
hl.config = function(config)
  if config.animations then state['animations.enabled'] = config.animations.enabled end
  for name, option in pairs(config.decoration) do state['decoration.' .. name .. '.enabled'] = option.enabled end
end
local function loadMode()
  binds['SUPER + G'] = nil
  dofile('serpantinum/low-load.lua')
  return assert(binds['SUPER + G'])
end
local function settings(bits)
  local result = {['animations.enabled'] = bits & 1 ~= 0}
  for i, name in ipairs(names) do result['decoration.' .. name .. '.enabled'] = bits & (1 << i) ~= 0 end
  return result
end
local function verify(bits)
  for key, value in pairs(settings(bits)) do assert(state[key] == value, key) end
end
for bits = 0, 31 do
  state = settings(bits)
  local toggle = loadMode()
  verify(bits)
  toggle(); verify(0)
  toggle(); verify(bits)
end
state = settings(31)
loadMode()(); verify(0)
state = settings(13)
local toggle = loadMode()
verify(0)
local rename = os.rename
os.rename = function() return nil end
toggle(); verify(0)
os.rename = rename
toggle(); verify(13)
toggle(); verify(0)
state = settings(31)
hl.get_config = function(key)
  if key == 'decoration.glow.enabled' then return nil end
  if key == 'decoration.wobble.enabled' then error('not supported') end
  return state[key]
end
toggle = loadMode()
verify(20)
toggle(); verify(31)
local flag = assert(io.open(os.getenv('XDG_RUNTIME_DIR') .. '/hypr/test/low-load'))
assert(flag:read('*l') == 'off')
flag:close()
binds['SUPER + G'] = nil
local silent = dofile('serpantinum/low-load.lua')
local notifications = 0
hl.exec_cmd = function() notifications = notifications + 1 end
silent(true); verify(20); assert(notifications == 0)
binds['SUPER + G'](); verify(31); assert(notifications == 1)
print('OK: 32 effect combinations, reload, failed write, unavailable options and silent toggle')
