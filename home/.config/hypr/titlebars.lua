-- Title bars (hyprbars plugin, loaded in autostart.lua).
-- Flat buttons on the right: minimize, maximize, close. Colors come from the
-- current Omarchy theme (Material 3 roles when the theme provides them).
-- Minimized windows go to special:minimized; restore them from the dock.
local function theme_colors()
  local colors = {}
  local f = io.open(os.getenv("HOME") .. "/.local/state/omarchy/current/theme/colors.toml")
  if f then
    for line in f:lines() do
      local k, v = line:match('^%s*([%w_]+)%s*=%s*"#(%x+)"')
      if k then
        colors[k] = "rgb(" .. v .. ")"
      end
    end
    f:close()
  end
  return colors
end

if hl.plugin.hyprbars ~= nil then
  local c = theme_colors()
  local bar = c.m3_surface_container or c.dark_background or c.background or "rgb(1a1b26)"
  -- Mica: the title bar is slightly see-through and blurred (bar_blur below)
  local bar_mica = bar:gsub("^rgb%((%x+)%)$", "rgba(%1e0)")
  local inactive = c.m3_surface_container_low or c.darker_background or "rgb(16161e)"
  local text = c.m3_on_surface or c.foreground or "rgb(a9b1d6)"
  local icon = c.m3_on_surface_variant or c.foreground or "rgb(a9b1d6)"
  local close = c.m3_error or c.red or "rgb(f7768e)"
  -- Maximize/restore: Windows-style via winsnap when it is loaded.
  -- {address} is replaced by hyprbars with the window the button belongs to.
  local maximize = hl.plugin.winsnap ~= nil and "hyprctl repl 'hl.plugin.winsnap.toggle_maximize(\"{address}\")'"
    or "hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"toggle\", window = \"address:{address}\" })'"

  hl.config({
    plugin = {
      hyprbars = {
        bar_height = 34,
        bar_color = bar_mica,
        bar_blur = true,
        ["col.text"] = text,
        bar_text_font = "JetBrainsMono Nerd Font",
        bar_text_size = 10,
        bar_text_weight = "medium",
        bar_text_align = "left",
        bar_buttons_alignment = "right",
        bar_part_of_window = true,
        bar_precedence_over_border = true,
        bar_padding = 14,
        bar_button_padding = 10,
        inactive_button_color = inactive,
        on_double_click = maximize,
      },
    },
  })

  -- Buttons are drawn right to left: close, maximize, minimize.
  hl.plugin.hyprbars.add_button({
    bg_color = bar,
    fg_color = close,
    hover_bg_color = "rgb(c42b1c)",
    hover_fg_color = "rgb(ffffff)",
    size = 24,
    icon = "󰅖",
    action = "hyprctl dispatch 'hl.dsp.window.close({ window = \"address:{address}\" })'",
  })
  hl.plugin.hyprbars.add_button({
    bg_color = bar,
    fg_color = icon,
    hover_fg_color = text,
    size = 24,
    icon = "󰝣",
    action = maximize,
    -- Windows 11 snap layouts when the pointer rests on the button
    hover_action = "omarchy-shell -q benzodock snapLayouts {address} {x} {y}",
  })
  hl.plugin.hyprbars.add_button({
    bg_color = bar,
    fg_color = icon,
    hover_fg_color = text,
    size = 24,
    icon = "󰍴",
    action = "hyprctl repl 'benzo_minimize(\"{address}\")'",
  })
end
