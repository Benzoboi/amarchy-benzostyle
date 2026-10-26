// Turns Dash to Panel's single bar into separate floating islands, like the
// old Omarchy desktop: the panel itself stays transparent (benzo-gnome-setup
// sets its opacity to 0) and each run of adjacent elements gets its own
// rounded background.
//
// All islands stay out, unless a maximized or fullscreen window covers that
// monitor. Then they hide: the mouse at the bottom edge brings out only the
// island for that part of the edge (left 300px: power buttons, right 300px:
// tray, the middle: start menu + taskbar). An island
// stays out while the mouse is on it or one of its menus / window previews is
// open. The panel reserves no space and lets clicks through, so windows use
// the whole screen.
//
// Dash to Panel rebuilds its panels on settings and monitor changes and emits
// 'panels-created' each time, so everything is set up again then.
import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

// Runs of Dash to Panel elements that form one island, left to right
// (element names as in its panel-element-positions setting).
const ISLANDS = [
    ['leftBox'],                                // benzo-power
    ['centerBox', 'taskbar'],                   // ArcMenu button + apps
    ['rightBox', 'dateMenu', 'systemMenu'],     // tray, clock, system menu
];
const CLASSES = ['benzo-island', 'benzo-island-single', 'benzo-island-start',
    'benzo-island-mid', 'benzo-island-end'];

const CORNER = 300;       // px of the bottom edge that belong to the side islands
const EDGE = 2;           // px from the bottom that count as "at the edge"
const HOVER_MARGIN = 12;  // px around a shown island that still keep it out
const HIDE_DELAY = 400;   // ms
const SLIDE = 80;         // px a hidden island moves down (off the screen)
const ANIM_TIME = 180;    // ms

export default class BenzoIslands extends Extension {
    enable() {
        this._islands = [];
        this._signals = [];
        this._apply();
        this._panelsCreatedId = global.dashToPanel?.connect('panels-created', () => this._apply());
        // Dash to Panel enabled after us: global.dashToPanel appears later
        if (!this._panelsCreatedId) {
            this._extensionStateId = Main.extensionManager.connect('extension-state-changed', () => {
                if (this._panelsCreatedId || !global.dashToPanel)
                    return;
                this._panelsCreatedId = global.dashToPanel.connect('panels-created', () => this._apply());
                this._apply();
            });
        }
        // GNOME 51 dropped ui/pointerWatcher.js; the cursor tracker reports moves
        this._cursorTracker = global.backend.get_cursor_tracker();
        this._cursorMovedId = this._cursorTracker.connect('position-invalidated', () => this._update());
        this._overviewIds = [
            Main.overview.connect('showing', () => this._update()),
            Main.overview.connect('hidden', () => this._update()),
        ];
        // anything that can cover a monitor or uncover it
        this._uncoveredMonitors = new Set();
        this._windowSignals = [
            [global.display, 'restacked'],
            [global.display, 'window-entered-monitor'],
            [global.display, 'window-left-monitor'],
            [global.window_manager, 'map'],
            [global.window_manager, 'minimize'],
            [global.window_manager, 'unminimize'],
            [global.window_manager, 'destroy'],
            [global.window_manager, 'size-changed'],
            [global.display, 'in-fullscreen-changed'],
            [global.workspace_manager, 'active-workspace-changed'],
        ].flatMap(([obj, signal]) => {
            // a signal a future GNOME renames must not take the whole extension down
            try {
                return [[obj, obj.connect(signal, () => this._queueWindowCheck())]];
            } catch (e) {
                console.warn(`benzo-islands: no ${signal} signal: ${e.message}`);
                return [];
            }
        });
        this._checkWindows();
    }

