// winsnap: Windows-style window snapping for floating windows in Hyprland.
//
//  - Drag a window to the top edge of a monitor   -> maximize
//  - Drag it to the left / right edge             -> half of the screen
//  - Drag it into a corner                        -> quarter of the screen
//  - A translucent preview shows where it will land; release to snap.
//  - Dragging a snapped/maximized window restores its previous size.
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
//   key(dir)           Win+Arrow behaviour, dir = "left" | "right" | "up" | "down".
//                      Returns "minimize" when the window should be minimized.

#define WLR_USE_UNSTABLE

#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/desktop/view/Window.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/layout/LayoutManager.hpp>
#include <hyprland/src/layout/supplementary/DragController.hpp>
#include <hyprland/src/layout/target/Target.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/managers/KeybindManager.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/state/MonitorState.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/render/pass/RectPassElement.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/config/lua/bindings/LuaBindingsInternal.hpp>
#include <hyprland/src/config/supplementary/executor/Executor.hpp>
#include <hyprland/src/config/ConfigValue.hpp>
#define private public
#include <hyprland/src/protocols/XDGShell.hpp>
#undef private
#include <hyprland/protocols/xdg-shell.hpp>

#include <hyprland/src/debug/log/Logger.hpp>
#include <linux/input-event-codes.h>
#include <format>
#include <cstdio>
#include <cstdlib>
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
    PHLWINDOWREF window;
    eZone        zone = ZONE_NONE;
    CBox         restore; // window surface box before snapping
};

static std::vector<SSnapState> g_states;

// drag tracking
static PHLWINDOWREF  g_dragWindow;
static eZone         g_dragZone = ZONE_NONE;
static PHLMONITORREF g_dragMonitor;
static CBox          g_previewBox; // global logical coords
static PHLMONITORREF g_previewMonitor;

static void wslog(const std::string& msg) {
    static FILE* f = [] {
        const char* dir = getenv("XDG_RUNTIME_DIR");
        return fopen((std::string(dir ? dir : "/tmp") + "/winsnap.log").c_str(), "w");
    }();
    if (f) {
        fprintf(f, "%s\n", msg.c_str());
        fflush(f);
    }
}
#define WSLOG(fmt, ...) wslog(std::format(fmt __VA_OPT__(,) __VA_ARGS__))

static std::string boxStr(const CBox& b) {
    return std::format("{:.0f},{:.0f} {:.0f}x{:.0f}", b.x, b.y, b.w, b.h);
}

static constexpr double EDGE        = 2.0;  // px from monitor edge that triggers a snap
static constexpr double CORNER_TOP  = 48.0; // px along the top edge that count as a corner
static constexpr double CORNER_SIDE = 0.2;  // fraction of height along side edges that counts as a corner

