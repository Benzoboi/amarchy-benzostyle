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
-- the 34px title bar and keep the window clear of the dock at first.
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

-- Games turn the view by warping the hidden cursor back to the middle every
-- frame (X11 / XWayland games like CS2): while one is focused, warps are
-- allowed, otherwise mouse look stands still. Everywhere else they stay off.
local GAME_CLASSES = { "^cs2$", "^steam_app_", "^gamescope$" }

local function is_game(w)
  if w == nil or w.class == nil then
    return false
  end
  for _, pattern in ipairs(GAME_CLASSES) do
    if w.class:find(pattern) then
      return true
    end
  end
  return false
end

benzo_is_game = is_game -- used by window-memory.lua

-- The title-bar maximize button: float the window first if it is tiled
-- (winsnap only maximizes floating windows), then toggle maximize.
function benzo_maximize(address)
  local w = hl.get_window("address:" .. address)
  if w == nil then
    return
  end
  -- winsnap 2 knows the real state (it floats a tiled window first, too)
  if hl.plugin.winsnap ~= nil and hl.plugin.winsnap.state ~= nil then
    hl.plugin.winsnap.toggle_maximize(address)
    return
  end
  if not w.floating then
    hl.dispatch(hl.dsp.window.float({ action = "on", window = "address:" .. address }))
    w = hl.get_window("address:" .. address)
    if w == nil then
      return
    end
  end
  if hl.plugin.winsnap == nil then
    hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle", window = "address:" .. address }))
    return
  end
  -- decide by the real size, not winsnap's state (which can be stale after the
  -- window was tiled): if it already fills the monitor, restore it; else maximize.
  local m = w.monitor
  local maximized = m ~= nil and w.size.x >= m.width - 4 and w.size.y >= m.height - 40
  if maximized then
    hl.plugin.winsnap.toggle_maximize(address)
    -- after restore, keep the title bar on screen (CSD windows like Brave can
    -- land with a negative top because of their shadow border)
    hl.timer(function()
      local r = hl.get_window("address:" .. address)
      if r == nil or r.monitor == nil then
        return
      end
      local mm = r.monitor
      local top = mm.y + mm.reserved.top
      local left = mm.x + mm.reserved.left
      local right = mm.x + mm.width - mm.reserved.right
      local nx, ny = r.at.x, r.at.y
      if ny < top then ny = top + 2 end
      if nx + 160 > right then nx = right - 160 end
      if nx + r.size.x - 160 < left then nx = left - r.size.x + 160 end
      if nx ~= r.at.x or ny ~= r.at.y then
        hl.dispatch(hl.dsp.window.move({ x = nx, y = ny, exact = true, window = "address:" .. address }))
      end
    end, { timeout = 30, type = "oneshot" })
  else
    hl.plugin.winsnap.snap_window(address, "max")
  end
end

