-- Windows-style window management: every window floats (no tiling),
-- opens centered, can be moved by its title bar and resized from its edges.
-- Remove `require("hypr.windows-style")` from hyprland.lua to go back to tiling.
o.window(".*", { float = true })

hl.config({
  general = {
    resize_on_border = true,
    extend_border_grab_area = 15,
    hover_icon_on_border = true,
    -- Snap windows to screen edges and to each other while dragging.
    snap = {
      enabled = true,
      window_gap = 10,
      monitor_gap = 10,
    },
  },
})

-- Open apps nearly full screen, except popups/dialogs and Omarchy's small
-- floating tool windows. (Hyprland allows only one truly maximized window per
-- workspace, so a large centered size is used instead; the title bar's
-- maximize button still toggles a real maximize.) The margins leave room for
-- the 60px dock strip at the bottom and the 34px title bar.
-- Only native Wayland apps: X11 apps (Java launchers like TLauncher, Steam
-- dialogs, Wine games) size their own windows and break when resized.
o.window({ modal = false, tag = "negative:floating-window", xwayland = false }, { size = { "monitor_w-80", "monitor_h-160" } })

o.window(".*", { center = true })

-- Like Windows: focus changes on click (not on hover; scrolling still goes to
-- the window under the cursor), and the focused window is always on top.
hl.config({
  input = {
    follow_mouse = 2,
  },
  -- Never move the mouse cursor on focus changes or new windows.
  cursor = {
    no_warps = true,
    warp_on_change_workspace = 0,
  },
})

local function raise(w)
  if w ~= nil and w.floating then
    hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = "address:" .. w.address }))
  end
end

local function focus_and_raise(address)
  local w = hl.get_window("address:" .. address)
  if w == nil or not w.mapped then
    return
  end
  hl.dispatch(hl.dsp.focus({ window = "address:" .. address }))
  raise(w)
end

-- New windows come to the front. The window is still being placed when
-- window.open fires (and some apps rearrange themselves while starting), so
-- repeat it shortly after to make it stick.
hl.on("window.open", function(w)
  local address = w.address
  focus_and_raise(address)
  for _, delay in ipairs({ 60, 250 }) do
    hl.timer(function()
      focus_and_raise(address)
    end, { timeout = delay, type = "oneshot" })
  end
end)
hl.on("window.active", raise)

-- Minimized windows live on special:minimized, which must never be shown.
-- Hyprland opens it when something focuses a minimized window (an app asking
-- for attention, a notification click...): restore that window instead, like
-- Windows does, and close the special workspace again.
hl.on("workspace.special_active", function(ws, mon)
  if ws == nil or ws.name ~= "special:minimized" or mon == nil then
    return
  end
  local w = hl.get_active_window()
  hl.dispatch(hl.dsp.workspace.toggle_special("minimized"))
  if w ~= nil and w.workspace ~= nil and w.workspace.name == "special:minimized" and mon.active_workspace ~= nil then
    local target = "address:" .. w.address
    hl.dispatch(hl.dsp.window.move({ workspace = tostring(mon.active_workspace.id), window = target }))
    hl.dispatch(hl.dsp.focus({ window = target }))
  end
end)

-- Clicking a window brings it to the front, even when it already had focus.
-- The click still reaches the app (non_consuming); raise once it has landed.
hl.bind("mouse:272", function()
  hl.timer(function()
    raise(hl.get_active_window())
  end, { timeout = 30, type = "oneshot" })
end, { non_consuming = true })
