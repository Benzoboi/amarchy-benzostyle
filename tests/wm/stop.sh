#!/bin/bash
# Stop the nested test compositor.
D=${WMTEST_DIR:-${XDG_RUNTIME_DIR}/wmtest}
[ -f "$D/pid" ] && kill "$(cat "$D/pid")" 2>/dev/null
sleep 0.5
[ -f "$D/pid" ] && kill -9 "$(cat "$D/pid")" 2>/dev/null
true
