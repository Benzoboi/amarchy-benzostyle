// winsnap: Windows-style window snapping for floating windows in Hyprland.
//
//  - Drag a window to the top edge of a monitor   -> maximize
//  - Drag it to the left / right edge             -> half of the screen
//  - Drag it into a corner                        -> quarter of the screen
//  - A translucent preview shows where it will land; release to snap.
//  - Like Windows 11: dragging a snapped/maximized window away restores it
//    under the cursor at its normal size (the size it had before), the same
//    part of the title bar under the cursor. A window that is not snapped is
//    never resized by grabbing it. When the normal size is unknown or not
//    usable (too small to be real, or for a drag about the whole screen
//    anyway) a Windows-like default is used: 70% x 75% of the screen.
//  - Between two monitors the cursor stops at the shared edge while a window
//    is dragged (an edge barrier like KDE's), so that edge snaps too; push on
//    to cross over.
//  - Maximized windows can't be resized from their edges (like Windows).
//  - The invisible resize border around a window only works over the empty
//    desktop: over another window the cursor belongs to that window.
//
// The snap state of a window is only trusted while the window still sits
// exactly where winsnap put it: once anything else moves or resizes it (the
// user, the app, a script), it simply counts as a normal window again. So the
// state can never go stale.
//
// Apps that draw their own title bar (Brave, Discord, GTK apps...) ask for
// minimize / maximize through xdg-shell: minimize sends them to the dock like
// our title bar button, maximize uses winsnap's maximize (Hyprland's own
// handling is turned off with the suppress_event = "maximize" window rule).
//
// Snap Assist: after a window snaps to a half, the dock (benzo.dock) is asked to
// offer the other windows for the remaining half.
//
// Lua API (hl.plugin.winsnap.*):
//   toggle_maximize(address?)  maximize the window (default: active), or restore it
//   snap_window(address, zone, monitor?)  snap a window, zone = "left" | "right" |
//                      "max" | "topleft" | "topright" | "bottomleft" | "bottomright"
//   restore(address)   un-snap / un-maximize a window
//   key(dir)           Win+Arrow behaviour, dir = "left" | "right" | "up" | "down".
//                      Returns "minimize" when the window should be minimized.
//   move_monitor(dir)  Win+Shift+Left/Right: the active window to the next
//                      monitor, keeping its snap / maximize state
//   state(address)     the window's zone right now ("none" when not snapped)
//   touched(address)   true once the user moved, resized or snapped the window
//   deco_top(address)  height of the grabbable decoration above the content
//   dialog(address)    true for dialogs (a window with a parent, or modal)
//   remembers()        true: winsnap keeps the per-app window memory
//   forget(class?)     drop the saved place of one app (or of all)

#define WLR_USE_UNSTABLE

#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/desktop/view/Window.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/state/ViewState.hpp>
#include <hyprland/src/desktop/state/ViewHitTester.hpp>
#include <hyprland/src/config/ConfigValue.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/layout/LayoutManager.hpp>
#include <hyprland/src/layout/supplementary/DragController.hpp>
#include <hyprland/src/layout/target/Target.hpp>
#include <hyprland/src/layout/space/Space.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/managers/KeybindManager.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>
#include <hyprland/src/managers/fullscreen/FullscreenController.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/pointer/PointerManager.hpp>
#include <hyprland/src/state/MonitorState.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/render/decorations/DecorationPositioner.hpp>
#include <hyprland/src/render/pass/RectPassElement.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/config/lua/bindings/LuaBindingsInternal.hpp>
#include <hyprland/src/config/shared/actions/ConfigActions.hpp>
#include <hyprland/src/config/supplementary/executor/Executor.hpp>
#define private public
#include <hyprland/src/protocols/XDGShell.hpp>
#undef private
#include <hyprland/protocols/xdg-shell.hpp>

#include <hyprland/src/debug/log/Logger.hpp>
#include <linux/input-event-codes.h>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <chrono>
#include <filesystem>
#include <fstream>
#include <unordered_map>
#include <format>
#include <list>
#include <string>
#include <vector>

extern "C" {
#include <lua.h>
#include <lauxlib.h>
}

inline HANDLE PHANDLE = nullptr;

static std::vector<CHyprSignalListener> g_listeners;

enum eZone : uint8_t {
    ZONE_NONE = 0,
    ZONE_MAX,
    ZONE_LEFT,
    ZONE_RIGHT,
    ZONE_TOPLEFT,
    ZONE_TOPRIGHT,
    ZONE_BOTTOMLEFT,
    ZONE_BOTTOMRIGHT,
};

struct SSnapState {
    PHLWINDOWREF  window;
    eZone         zone = ZONE_NONE;
    PHLMONITORREF mon;        // the monitor the zone is on
    CBox          placed;     // surface box winsnap put the window in
    CBox          restore;    // surface box before snapping (global coords)
    std::string   restoreMon; // the monitor `restore` was on
    bool          maxLook = false; // square corners, no border
    bool          touched = false; // the user moved / resized / snapped it
    bool          pendingMax = false; // the app asked to open maximized
    std::optional<CBox> dragOrigin;    // where the current drag picked it up
    std::chrono::steady_clock::time_point leftFullscreen; // when it last left fullscreen
};

struct SMemory {
    std::string mon;
    double      x = 0, y = 0, w = 0, h = 0;
    bool        max = false;
};
static std::unordered_map<std::string, SMemory> g_memory;

// a list: pointers to its elements stay valid while others are added
static std::list<SSnapState> g_states;

// drag tracking
static PHLWINDOWREF  g_dragWindow;
static eZone         g_dragZone = ZONE_NONE;
static PHLMONITORREF g_dragMonitor;
static CBox          g_previewBox; // global logical coords
static PHLMONITORREF g_previewMonitor;

// edge barrier between monitors while dragging
static constexpr double BARRIER = 90.0; // px to push through the shared edge
static PHLMONITORREF    g_barrierMon;   // monitor the cursor was on last
static Vector2D         g_barrierLast;
static double           g_barrierPush = 0;
static bool             g_warping     = false;

// where the left button went down; a drag only un-snaps after this many px
static Vector2D         g_pressPos;
static constexpr double DRAG_THRESHOLD = 5.0; // (hyprbars starts its drags after the same distance)

static void wslog(const std::string& msg) {
    static FILE* f = [] {
        // one log per compositor instance (a nested test Hyprland must not
        // overwrite the session's log)
        if (const char* path = getenv("WINSNAP_LOG"))
            return fopen(path, "w");
        const char* dir = getenv("XDG_RUNTIME_DIR");
        const char* sig = getenv("HYPRLAND_INSTANCE_SIGNATURE");
        std::string path = std::string(dir ? dir : "/tmp") + (sig ? std::string("/hypr/") + sig : std::string()) + "/winsnap.log";
        return fopen(path.c_str(), "w");
    }();
    if (f) {
        fprintf(f, "%s\n", msg.c_str());
        fflush(f);
    }
}
#define WSLOG(fmt, ...) wslog(std::format(fmt __VA_OPT__(, ) __VA_ARGS__))

static std::string boxStr(const CBox& b) {
    return std::format("{:.0f},{:.0f} {:.0f}x{:.0f}", b.x, b.y, b.w, b.h);
}

