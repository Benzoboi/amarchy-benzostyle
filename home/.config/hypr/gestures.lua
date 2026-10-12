-- Touchpad gestures like a Windows precision touchpad.
--   3 fingers up         task view
--   3 fingers down       show the desktop (again: the windows come back)
--   3 fingers left/right switch to the previous / next app (like Alt+Tab)
--   4 fingers left/right switch virtual desktops (follows the fingers)
--   4 fingers up / down  task view / show the desktop

local function task_view()
  benzo_leave_fullscreen_game()
  hl.exec_cmd("omarchy-shell -q benzodock taskView")
end

for _, fingers in ipairs({ 3, 4 }) do
  hl.gesture({ fingers = fingers, direction = "up", action = task_view })
  hl.gesture({ fingers = fingers, direction = "down", action = function() benzo_show_desktop() end })
end

hl.gesture({ fingers = 3, direction = "right", action = function() benzo_alttab_step(1) end })
hl.gesture({ fingers = 3, direction = "left", action = function() benzo_alttab_step(-1) end })
hl.gesture({ fingers = 4, direction = "horizontal", action = "workspace" })