    disable() {
        if (this._cursorMovedId)
            this._cursorTracker.disconnect(this._cursorMovedId);
        this._cursorMovedId = 0;
        this._cursorTracker = null;
        this._overviewIds?.forEach(id => Main.overview.disconnect(id));
        this._overviewIds = null;
        this._windowSignals?.forEach(([obj, id]) => obj.disconnect(id));
        this._windowSignals = null;
        if (this._windowCheckId)
            GLib.source_remove(this._windowCheckId);
        this._windowCheckId = 0;
        if (this._extensionStateId)
            Main.extensionManager.disconnect(this._extensionStateId);
        if (this._panelsCreatedId)
            global.dashToPanel?.disconnect(this._panelsCreatedId);
        this._extensionStateId = this._panelsCreatedId = null;
        this._clear();
        this._islands = this._signals = null;
    }

    _clear() {
        // after 'panels-created' the old panels are already destroyed: only
        // what still lives gets restored
        const alive = new Set(global.dashToPanel?.panels ?? []);
        this._signals.forEach(([obj, id]) => {
            try {
                obj.disconnect(id);
            } catch {}
        });
        this._signals = [];
        for (const island of this._islands) {
            if (island.hideTimeout)
                GLib.source_remove(island.hideTimeout);
            if (!alive.has(island.panel))
                continue;
            for (const actor of island.actors) {
                actor.remove_all_transitions();
                actor.translation_y = 0;
                actor.opacity = 255;
            }
        }
        for (const panel of (this._panels ?? []).filter(p => alive.has(p)))
            this._setPanelChrome(panel, true);
        this._islands.filter(i => alive.has(i.panel)).flatMap(i => i.actors)
            .forEach(actor => CLASSES.forEach(c => actor.remove_style_class_name(c)));
        this._islands = [];
        this._panels = [];
        Main.layoutManager._queueUpdateRegions();
    }

    // reserve = true gives the panel back what Dash to Panel set up: a strut at
    // the bottom and clicks on the whole bar. Without it only the islands' own
    // buttons are reactive, so clicks on the empty bar reach the windows below
    // (GNOME 50+ has no chrome input region any more, picking decides).
    _setPanelChrome(panel, reserve) {
        const boxData = this._trackedData(panel.panelBox);
        if (boxData)
            boxData.affectsStruts = reserve;
        for (const actor of [panel, panel.panel, panel.panelBox]) {
            if (!actor)
                continue;
            if (reserve && actor._benzoReactive !== undefined) {
                actor.reactive = actor._benzoReactive;
                delete actor._benzoReactive;
            } else if (!reserve && actor._benzoReactive === undefined) {
                actor._benzoReactive = actor.reactive;
                actor.reactive = false;
            }
        }
    }

    _trackedData(actor) {
        const i = actor ? Main.layoutManager._findActor(actor) : -1;
        return i >= 0 ? Main.layoutManager._trackedActors[i] : null;
    }

    _apply() {
        this._clear();
        this._panels = [...(global.dashToPanel?.panels ?? [])];
        for (const panel of this._panels) {
            this._setPanelChrome(panel, false);
            const map = panel.allocationMap ?? {};
            ISLANDS.forEach((names, index) => {
                const actors = names.map(name => map[name]?.actor).filter(a => a);
                if (!actors.length)
                    return;
                actors.forEach((actor, i) => {
                    let part = 'mid';
                    if (actors.length === 1)
                        part = 'single';
                    else if (i === 0)
                        part = 'start';
                    else if (i === actors.length - 1)
                        part = 'end';
                    actor.add_style_class_name('benzo-island');
                    actor.add_style_class_name(`benzo-island-${part}`);
                    actor.translation_y = SLIDE;
                    actor.opacity = 0;
                });
                this._islands.push({panel, index, actors, shown: false, hideTimeout: 0});
            });
            // a menu or window preview opened from an island keeps it out (and
            // brings it out when opened from the keyboard, e.g. Super for ArcMenu)
            for (const indicator of Object.values(panel.statusArea ?? {})) {
                if (indicator?.menu?.connect)
                    this._signals.push([indicator.menu, indicator.menu.connect('open-state-changed', () => this._update())]);
            }
            const preview = panel.taskbar?.previewMenu;
            if (preview)
                this._signals.push([preview, preview.connect('open-state-changed', () => this._update())]);
        }
        Main.layoutManager._queueUpdateRegions();
        this._update();
    }