static std::string addrStr(PHLWINDOW w) {
    return std::format("0x{:x}", (uintptr_t)w.get());
}

static constexpr double EDGE        = 2.0;  // px from monitor edge that triggers a snap
static constexpr double CORNER_TOP  = 48.0; // px along the top edge that count as a corner
static constexpr double CORNER_SIDE = 0.2;  // fraction of height along side edges that counts as a corner
static constexpr double SAME        = 3.0;  // px: still "where winsnap put it"

static SSnapState* stateFor(PHLWINDOW w, bool create) {
    std::erase_if(g_states, [](const auto& s) { return s.window.expired(); });
    for (auto& s : g_states) {
        if (s.window.lock() == w)
            return &s;
    }
    if (!create || !w)
        return nullptr;
    g_states.push_back({.window = w});
    return &g_states.back();
}

static CBox zoneBox(PHLMONITOR mon, eZone zone) {
    const CBox A  = mon->logicalBoxMinusReserved();
    const auto hw = std::round(A.w / 2.0), hh = std::round(A.h / 2.0);
    switch (zone) {
        case ZONE_MAX: return mon->logicalBox(); // maximized covers everything, the bars hide
        case ZONE_LEFT: return {A.x, A.y, hw, A.h};
        case ZONE_RIGHT: return {A.x + hw, A.y, A.w - hw, A.h};
        case ZONE_TOPLEFT: return {A.x, A.y, hw, hh};
        case ZONE_TOPRIGHT: return {A.x + hw, A.y, A.w - hw, hh};
        case ZONE_BOTTOMLEFT: return {A.x, A.y + hh, hw, A.h - hh};
        case ZONE_BOTTOMRIGHT: return {A.x + hw, A.y + hh, A.w - hw, A.h - hh};
        default: return {};
    }
}

static const char* zoneName(eZone z) {
    switch (z) {
        case ZONE_MAX: return "max";
        case ZONE_LEFT: return "left";
        case ZONE_RIGHT: return "right";
        case ZONE_TOPLEFT: return "topleft";
        case ZONE_TOPRIGHT: return "topright";
        case ZONE_BOTTOMLEFT: return "bottomleft";
        case ZONE_BOTTOMRIGHT: return "bottomright";
        default: return "none";
    }
}

static eZone zoneFromName(const std::string& n) {
    for (const auto z : {ZONE_MAX, ZONE_LEFT, ZONE_RIGHT, ZONE_TOPLEFT, ZONE_TOPRIGHT, ZONE_BOTTOMLEFT, ZONE_BOTTOMRIGHT}) {
        if (n == zoneName(z))
            return z;
    }
    return ZONE_NONE;
}

static PHLMONITOR monitorNamed(const std::string& name) {
    for (auto& m : State::monitorState()->monitors()) {
        if (m->m_name == name)
            return m;
    }
    return nullptr;
}

static PHLMONITOR monitorAt(const Vector2D& p) {
    for (auto& m : State::monitorState()->monitors()) {
        if (m->m_enabled && m->logicalBox().containsPoint(p))
            return m;
    }
    return nullptr;
}

// For floating windows the layout target box is the surface box (decorations excluded).
static CBox surfaceBox(PHLWINDOW w) {
    return w->layoutTarget()->position();
}

static bool sameBox(const CBox& a, const CBox& b) {
    return std::abs(a.x - b.x) <= SAME && std::abs(a.y - b.y) <= SAME && std::abs(a.w - b.w) <= SAME && std::abs(a.h - b.h) <= SAME;
}

static bool isFullscreen(PHLWINDOW w) {
    return Fullscreen::controller()->isFullscreen(w);
}

// The window's zone, but only while it still sits where winsnap put it.
static eZone effectiveZone(PHLWINDOW w) {
    const auto* st = stateFor(w, false);
    if (!st || st->zone == ZONE_NONE || !w->m_isFloating || isFullscreen(w))
        return ZONE_NONE;
    return sameBox(surfaceBox(w), st->placed) ? st->zone : ZONE_NONE;
}

// Maximized windows are square and borderless, like on Windows. Applied right
// away (not through a spawned hyprctl) so it can never land out of order.
// Every app hears "maximized", all the time, like Hyprland does it itself:
// otherwise apps that draw their own frame (Brave, Discord and every other
// Chromium / Electron app) add an invisible shadow border around themselves,
// and Hyprland can't cut that off (it ignores the xdg window geometry offset):
// an empty strip on the left and top, the right side cut off, clicks off
// target. Their own maximize button then always asks to *un*maximize: winsnap
// takes that as a toggle (onClientStateRequest).
static void tellMaximized(PHLWINDOW w) {
    if (!w || w->m_isX11 || !w->m_xdgSurface || !w->m_xdgSurface->m_toplevel)
        return;
    w->m_xdgSurface->m_toplevel->setMaximized(true);
}

// After an app's own maximize request: one configure without "maximized",
// then (in a configure of its own, right after) "maximized" again. Chromium
// asks to unmaximize, then ignores its own button until it has seen that
// state once (it worked once, then never). Back to back, the app only draws
// the last state: no frame shows.
static void pulseMaximized(PHLWINDOW w) {
    if (!w || w->m_isX11 || !w->m_xdgSurface || !w->m_xdgSurface->m_toplevel)
        return;
    w->m_xdgSurface->m_toplevel->setMaximized(false);
    // (doLater runs in order: after the configure just scheduled)
    g_pEventLoopManager->doLater([ref = PHLWINDOWREF{w}] { tellMaximized(ref.lock()); });
}

static void setLook(PHLWINDOW w, bool maximized) {
    auto* st = stateFor(w, true);
    if (!st || st->maxLook == maximized)
        return;
    st->maxLook = maximized;
    for (const char* prop : {"rounding", "border_size"})
        (void)Config::Actions::setProp(prop, maximized ? "0" : "unset", w);
    // the border is part of the reserved area: recompute it now, the
    // placement below depends on it
    g_pDecorationPositioner->forceRecalcFor(w);
    g_pDecorationPositioner->onWindowUpdate(w);
}

// The look follows the real state (a maximized window that something else
// resized gets its border and corners back).
static void syncLook(PHLWINDOW w) {
    const auto* st = stateFor(w, false);
    if (st && st->maxLook && effectiveZone(w) != ZONE_MAX)
        setLook(w, false);
}

// The window belongs to the workspace of the monitor it is put on (like at the
// end of a drag), so it doesn't jump back or vanish with the other workspace.
static void adoptMonitor(PHLWINDOW w, PHLMONITOR mon) {
    if (!mon || w->m_monitor.lock() == mon || !mon->m_activeWorkspace)
        return;
    const auto ws = w->m_workspace;
    if (ws && ws->m_isSpecialWorkspace)
        return;
    w->layoutTarget()->assignToSpace(mon->m_activeWorkspace->m_space);
}

static void setSurfaceBox(PHLWINDOW w, CBox box) {
    box.round();
    g_layoutManager->setTargetGeom(box, w->layoutTarget());
    if (const auto mon = monitorAt(box.middle())) {
        adoptMonitor(w, mon);
        if (!sameBox(surfaceBox(w), box))
            g_layoutManager->setTargetGeom(box, w->layoutTarget());
    }
}

