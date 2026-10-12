.pragma library
// Desktop widget layout on the icon grid, in whole cells. Pure functions so
// they can be unit tested (node WidgetGrid.test.js).
//
// grid:    { cols, rows }                    usable cells on the desktop
// widget:  { id, type, c, r, cols, rows }    position and size in cells
// icons:   { "c,r": true }                   cells taken by desktop icons

function key(c, r) {
  return c + "," + r
}

// cells covered by the widgets (except the one with id `exceptId`)
function widgetCells(widgets, exceptId) {
  var out = {}
  for (var i = 0; i < widgets.length; i++) {
    var w = widgets[i]
    if (w.id === exceptId) continue
    for (var c = w.c; c < w.c + w.cols; c++)
      for (var r = w.r; r < w.r + w.rows; r++) out[key(c, r)] = true
  }
  return out
}

// can a cols x rows widget sit at (c, r)?
function fits(grid, widgets, icons, id, c, r, cols, rows) {
  if (c < 0 || r < 0 || cols < 1 || rows < 1) return false
  if (c + cols > grid.cols || r + rows > grid.rows) return false
  var taken = widgetCells(widgets, id)
  for (var x = c; x < c + cols; x++) {
    for (var y = r; y < r + rows; y++) {
      if (taken[key(x, y)] || icons[key(x, y)]) return false
    }
  }
  return true
}

// the free spot closest to (c, r) for a cols x rows widget, or null
function nearestFree(grid, widgets, icons, id, c, r, cols, rows) {
  var best = null, bestDist = Infinity
  for (var y = 0; y + rows <= grid.rows; y++) {
    for (var x = 0; x + cols <= grid.cols; x++) {
      var d = (x - c) * (x - c) + (y - r) * (y - r)
      if (d < bestDist && fits(grid, widgets, icons, id, x, y, cols, rows)) {
        best = { c: x, r: y }
        bestDist = d
      }
    }
  }
  return best
}

// Where a dragged widget ends up: the target cell if it is free, otherwise
// back where it was. The size never changes.
function dropAt(grid, widgets, icons, w, c, r) {
  if (fits(grid, widgets, icons, w.id, c, r, w.cols, w.rows)) return { c: c, r: r }
  return { c: w.c, r: w.r }
}

// The largest size up to cols x rows (and at least min) that fits where the
// widget stands; shrinks width first, then height. Returns its current size
// if nothing bigger than the minimum fits.
function clampSize(grid, widgets, icons, w, cols, rows, minCols, minRows) {
  cols = Math.max(minCols, cols)
  rows = Math.max(minRows, rows)
  for (var h = rows; h >= minRows; h--) {
    for (var cw = cols; cw >= minCols; cw--) {
      if (fits(grid, widgets, icons, w.id, w.c, w.r, cw, h)) return { cols: cw, rows: h }
    }
  }
  return { cols: w.cols, rows: w.rows }
}

// old pixel-based entries ({ x, y, w, h }) -> cells
function fromPixels(entry, margin, cellW, cellH, defaultCols, defaultRows) {
  if (entry.c !== undefined && entry.cols !== undefined) return entry
  var out = {}
  for (var k in entry) {
    if (k !== "x" && k !== "y" && k !== "w" && k !== "h") out[k] = entry[k]
  }
  out.c = Math.max(0, Math.round(((entry.x || 0) - margin) / cellW))
  out.r = Math.max(0, Math.round(((entry.y || 0) - margin) / cellH))
  out.cols = entry.w ? Math.max(1, Math.round((entry.w + 6) / cellW)) : defaultCols
  out.rows = entry.h ? Math.max(1, Math.round((entry.h + 6) / cellH)) : defaultRows
  return out
}
