// A small Claude logo in the tray with the Claude Code plan usage, like the
// Omarchy bar's agents widget: the label is the 5-hour session use, the menu
// shows the session and weekly limits with their reset times. The numbers
// come from Omarchy's own omarchy-agent-usage-update, which writes
// ~/.local/state/omarchy/agents/usage/claude.json; we run it every 5 minutes
// (and when the menu opens on stale data) and read that file.
import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import St from 'gi://St';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

const REFRESH_SECONDS = 300;
const STALE_SECONDS = 60;
const ALARM = 0.9;
const DAYS = ['', 'hétfő', 'kedd', 'szerda', 'csütörtök', 'péntek', 'szombat', 'vasárnap'];
const LABELS = {
    'Session (5-hour)': '5 órás keret',
    'Weekly (7-day)': 'Heti keret',
};

function usageFile() {
    const state = GLib.getenv('XDG_STATE_HOME') || GLib.build_filenamev([GLib.get_home_dir(), '.local', 'state']);
    return GLib.build_filenamev([state, 'omarchy', 'agents', 'usage', 'claude.json']);
}

function resetText(iso) {
    if (!iso)
        return '';
    const when = GLib.DateTime.new_from_iso8601(iso, null)?.to_local();
    if (!when)
        return '';
    const now = GLib.DateTime.new_now_local();
    const time = when.format('%H:%M');
    if (when.get_day_of_year() === now.get_day_of_year() && when.get_year() === now.get_year())
        return `visszaáll ma ${time}`;
    return `visszaáll ${DAYS[when.get_day_of_week()]} ${time}`;
}

export default class BenzoClaude extends Extension {
    enable() {
        this._button = new PanelMenu.Button(0.5, 'Claude', false);
        const box = new St.BoxLayout({style_class: 'benzo-claude-box'});
        box.add_child(new St.Icon({
            gicon: Gio.FileIcon.new(this.dir.get_child('claude.svg')),
            style_class: 'benzo-claude-icon',
        }));
        this._label = new St.Label({text: '…', style_class: 'benzo-claude-label', y_align: Clutter.ActorAlign.CENTER});
        box.add_child(this._label);
        this._button.add_child(box);

        this._section = new PopupMenu.PopupMenuSection();
        this._button.menu.addMenuItem(this._section);
        this._button.menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());
        this._button.menu.addAction('Frissítés', () => this._refresh());
        this._button.menu.connect('open-state-changed', (_menu, open) => {
            if (open && this._age() > STALE_SECONDS)
                this._refresh();
        });

        Main.panel.addToStatusArea('benzo-claude', this._button, 0, 'right');
        this._read();
        this._refresh();
        this._timer = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, REFRESH_SECONDS, () => {
            this._refresh();
            return GLib.SOURCE_CONTINUE;
        });
    }

    disable() {
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = 0;
        this._proc?.force_exit();
        this._proc = null;
        this._button?.destroy();
        this._button = this._label = this._section = this._record = null;
    }

    _age() {
        const updated = this._record?.updatedAt && GLib.DateTime.new_from_iso8601(this._record.updatedAt, null);
        if (!updated)
            return Infinity;
        return GLib.DateTime.new_now_utc().difference(updated) / GLib.USEC_PER_SEC;
    }

    _refresh() {
        if (this._proc)
            return;
        try {
            this._proc = Gio.Subprocess.new(['omarchy-agent-usage-update', '--limits-only', 'claude'],
                Gio.SubprocessFlags.STDOUT_SILENCE | Gio.SubprocessFlags.STDERR_SILENCE);
        } catch (e) {
            // no Omarchy updater on this system: keep what the file says
            console.warn(`benzo-claude: ${e.message}`);
            return;
        }
        const proc = this._proc;
        proc.wait_async(null, () => {
            if (this._proc !== proc)
                return;
            this._proc = null;
            this._read();
        });
    }

    _read() {
        try {
            const [, bytes] = GLib.file_get_contents(usageFile());
            this._record = JSON.parse(new TextDecoder().decode(bytes));
        } catch {
            this._record = null;
        }
        this._render();
    }

    _render() {
        if (!this._button)
            return;
        const limits = (this._record?.limits ?? []).filter(l => Number(l.percent) >= 0);
        const session = limits.find(l => /5-hour|session/i.test(l.label)) ?? limits[0];
        const top = Math.max(0, ...limits.map(l => Number(l.percent)));
        this._label.text = session ? `${Math.round(Number(session.percent) * 100)}%` : '–';
        if (top >= ALARM)
            this._label.add_style_class_name('benzo-claude-alarm');
        else
            this._label.remove_style_class_name('benzo-claude-alarm');

        this._section.removeAll();
        const title = ['Claude', this._record?.tierLabel].filter(t => t).join(' · ');
        this._section.addMenuItem(new PopupMenu.PopupMenuItem(title, {reactive: false}));
        if (!limits.length)
            this._section.addMenuItem(new PopupMenu.PopupMenuItem('Nincs adat', {reactive: false}));
        for (const limit of limits) {
            const percent = Number(limit.percent);
            const item = new PopupMenu.PopupBaseMenuItem({reactive: false});
            const column = new St.BoxLayout({vertical: true, style_class: 'benzo-claude-row', x_expand: true});
            column.add_child(new St.Label({text: `${LABELS[limit.label] ?? limit.label}: ${Math.round(percent * 100)}%`}));
            const bar = new St.Widget({style_class: 'benzo-claude-bar', x_expand: true});
            const fill = new St.Widget({style_class: 'benzo-claude-fill'});
            if (percent >= ALARM)
                fill.add_style_class_name('benzo-claude-alarm');
            bar.add_child(fill);
            bar.connect('notify::width', () => fill.set_width(Math.round(bar.width * Math.min(1, percent))));
            column.add_child(bar);
            const reset = resetText(limit.resetsAt);
            if (reset)
                column.add_child(new St.Label({text: reset, style_class: 'benzo-claude-dim'}));
            item.add_child(column);
            this._section.addMenuItem(item);
        }
        const status = this._record?.usageStatusText;
        if (status)
            this._section.addMenuItem(new PopupMenu.PopupMenuItem(status, {reactive: false}));
    }
}