// Place the window so that its whole frame (title bar included) fills `box`.
static void placeWindow(PHLWINDOW w, const CBox& box) {
    const auto ext = w->getFullWindowReservedArea();
    setSurfaceBox(w, {box.pos() + ext.topLeft, box.size() - ext.topLeft - ext.bottomRight});
}

// Fit a surface box (plus its decorations) into a monitor's work area.
static CBox fitInto(PHLWINDOW w, CBox box, PHLMONITOR mon) {
    const CBox A   = mon->logicalBoxMinusReserved();
    const auto ext = w->getFullWindowReservedArea();
    box.w          = std::min(box.w, A.w - ext.topLeft.x - ext.bottomRight.x);
    box.h          = std::min(box.h, A.h - ext.topLeft.y - ext.bottomRight.y);
    box.x          = std::clamp(box.x, A.x + ext.topLeft.x, A.x + A.w - ext.bottomRight.x - box.w);
    box.y          = std::clamp(box.y, A.y + ext.topLeft.y, A.y + A.h - ext.bottomRight.y - box.h);
    return box;
}

// The same place on another monitor (relative to the work areas).
static CBox translateBox(const CBox& box, PHLMONITOR from, PHLMONITOR to) {
    if (!from || !to || from == to)
        return box;
    const CBox F = from->logicalBoxMinusReserved(), T = to->logicalBoxMinusReserved();
    return {T.x + (box.x - F.x) * (T.w / std::max(F.w, 1.0)), T.y + (box.y - F.y) * (T.h / std::max(F.h, 1.0)), box.w, box.h};
}

// A normal (restore) size that can't be used: too small to be a real window
// size (leftovers of the old shrink-on-grab rules). For a drag also one that
// is about the whole screen (new apps open that big): pulled off the top it
// would still fill the screen, so it comes loose at the default instead.
static bool unusableNormal(const CBox& box, const CBox& A, bool drag) {
    return box.w < 300 || box.h < 250 || (drag && box.w >= A.w * 0.85 && box.h >= A.h * 0.85);
}

// The surface box a snapped / maximized window gets back on `mon` (restore
// button / double-click: exactly its old size, like Windows; drag: see above).
static CBox normalBox(const SSnapState* st, PHLMONITOR mon, bool drag) {
    const CBox A   = mon->logicalBoxMinusReserved();
    CBox       box = st ? translateBox(st->restore, monitorNamed(st->restoreMon), mon) : CBox{};
    if (unusableNormal(box, A, drag))
        box = {A.x + A.w * 0.15, A.y + A.h * 0.125, std::round(A.w * 0.7), std::round(A.h * 0.75)};
    return box;
}

// The dock and the corner bar hide while a maximized window is on screen.
static void notifyShell() {
    Config::Supplementary::executor()->spawn("sleep 0.15; omarchy-shell -q benzodock refresh");
}

// Ask the dock to offer other windows for the half that is still free.
static void requestSnapAssist(PHLWINDOW w, PHLMONITOR mon, eZone zone) {
    if (zone != ZONE_LEFT && zone != ZONE_RIGHT)
        return;
    const eZone free = zone == ZONE_LEFT ? ZONE_RIGHT : ZONE_LEFT;
    const CBox  box  = zoneBox(mon, free);
    const auto  json = std::format(R"({{"monitor":"{}","zone":"{}","exclude":"{}","x":{:.0f},"y":{:.0f},"w":{:.0f},"h":{:.0f}}})", mon->m_name, zoneName(free),
                                   addrStr(w), box.x, box.y, box.w, box.h);
    WSLOG("snap assist {}", json);
    Config::Supplementary::executor()->spawn("omarchy-shell -q benzodock snapAssist '" + json + "'");
}

// `before`: the box to come back to (default: where the window is now)
static void snap(PHLWINDOW w, PHLMONITOR mon, eZone zone, std::optional<CBox> before = std::nullopt) {
    if (!w || !mon || zone == ZONE_NONE || !validMapped(w) || !w->m_isFloating || isFullscreen(w))
        return;
    auto* st = stateFor(w, true);
    if (effectiveZone(w) == ZONE_NONE) {
        st->restore = before.value_or(surfaceBox(w));
        // the monitor that box is on (not the window's: half of a window
        // dragged to the edge may already hang over the next monitor)
        auto from = monitorAt(st->restore.middle());
        if (!from)
            from = w->m_monitor.lock();
        st->restoreMon = from ? from->m_name : mon->m_name;
    }
    setLook(w, zone == ZONE_MAX);
    placeWindow(w, zoneBox(mon, zone));
    st->zone    = zone;
    st->mon     = mon;
    st->placed  = surfaceBox(w);
    st->touched = true;
    notifyShell();
    WSLOG("snap {} zone={} mon={} target={} -> now {}", addrStr(w), zoneName(zone), mon->m_name, boxStr(zoneBox(mon, zone)), boxStr(st->placed));
}

// Back to the size and place it had before it was snapped, on the monitor it
// is on now.
static void restore(PHLWINDOW w) {
    auto* st = stateFor(w, false);
    if (!st)
        return;
    const eZone zone = effectiveZone(w);
    st->zone         = ZONE_NONE;
    st->touched      = true;
    setLook(w, false);
    if (zone == ZONE_NONE)
        return;
    auto mon = st->mon.lock();
    if (!mon)
        mon = w->m_monitor.lock();
    if (!mon)
        return;
    setSurfaceBox(w, fitInto(w, normalBox(st, mon, false), mon));
    notifyShell();
    WSLOG("restore {} -> {}", addrStr(w), boxStr(surfaceBox(w)));
}

static void toggleMaximize(PHLWINDOW w) {
    if (!w || !validMapped(w) || isFullscreen(w))
        return;
    if (!w->m_isFloating)
        (void)Config::Actions::floatWindow(Config::Actions::TOGGLE_ACTION_ENABLE, w);
    if (!w->m_isFloating)
        return;
    if (effectiveZone(w) == ZONE_MAX)
        restore(w);
    else
        snap(w, w->m_monitor.lock(), ZONE_MAX);
}

static eZone zoneAt(const Vector2D& c, PHLMONITOR mon) {
    const CBox M = mon->logicalBox();
    const bool top = c.y <= M.y + EDGE, left = c.x <= M.x + EDGE, right = c.x >= M.x + M.w - 1 - EDGE;

    if (left) {
        if (c.y < M.y + M.h * CORNER_SIDE)
            return ZONE_TOPLEFT;
        if (c.y > M.y + M.h * (1 - CORNER_SIDE))
            return ZONE_BOTTOMLEFT;
        return ZONE_LEFT;
    }
    if (right) {
        if (c.y < M.y + M.h * CORNER_SIDE)
            return ZONE_TOPRIGHT;
        if (c.y > M.y + M.h * (1 - CORNER_SIDE))
            return ZONE_BOTTOMRIGHT;
        return ZONE_RIGHT;
    }
    if (top) {
        if (c.x < M.x + CORNER_TOP)
            return ZONE_TOPLEFT;
        if (c.x > M.x + M.w - CORNER_TOP)
            return ZONE_TOPRIGHT;
        return ZONE_MAX;
    }
    return ZONE_NONE;
}

