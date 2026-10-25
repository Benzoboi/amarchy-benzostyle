// benzo: Windows-like Win+Up / Win+Down for KWin.
//  Win+Up    maximize
//  Win+Down  a maximized (or half / quarter snapped) window gets its old size
//            back; any other window is minimized
// KWin's own Meta+Up / Meta+Down (quick tile top / bottom) are unbound by
// benzo-plasma-setup, so these shortcuts can take the keys.

function maximized(w) {
    var a = workspace.clientArea(KWin.MaximizeArea, w);
    var g = w.frameGeometry;
    return Math.abs(g.x - a.x) <= 2 && Math.abs(g.y - a.y) <= 2 &&
        Math.abs(g.width - a.width) <= 2 && Math.abs(g.height - a.height) <= 2;
}

registerShortcut("benzo-maximize", "benzo: Maximize (Win+Up)", "Meta+Up", function () {
    var w = workspace.activeWindow;
    if (w && w.maximizable && !maximized(w))
        w.setMaximize(true, true);
});

registerShortcut("benzo-restore-minimize", "benzo: Restore or minimize (Win+Down)", "Meta+Down", function () {
    var w = workspace.activeWindow;
    if (!w)
        return;
    if (maximized(w)) {
        w.setMaximize(false, false);
    } else if (w.tile) {
        w.tile = null;
    } else if (w.minimizable) {
        w.minimized = true;
    }
});
