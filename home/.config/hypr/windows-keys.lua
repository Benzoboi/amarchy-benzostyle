-- Windows keyboard shortcuts.
--   Win (on its own)   start menu (benzo.dock)
--   Win+V              clipboard history
--   Win+Shift+S        screenshot of a region (snipping)
--   Win+E              file manager
--   Ctrl+Shift+Esc     task manager (Mission Center)
--   Win+Tab            task view
--   Win+N              notifications + calendar

-- Win tapped alone: Hyprland fires this on release only when no other key
-- was pressed with it, so Win+<key> shortcuts keep working.
o.bind("SUPER + SUPER_L", "Start menu", "omarchy-shell -q benzodock startMenu", { release = true })

hl.unbind("SUPER + V")
o.bind("SUPER + V", "Clipboard history", "omarchy-shell shell toggle omarchy.clipboard")

hl.unbind("SUPER + SHIFT + S")
o.bind("SUPER + SHIFT + S", "Snip a region", "omarchy-capture-screenshot region")

hl.unbind("SUPER + E")
o.bind("SUPER + E", "File manager", "uwsm-app -- nautilus --new-window")

o.bind("CTRL + SHIFT + ESCAPE", "Task manager", "uwsm-app -- missioncenter")

-- Win+Tab: Task View (windows of this desktop, all desktops)
hl.unbind("SUPER + TAB")
o.bind("SUPER + TAB", "Task view", "omarchy-shell -q benzodock taskView")

-- Win+N: notifications and the calendar, like the Windows 11 notification center
hl.unbind("SUPER + N")
o.bind("SUPER + N", "Notification center", "omarchy-shell notifications showHistory; omarchy-shell omarchy.clock open")