static void damagePreview() {
    if (auto m = g_previewMonitor.lock())
        g_pHyprRenderer->damageMonitor(m);
}

static void setPreview(PHLMONITOR mon, eZone zone) {
    damagePreview();
    if (zone == ZONE_NONE || !mon) {
        g_previewMonitor.reset();
        g_previewBox = {};
        return;
    }
    g_previewMonitor = mon;
    g_previewBox     = zoneBox(mon, zone).expand(-6);
    damagePreview();
}

static void endDrag() {
    g_dragWindow.reset();
    g_dragZone = ZONE_NONE;
    g_dragMonitor.reset();
    g_barrierMon.reset();
    g_barrierPush = 0;
    setPreview(nullptr, ZONE_NONE);
}

static void finishDrag();

// the zone of a window a drag just picked up: the title bar plugin moves the
// window along by the few pixels the cursor travelled before the drag began,
// so the same size at nearly the same place still counts as snapped
static eZone dragZone(PHLWINDOW w) {
    const auto* st   = stateFor(w, false);
    const eZone zone = effectiveZone(w);
    if (zone != ZONE_NONE || !st || st->zone == ZONE_NONE || isFullscreen(w))
        return zone;
    const auto cur = surfaceBox(w);
    if (std::abs(cur.w - st->placed.w) <= SAME && std::abs(cur.h - st->placed.h) <= SAME && std::abs(cur.x - st->placed.x) < 200 && std::abs(cur.y - st->placed.y) < 200)
        return st->zone;
    return ZONE_NONE;
}

// dragging it changes its size (un-snap)
static bool needsUnsnap(PHLWINDOW w) {
    return dragZone(w) != ZONE_NONE;
}

// A new move drag of `w` started at `pos`: un-snap it under the cursor.
static void onDragStart(PHLWINDOW w, SP<Layout::ITarget> target, const Vector2D& pos) {
    auto*      st   = stateFor(w, true);
    const auto mon0 = w->m_monitor.lock();
    st->touched     = true;
    if (!mon0)
        return;
    const eZone zone = dragZone(w);
    const auto  cur  = surfaceBox(w);
    WSLOG("drag start {} '{}' at {:.0f},{:.0f} box {} zone {}", addrStr(w), w->m_title, pos.x, pos.y, boxStr(cur), zoneName(zone));
    if (zone == ZONE_NONE) {
        // like Windows: a window that is not snapped keeps its size
        syncLook(w);
        st->dragOrigin = cur;
        return;
    }
    // Like Windows 11: a snapped / maximized window comes loose at its normal
    // size (the one from before it was snapped)
    const auto     ext  = w->getFullWindowReservedArea();
    const Vector2D size = normalBox(st, mon0, true).size();
    // keep the grab point: same fraction across, same height from the top
    const double frac = std::clamp((pos.x - cur.x) / std::max(cur.w, 1.0), 0.0, 1.0);
    const double offY = std::clamp(pos.y - cur.y, -ext.topLeft.y, size.y - 1);
    st->zone          = ZONE_NONE;
    setLook(w, false);
    setSurfaceBox(w, {pos.x - frac * size.x, pos.y - offY, size.x, size.y});
    st->dragOrigin = surfaceBox(w);
    g_layoutManager->beginDragTarget(target, MBIND_MOVE);
    if (zone != ZONE_NONE)
        notifyShell();
}

// While a window is dragged across the edge two monitors share, hold the
// cursor at that edge until it has been pushed BARRIER px further.
static bool edgeBarrier(const Vector2D& pos, Event::SCallbackInfo& info) {
    const auto mon  = monitorAt(pos);
    const auto last = g_barrierMon.lock();
    if (g_warping || !mon || !last || mon == last) {
        if (mon && mon == last) {
            const CBox L = last->logicalBox();
            // moved away from the edge: start over
            if (pos.x > L.x + 3 && pos.x < L.x + L.w - 4 && pos.y > L.y + 3 && pos.y < L.y + L.h - 4)
                g_barrierPush = 0;
        }
        g_barrierMon  = mon;
        g_barrierLast = pos;
        return false;
    }
    const CBox L = last->logicalBox();
    Vector2D   edge = pos;
    double     over = 0;
    if (pos.x >= L.x + L.w)
        edge.x = L.x + L.w - 1, over = pos.x - edge.x;
    else if (pos.x < L.x)
        edge.x = L.x, over = edge.x - pos.x;
    if (pos.y >= L.y + L.h)
        edge.y = L.y + L.h - 1, over = std::max(over, pos.y - edge.y);
    else if (pos.y < L.y)
        edge.y = L.y, over = std::max(over, edge.y - pos.y);
    g_barrierPush += over;
    if (over <= 0 || g_barrierPush >= BARRIER) {
        g_barrierPush = 0;
        g_barrierMon  = mon;
        g_barrierLast = pos;
        return false;
    }
    g_warping = true;
    Pointer::mgr()->warpTo(edge);
    info.cancelled = true;
    g_pInputManager->simulateMouseMovement();
    g_warping = false;
    return true;
}

static void onMouseMove(const Vector2D& pos, Event::SCallbackInfo& info) {
    const auto& dc     = g_layoutManager->dragController();
    const auto  target = dc->target();
    const auto  w      = target ? target->window() : nullptr;

    // maximized windows aren't resized from their edges, like on Windows
    if (dc->mode() == MBIND_RESIZE && w && w->m_isFloating) {
        if (effectiveZone(w) == ZONE_MAX) {
            WSLOG("no resize of a maximized window");
            CKeybindManager::changeMouseBindMode(MBIND_INVALID);
            return;
        }
        if (auto* st = stateFor(w, true))
            st->touched = true;
        syncLook(w);
    }

    if (dc->mode() != MBIND_MOVE || !w || !w->m_isFloating) {
        if (!g_dragWindow.expired()) {
            WSLOG("drag ended: mode={} target={} floating={}", (int)dc->mode(), (bool)w, w ? w->m_isFloating : false);
            // The drag can end (e.g. a title bar plugin handling the release)
            // before we see the button release: finish the snap here too.
            finishDrag();
        }
        return;
    }

    if (g_dragWindow.lock() != w) {
        // Like Windows, a snapped / maximized / big window only comes loose
        // once the cursor has really moved (a double-click on the title bar
        // with a 1px jitter must not shrink it). Until then it stays put.
        if (needsUnsnap(w) && std::hypot(pos.x - g_pressPos.x, pos.y - g_pressPos.y) < DRAG_THRESHOLD) {
            info.cancelled = true;
            return;
        }
        g_dragWindow  = w;
        g_barrierMon  = monitorAt(pos);
        g_barrierPush = 0;
        onDragStart(w, target, pos);
    }

    if (edgeBarrier(pos, info))
        return;

    const auto mon  = monitorAt(pos);
    const auto zone = mon ? zoneAt(pos, mon) : ZONE_NONE;
    if (zone != g_dragZone || mon != g_dragMonitor.lock()) {
        g_dragZone    = zone;
        g_dragMonitor = mon;
        WSLOG("zone {} on {} at {:.0f},{:.0f}", zoneName(zone), mon ? mon->m_name : std::string("none"), pos.x, pos.y);
        setPreview(mon, zone);
    }
}