static SSnapState* stateFor(PHLWINDOW w, bool create) {
    std::erase_if(g_states, [](const auto& s) { return s.window.expired(); });
    for (auto& s : g_states) {
        if (s.window.lock() == w)
            return &s;
    }
    if (!create)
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

// For floating windows the layout target box is the surface box (decorations excluded).
static CBox surfaceBox(PHLWINDOW w) {
    return w->layoutTarget()->position();
}

static void setSurfaceBox(PHLWINDOW w, const CBox& box) {
    g_layoutManager->setTargetGeom(box.copy().round(), w->layoutTarget());
}

// Place the window so that its whole frame (title bar included) fills `box`.
// The border is about to change with the maximized look (set asynchronously),
// so plan with the border the window will have, not the one it has now.
static void placeWindow(PHLWINDOW w, const CBox& box, bool maximized) {
    static auto PBORDER = CConfigValue<Config::INTEGER>("general:border_size");
    const double delta  = (maximized ? 0 : *PBORDER) - w->getRealBorderSize();
    auto         ext    = w->getFullWindowReservedArea();
    ext.topLeft += Vector2D{delta, delta};
    ext.bottomRight += Vector2D{delta, delta};
    setSurfaceBox(w, {box.pos() + ext.topLeft, box.size() - ext.topLeft - ext.bottomRight});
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

static void dispatchLua(const std::string& lua) {
    Config::Supplementary::executor()->spawn("hyprctl dispatch '" + lua + "'");
}

// Maximized windows are square and borderless, like on Windows.
static void setMaximizedLook(PHLWINDOW w, bool maximized) {
    const auto addr = std::format("address:0x{:x}", (uintptr_t)w.get());
    for (const char* prop : {"rounding", "border_size"})
        dispatchLua(std::format(R"(hl.dsp.window.set_prop({{ prop = "{}", value = "{}", window = "{}" }}))", prop, maximized ? "0" : "unset", addr));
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
    const auto  json = std::format(R"({{"monitor":"{}","zone":"{}","exclude":"0x{:x}","x":{:.0f},"y":{:.0f},"w":{:.0f},"h":{:.0f}}})", mon->m_name, zoneName(free),
                                   (uintptr_t)w.get(), box.x, box.y, box.w, box.h);
    WSLOG("snap assist {}", json);
    Config::Supplementary::executor()->spawn("omarchy-shell -q benzodock snapAssist '" + json + "'");
}

static void snap(PHLWINDOW w, PHLMONITOR mon, eZone zone) {
    if (!w || !mon || !w->m_isFloating)
        return;
    auto* st = stateFor(w, true);
    if (st->zone == ZONE_NONE)
        st->restore = surfaceBox(w);
    if ((st->zone == ZONE_MAX) != (zone == ZONE_MAX))
        setMaximizedLook(w, zone == ZONE_MAX);
    st->zone = zone;
    placeWindow(w, zoneBox(mon, zone), zone == ZONE_MAX);
    notifyShell();
    WSLOG("snap zone={} mon={} target={} -> now {}", (int)zone, mon->m_name, boxStr(zoneBox(mon, zone)), boxStr(surfaceBox(w)));
}

static void restore(PHLWINDOW w) {
    auto* st = stateFor(w, false);
    if (!st || st->zone == ZONE_NONE)
        return;
    if (st->zone == ZONE_MAX)
        setMaximizedLook(w, false);
    st->zone = ZONE_NONE;
    auto box = st->restore;
    if (box.w < 50 || box.h < 50) {
        const auto A = w->m_monitor.lock()->logicalBoxMinusReserved();
        box          = {A.x + A.w * 0.2, A.y + A.h * 0.15, A.w * 0.6, A.h * 0.7};
    }
    setSurfaceBox(w, box);
    notifyShell();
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

static PHLMONITOR monitorAt(const Vector2D& p) {
    for (auto& m : State::monitorState()->monitors()) {
        if (m->m_enabled && m->logicalBox().containsPoint(p))
            return m;
    }
    return nullptr;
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
    setPreview(nullptr, ZONE_NONE);
}

static void finishDrag();

static void onMouseMove(const Vector2D& pos) {
    const auto& dc     = g_layoutManager->dragController();
    const auto  target = dc->target();
    const auto  w      = target ? target->window() : nullptr;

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
        // A new drag started. Like Windows, dragging a large window (maximized,
        // snapped, or just big) shrinks it to a quarter of the screen under the
        // cursor and then keeps moving it.
        g_dragWindow = w;
        WSLOG("drag start '{}' at {} box {}", w->m_title, std::format("{:.0f},{:.0f}", pos.x, pos.y), boxStr(surfaceBox(w)));
        auto*      st   = stateFor(w, false);
        const auto mon0 = w->m_monitor.lock();
        if (mon0) {
            const CBox A       = mon0->logicalBoxMinusReserved();
            const auto cur     = surfaceBox(w);
            const bool snapped = st && st->zone != ZONE_NONE;
            const bool big     = cur.w >= A.w * 0.6 || cur.h >= A.h * 0.6;
            if (big || snapped) {
                const Vector2D size   = {std::round(A.w / 2.0), std::round(A.h / 2.0)};
                const auto     frac   = std::clamp((pos.x - cur.x) / std::max(cur.w, 1.0), 0.0, 1.0);
                const Vector2D newPos = {pos.x - frac * size.x, pos.y - 17.0};
                if (st && st->zone == ZONE_MAX)
                    setMaximizedLook(w, false);
                if (st) {
                    st->zone = ZONE_NONE;
                    notifyShell();
                }
                setSurfaceBox(w, {newPos, size});
                g_layoutManager->beginDragTarget(target, MBIND_MOVE);
            }
        }
    }

    const auto mon  = monitorAt(pos);
    const auto zone = mon ? zoneAt(pos, mon) : ZONE_NONE;
    if (zone != g_dragZone || mon != g_dragMonitor.lock()) {
        g_dragZone    = zone;
        g_dragMonitor = mon;
        WSLOG("zone {} on {} at {:.0f},{:.0f}", (int)zone, mon ? mon->m_name : std::string("none"), pos.x, pos.y);
        setPreview(mon, zone);
    }
}

// Drag finished (button released or drag ended): snap if it ended in a zone.
static void finishDrag() {
    const auto w    = g_dragWindow.lock();
    const auto mon  = g_dragMonitor.lock();
    const auto zone = g_dragZone;
    WSLOG("finish zone={} mode={}", (int)zone, (int)g_layoutManager->dragController()->mode());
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
        if (zone != ZONE_NONE && w && validMapped(w) && mr.lock()) {
            snap(w, mr.lock(), zone);
            requestSnapAssist(w, mr.lock(), zone);
        }
    });
}

