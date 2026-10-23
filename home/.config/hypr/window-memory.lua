-- Like Windows: every app opens where (and as big as) it was last closed.
-- On close the window's monitor, position and size are saved per app class
-- (~/.local/state/benzo-dock/window-positions.tsv); on open they are put back.
-- Maximized / snapped windows, fullscreen windows and games are left out, and
-- a second window of an app already sitting there is shifted down-right.

-- (BENZO_WINDOW_MEMORY: the nested test compositor keeps its own file)
local FILE = os.getenv("BENZO_WINDOW_MEMORY") or (os.getenv("HOME") .. "/.local/state/benzo-dock/window-positions.tsv")
local saved = {} -- class -> { mon, x, y, w, h } (x/y relative to the monitor)

local function load()
  local f = io.open(FILE, "r")
  if f == nil then
    return
  end
  for line in f:lines() do
    local class, mon, x, y, w, h = line:match("^([^\t]+)\t([^\t]+)\t(-?%d+)\t(-?%d+)\t(%d+)\t(%d+)$")
    if class then
      saved[class] = { mon = mon, x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h) }
    end
  end
  f:close()
end

local function store()
  os.execute("mkdir -p '" .. FILE:match("^(.*)/") .. "'")
  local f = io.open(FILE, "w")
  if f == nil then
    return
  end
  for class, g in pairs(saved) do
    f:write(string.format("%s\t%s\t%d\t%d\t%d\t%d\n", class, g.mon, g.x, g.y, g.w, g.h))
  end
  f:close()
end

load()

local function work_area(m)
  local r = m.reserved
  return { x = m.x + r.left, y = m.y + r.top, w = m.width - r.left - r.right, h = m.height - r.top - r.bottom }
end

local function near(a, b)
  return math.abs(a - b) <= 12
end

-- maximized or snapped to a half / quarter by winsnap: not a "normal" size
local function snapped(w, a)
  local x, y, sw, sh = w.at.x, w.at.y, w.size.x, w.size.y
  if sw >= a.w - 12 or sh >= a.h - 40 then
    return true
  end
  local half_w, half_h = near(sw, a.w / 2), near(sh, a.h / 2) or near(sh, (a.h - 34) / 2)
  local at_side = near(x, a.x) or near(x + sw, a.x + a.w)
  local at_top_bottom = near(y, a.y) or near(y, a.y + 34) or near(y + sh, a.y + a.h)
  return half_w and half_h and at_side and at_top_bottom -- a quarter (halves are full height, caught above)
end

local function remember(w)
  if w == nil or w.class == nil or w.class == "" or not w.floating or w.fullscreen ~= 0 or w.monitor == nil then
    return
  end
  if benzo_is_game ~= nil and benzo_is_game(w) then
    return
  end
  local m = w.monitor
  local a = work_area(m)
  if snapped(w, a) or w.size.x < 120 or w.size.y < 80 then
    return
  end
  saved[w.class] = { mon = m.name, x = w.at.x - m.x, y = w.at.y - m.y, w = w.size.x, h = w.size.y }
  store()
end

-- winsnap 2 keeps the memory itself (and opens windows there before they
-- show); this file is only the fallback for the old plugin
local function plugin_remembers()
  return hl.plugin.winsnap ~= nil and hl.plugin.winsnap.remembers ~= nil
end

hl.on("window.close", function(w)
  if not plugin_remembers() then
    remember(w)
  end
end)

-- The saved geometry for an app class (or nil). windows-style.lua's single
-- window.open authority asks for it and, if there is one, calls benzo_place.
function benzo_saved_geom(class)
  if plugin_remembers() then
    return nil
  end
  return class ~= nil and saved[class] or nil
end

function benzo_place(address, g)
  local w = hl.get_window("address:" .. address)
  if w == nil or not w.mapped or not w.floating or w.fullscreen ~= 0 then
    return
  end
  local m = hl.get_monitor(g.mon) or w.monitor
  if m == nil then
    return
  end
  local a = work_area(m)
  local ww, hh = math.min(g.w, a.w), math.min(g.h, a.h)
  local x = math.max(a.x, math.min(m.x + g.x, a.x + a.w - ww))
  local y = math.max(a.y, math.min(m.y + g.y, a.y + a.h - hh))
  -- another window of the app already there: cascade like Windows
  for _, o in ipairs(hl.get_windows()) do
    if o.address ~= address and o.class == w.class and o.mapped and near(o.at.x, x) and near(o.at.y, y) then
      x, y = math.min(x + 30, a.x + a.w - ww), math.min(y + 30, a.y + a.h - hh)
    end
  end
  if w.workspace ~= nil and w.monitor ~= nil and w.monitor.name ~= m.name and m.active_workspace ~= nil then
    hl.dispatch(hl.dsp.window.move({ workspace = tostring(m.active_workspace.id), follow = false, window = "address:" .. address }))
  end
  hl.dispatch(hl.dsp.window.resize({ x = ww, y = hh, exact = true, window = "address:" .. address }))
  hl.dispatch(hl.dsp.window.move({ x = x, y = y, exact = true, window = "address:" .. address }))
end

-- No window.open handler here any more: windows-style.lua owns window.open and
-- calls benzo_place via benzo_saved_geom, so nothing fights over placement.