// Drag finished (button released or drag ended): snap if it ended in a zone.
static void finishDrag() {
    const auto w    = g_dragWindow.lock();
    const auto mon  = g_dragMonitor.lock();
    const auto zone = g_dragZone;
    WSLOG("finish zone={} mode={}", zoneName(zone), (int)g_layoutManager->dragController()->mode());
    endDrag();

    // Let the drag finish first, then snap.
    g_pEventLoopManager->doLater([wr = PHLWINDOWREF{w}, mr = PHLMONITORREF{mon}, zone] {
        // The button is up, so no drag may survive it (a title bar plugin can
        // miss the release when the cursor is over a bar or the dock).
        if (g_layoutManager->dragController()->mode() != MBIND_INVALID) {
            WSLOG("drag still active after release, ending it");
            CKeybindManager::changeMouseBindMode(MBIND_INVALID);
        }

        const auto w = wr.lock();
        if (!w)
            return;
        auto* st = stateFor(w, false);
        // like Windows: a window snapped by dragging comes back to where the
        // drag picked it up (with the size it had while dragged)
        std::optional<CBox> before;
        if (st && st->dragOrigin) {
            before = CBox{st->dragOrigin->pos(), surfaceBox(w).size()};
            st->dragOrigin.reset();
        }
        if (zone != ZONE_NONE && validMapped(w) && mr.lock()) {
            snap(w, mr.lock(), zone, before);
            requestSnapAssist(w, mr.lock(), zone);
        }
    });
}

static void onMouseButton(const IPointer::SButtonEvent& e) {
    if (e.button != BTN_LEFT)
        return;
    if (e.state == WL_POINTER_BUTTON_STATE_PRESSED) {
        g_pressPos = g_pInputManager->getMouseCoordsInternal();
        return;
    }
    if (const auto& dc = g_layoutManager->dragController(); dc->mode() != MBIND_INVALID) {
        const auto t = dc->target();
        WSLOG("left release: drag mode={} target={} ours={}", (int)dc->mode(), t && t->window() ? addrStr(t->window()) : std::string("-"), !g_dragWindow.expired());
    }
    if (!g_dragWindow.expired()) {
        WSLOG("left release while dragging");
        finishDrag();
    }
}

// ---- invisible resize border --------------------------------------------------
// Hyprland grows every window's hit box by general:extend_border_grab_area on
// all sides, for hover and clicks alike. So the top window swallowed the
// cursor up to 15px beyond its edge: over the window under it (clicks
// landing in the wrong window, or starting a resize), and a maximized window
// even on the next monitor. The value is set for each cursor position (Hyprland
// reads it on every hit test), from what's really visible there:
//  - over nothing but the desktop: the full grab area (resize like on Windows)
//  - over another window: only the visible 1px border
//  - maximized / fullscreen windows: nothing (they aren't resized anyway)
static Config::INTEGER g_grabArea    = -1; // the configured value
static Config::INTEGER g_grabWritten = -1; // what winsnap wrote last

static void updateGrabArea(const Vector2D& pos) {
    static auto PGRAB   = CConfigValue<Config::INTEGER>("general:extend_border_grab_area");
    static auto PBORDER = CConfigValue<Config::INTEGER>("general:border_size");
    auto* const value   = PGRAB.ptr();
    // a config (re)load wrote its own value: that's the one to use
    if (*value != g_grabWritten)
        g_grabArea = *value;
    // the hit box during a drag or resize doesn't matter, keep it stable
    if (g_layoutManager->dragController()->mode() != MBIND_INVALID)
        return;

    constexpr auto PROPS = Desktop::View::RESERVED_EXTENTS | Desktop::View::INPUT_EXTENTS | Desktop::View::ALLOW_FLOATING;
    const auto     hitWith = [&](Config::INTEGER grab) {
        *value = grab;
        return Desktop::viewState()->hitTest().windowAt(pos, PROPS);
    };
    const auto grabber = hitWith(g_grabArea);
    const auto visible = hitWith(-*PBORDER); // no grab area at all

    Config::INTEGER grab = g_grabArea;
    if (grabber && grabber != visible) {
        if (isFullscreen(grabber) || effectiveZone(grabber) == ZONE_MAX)
            grab = -*PBORDER;
        else if (visible)
            grab = 0;
    }
    *value = g_grabWritten = grab;
}

static void onRenderStage(eRenderStage stage) {
    if (stage != RENDER_PRE_WINDOWS || g_previewBox.empty())
        return;
    const auto mon = g_pHyprRenderer->m_renderData.pMonitor.lock();
    if (!mon || mon != g_previewMonitor.lock())
        return;

    CRectPassElement::SRectData data;
    data.box   = g_previewBox.copy().translate(-mon->m_position).scale(mon->m_scale).round();
    data.color = CHyprColor(0.75, 0.8, 1.0, 0.18);
    data.round = std::round(10 * mon->m_scale);
    data.blur  = true;
    g_pHyprRenderer->m_renderPass.add(makeUnique<CRectPassElement>(data));
}

// ---- Lua API ----------------------------------------------------------------

static PHLWINDOW windowByAddress(const std::string& address) {
    uintptr_t value = 0;
    try {
        value = std::stoull(address.starts_with("0x") ? address.substr(2) : address, nullptr, 16);
    } catch (...) { return nullptr; }
    for (const auto& w : Desktop::windowState()->windows()) {
        if ((uintptr_t)w.get() == value)
            return w;
    }
    return nullptr;
}

// the window named by the Lua argument at `idx`, or the active one
static PHLWINDOW windowArg(lua_State* L, int idx) {
    if (lua_gettop(L) >= idx && lua_isstring(L, idx)) {
        const std::string a = lua_tostring(L, idx);
        if (!a.empty())
            return windowByAddress(a);
    }
    return Desktop::focusState()->window();
}

static PHLWINDOW activeFloating() {
    const auto w = Desktop::focusState()->window();
    return w && w->m_isFloating && validMapped(w) && !isFullscreen(w) ? w : nullptr;
}

// toggle_maximize(address?): the given window, or the active one.
static int luaToggleMaximize(lua_State* L) {
    toggleMaximize(windowArg(L, 1));
    return 0;
}

static int luaRestore(lua_State* L) {
    const auto w = windowArg(L, 1);
    if (w && validMapped(w))
        restore(w);
    return 0;
}

static int luaState(lua_State* L) {
    const auto w = windowArg(L, 1);
    if (w)
        syncLook(w);
    lua_pushstring(L, w ? zoneName(effectiveZone(w)) : "none");
    return 1;
}

static int luaTouched(lua_State* L) {
    const auto  w  = windowArg(L, 1);
    const auto* st = w ? stateFor(w, false) : nullptr;
    lua_pushboolean(L, st && st->touched);
    return 1;
}

