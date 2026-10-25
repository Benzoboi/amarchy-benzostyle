// benzo: the Omarchy desktop rebuilt from Plasma's own parts (Plasma shell
// script; run with benzo-plasma-layout). Replaces every panel and the widgets
// of the main desktop, like the Omarchy benzo.dock / benzo.bar setup:
//  - on every screen, bottom center: floating dock, start menu + pinned / running apps
//    (pins from ~/.local/state/benzo-dock/pins.json, filled in by the wrapper)
//  - bottom right: tray pill (tray icons + clock), like the corner bar
//  - bottom left: power pill (lock / log out / restart / shut down)
//  - all three dodge windows: a maximized window gets the whole screen, and
//    windows may go down to the bottom edge (no reserved strip)
//  - desktop: the ~/Asztal icons (folder view) and the widgets on the right
var LAUNCHERS = __LAUNCHERS__;

panels().forEach(function (p) { p.remove(); });

function pill(screen, align, height) {
  var p = new Panel("org.kde.panel");
  p.screen = screen;
  p.location = "bottom";
  p.height = height;
  p.lengthMode = "fit";
  p.alignment = align;
  p.floating = true;
  p.hiding = "dodgewindows";
  return p;
}

// every screen gets its own set, the dock shows the apps on that screen
// (like the Omarchy dock on each monitor)
for (var s = 0; s < screenCount; s++) {
  // --- the dock ---
  var dock = pill(s, "center", 56); // 40 px icons, like the Omarchy dock
  var start = dock.addWidget("org.kde.plasma.kickoff");
  start.currentConfigGroup = ["General"];
  start.writeConfig("icon", userDataPath("data", "benzo/icons/start.svg")); // the Omarchy dock's apps button (benzo-plasma-colors)
  var tasks = dock.addWidget("org.kde.plasma.icontasks");
  tasks.currentConfigGroup = ["General"];
  tasks.writeConfig("launchers", LAUNCHERS);
  tasks.writeConfig("showOnlyCurrentDesktop", "false");
  tasks.writeConfig("showOnlyCurrentScreen", screenCount > 1 ? "true" : "false");
  tasks.writeConfig("groupingStrategy", "1");
  tasks.writeConfig("middleClickAction", "Close");
  tasks.writeConfig("maxStripes", "1");

  // --- the corner (tray + clock) ---
  var corner = pill(s, "right", 44);
  corner.addWidget("org.kde.plasma.systemtray");
  var clock = corner.addWidget("org.kde.plasma.digitalclock");
  clock.currentConfigGroup = ["Appearance"];
  clock.writeConfig("showDate", "true");
  clock.writeConfig("dateFormat", "shortDate");
  clock.writeConfig("use24hFormat", "2");
  corner.addWidget("org.kde.plasma.showdesktop");

  // --- the power tray ---
  var power = pill(s, "left", 44);
  var lo = power.addWidget("org.kde.plasma.lock_logout");
  lo.currentConfigGroup = ["General"];
  lo.writeConfig("show_lockScreen", "true");
  lo.writeConfig("show_requestShutDown", "true");
  lo.writeConfig("show_requestReboot", "true");
  lo.writeConfig("show_requestLogout", "true");
  lo.writeConfig("show_suspendToRam", "true");
  lo.writeConfig("show_requestLogoutScreen", "false");
  lo.writeConfig("show_switchUser", "false");
  lo.writeConfig("show_suspendToDisk", "false");
}

// --- desktop icons like the Omarchy desktop: 48 px, top-down columns from
// the top left (like Windows), image thumbnails ---
desktops().forEach(function (d) {
  d.currentConfigGroup = ["General"];
  d.writeConfig("iconSize", "2");
  d.writeConfig("arrangement", "1");
  d.writeConfig("previews", "true");
});

// --- desktop widgets on the main screen (right half, like the Omarchy grid) ---
var desk = desktopForScreen(0);
desk.widgets().forEach(function (w) { w.remove(); });
var W = screenGeometry(0).width;
function cell(c) { return Math.round(W * c / 20); }
var CH = 106;
var added = [];
function widget(plugin, c, r, cols, rows) {
  if (knownWidgetTypes.indexOf(plugin) === -1) return null;
  var w = desk.addWidget(plugin, cell(c), 16 + r * CH, cell(c + cols) - cell(c) - 8, rows * CH - 8);
  added.push(plugin);
  return w;
}
widget("org.kde.plasma.notes", 10, 0, 3, 3);
widget("org.kde.plasma.digitalclock", 13, 3, 3, 1);
widget("org.kde.plasma.mediacontroller", 16, 0, 4, 2);
var sys = widget("org.kde.plasma.systemmonitor.cpucore", 13, 4, 3, 3);
widget("org.kde.plasma.systemmonitor.memory", 16, 2, 4, 2);
widget("org.kde.plasma.calendar", 16, 4, 4, 3);
widget("org.kde.plasma.weather", 13, 0, 3, 3);
print("widgets: " + added.join(" "));