-- Everything floats. If a window ever ends up tiled (then the title-bar
-- maximize/snap buttons don't work - winsnap only acts on floating windows),
-- put it back to floating as soon as it is touched.
local function ensure_floating(w)
  if w ~= nil and w.mapped and not w.floating and w.fullscreen == 0
    and not (w.workspace ~= nil and (w.workspace.name or ""):sub(1, 8) == "special:") then
    hl.dispatch(hl.dsp.window.float({ action = "on", window = "address:" .. w.address }))
  end
end

hl.on("window.active", function(w)
  hl.config({ cursor = { no_warps = not is_game(w) } })
  ensure_floating(w)
end)
-- and right away (a config reload while playing)
hl.config({ cursor = { no_warps = not is_game(hl.get_active_window()) } })

-- Like Windows: switching away from a fullscreen game (Alt+Tab, the dock, a
-- new window) minimizes the game, and the other window shows normally with
-- its title bar (Omarchy's default made it take over the fullscreen, without
-- buttons). Back on the game, it is fullscreen again.
hl.config({ misc = { on_focus_under_fullscreen = 2 } }) -- 2: the fullscreen one steps back

local game_fullscreen = {} -- address -> the game was fullscreen when last used
for _, g in ipairs(hl.get_windows()) do -- (a config reload forgets the table)
  if is_game(g) and g.fullscreen ~= 0 then
    game_fullscreen[g.address] = true
  end
end

hl.on("window.active", function(w)
  if w == nil then
    return
  end
  if is_game(w) then
    if w.fullscreen ~= 0 then
      game_fullscreen[w.address] = true
    elseif game_fullscreen[w.address] then
      hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle", window = "address:" .. w.address }))
    end
    return
  end
  if w.workspace == nil then
    return
  end
  for _, g in ipairs(hl.get_windows()) do
    if g.address ~= w.address and game_fullscreen[g.address] and is_game(g) and g.mapped
      and g.workspace ~= nil and g.workspace.id == w.workspace.id then
      hl.dispatch(hl.dsp.window.move({ workspace = "special:minimized", follow = false, window = "address:" .. g.address }))
    end
  end
end)

hl.on("window.close", function(w)
  if w ~= nil then
    game_fullscreen[w.address] = nil
  end
end)

-- The Windows key (and the other panel shortcuts) over a fullscreen game:
-- the game goes down to the dock first, like on Windows, so the start menu,
-- task view... show over the desktop. Called by windows-keys.lua:
--   hyprctl repl 'benzo_leave_fullscreen_game()'
function benzo_leave_fullscreen_game()
  local w = hl.get_active_window()
  if w ~= nil and is_game(w) and w.fullscreen ~= 0 then
    game_fullscreen[w.address] = true
    hl.dispatch(hl.dsp.window.move({ workspace = "special:minimized", follow = false, window = "address:" .. w.address }))
  end
end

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

-- New windows come to the front and are placed by the single window.open
-- authority further down (settle_window); window.active just keeps the focused
-- window on top.
hl.on("window.active", raise)

-- When a shell surface (the desktop, a menu) gives the keyboard back, Hyprland
-- refocuses the last window, even a minimized one: that is not the window
-- asking for attention, so it must stay minimized. Remember whether the
-- focus came from "no window".
local focus_from_nothing = false
local minimizing_all = false

-- While we minimize or restore a window ourselves, Hyprland hands the focus
-- around (sometimes to another minimized window), which would make the guard
-- below drag that one back onto the screen. minimize-anim.lua pauses it.
function benzo_suppress_restore(ms)
  minimizing_all = true
  hl.timer(function()
    minimizing_all = false
  end, { timeout = ms or 500, type = "oneshot" })
end
local last_active = nil
hl.on("window.active", function(w)
  focus_from_nothing = last_active == nil
  last_active = w
end)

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
  if focus_from_nothing or minimizing_all then
    return -- only a refocus, see above
  end
  if w ~= nil and w.workspace ~= nil and w.workspace.name == "special:minimized" and mon.active_workspace ~= nil then
    if benzo_restore ~= nil then
      benzo_restore(w.address, tostring(mon.active_workspace.id))
    else
      local target = "address:" .. w.address
      hl.dispatch(hl.dsp.window.move({ workspace = tostring(mon.active_workspace.id), window = target }))
      hl.dispatch(hl.dsp.focus({ window = target }))
    end
  end
end)

-- A click on the bare desktop: every window on that monitor's current
-- workspace goes down to the dock. While they go, Hyprland focuses the next
-- one, which must not bring it back up. Called by the desktop:
--   hyprctl repl 'benzo_minimize_all("HDMI-A-1")'
function benzo_minimize_all(monitor_name)
  minimizing_all = true
  for _, w in ipairs(hl.get_windows()) do
    local m = w.monitor
    if w.mapped and m ~= nil and m.name == monitor_name and w.workspace ~= nil
      and m.active_workspace ~= nil and w.workspace.id == m.active_workspace.id then
      benzo_minimize(w.address) -- animated, see minimize-anim.lua
    end
  end
  hl.timer(function()
    minimizing_all = false
  end, { timeout = 500, type = "oneshot" })
end

-- Show the desktop and back (touchpad: three fingers down): the windows on the
-- focused monitor go down to the dock; the next time the same ones come back.
local shown_desktop = nil -- { monitor, addresses } of the windows it put away

