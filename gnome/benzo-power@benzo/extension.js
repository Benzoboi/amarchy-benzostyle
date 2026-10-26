// Small power buttons at the left end of the panel (Dash to Panel puts the
// panel's left box there): lock (only with GDM), sleep, log out, restart,
// shut down. The last three go through gnome-session-quit, which asks for
// confirmation itself.
import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';
import St from 'gi://St';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

const ACTIONS = [
    {id: 'lock', icon: 'system-lock-screen-symbolic', tip: 'Zárolás', run: () => Main.screenShield.lock(true)},
    {id: 'suspend', icon: 'weather-clear-night-symbolic', tip: 'Alvó mód', argv: ['systemctl', 'suspend']},
    {id: 'logout', icon: 'system-log-out-symbolic', tip: 'Kijelentkezés', argv: ['gnome-session-quit', '--logout']},
    {id: 'reboot', icon: 'system-reboot-symbolic', tip: 'Újraindítás', argv: ['gnome-session-quit', '--reboot']},
    {id: 'shutdown', icon: 'system-shutdown-symbolic', tip: 'Kikapcsolás', argv: ['gnome-session-quit', '--power-off']},
];

export default class BenzoPower extends Extension {
    enable() {
        // GNOME only locks through GDM; with SDDM there is no screen shield,
        // so the lock button would do nothing
        const actions = ACTIONS.filter(a => a.id !== 'lock' || Main.screenShield);
        this._buttons = actions.map((action, i) => {
            const button = new PanelMenu.Button(0.5, action.tip, true);
            button.accessible_name = action.tip;
            button.add_style_class_name('benzo-power-button');
            button.add_child(new St.Icon({icon_name: action.icon, style_class: 'system-status-icon'}));
            button.connect('button-release-event', () => {
                this._run(action);
                return Clutter.EVENT_STOP;
            });
            Main.panel.addToStatusArea(`benzo-power-${action.id}`, button, i, 'left');
            return button;
        });
    }

    disable() {
        this._buttons?.forEach(b => b.destroy());
        this._buttons = null;
    }

    _run(action) {
        if (action.run) {
            action.run();
            return;
        }
        try {
            GLib.spawn_async(null, action.argv, null, GLib.SpawnFlags.SEARCH_PATH, null);
        } catch (e) {
            logError(e, `benzo-power: ${action.argv.join(' ')}`);
        }
    }
}