static void onMouseButton(const IPointer::SButtonEvent& e) {
    if (e.button != BTN_LEFT || e.state != WL_POINTER_BUTTON_STATE_RELEASED)
        return;
    WSLOG("left release, dragging={}", !g_dragWindow.expired());
    if (!g_dragWindow.expired())
        finishDrag();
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

static PHLWINDOW activeFloating() {
    const auto w = Desktop::focusState()->window();
    return w && w->m_isFloating && validMapped(w) ? w : nullptr;
}

static PHLWINDOW windowByAddress(const std::string& address);

// toggle_maximize(address?): the given window, or the active one.
static int luaToggleMaximize(lua_State* L) {
    PHLWINDOW w;
    if (lua_gettop(L) >= 1 && lua_isstring(L, 1)) {
        try {
            w = windowByAddress(lua_tostring(L, 1));
        } catch (...) {}
        if (w && (!w->m_isFloating || !validMapped(w)))
            w = nullptr;
    } else
        w = activeFloating();
    if (!w)
        return 0;
    const auto* st = stateFor(w, false);
    if (st && st->zone == ZONE_MAX)
        restore(w);
    else
        snap(w, w->m_monitor.lock(), ZONE_MAX);
    return 0;
}

// deco_top(address): how tall the grabbable top decoration is above the
// window's content, in logical pixels. This is our hyprbars title bar (~34)
// for ordinary apps, and ~0 for apps that draw their own title bar inside the
// window (Chromium/Brave, GTK/GNOME file managers, ...). The Lua config uses it
// to keep each window's title bar on screen without needing a per-app list.
static int luaDecoTop(lua_State* L) {
    PHLWINDOW w;
    if (lua_gettop(L) >= 1 && lua_isstring(L, 1)) {
        try {
            w = windowByAddress(lua_tostring(L, 1));
        } catch (...) {}
    }
    if (!w) {
        lua_pushnumber(L, 0);
        return 1;
    }
    lua_pushnumber(L, w->getFullWindowReservedArea().topLeft.y);
    return 1;
}

static PHLMONITOR neighbourMonitor(PHLMONITOR mon, bool toLeft) {
    PHLMONITOR best;
    for (auto& m : State::monitorState()->monitors()) {
        if (m == mon || !m->m_enabled)
            continue;
        const bool ok = toLeft ? m->m_position.x + m->m_size.x <= mon->m_position.x + 1 : m->m_position.x >= mon->m_position.x + mon->m_size.x - 1;
        if (ok && (!best || (toLeft ? m->m_position.x > best->m_position.x : m->m_position.x < best->m_position.x)))
            best = m;
    }
    return best;
}

static int luaKey(lua_State* L) {
    const std::string dir = luaL_checkstring(L, 1);
    const auto        w   = activeFloating();
    if (!w)
        return 0;

    const auto  mon  = w->m_monitor.lock();
    const auto* st   = stateFor(w, false);
    const eZone zone = st ? st->zone : ZONE_NONE;

    auto        go = [&](eZone z) {
        snap(w, mon, z);
        requestSnapAssist(w, mon, z);
    };

    if (dir == "up") {
        switch (zone) {
            case ZONE_LEFT: go(ZONE_TOPLEFT); break;
            case ZONE_RIGHT: go(ZONE_TOPRIGHT); break;
            case ZONE_BOTTOMLEFT: go(ZONE_LEFT); break;
            case ZONE_BOTTOMRIGHT: go(ZONE_RIGHT); break;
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
            case ZONE_TOPLEFT: go(left ? ZONE_TOPLEFT : ZONE_TOPRIGHT); break;
            case ZONE_TOPRIGHT: go(left ? ZONE_TOPLEFT : ZONE_TOPRIGHT); break;
            case ZONE_BOTTOMLEFT: go(left ? ZONE_BOTTOMLEFT : ZONE_BOTTOMRIGHT); break;
            case ZONE_BOTTOMRIGHT: go(left ? ZONE_BOTTOMLEFT : ZONE_BOTTOMRIGHT); break;
            default:
                if (zone == otherHalf)
                    restore(w);
                else if (zone == half) {
                    // already there: jump to the next monitor in that direction
                    if (const auto next = neighbourMonitor(mon, left))
                        snap(w, next, otherHalf), requestSnapAssist(w, next, otherHalf);
                } else
                    go(half);
        }
    }
    return 0;
}

static PHLWINDOW windowByAddress(const std::string& address) {
    const auto value = std::stoull(address.starts_with("0x") ? address.substr(2) : address, nullptr, 16);
    for (const auto& w : Desktop::windowState()->windows()) {
        if ((uintptr_t)w.get() == value)
            return w;
    }
    return nullptr;
}

// snap_window(address, zone, monitor?): used by the dock's Snap Assist.
static int luaSnapWindow(lua_State* L) {
    const std::string address = luaL_checkstring(L, 1);
    const eZone       zone    = zoneFromName(luaL_checkstring(L, 2));
    PHLWINDOW         w;
    try {
        w = windowByAddress(address);
    } catch (...) { return 0; }
    if (!w || !validMapped(w) || !w->m_isFloating || zone == ZONE_NONE)
        return 0;

    PHLMONITOR mon = w->m_monitor.lock();
    if (lua_gettop(L) >= 3 && lua_isstring(L, 3)) {
        const std::string name = lua_tostring(L, 3);
        for (auto& m : State::monitorState()->monitors()) {
            if (m->m_name == name)
                mon = m;
        }
    }
    snap(w, mon, zone);
    return 0;
}

// ---- client-side minimize / maximize requests ------------------------------

struct SToplevelWatch {
    PHLWINDOWREF        window;
    CHyprSignalListener listener;
};
static std::vector<SToplevelWatch> g_watches;

static void onClientStateRequest(PHLWINDOWREF ref, bool minimize, bool maximize) {
    const auto w = ref.lock();
    if (!w || !validMapped(w))
        return;

    if (minimize) {
        WSLOG("client minimize request '{}'", w->m_title);
        dispatchLua(std::format(R"(hl.dsp.window.move({{ workspace = "special:minimized", follow = false, window = "address:0x{:x}" }}))", (uintptr_t)w.get()));
        return;
    }

    // Our maximize isn't reported to the client, so it always asks to maximize:
    // treat every request as a toggle. Route through benzo_maximize so a tiled
    // window is floated first and the toggle is decided by the real size
    // (CSD apps like Brave send this request from their own maximize button).
    if (maximize) {
        WSLOG("client maximize request '{}'", w->m_title);
        dispatchLua(std::format("benzo_maximize(\"0x{:x}\")", (uintptr_t)w.get()));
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
    for (uint32_t c : {(uint32_t)XDG_TOPLEVEL_WM_CAPABILITIES_WINDOW_MENU,
                       (uint32_t)XDG_TOPLEVEL_WM_CAPABILITIES_MAXIMIZE,
                       (uint32_t)XDG_TOPLEVEL_WM_CAPABILITIES_FULLSCREEN,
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
    PHLWINDOWREF ref = w;
    WP<CXDGToplevelResource> toplevel = w->m_xdgSurface->m_toplevel;
    g_watches.push_back({ref, toplevel->m_events.stateChanged.listen([ref, toplevel] {
                             const auto tl = toplevel.lock();
                             if (!tl)
                                 return;
                             // the request is only readable while the signal fires
                             const bool minimize = tl->m_state.requestsMinimize.value_or(false);
                             const bool maximize = tl->m_state.requestsMaximize.has_value();
                             if (minimize || maximize)
                                 g_pEventLoopManager->doLater([ref, minimize, maximize] { onClientStateRequest(ref, minimize, maximize); });
                         })});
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

    g_listeners.push_back(Event::bus()->m_events.window.openEarly.listen([](PHLWINDOW w) { watchWindow(w); }));
    for (const auto& w : Desktop::windowState()->windows())
        watchWindow(w);
    g_listeners.push_back(Event::bus()->m_events.input.mouse.move.listen([](const Vector2D& pos, Event::SCallbackInfo&) { onMouseMove(pos); }));
    g_listeners.push_back(Event::bus()->m_events.input.mouse.button.listen([](const IPointer::SButtonEvent& e, Event::SCallbackInfo&) { onMouseButton(e); }));
    g_listeners.push_back(Event::bus()->m_events.render.stage.listen([](eRenderStage s) { onRenderStage(s); }));

    HyprlandAPI::addLuaFunction(PHANDLE, "winsnap", "toggle_maximize", ::luaToggleMaximize);
    HyprlandAPI::addLuaFunction(PHANDLE, "winsnap", "key", ::luaKey);
    HyprlandAPI::addLuaFunction(PHANDLE, "winsnap", "snap_window", ::luaSnapWindow);
    HyprlandAPI::addLuaFunction(PHANDLE, "winsnap", "deco_top", ::luaDecoTop);

    return {"winsnap", "Windows-style window snapping", "benzo", "1.0"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    g_listeners.clear();
    g_watches.clear();
    endDrag();
    g_states.clear();
}