function benzo_show_desktop()
  local m = hl.get_active_monitor()
  if m == nil or m.active_workspace == nil then
    return
  end
  local visible = {}
  for _, w in ipairs(hl.get_windows()) do
    if w.mapped and w.workspace ~= nil and w.workspace.id == m.active_workspace.id then
      visible[#visible + 1] = w.address
    end
  end
  if #visible > 0 then
    shown_desktop = { monitor = m.name, addresses = visible }
    benzo_minimize_all(m.name)
    return
  end
  if shown_desktop == nil or shown_desktop.monitor ~= m.name then
    return
  end
  local back = shown_desktop.addresses
  shown_desktop = nil
  minimizing_all = true -- (the guard must not interfere while they come back)
  for _, address in ipairs(back) do
    local w = hl.get_window("address:" .. address)
    if w ~= nil and w.workspace ~= nil and w.workspace.name == "special:minimized" then
      hl.dispatch(hl.dsp.window.move({ workspace = tostring(m.active_workspace.id), follow = false, window = "address:" .. address }))
    end
  end
  if back[1] ~= nil then
    hl.dispatch(hl.dsp.focus({ window = "address:" .. back[1] }))
  end
  hl.timer(function()
    minimizing_all = false
  end, { timeout = 300, type = "oneshot" })
end

-- Never lose a title bar off the top of the screen (like Windows): new windows
-- are fitted into the free area of their monitor (shrunk if they are too big),
-- and after a drag the title bar is pulled back below the top edge, with at
-- least 160px of it (the buttons) left on screen sideways. Maximized and
-- minimized windows are left alone.
local TITLE = 34 -- title bar height (hyprbars bar_height)

local function work_area(m)
  local r = m.reserved
  return {
    x = m.x + r.left,
    y = m.y + r.top,
    w = m.width - r.left - r.right,
    h = m.height - r.top - r.bottom,
  }
end

-- How much of a window's top must stay on screen: the height of its grabbable
-- top decoration. For ordinary apps that is our hyprbars title bar (~34px, sits
-- above the window); for apps that draw their own title bar inside the window
-- (browsers, file managers, GTK/GNOME apps) it is ~0, so they may go right up
-- to the top edge. winsnap reports this for EVERY window (no per-app list);
-- until the plugin is reloaded at the next login we fall back to a small list.
local function top_decoration(w)
  if hl.plugin.winsnap ~= nil and hl.plugin.winsnap.deco_top ~= nil then
    local t = hl.plugin.winsnap.deco_top(w.address)
    if t ~= nil then
      return math.max(0, math.floor(t + 0.5))
    end
  end
  local c = (w.class or ""):lower()
  local csd = c:find("brave") or c:find("chromium") or c:find("google%-chrome")
    or c:find("^chrome") or c:find("nautilus") or c:find("^org%.gnome%.")
    or c:find("thunar") or c:find("nemo") or c:find("dolphin")
  return csd and 0 or TITLE
end

local function keep_title_visible(w, whole)
  if w == nil or not w.mapped or not w.floating or w.fullscreen ~= 0 or w.monitor == nil then
    return
  end
  if w.workspace ~= nil and (w.workspace.name or ""):sub(1, 8) == "special:" then
    return
  end
  -- snapped / maximized by winsnap: it sits exactly where it belongs
  local snapper = hl.plugin.winsnap
  if snapper ~= nil and snapper.state ~= nil and snapper.state(w.address) ~= "none" then
    return
  end
  local m = w.monitor
  local x, y, sw, sh = w.at.x, w.at.y, w.size.x, w.size.y
  -- how much of the top must stay on screen (hyprbars bar height, or ~0 for
  -- apps that draw their own title bar); general, no per-app list
  local bar = top_decoration(w)
  -- A maximalizált ablak a teljes monitort fedi (ez szándékos) - békén hagyjuk,
  -- de a címsora sosem lóghat ki a képernyő teteje fölé (a CSD-árnyék negatívba
  -- viheti y-t), ezért azt az egy esetet még visszahúzzuk.
  if sw >= m.width - 2 and x <= m.x + 2 then
    if y < m.y then
      hl.dispatch(hl.dsp.window.move({ x = x, y = m.y, exact = true, window = "address:" .. w.address }))
    end
    return
  end
  local a = work_area(m)
  local nx, ny, nw, nh = x, y, sw, sh
  if whole then
    nw = math.min(sw, a.w - 2)
    nh = math.min(sh, a.h - bar - 2)
    nx = math.max(a.x + 1, math.min(x, a.x + a.w - nw - 1))
    ny = math.max(a.y + bar, math.min(y, a.y + a.h - nh - 1))
  else
    if y - bar < a.y then
      ny = a.y + bar
    end
    nx = math.max(a.x - sw + 160, math.min(x, a.x + a.w - 160))
  end
  local target = "address:" .. w.address
  if nw ~= sw or nh ~= sh then
    hl.dispatch(hl.dsp.window.resize({ x = nw, y = nh, exact = true, window = target }))
  end
  if nx ~= x or ny ~= y then
    hl.dispatch(hl.dsp.window.move({ x = nx, y = ny, exact = true, window = target }))
  end
end

-- Pull a window's title bar back on screen on demand (used by the desktop and
-- by tests). CSD windows (browsers) reach the top edge; hyprbars apps keep
-- their bar visible.
function benzo_clamp_on_screen(address)
  keep_title_visible(hl.get_window("address:" .. address), false)
end

