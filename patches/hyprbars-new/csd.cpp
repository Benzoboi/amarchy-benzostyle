// Detect windows that draw their own title bar (client-side decorations), so
// hyprbars does not add a second one on top (Brave, Discord, GTK4 apps, ...).
//
// Hyprland keeps the xdg-decoration state private; this translation unit is
// built against the exact Hyprland headers it runs with, so opening the access
// here is safe. Nothing else in the plugin sees these internals.

#define WLR_USE_UNSTABLE

#include <algorithm>
#include <functional>
#include <memory>
#include <optional>
#include <string>
#include <unordered_map>
#include <vector>

#include <hyprland/src/desktop/view/Window.hpp>

#define private public
#include <hyprland/src/protocols/XDGShell.hpp>
#include <hyprland/src/protocols/XDGDecoration.hpp>
#include <hyprland/src/protocols/ServerDecorationKDE.hpp>
#undef private

#include "csd.hpp"

bool clientDrawsOwnDecorations(PHLWINDOW w) {
    if (!w)
        return false;

    if (w->m_isX11)
        return w->m_X11DoesntWantBorders;

    if (!PROTO::xdgDecoration || !w->m_xdgSurface || !w->m_xdgSurface->m_toplevel || !w->m_xdgSurface->m_toplevel->m_resource)
        return false;

    // GTK3 apps (FileZilla, GIMP, ...) ask for a server-side frame through the
    // KDE protocol instead (mode 2 = server).
    if (PROTO::serverDecorationKDE) {
        const auto SURF = w->resource();
        for (const auto& d : PROTO::serverDecorationKDE->m_decos) {
            if (d && d->m_surf == SURF)
                return d->m_mostRecentlyRequested != ORG_KDE_KWIN_SERVER_DECORATION_MODE_SERVER;
        }
    }

    const auto  RES   = w->m_xdgSurface->m_toplevel->m_resource->resource();
    const auto& DECOS = PROTO::xdgDecoration->m_decorations;
    const auto  IT    = DECOS.find(RES);

    // Never asked for server-side decorations: the client draws its own frame.
    if (IT == DECOS.end())
        return true;

    return IT->second->mostRecentlyRequested == ZXDG_TOPLEVEL_DECORATION_V1_MODE_CLIENT_SIDE;
}
