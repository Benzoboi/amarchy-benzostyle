-- Windows-style Alt+Tab: most recently used windows, live previews in the
-- middle of the screen (drawn by the benzo.dock shell plugin), switch on Alt
-- release. The overlay shows at once on the first press. Minimized windows
-- are included and restored when picked.

local MINIMIZED = "special:minimized"
local TICK_MS = 30

-- most recently used window addresses, newest first
local mru = {}

hl.on("window.active", function(w)
  if w == nil then
    return
  end
  for i, address in ipairs(mru) do
    if address == w.address then
      table.remove(mru, i)
      break
    end
  end
  table.insert(mru, 1, w.address)
end)

local function switchable(w)
  if not w.mapped or w.workspace == nil then
    return false
  end
  local name = w.workspace.name or ""
  return name:sub(1, 8) ~= "special:" or name == MINIMIZED
end

-- MRU order first, then whatever was never focused
local function candidates()
  local all = hl.get_windows()
  local open = {}
  for _, w in ipairs(all) do
    if switchable(w) then
      open[w.address] = true
    end
  end
  local list = {}
  for _, address in ipairs(mru) do
    if open[address] then
      list[#list + 1] = address
      open[address] = nil
    end
  end
  for _, w in ipairs(all) do
    if open[w.address] then
      list[#list + 1] = w.address
      open[w.address] = nil
    end
  end
  return list
end

local state = nil -- { list, index, shown, timer }

local function shell(args)
  hl.exec_cmd("omarchy-shell -q benzodock " .. args)
end

local function show()
  local quoted = {}
  for i, address in ipairs(state.list) do
    quoted[i] = '"' .. address .. '"'
  end
  shell("switcher '{\"items\":[" .. table.concat(quoted, ",") .. "],\"index\":" .. (state.index - 1) .. "}'")
end

local function finish(pick)
  local s = state
  state = nil
  s.timer:set_enabled(false)
  if s.shown then
    shell("switcherHide")
  end
  local address = pick and s.list[s.index] or nil
  local w = address and hl.get_window("address:" .. address) or nil
  if w == nil then
    return
  end
  local target = "address:" .. address
  if w.workspace ~= nil and w.workspace.name == MINIMIZED then
    local mon = hl.get_active_monitor()
    local ws = mon ~= nil and mon.active_workspace ~= nil and tostring(mon.active_workspace.id) or "1"
    -- grow it back out of the dock (restores the remembered size), see minimize-anim.lua
    if benzo_restore ~= nil then
      benzo_restore(address, ws)
    else
      hl.dispatch(hl.dsp.window.move({ workspace = ws, window = target }))
      hl.dispatch(hl.dsp.focus({ window = target }))
    end
    return
  end
  hl.dispatch(hl.dsp.focus({ window = target }))
  hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = target }))
end

local function step(dir)
  if state == nil then
    local list = candidates()
    if #list < 2 then
      return
    end
    state = { list = list, index = 1, shown = true }
    state.timer = hl.timer(function()
      if state ~= nil and not hl.is_key_down("Alt_L") and not hl.is_key_down("Alt_R") then
        finish(true)
      end
    end, { timeout = TICK_MS, type = "repeat" })
  end
  state.index = (state.index - 1 + dir) % #state.list + 1
  show()
end

-- touchpad gestures (gestures.lua): one step, finished right away (no Alt held)
benzo_alttab_step = step

-- called by the switcher overlay: hover selects, click switches right away
function benzo_switcher_select(index)
  if state ~= nil and state.list[index + 1] ~= nil then
    state.index = index + 1
  end
end

function benzo_switcher_pick(index)
  if state ~= nil and state.list[index + 1] ~= nil then
    state.index = index + 1
    finish(true)
  end
end

hl.unbind("ALT + TAB")
hl.unbind("ALT + SHIFT + TAB")
o.bind("ALT + TAB", "Switch windows", function() step(1) end)
o.bind("SHIFT + ALT + TAB", "Switch windows backwards", function() step(-1) end)