    _queueWindowCheck() {
        if (this._windowCheckId)
            return;
        // after the window settled (a closing window still counts at 'destroy')
        this._windowCheckId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 150, () => {
            this._windowCheckId = 0;
            this._checkWindows();
            return GLib.SOURCE_REMOVE;
        });
    }

    // which monitors have no maximized or fullscreen window on the active
    // workspace (DING's own desktop window and taskbar-less helpers don't count)
    _checkWindows() {
        const workspace = global.workspace_manager.get_active_workspace();
        const covered = new Set();
        for (const actor of global.get_window_actors()) {
            const w = actor.meta_window;
            if (!w || w.minimized || w.skip_taskbar || w.customJS_ding)
                continue;
            if (w.window_type !== Meta.WindowType.NORMAL && w.window_type !== Meta.WindowType.DIALOG &&
                w.window_type !== Meta.WindowType.MODAL_DIALOG)
                continue;
            if (!w.located_on_workspace(workspace) || !w.showing_on_its_workspace())
                continue;
            if (w.is_fullscreen() || w.is_maximized())
                covered.add(w.get_monitor());
        }
        this._uncoveredMonitors = new Set(Main.layoutManager.monitors.map(m => m.index).filter(i => !covered.has(i)));
        this._update();
    }

    _wanted(island, x, y) {
        if (Main.overview.visible)
            return true;
        const {panel, index, actors} = island;
        if (panel.monitor && this._uncoveredMonitors?.has(panel.monitor.index))
            return true;
        if (panel.taskbar?.previewMenu?.opened && actors.includes(panel.taskbar.actor))
            return true;
        const source = panel.menuManager?.activeMenu?.sourceActor;
        if (source && actors.some(a => a.contains(source)))
            return true;

        const mon = panel.monitor;
        if (!mon || x < mon.x || x >= mon.x + mon.width || y < mon.y || y >= mon.y + mon.height)
            return false;
        if (y >= mon.y + mon.height - EDGE) {
            const zone = x < mon.x + CORNER ? 0 : x >= mon.x + mon.width - CORNER ? 2 : 1;
            if (zone === index)
                return true;
        }
        if (!island.shown)
            return false;
        return actors.some(actor => {
            const [ax, ay] = actor.get_transformed_position();
            const [aw, ah] = actor.get_transformed_size();
            return x >= ax - HOVER_MARGIN && x < ax + aw + HOVER_MARGIN &&
                y >= ay - HOVER_MARGIN && y < ay + ah + SLIDE;
        });
    }

    _pointer() {
        const [coords] = global.backend.get_cursor_tracker().get_pointer();
        return [coords.x, coords.y];
    }

    _update() {
        if (!this._islands?.length)
            return;
        const [x, y] = this._pointer();
        for (const island of this._islands) {
            if (this._wanted(island, x, y)) {
                if (island.hideTimeout) {
                    GLib.source_remove(island.hideTimeout);
                    island.hideTimeout = 0;
                }
                if (!island.shown)
                    this._show(island, true);
            } else if (island.shown && !island.hideTimeout) {
                island.hideTimeout = GLib.timeout_add(GLib.PRIORITY_DEFAULT, HIDE_DELAY, () => {
                    island.hideTimeout = 0;
                    const [px, py] = this._pointer();
                    if (!this._wanted(island, px, py))
                        this._show(island, false);
                    return GLib.SOURCE_REMOVE;
                });
            }
        }
    }

    _show(island, shown) {
        island.shown = shown;
        for (const actor of island.actors) {
            actor.ease({
                translation_y: shown ? 0 : SLIDE,
                opacity: shown ? 255 : 0,
                duration: ANIM_TIME,
                mode: Clutter.AnimationMode.EASE_OUT_QUAD,
                onComplete: () => Main.layoutManager._queueUpdateRegions(),
            });
        }
        Main.layoutManager._queueUpdateRegions();
    }
}