// deco_top(address): how tall the grabbable top decoration is above the
// window's content, in logical pixels. This is our hyprbars title bar (~34)
// for ordinary apps, and ~0 for apps that draw their own title bar inside the
// window (Chromium/Brave, GTK/GNOME file managers, ...). The Lua config uses it
// to keep each window's title bar on screen without needing a per-app list.
static int luaDecoTop(lua_State* L) {
    const auto w = lua_gettop(L) >= 1 && lua_isstring(L, 1) ? windowByAddress(lua_tostring(L, 1)) : nullptr;
    lua_pushnumber(L, w ? w->getFullWindowReservedArea().topLeft.y : 0);
    return 1;
}

// the next monitor to the left / right (wraps around, like Windows)
static PHLMONITOR neighbourMonitor(PHLMONITOR mon, bool toLeft, bool wrap) {
    PHLMONITOR best, far;
    for (auto& m : State::monitorState()->monitors()) {
        if (m == mon || !m->m_enabled)
            continue;
        const bool ok = toLeft ? m->m_position.x + m->m_size.x <= mon->m_position.x + 1 : m->m_position.x >= mon->m_position.x + mon->m_size.x - 1;
        if (ok && (!best || (toLeft ? m->m_position.x > best->m_position.x : m->m_position.x < best->m_position.x)))
            best = m;
        // the one furthest the other way, for wrapping around
        if (!far || (toLeft ? m->m_position.x > far->m_position.x : m->m_position.x < far->m_position.x))
            far = m;
    }
    return best ? best : (wrap ? far : nullptr);
}

static int luaKey(lua_State* L) {
    const std::string dir = luaL_checkstring(L, 1);
    // Win+Down on a fullscreen window (a game) minimizes it, like Windows
    if (const auto f = Desktop::focusState()->window(); f && validMapped(f) && isFullscreen(f)) {
        if (dir == "down") {
            lua_pushstring(L, "minimize");
            return 1;
        }
        return 0;
    }
    const auto w = activeFloating();
    if (!w)
        return 0;

    syncLook(w);
    const auto  mon  = w->m_monitor.lock();
    const eZone zone = effectiveZone(w);
    if (!mon)
        return 0;

    auto go = [&](eZone z) {
        snap(w, mon, z);
        requestSnapAssist(w, mon, z);
    };

    if (dir == "up") {
        switch (zone) {
            case ZONE_LEFT: go(ZONE_TOPLEFT); break;
            case ZONE_RIGHT: go(ZONE_TOPRIGHT); break;
            case ZONE_BOTTOMLEFT: go(ZONE_LEFT); break;
            case ZONE_BOTTOMRIGHT: go(ZONE_RIGHT); break;
            case ZONE_TOPLEFT:
            case ZONE_TOPRIGHT:
            case ZONE_NONE: go(ZONE_MAX); break;
            default: break;
        }
    } else if (dir == "down") {
        switch (zone) {
            case ZONE_MAX: restore(w); break;
            case ZONE_LEFT: go(ZONE_BOTTOMLEFT); break;
            case ZONE_RIGHT: go(ZONE_BOTTOMRIGHT); break;
            case ZONE_TOPLEFT: go(ZONE_LEFT); break;
            case ZONE_TOPRIGHT: go(ZONE_RIGHT); break;
            default: lua_pushstring(L, "minimize"); return 1;
        }
    } else if (dir == "left" || dir == "right") {
        const bool  left = dir == "left";
        const eZone half = left ? ZONE_LEFT : ZONE_RIGHT, otherHalf = left ? ZONE_RIGHT : ZONE_LEFT;
        switch (zone) {
            case ZONE_TOPLEFT:
            case ZONE_TOPRIGHT: go(left ? ZONE_TOPLEFT : ZONE_TOPRIGHT); break;
            case ZONE_BOTTOMLEFT:
            case ZONE_BOTTOMRIGHT: go(left ? ZONE_BOTTOMLEFT : ZONE_BOTTOMRIGHT); break;
            default:
                if (zone == otherHalf)
                    restore(w);
                else if (zone == half) {
                    // already there: on to the next monitor in that direction
                    if (const auto next = neighbourMonitor(mon, left, false)) {
                        snap(w, next, otherHalf);
                        requestSnapAssist(w, next, otherHalf);
                    }
                } else
                    go(half);
        }
    }
    return 0;
}

// move_monitor(dir): Win+Shift+Left/Right.
static int luaMoveMonitor(lua_State* L) {
    const std::string dir = luaL_checkstring(L, 1);
    const auto        w   = activeFloating();
    if (!w)
        return 0;
    const auto mon  = w->m_monitor.lock();
    const auto next = mon ? neighbourMonitor(mon, dir == "left", true) : nullptr;
    if (!next)
        return 0;
    const eZone zone = effectiveZone(w);
    if (zone != ZONE_NONE) {
        // same zone over there; the old size goes along for a later restore
        auto*      st   = stateFor(w, true);
        const CBox keep = translateBox(st->restore, monitorNamed(st->restoreMon), next);
        snap(w, next, zone); // (still snapped, so snap() keeps the restore box)
        st->restore    = keep;
        st->restoreMon = next->m_name;
    } else {
        setSurfaceBox(w, fitInto(w, translateBox(surfaceBox(w), mon, next), next));
        if (auto* st = stateFor(w, true))
            st->touched = true;
    }
    WSLOG("move monitor {} -> {} zone {}", addrStr(w), next->m_name, zoneName(zone));
    return 0;
}

// snap_window(address, zone, monitor?): used by the dock's Snap Assist and
// Snap Layouts.
static int luaSnapWindow(lua_State* L) {
    const auto  w    = windowByAddress(luaL_checkstring(L, 1));
    const eZone zone = zoneFromName(luaL_checkstring(L, 2));
    if (!w || !validMapped(w) || zone == ZONE_NONE)
        return 0;
    if (!w->m_isFloating)
        (void)Config::Actions::floatWindow(Config::Actions::TOGGLE_ACTION_ENABLE, w);

    PHLMONITOR mon = w->m_monitor.lock();
    if (lua_gettop(L) >= 3 && lua_isstring(L, 3)) {
        if (const auto m = monitorNamed(lua_tostring(L, 3)))
            mon = m;
    }
    snap(w, mon, zone);
    return 0;
}

static bool isDialog(PHLWINDOW w);

static int luaDialog(lua_State* L) {
    const auto w = windowArg(L, 1);
    lua_pushboolean(L, w && isDialog(w));
    return 1;
}

static void storeMemory();

// forget(class?): drop the saved place of one app, or of all apps
static int luaForget(lua_State* L) {
    if (lua_gettop(L) >= 1 && lua_isstring(L, 1))
        g_memory.erase(lua_tostring(L, 1));
    else
        g_memory.clear();
    storeMemory();
    return 0;
}

static int luaRemembers(lua_State* L) {
    lua_pushboolean(L, 1);
    return 1;
}

// ---- client-side minimize / maximize requests ------------------------------

struct SToplevelWatch {
    PHLWINDOWREF        window;
    CHyprSignalListener listener;
};
static std::vector<SToplevelWatch> g_watches;

