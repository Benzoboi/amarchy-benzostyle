// Turns Dash to Panel's single bar into separate floating islands, like the
// old Omarchy desktop: the panel itself stays transparent (benzo-gnome-setup
// sets its opacity to 0) and each run of adjacent elements gets its own
// rounded background. Dash to Panel rebuilds its panels on settings and
// monitor changes and emits 'panels-created' each time, so the classes are
// put back then.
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

export default class BenzoIslands extends Extension {
    enable() {
        this._styled = [];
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
    }

    disable() {
        if (this._extensionStateId)
            Main.extensionManager.disconnect(this._extensionStateId);
        if (this._panelsCreatedId)
            global.dashToPanel?.disconnect(this._panelsCreatedId);
        this._extensionStateId = this._panelsCreatedId = null;
        this._clear();
        this._styled = null;
    }

    _clear() {
        this._styled.forEach(actor => CLASSES.forEach(c => actor.remove_style_class_name(c)));
        this._styled = [];
    }

    _apply() {
        this._clear();
        for (const panel of global.dashToPanel?.panels ?? []) {
            const map = panel.allocationMap ?? {};
            for (const island of ISLANDS) {
                const actors = island.map(name => map[name]?.actor).filter(a => a);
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
                    this._styled.push(actor);
                });
            }
        }
    }
}
