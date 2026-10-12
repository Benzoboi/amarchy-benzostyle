-- Windows keyboard shortcuts.
--   Win (on its own)   start menu (benzo.dock)
--   Win+V              clipboard history
--   Win+Shift+S        screenshot of a region (snipping)
--   Win+E              file manager
--   Ctrl+Shift+Esc     task manager (Mission Center)
--   Win+Tab            task view
--   Win+N              notifications + calendar

-- Over a fullscreen game these panels first send the game down to the dock
-- (benzo_leave_fullscreen_game in windows-style.lua), like on Windows.
local LEAVE_GAME = "hyprctl repl 'benzo_leave_fullscreen_game()' >/dev/null; "

-- Win tapped alone: Hyprland fires this on release only when no other key
-- was pressed with it, so Win+<key> shortcuts keep working.
o.bind("SUPER + SUPER_L", "Start menu", LEAVE_GAME .. "omarchy-shell -q benzodock startMenu", { release = true })

hl.unbind("SUPER + V")
o.bind("SUPER + V", "Clipboard history", LEAVE_GAME .. "omarchy-shell shell toggle omarchy.clipboard")

hl.unbind("SUPER + SHIFT + S")
o.bind("SUPER + SHIFT + S", "Snip a region", "omarchy-capture-screenshot region")

hl.unbind("SUPER + E")
o.bind("SUPER + E", "File manager", "uwsm-app -- nautilus --new-window")

o.bind("CTRL + SHIFT + ESCAPE", "Task manager", "uwsm-app -- missioncenter")

-- Win+Tab: Task View (windows of this desktop, all desktops)
hl.unbind("SUPER + TAB")
o.bind("SUPER + TAB", "Task view", LEAVE_GAME .. "omarchy-shell -q benzodock taskView")

-- Win+N: notifications and the calendar, like the Windows 11 notification center
hl.unbind("SUPER + N")
o.bind("SUPER + N", "Notification center", LEAVE_GAME .. "omarchy-shell notifications showHistory; omarchy-shell omarchy.clock open")

-- Win+L: lock the screen (Omarchy had the workspace layout toggle here)
hl.unbind("SUPER + L")
o.bind("SUPER + L", "Lock screen", "omarchy-system-lock")

-- Alt+F4 closes the window, like on Windows (Omarchy's Super+W is dropped)
hl.unbind("SUPER + W")
o.bind("ALT + F4", "Close window", hl.dsp.window.close())