static void onClientStateRequest(PHLWINDOWREF ref, bool minimize, std::optional<bool> maximize) {
    const auto w = ref.lock();
    if (!w)
        return;

    // asked before it is on screen: ignored, apps always think they are
    // maximized (they all hear so); the window memory reopens maximized ones
    if (!validMapped(w))
        return;

    if (minimize) {
        WSLOG("client minimize request '{}'", w->m_title);
        Config::Supplementary::executor()->spawn(std::format("hyprctl repl 'benzo_minimize(\"{}\")'", addrStr(w)));
        return;
    }

    // The app always thinks it is maximized (tellMaximized): an unmaximize
    // request is its maximize button or title-bar double-click, a toggle. A
    // maximize request only maximizes, but not right after fullscreen (F11,
    // a video): browsers ask for it then because they think they were.
    if (maximize.has_value()) {
        const eZone zone = effectiveZone(w);
        const auto* st   = stateFor(w, false);
        WSLOG("client {} request '{}' (now {})", *maximize ? "maximize" : "unmaximize", w->m_title, zoneName(zone));
        if (!*maximize)
            zone == ZONE_MAX ? restore(w) : toggleMaximize(w);
        else if (isFullscreen(w) || (st && std::chrono::steady_clock::now() - st->leftFullscreen < std::chrono::milliseconds(1500)))
            WSLOG("  ignored: just left fullscreen");
        else if (zone != ZONE_MAX)
            toggleMaximize(w);
        pulseMaximized(w);
    }
}

// GTK / libadwaita apps grey out their own minimize button unless the
// compositor advertises the minimize capability. Hyprland doesn't, so we send
// the full set (window menu, maximize, fullscreen, minimize) ourselves; the
// minimize click then arrives as requestsMinimize, handled above.
static void advertiseMinimize(PHLWINDOW w) {
    if (!w || !w->m_xdgSurface || !w->m_xdgSurface->m_toplevel)
        return;
    const auto tl = w->m_xdgSurface->m_toplevel;
    if (!tl->m_resource || !tl->m_resource->resource())
        return;
    if (wl_resource_get_version(tl->m_resource->resource()) < 5) // wm_capabilities: xdg-shell v5
        return;
    wl_array caps;
    wl_array_init(&caps);
    for (uint32_t c : {(uint32_t)XDG_TOPLEVEL_WM_CAPABILITIES_WINDOW_MENU, (uint32_t)XDG_TOPLEVEL_WM_CAPABILITIES_MAXIMIZE, (uint32_t)XDG_TOPLEVEL_WM_CAPABILITIES_FULLSCREEN,
                       (uint32_t)XDG_TOPLEVEL_WM_CAPABILITIES_MINIMIZE}) {
        if (uint32_t* p = (uint32_t*)wl_array_add(&caps, sizeof(uint32_t)))
            *p = c;
    }
    tl->m_resource->sendWmCapabilities(&caps);
    wl_array_release(&caps);
}

static void watchWindow(PHLWINDOW w) {
    if (!w || w->m_isX11 || !w->m_xdgSurface || !w->m_xdgSurface->m_toplevel)
        return;
    advertiseMinimize(w);
    std::erase_if(g_watches, [](const auto& x) { return x.window.expired(); });
    for (const auto& x : g_watches) {
        if (x.window.lock() == w)
            return;
    }
    PHLWINDOWREF             ref      = w;
    WP<CXDGToplevelResource> toplevel = w->m_xdgSurface->m_toplevel;
    g_watches.push_back({ref, toplevel->m_events.stateChanged.listen([ref, toplevel] {
                             const auto tl = toplevel.lock();
                             if (!tl)
                                 return;
                             // the request is only readable while the signal fires
                             const bool                minimize = tl->m_state.requestsMinimize.value_or(false);
                             const std::optional<bool> maximize = tl->m_state.requestsMaximize;
                             if (minimize || maximize.has_value())
                                 g_pEventLoopManager->doLater([ref, minimize, maximize] { onClientStateRequest(ref, minimize, maximize); });
                         })});
}

// ---- window memory ----------------------------------------------------------
//
// Like Windows: every app opens where (and as big as) it was last closed, and
// maximized again if it was closed maximized. Saved per app class on close,
// applied before the window first shows (no jump after it appears). Dialogs,
// X11 apps (they size themselves) and games are left alone.
// File: $BENZO_WINDOW_MEMORY or ~/.local/state/benzo-dock/window-positions.tsv
//   class <tab> monitor <tab> x <tab> y <tab> w <tab> h [<tab> max]
// (x / y relative to the monitor)



// the size rule windows-style.lua gives every new main window
static const char* OPEN_SIZE_X = "monitor_w-80";

static std::string memoryPath() {
    if (const char* p = getenv("BENZO_WINDOW_MEMORY"))
        return p;
    return std::string(getenv("HOME") ? getenv("HOME") : "/tmp") + "/.local/state/benzo-dock/window-positions.tsv";
}

static void loadMemory() {
    g_memory.clear();
    std::ifstream f(memoryPath());
    std::string   line;
    while (std::getline(f, line)) {
        std::vector<std::string> cols;
        size_t                   start = 0;
        for (size_t tab; (tab = line.find('\t', start)) != std::string::npos; start = tab + 1)
            cols.push_back(line.substr(start, tab - start));
        cols.push_back(line.substr(start));
        if (cols.size() < 6 || cols[0].empty())
            continue;
        try {
            // sizes this small are leftovers of the old shrink-on-grab rules
            // (a 533x237 browser): forget them, the app opens normally again
            if (std::stod(cols[4]) < 300 || std::stod(cols[5]) < 250)
                continue;
            g_memory[cols[0]] = {cols[1], std::stod(cols[2]), std::stod(cols[3]), std::stod(cols[4]), std::stod(cols[5]), cols.size() > 6 && cols[6] == "max"};
        } catch (...) {}
    }
}

static void storeMemory() {
    const auto path = memoryPath();
    std::error_code ec;
    std::filesystem::create_directories(std::filesystem::path(path).parent_path(), ec);
    const auto tmp = path + ".tmp";
    {
        std::ofstream f(tmp, std::ios::trunc);
        for (const auto& [cls, m] : g_memory)
            f << std::format("{}\t{}\t{:.0f}\t{:.0f}\t{:.0f}\t{:.0f}{}\n", cls, m.mon, m.x, m.y, m.w, m.h, m.max ? "\tmax" : "");
    }
    std::filesystem::rename(tmp, path, ec);
}

static bool isGame(PHLWINDOW w) {
    return w->m_class == "cs2" || w->m_class.starts_with("steam_app_") || w->m_class == "gamescope";
}

static bool isDialog(PHLWINDOW w) {
    return w->parent() != nullptr || w->isModal();
}

static bool remembers(PHLWINDOW w) {
    return w && !w->m_isX11 && !w->m_class.empty() && !isDialog(w) && !isGame(w);
}

