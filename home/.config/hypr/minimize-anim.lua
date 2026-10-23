-- Windows-like minimize animation: the window shrinks and slides down into the
-- dock, and grows back out of it. Hyprland animates every move/resize, so the
-- trick is to move the window to a small rectangle above the dock first, and
-- only then park it on special:minimized (where its real size is restored
-- invisibly, so it is ready for the next time).
--
--   hyprctl repl 'benzo_minimize("0x...")'   (empty address = the active window)
--   hyprctl repl 'benzo_restore("0x...")'

local SHRINK_MS = 160 -- how long the shrink runs before the window is parked
local GROW_MS = 20 -- the small rectangle is on screen this long before growing
local HIDE_MS = 220 -- wait for it to be off the screen before resizing it back
local DOCK_H = 60 -- dock strip at the bottom

local geom = {} -- address -> { x, y, w, h }

local function target(address)
  return "address:" .. address
end

local function set_geom(address, x, y, w, h)
  hl.dispatch(hl.dsp.window.resize({ x = w, y = h, exact = true, window = target(address) }))
  hl.dispatch(hl.dsp.window.move({ x = x, y = y, exact = true, window = target(address) }))
end

-- a quarter-size rectangle just above the middle of the dock
local function dock_rect(w)
  local m = w.monitor
  local sw = math.max(120, math.floor(w.size.x * 0.22))
  local sh = math.max(80, math.floor(w.size.y * 0.22))
  return math.floor(m.x + m.width / 2 - sw / 2), math.floor(m.y + m.height - DOCK_H - sh / 2), sw, sh
end

local function animatable(w)
  return w ~= nil and w.mapped and w.floating and w.fullscreen == 0 and w.monitor ~= nil
    and not (benzo_is_game ~= nil and benzo_is_game(w))
end

function benzo_minimize(address)
  local w = address ~= nil and address ~= "" and hl.get_window(target(address)) or hl.get_active_window()
  if w == nil then
    return
  end
  address = w.address
  if w.workspace ~= nil and w.workspace.name == "special:minimized" then
    return
  end
  benzo_suppress_restore(SHRINK_MS + 400)
  local park = function()
    hl.dispatch(hl.dsp.window.move({ workspace = "special:minimized", follow = false, window = target(address) }))
  end
  if not animatable(w) then
    park()
    return
  end
  -- remember the real size, then shrink into the dock. The window stays small
  -- while hidden (no resize-back, which used to flash on screen); every restore
  -- path (benzo_restore) grows it from small back to this size.
  geom[address] = { x = w.at.x, y = w.at.y, w = w.size.x, h = w.size.y }
  set_geom(address, dock_rect(w))
  hl.timer(park, { timeout = SHRINK_MS, type = "oneshot" })
end

function benzo_restore(address, workspace)
  local w = hl.get_window(target(address))
  if w == nil then
    return
  end
  benzo_suppress_restore(500)
  local mon = hl.get_active_monitor()
  workspace = workspace or (mon ~= nil and mon.active_workspace ~= nil and tostring(mon.active_workspace.id)) or "1"
  local g = geom[address]
  hl.dispatch(hl.dsp.window.move({ workspace = workspace, window = target(address) }))
  hl.dispatch(hl.dsp.focus({ window = target(address) }))
  w = hl.get_window(target(address))
  if g == nil or not animatable(w) then
    return
  end
  -- appear small above the dock, then grow back to where it was
  set_geom(address, dock_rect(w))
  hl.timer(function()
    set_geom(address, g.x, g.y, g.w, g.h)
  end, { timeout = GROW_MS, type = "oneshot" })
end

hl.on("window.close", function(w)
  if w ~= nil then
    geom[w.address] = nil
  end
end)

-- Snap Assist / Snap Layouts pick: snap a window into a zone, also when it is
-- minimized (it first gets its real size back, so un-snapping it later
-- restores that size and not the small dock rectangle).
--   hyprctl repl 'benzo_snap_to("0x...", "right", "HDMI-A-1")'
function benzo_snap_to(address, zone, monitor)
  local w = hl.get_window(target(address))
  if w == nil or hl.plugin.winsnap == nil then
    return
  end
  local mon = (monitor ~= nil and hl.get_monitor(monitor)) or hl.get_active_monitor()
  if w.workspace ~= nil and w.workspace.name == "special:minimized" then
    benzo_suppress_restore(500)
    local ws = mon ~= nil and mon.active_workspace ~= nil and tostring(mon.active_workspace.id) or "1"
    hl.dispatch(hl.dsp.window.move({ workspace = ws, follow = false, window = target(address) }))
    local g = geom[address]
    if g ~= nil then
      set_geom(address, g.x, g.y, g.w, g.h)
      geom[address] = nil
    end
  end
  hl.plugin.winsnap.snap_window(address, zone, mon ~= nil and mon.name or nil)
  hl.dispatch(hl.dsp.focus({ window = target(address) }))
end
