-- Config for the nested test compositor (tests/wm/run.sh). Loads the real
-- user config, but nothing from the session autostart (no second shell,
-- no idle daemon...), and two nested 1920x1080 monitors (WAYLAND-1, WAYLAND-2)
-- like the real ones.
local real_on = hl.on
hl.on = function(event, fn, ...)
  if event == "hyprland.start" then
    return
  end
  return real_on(event, fn, ...)
end

dofile((os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/default/hypr/bootstrap.lua")
require("default.hypr.omarchy")
-- the window-management modules under test come from tests/wm/stage first
package.path = os.getenv("WMTEST_STAGE") .. "/?.lua;" .. package.path
-- Omarchy puts its bin dir first in PATH: the shell stub must win over the
-- real omarchy-shell, or the test would drive the real dock.
hl.env("PATH", os.getenv("WMTEST_STUBS") .. ":" .. (os.getenv("PATH") or ""))
require("hypr.input")
require("hypr.bindings")
require("hypr.looknfeel")
require("hypr.titlebars")
require("hypr.windows-style")
require("hypr.window-memory")
require("hypr.minimize-anim")
require("hypr.winsnap")
require("hypr.alttab")
require("hypr.windows-keys")
require("hypr.gestures")

-- the dock doesn't reserve its strip (windows may go behind it, down to the
-- bottom edge); WMTEST_DOCK=60 tests the old reserved strip
DOCK = tonumber(os.getenv("WMTEST_DOCK") or "0")
hl.monitor({ output = "WAYLAND-1", mode = "1920x1080@60", position = "0x0", scale = 1, reserved = { bottom = DOCK } })
hl.monitor({ output = "WAYLAND-2", mode = "1920x1080@60", position = "1920x0", scale = 1, reserved = { bottom = DOCK } })
hl.config({ misc = { disable_hyprland_logo = true, disable_splash_rendering = true }, debug = { disable_logs = false } })
-- wtype sends its own keymap: match binds by its keysyms, not by key position
hl.config({ input = { resolve_binds_by_sym = true } })
