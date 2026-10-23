-- Windows-style window snapping (winsnap plugin, loaded in autostart.lua;
-- source in ~/.local/src/winsnap, rebuild with `make install` there).
--   Drag a window to the top edge        -> maximize
--   Drag it to the left / right edge     -> half of the screen
--   Drag it into a corner                -> quarter of the screen
--   Drag a snapped window away           -> it gets its old size back
--   SUPER + arrows                       -> snap like Win + arrows
--                                           (Down on a normal window minimizes)
--   SUPER + SHIFT + Left / Right         -> to the next monitor
if hl.plugin.winsnap ~= nil then
  -- An app's own maximize button goes through winsnap (covers the bars,
  -- square corners), so Hyprland must not handle the request itself.
  o.window(".*", { suppress_event = "maximize" })

  local function snap(dir)
    return function()
      if hl.plugin.winsnap.key(dir) == "minimize" then
        benzo_minimize("")
      end
    end
  end

  for _, key in ipairs({ "LEFT", "RIGHT", "UP", "DOWN" }) do
    hl.unbind("SUPER + " .. key)
    o.bind("SUPER + " .. key, "Snap window " .. key:lower(), snap(key:lower()))
  end

  -- Win+Shift+Left/Right: the window to the next monitor, like Windows (it
  -- stays maximized / snapped). Omarchy had window swapping (tiling) here.
  if hl.plugin.winsnap.move_monitor ~= nil then
    for _, key in ipairs({ "LEFT", "RIGHT" }) do
      hl.unbind("SUPER + SHIFT + " .. key)
      o.bind("SUPER + SHIFT + " .. key, "Move window to the " .. key:lower() .. " monitor", function()
        hl.plugin.winsnap.move_monitor(key:lower())
      end)
    end
  end
end