-- Some apps (Brave, and a few others) ignore the catch-all float rule and open
-- tiled; the title-bar buttons (winsnap) only work on floating windows, so
-- force every window floating right after it opens.
local function force_float(address)
  local w = hl.get_window("address:" .. address)
  if w ~= nil and w.mapped and not w.floating and w.fullscreen == 0 then
    hl.dispatch(hl.dsp.window.float({ action = "on", window = "address:" .. address }))
  end
end

-- The one and only authority over a new window. Three things used to fight
-- here (focus/raise, float, and the saved-position restore from
-- window-memory.lua), each on its own timers, which is why windows sometimes
-- opened in the wrong place or half off-screen. Now a single function decides
-- everything, in a fixed order, and is simply re-run a few times because apps
-- resize themselves while starting. Every run leaves the same, consistent
-- result, so the runs can never contradict each other, and they stop as soon
-- as the user takes over the window.
local function settle_window(address, bring_to_front)
  local w = hl.get_window("address:" .. address)
  if w == nil or not w.mapped then
    return
  end
  -- once the user has taken the window (dragged, resized, snapped it, or the
  -- app reopened maximized), it is theirs: nothing here may move it back
  local snapper = hl.plugin.winsnap
  if snapper ~= nil and snapper.touched ~= nil and snapper.touched(address) then
    return
  end
  -- 1. everything floats (Brave and friends open tiled; the title-bar buttons
  --    only work on floating windows)
  force_float(address)
  -- 2. the first runs bring it to the front (later runs don't steal focus if
  --    the user has already clicked somewhere else). Windows a rule opened
  --    silently on a hidden special workspace stay in the background.
  local on_special = w.workspace ~= nil and (w.workspace.name or ""):sub(1, 8) == "special:"
  if bring_to_front and not on_special then
    focus_and_raise(address)
  end
  w = hl.get_window("address:" .. address)
  if w == nil then
    return
  end
  -- 3. place it: a saved per-app position wins (winsnap 2 already opened it
  --    there before it showed; with the old plugin window-memory.lua moves it),
  --    otherwise just make sure the whole title bar stays on screen
  local g = nil
  local remembered = snapper ~= nil and snapper.remembers ~= nil
  if not remembered and not is_game(w) and benzo_saved_geom ~= nil then
    g = benzo_saved_geom(w.class)
  end
  if g ~= nil and benzo_place ~= nil then
    benzo_place(address, g)
  else
    keep_title_visible(w, true)
  end
end

hl.on("window.open", function(w)
  local address = w.address
  settle_window(address, true)
  for i, delay in ipairs({ 60, 200, 450, 900, 1600 }) do
    local bring_to_front = i <= 1 -- only the 60ms re-run still focuses
    hl.timer(function()
      settle_window(address, bring_to_front)
    end, { timeout = delay, type = "oneshot" })
  end
end)

-- after dragging a window (left button released). winsnap finishes an
-- edge-snap asynchronously, so re-check a few times to catch the window after
-- it lands (otherwise a snapped browser could stay with its top off-screen).
hl.bind("mouse:272", function()
  local w = hl.get_active_window()
  local address = w ~= nil and w.address or nil
  if address == nil then
    return
  end
  for _, delay in ipairs({ 120, 320, 650 }) do
    hl.timer(function()
      keep_title_visible(hl.get_window("address:" .. address), false)
    end, { timeout = delay, type = "oneshot" })
  end
end, { release = true, non_consuming = true })

-- Clicking a window brings it to the front, even when it already had focus.
-- The click still reaches the app (non_consuming); raise once it has landed.
hl.bind("mouse:272", function()
  hl.timer(function()
    raise(hl.get_active_window())
  end, { timeout = 30, type = "oneshot" })
end, { non_consuming = true })

-- The dock, start menu, desktop and the other benzo.dock surfaces animate
-- themselves; Hyprland's layer slide would move the dock across the screen
-- whenever its surface changes size (the start menu grows it to full height).
hl.layer_rule({ match = { namespace = "^benzo-.*" }, no_anim = true, animation = "none" })

-- Games may tear (no vsync wait, lowest input lag) when their rule says
-- "immediate", like exclusive fullscreen without vsync on Windows.
hl.config({ general = { allow_tearing = true } })

-- Games. Wayland has no exclusive fullscreen: CS2's "fullscreen windowed" is
-- a plain window here, so Hyprland makes it truly fullscreen (no title bar,
-- no dock, scanned out directly like exclusive fullscreen on Windows). Steam
-- games are never see-through (Omarchy's default opacity).
o.window({ class = "^cs2$" }, { fullscreen = true, idle_inhibit = "fullscreen", immediate = true })
o.window({ class = "^(cs2|steam_app_.*)$" }, { opacity = "1.0 override 1.0 override" })
