// Unit tests for WidgetGrid.js:  node tests/widgetgrid.test.js
const fs = require('fs'), vm = require('vm'), assert = require('assert'), os = require('os')
const file = process.argv[2] || os.homedir() + '/.config/omarchy/plugins/benzo.dock/WidgetGrid.js'
const src = fs.readFileSync(file, 'utf8').replace(/^\.pragma library\s*$/m, '')
const G = {}; vm.createContext(G); vm.runInContext(src, G)
const eq = (a, b) => assert.strictEqual(JSON.stringify(a), JSON.stringify(b))
let n = 0; const t = (name, fn) => { fn(); n++; console.log('ok -', name) }

const grid = { cols: 19, rows: 9 }
const A = { id: 'a', type: 'media', c: 10, r: 0, cols: 3, rows: 2 }
const B = { id: 'b', type: 'clock', c: 14, r: 0, cols: 3, rows: 1 }
const W = [A, B]
const icons = { '0,0': true, '0,1': true }

t('fits on free cells', () => assert(G.fits(grid, W, icons, 'a', 5, 3, 3, 2)))
t('no fit over another widget', () => assert(!G.fits(grid, W, icons, 'a', 13, 0, 3, 2)))
t('fits on its own old cells', () => assert(G.fits(grid, W, icons, 'a', 11, 0, 3, 2)))
t('no fit over icons', () => assert(!G.fits(grid, W, icons, 'a', 0, 0, 3, 2)))
t('no fit past right edge', () => assert(!G.fits(grid, W, icons, 'a', 17, 0, 3, 2)))
t('no fit past bottom edge', () => assert(!G.fits(grid, W, icons, 'a', 5, 8, 3, 2)))
t('drop on another widget goes back, size kept', () => eq(G.dropAt(grid, W, icons, A, 14, 0), { c: 10, r: 0 }))
t('drop on free spot moves', () => eq(G.dropAt(grid, W, icons, A, 4, 4), { c: 4, r: 4 }))
t('dropping never changes other widgets', () => {
  const before = JSON.stringify(W); G.dropAt(grid, W, icons, A, 14, 0); assert.strictEqual(JSON.stringify(W), before)
})
t('resize grows when free', () => eq(G.clampSize(grid, W, icons, A, 4, 3, 3, 2), { cols: 4, rows: 3 }))
t('resize stops at neighbour', () => eq(G.clampSize(grid, W, icons, A, 6, 2, 3, 2), { cols: 4, rows: 2 }))
t('resize respects minimum', () => eq(G.clampSize(grid, W, icons, A, 1, 1, 3, 2), { cols: 3, rows: 2 }))
t('resize stops at screen edge', () => {
  const C = { id: 'c', c: 16, r: 5, cols: 2, rows: 2 }
  eq(G.clampSize(grid, [C], {}, C, 9, 9, 2, 2), { cols: 3, rows: 4 })
})
t('nearest free avoids widgets and icons', () => {
  const s = G.nearestFree(grid, W, icons, 'new', 0, 0, 3, 2); assert(s && G.fits(grid, W, icons, 'new', s.c, s.r, 3, 2))
})
t('pixel entries convert to cells', () => {
  const e = G.fromPixels({ id: 'm', type: 'media', x: 1550, y: 14, w: 282, h: 206 }, 14, 96, 106, 4, 2)
  eq([e.c, e.r, e.cols, e.rows, e.x], [16, 0, 3, 2, undefined])
})
t('pixel entry without size gets defaults', () => {
  const e = G.fromPixels({ id: 'k', x: 1454, y: 332 }, 14, 96, 106, 3, 1); eq([e.c, e.r, e.cols, e.rows], [15, 3, 3, 1])
})
t('cell entries pass through', () => { const e = { id: 'z', c: 1, r: 1, cols: 2, rows: 2 }; assert.strictEqual(G.fromPixels(e, 14, 96, 106, 3, 1), e) })
console.log(`\n${n} teszt sikeres`)
