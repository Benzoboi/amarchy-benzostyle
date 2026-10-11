-- Extra autostart processes.
-- o.launch_on_start("my-service")

-- Load Hyprland plugins (hyprbars title bars).
o.exec_on_start("hyprctl plugin load " .. os.getenv("HOME") .. "/.local/lib/hyprland/hyprbars.so")

-- Windows-style snapping (configured in winsnap.lua).
o.exec_on_start("hyprctl plugin load " .. os.getenv("HOME") .. "/.local/lib/hyprland/winsnap.so")
