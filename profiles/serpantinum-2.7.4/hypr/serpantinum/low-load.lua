-- One flag per compositor session. QuickShell watches it; neither side polls.
local runtime = os.getenv("XDG_RUNTIME_DIR")
local signature = os.getenv("HYPRLAND_INSTANCE_SIGNATURE")
local flag = runtime and signature and (runtime .. "/hypr/" .. signature .. "/low-load")
local effects = { "blur", "glow", "shadow", "wobble" }
local previous

-- Only modify options that can be read and restored on this compositor.
local function options(saved)
    local function effect(key, prior)
        local ok, value = pcall(hl.get_config, key .. ".enabled")
        if not ok or type(value) ~= "boolean" then return nil end
        if saved then return prior end
        return { enabled = value }
    end
    local decoration = {}
    for _, name in ipairs(effects) do
        decoration[name] = effect("decoration." .. name, saved and saved.decoration[name])
    end
    return { animations = effect("animations", saved and saved.animations), decoration = decoration }
end

local function disable(before)
    local decoration = {}
    for name in pairs(before.decoration) do decoration[name] = { enabled = false } end
    return { animations = before.animations and { enabled = false }, decoration = decoration }
end

local function publish(active)
    if not flag then return false end
    local temp = flag .. ".tmp"
    local file = io.open(temp, "w")
    if not file then return false end
    local written = file:write(active and "on\n" or "off\n")
    if file:close() and written and os.rename(temp, flag) then return true end
    os.remove(temp)
    return false
end

-- Loaded after window-overrides.lua: a reload picks up the latest saved preferences.
local file = flag and io.open(flag, "r")
if file then
    local active = file:read("*l") == "on"
    file:close()
    if active then
        previous = options()
        hl.config(disable(previous))
    end
end

local function toggle(silent)
    local entering = previous == nil
    local before = options()
    hl.config(entering and disable(before) or options(previous))
    if not publish(entering) then
        hl.config(before)
        hl.exec_cmd("notify-send 'Не удалось переключить режим низкой нагрузки'")
        return
    end
    previous = entering and before or nil
    if not silent then
        hl.exec_cmd(entering and "notify-send 'Низкая нагрузка включена'" or "notify-send 'Низкая нагрузка выключена'")
    end
end

hl.bind((_G.mainMod or "SUPER") .. " + G", function() toggle(false) end)
return toggle
