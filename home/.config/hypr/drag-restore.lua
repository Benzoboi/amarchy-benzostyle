-- Like Windows: dragging a maximized (full-width) window by its title bar
-- restores it to a comfortable size under the cursor, instead of dragging the
-- huge window around. Hyprland has no drag event, so a short poll after the
-- press watches whether the pointer actually moves.

local TITLE = 34 -- title bar height (hyprbars bar_height)
local MOVE_PX = 14 -- that much pointer movement counts as a drag
local TICK_MS = 25
local TICKS = 32 -- ~0.8 s to start the drag

local watch = nil

local function work_area(m)
  local r = m.reserved
  return { x = m.x + r.left, y = m.y + r.top, w = m.width - r.left - r.right, h = m.height - r.top - r.bottom }
end

local function shrink_under_cursor(w, cx, cy)
  local a = work_area(w.monitor)
  -- a quarter of the screen (half width x half height), like Windows
  local nw = math.floor(a.w * 0.5)
  local nh = math.floor(a.h * 0.5)
  -- keep the grabbed spot of the title bar under the pointer
  local rel = w.size.x > 0 and (cx - w.at.x) / w.size.x or 0.5
  local nx = math.floor(cx - rel * nw)
  local ny = math.floor(cy + TITLE / 2)
  nx = math.max(a.x, math.min(nx, a.x + a.w - nw))
  ny = math.max(a.y + TITLE, math.min(ny, a.y + a.h - nh))
  local t = "address:" .. w.address
  hl.dispatch(hl.dsp.window.resize({ x = nw, y = nh, exact = true, window = t }))
  hl.dispatch(hl.dsp.window.move({ x = nx, y = ny, exact = true, window = t }))
end

-- is this window full width (maximized or snapped to the top)?
local function is_big(w)
  if w == nil or not w.mapped or not w.floating or w.fullscreen ~= 0 or w.monitor == nil then
    return false
  end
  if w.workspace ~= nil and (w.workspace.name or ""):sub(1, 8) == "special:" then
    return false
  end
  if benzo_is_game ~= nil and benzo_is_game(w) then
    return false
  end
  local a = work_area(w.monitor)
  return w.size.x >= a.w - 20 and w.size.y >= a.h - TITLE - 30
end

local function stop()
  if watch ~= nil then
    watch:set_enabled(false)
    watch = nil
  end
end

hl.bind("mouse:272", function()
  stop()
  local p = hl.get_cursor_pos()
  local sx, sy, ticks = p.x, p.y, 0
  watch = hl.timer(function()
    ticks = ticks + 1
    local c = hl.get_cursor_pos()
    if ticks > TICKS then
      stop()
      return
    end
    if math.abs(c.x - sx) + math.abs(c.y - sy) < MOVE_PX then
      return
    end
    stop()
    local w = hl.get_active_window()
    -- the press must have landed on the title bar of a full-width window
    if is_big(w) and sy >= w.at.y - TITLE - 4 and sy <= w.at.y + TITLE then
      shrink_under_cursor(w, c.x, c.y)
    end
  end, { timeout = TICK_MS, type = "repeat" })
end, { non_consuming = true })

hl.bind("mouse:272", stop, { release = true, non_consuming = true })