static void rememberWindow(PHLWINDOW w) {
    if (!remembers(w) || !w->m_isFloating || isFullscreen(w) || !w->m_workspace || w->m_workspace->m_isSpecialWorkspace)
        return; // (a minimized window is only a small rectangle now: keep what was saved)
    const auto mon = w->m_monitor.lock();
    if (!mon)
        return;
    const eZone zone = effectiveZone(w);
    const auto* st   = stateFor(w, false);
    CBox        box  = surfaceBox(w);
    auto        from = mon;
    if (zone != ZONE_NONE && st) {
        // snapped / maximized: its normal size is what comes back
        box = st->restore;
        if (const auto m = monitorNamed(st->restoreMon))
            from = m;
    }
    if (box.w < 300 || box.h < 250)
        return; // (not a real window size; see loadMemory)
    g_memory[w->m_class] = {from->m_name, box.x - from->m_position.x, box.y - from->m_position.y, box.w, box.h, zone == ZONE_MAX};
    storeMemory();
    WSLOG("remember {} {} {}{}", w->m_class, from->m_name, boxStr(box), zone == ZONE_MAX ? " max" : "");
}

// before the window maps: open it at its saved place (window rules decided
// the monitor already; the saved spot is used relative to that monitor)
static void applyMemory(PHLWINDOW w) {
    if (!remembers(w))
        return;
    const auto it  = g_memory.find(w->m_class);
    const auto mon = w->m_monitor.lock();
    if (it == g_memory.end() || !mon)
        return;
    const auto& m = it->second;
    const CBox  A = mon->logicalBoxMinusReserved();
    CBox        box{mon->m_position.x + m.x, mon->m_position.y + m.y, std::min(m.w, A.w), std::min(m.h, A.h)};
    // still on this screen (windows-style.lua then fits the title bar exactly)
    box.x = std::clamp(box.x, A.x - box.w + 160, A.x + A.w - 160);
    box.y = std::clamp(box.y, A.y, A.y + A.h - 80);
    // another window of the app already there: cascade like Windows
    for (bool moved = true; moved;) {
        moved = false;
        for (const auto& o : Desktop::windowState()->windows()) {
            if (o == w || !validMapped(o) || o->m_class != w->m_class)
                continue;
            const auto ob = surfaceBox(o);
            if (std::abs(ob.x - box.x) <= 12 && std::abs(ob.y - box.y) <= 12) {
                box.x = std::min(box.x + 30, A.x + A.w - 160);
                box.y = std::min(box.y + 30, A.y + A.h - 80);
                moved = box.x < A.x + A.w - 160 && box.y < A.y + A.h - 80;
                break;
            }
        }
    }
    auto& rules = w->m_ruleApplicator->static_;
    rules.size     = Math::SExpressionVec2{std::format("{:.0f}", box.w), std::format("{:.0f}", box.h)};
    rules.position = Math::SExpressionVec2{std::format("{:.0f}", box.x - mon->m_position.x), std::format("{:.0f}", box.y - mon->m_position.y)};
    rules.center.reset();
    if (m.max)
        if (auto* st = stateFor(w, true))
            st->pendingMax = true;
    WSLOG("open {} at saved {}{}", w->m_class, boxStr(box), m.max ? " max" : "");
}

// before the window maps
static void onWindowOpenEarly(PHLWINDOW w) {
    watchWindow(w);
    // (no "maximized" yet: Hyprland says so itself when it maps. Said before,
    // a browser reopening believed it was maximized and took its own size
    // instead of the remembered one)
    // dialogs keep their own size (the "open big" rule is for main windows)
    auto& size = w->m_ruleApplicator->static_.size;
    if (isDialog(w) && size && size->x == OPEN_SIZE_X)
        size.reset();
    applyMemory(w);
}

static void onWindowOpen(PHLWINDOW w) {
    auto* st = stateFor(w, false);
    if (!st || !st->pendingMax)
        return;
    st->pendingMax = false;
    g_pEventLoopManager->doLater([ref = PHLWINDOWREF{w}] {
        if (const auto w = ref.lock(); w && validMapped(w) && effectiveZone(w) != ZONE_MAX)
            toggleMaximize(w);
    });
}

APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    PHANDLE = handle;

    if (std::string(__hyprland_api_get_hash()) != std::string(__hyprland_api_get_client_hash())) {
        HyprlandAPI::addNotification(PHANDLE, "[winsnap] Version mismatch, rebuild the plugin", CHyprColor{1.0, 0.2, 0.2, 1.0}, 5000);
        throw std::runtime_error("[winsnap] Version mismatch");
    }

    loadMemory();
    g_listeners.push_back(Event::bus()->m_events.window.openEarly.listen([](PHLWINDOW w) { onWindowOpenEarly(w); }));
    g_listeners.push_back(Event::bus()->m_events.window.close.listen([](PHLWINDOW w) { rememberWindow(w); }));
    g_listeners.push_back(Event::bus()->m_events.window.fullscreen.listen([](PHLWINDOW w) {
        if (w && !isFullscreen(w))
            if (auto* st = stateFor(w, true))
                st->leftFullscreen = std::chrono::steady_clock::now();
    }));
    g_listeners.push_back(Event::bus()->m_events.window.open.listen([](PHLWINDOW w) { onWindowOpen(w); }));
    for (const auto& w : Desktop::windowState()->windows())
        watchWindow(w);
    g_listeners.push_back(Event::bus()->m_events.input.mouse.move.listen([](const Vector2D& pos, Event::SCallbackInfo& info) {
        updateGrabArea(pos);
        onMouseMove(pos, info);
    }));
    g_listeners.push_back(Event::bus()->m_events.input.mouse.button.listen([](const IPointer::SButtonEvent& e, Event::SCallbackInfo&) {
        // the windows may have changed since the last move (one was raised)
        updateGrabArea(g_pInputManager->getMouseCoordsInternal());
        onMouseButton(e);
    }));
    g_listeners.push_back(Event::bus()->m_events.render.stage.listen([](eRenderStage s) { onRenderStage(s); }));

    HyprlandAPI::addLuaFunction(PHANDLE, "winsnap", "toggle_maximize", ::luaToggleMaximize);
    HyprlandAPI::addLuaFunction(PHANDLE, "winsnap", "restore", ::luaRestore);
    HyprlandAPI::addLuaFunction(PHANDLE, "winsnap", "key", ::luaKey);
    HyprlandAPI::addLuaFunction(PHANDLE, "winsnap", "move_monitor", ::luaMoveMonitor);
    HyprlandAPI::addLuaFunction(PHANDLE, "winsnap", "snap_window", ::luaSnapWindow);
    HyprlandAPI::addLuaFunction(PHANDLE, "winsnap", "state", ::luaState);
    HyprlandAPI::addLuaFunction(PHANDLE, "winsnap", "touched", ::luaTouched);
    HyprlandAPI::addLuaFunction(PHANDLE, "winsnap", "deco_top", ::luaDecoTop);
    HyprlandAPI::addLuaFunction(PHANDLE, "winsnap", "dialog", ::luaDialog);
    HyprlandAPI::addLuaFunction(PHANDLE, "winsnap", "remembers", ::luaRemembers);
    HyprlandAPI::addLuaFunction(PHANDLE, "winsnap", "forget", ::luaForget);

    return {"winsnap", "Windows-style window snapping", "benzo", "2.0"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    g_listeners.clear();
    if (g_grabArea >= 0)
        *CConfigValue<Config::INTEGER>("general:extend_border_grab_area").ptr() = g_grabArea;
    g_watches.clear();
    endDrag();
    g_states.clear();
}
