-- Laptop configuration; Serpantinum manages window-overrides.lua.
require("serpantinum/variables")
require("serpantinum/env")
require("serpantinum/monitors")
require("serpantinum/settings")
require("serpantinum/keybinds")
require("serpantinum/windowrules")
require("serpantinum/autostart")

-- Window appearance managed from Serpantinum Settings > Windows.
dofile(os.getenv("HOME") .. "/.config/hypr/serpantinum/window-overrides.lua")
require("serpantinum/low-load")
