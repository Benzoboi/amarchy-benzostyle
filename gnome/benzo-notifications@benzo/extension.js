// Notification banners in the top right corner, like Omarchy's, instead of
// the top middle. GNOME's panel puts them back under the clock whenever the
// session mode updates its boxes (and Dash to Panel moves the clock away from
// the top bar, so that lands in the middle), hence the re-apply on 'updated'.
import Clutter from 'gi://Clutter';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

export default class BenzoNotifications extends Extension {
    enable() {
        this._oldAlignment = Main.messageTray.bannerAlignment;
        this._apply();
        this._sessionId = Main.sessionMode.connect('updated', () => this._apply());
    }

    disable() {
        if (this._sessionId)
            Main.sessionMode.disconnect(this._sessionId);
        this._sessionId = 0;
        Main.messageTray.bannerAlignment = this._oldAlignment ?? Clutter.ActorAlign.CENTER;
    }

    _apply() {
        Main.messageTray.bannerAlignment = Clutter.ActorAlign.END;
    }
}
