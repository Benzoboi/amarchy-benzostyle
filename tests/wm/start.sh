#!/bin/bash
# Start the nested test compositor in the background. Prints the env to
# source:  eval "$(tests/wm/start.sh)"
# It never shows on the real desktop (host rule: special:wmtest, silent),
# uses two nested 1920x1080 monitors, and stubs out the shell.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
export WMTEST_DIR=${WMTEST_DIR:-${XDG_RUNTIME_DIR}/wmtest}
rm -rf "$WMTEST_DIR"; mkdir -p "$WMTEST_DIR"
HOST_SIG=$HYPRLAND_INSTANCE_SIGNATURE
# keep the nested window off the real screens (no focus steal)
hyprctl -i "$HOST_SIG" repl 'hl.window_rule({ match = { class = "^aquamarine$" }, workspace = "special:wmtest silent", no_initial_focus = true, size = { 1920, 1080 }, render_unfocused = true })' >/dev/null 2>&1 \
  || hyprctl repl 'hl.window_rule({ match = { class = "^aquamarine$" }, workspace = "special:wmtest silent", no_initial_focus = true, size = { 1920, 1080 }, render_unfocused = true })' >/dev/null
before=$(ls "$XDG_RUNTIME_DIR/hypr")
(
  cd "$WMTEST_DIR"
  unset HYPRLAND_INSTANCE_SIGNATURE
  env PATH="$HERE/stubs:$PATH" WMTEST_STUBS="$HERE/stubs" WMTEST_DOCK="${WMTEST_DOCK:-0}" WMTEST_STAGE="${WMTEST_STAGE:-$HERE/stage}" BENZO_WINDOW_MEMORY="$WMTEST_DIR/window-positions.tsv" \
    WINSNAP_LOG="$WMTEST_DIR/winsnap.log" \
    setsid Hyprland -c "$HERE/nested.lua" >"$WMTEST_DIR/hyprland.out" 2>&1 &
  echo $! > "$WMTEST_DIR/pid"
)
for i in $(seq 1 100); do
  sig=$(comm -13 <(echo "$before") <(ls "$XDG_RUNTIME_DIR/hypr") | head -1)
  [ -n "$sig" ] && [ -S "$XDG_RUNTIME_DIR/hypr/$sig/.socket.sock" ] && break
  sleep 0.1
done
[ -n "$sig" ] || { echo "echo 'nested Hyprland did not start' >&2; false"; exit 1; }
sleep 1
H="hyprctl -i $sig"
$H output create wayland WAYLAND-2 >/dev/null
sleep 0.5
# the host's own rules shrink the nested windows: make both outputs 1920x1080
for a in $(hyprctl -i "$HOST_SIG" clients -j | jq -r '.[] | select(.class == "aquamarine") | .address'); do
  hyprctl -i "$HOST_SIG" dispatch "hl.dsp.window.resize({ x = 1920, y = 1080, exact = true, window = \"address:$a\" })" >/dev/null
  # keep it drawing while hidden: apps inside wait for frames before they
  # apply a new state (a browser stopped acking configures otherwise)
  hyprctl -i "$HOST_SIG" dispatch "hl.dsp.window.set_prop({ prop = \"render_unfocused\", value = \"1\", window = \"address:$a\" })" >/dev/null
done
sleep 0.5
# the plugins under test: the fresh builds (copies, so a rebuild can't touch
# the loaded files); WMTEST_INSTALLED=1 tests the installed ones instead
if [ -n "${WMTEST_INSTALLED:-}" ]; then
  BARS=$HOME/.local/lib/hyprland/hyprbars.so; SNAP=$HOME/.local/lib/hyprland/winsnap.so
else
  BARS=$HOME/.local/src/hyprland-plugins/hyprbars/hyprbars.so; SNAP=$HOME/.local/src/winsnap/winsnap.so
fi
BARS=${HYPRBARS_SO:-$BARS}; SNAP=${WINSNAP_SO:-$SNAP} # (or any given build)
cp "$BARS" "$WMTEST_DIR/hyprbars-test.so"; cp "$SNAP" "$WMTEST_DIR/winsnap-test.so"
$H plugin load "$WMTEST_DIR/hyprbars-test.so" >/dev/null
$H plugin load "$WMTEST_DIR/winsnap-test.so" >/dev/null
$H reload >/dev/null; sleep 0.5
wl=$(ls "$XDG_RUNTIME_DIR" | grep -E '^wayland-[0-9]+$' | while read s; do
  [ "$(stat -c %Y "$XDG_RUNTIME_DIR/$s")" -ge "$(stat -c %Y "$WMTEST_DIR/pid")" ] && echo "$s"; done | tail -1)
echo "export WMTEST_DIR='$WMTEST_DIR' NSIG='$sig' NWL='$wl' HOST_SIG='$HOST_SIG'" | tee "$WMTEST_DIR/env"
