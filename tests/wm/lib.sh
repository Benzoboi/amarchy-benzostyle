# Helpers for the window-management tests (source after start.sh).
source "$XDG_RUNTIME_DIR/wmtest/env"
HERE=${HERE:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
N() { hyprctl -i "$NSIG" "$@"; }
nlua() { hyprctl -i "$NSIG" repl "$1"; }
ndsp() { hyprctl -i "$NSIG" dispatch "$1" >/dev/null; }
V() { WAYLAND_DISPLAY=$NWL VPTR_W=3840 VPTR_H=1080 "$HERE/../vptr/vptr" "$@"; }
key() { WAYLAND_DISPLAY=$NWL wtype "$@"; }
# spawn a test terminal with its own app id; waits until it is mapped
spawn() { # spawn APPID [extra foot args]
  local id=$1; shift
  (WAYLAND_DISPLAY=$NWL DISPLAY= setsid foot --app-id "$id" -T "$id" "$@" -e sleep 600 >/dev/null 2>&1 &)
  waitwin "$id"
}
waitwin() { for _ in $(seq 1 60); do [ -n "$(addr "$1")" ] && { sleep 0.3; return 0; }; sleep 0.1; done; echo "  (no window $1)"; return 1; }
addr() { N clients -j | jq -r --arg c "$1" '[.[] | select(.class == $c)][0].address // empty'; }
# window geometry "x y w h" (global), by class
geom() { N clients -j | jq -r --arg c "$1" '[.[] | select(.class == $c)][0] | "\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"'; }
field() { N clients -j | jq -r --arg c "$1" "[.[] | select(.class == \$c)][0] | $2"; }
closeall() { for a in $(N clients -j | jq -r '.[].address'); do ndsp "hl.dsp.window.close({ window = \"address:$a\" })"; done; sleep 0.5; }
pass=0; fail=0; failed=()
check() { # check NAME EXPECTED ACTUAL
  if [[ "$2" == "$3" ]]; then echo "  OK   $1"; pass=$((pass+1)); else echo "  HIBA $1: várt '$2', kapott '$3'"; fail=$((fail+1)); failed+=("$1"); fi
}
near() { # near A B [tol]: numbers close enough
  awk -v a="$1" -v b="$2" -v t="${3:-3}" 'BEGIN { d = a - b; if (d < 0) d = -d; exit !(d <= t) }'
}
checkgeom() { # checkgeom NAME "x y w h" "x y w h" [tol]
  local e=($2) g=($3) ok=1
  for i in 0 1 2 3; do near "${e[$i]}" "${g[$i]}" "${4:-3}" || ok=0; done
  if [[ $ok == 1 ]]; then check "$1" "$3" "$3"; else check "$1" "$2" "$3"; fi
}
summary() { echo; echo "Eredmény: $pass sikeres, $fail hibás"; for f in "${failed[@]}"; do echo "  - $f"; done; [[ $fail -eq 0 ]]; }
# a GTK4 test app (draws its own title bar); waits until it is mapped
gspawn() { local id=$1; shift
  (WAYLAND_DISPLAY=$NWL DISPLAY= setsid python3 "$HERE/apps/gtkapp.py" "$id" "$@" >"$WMTEST_DIR/$id.log" 2>&1 &)
  waitwin "$id"
}
# geometry by window title
geomt() { N clients -j | jq -r --arg t "$1" '[.[] | select(.title == $t)][0] | "\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"'; }
# the host may shrink the nested windows (its own size rules): put both
# outputs back to 1920x1080 before a test
fixsize() {
  local sizes; sizes=$(nlua 'for _,m in ipairs(hl.get_monitors()) do print(m.width .. "x" .. m.height) end' | sort -u)
  [ "$sizes" = "1920x1080" ] && return 0
  for a in $(hyprctl -i "$HOST_SIG" clients -j | jq -r '.[] | select(.class == "aquamarine") | .address'); do
    hyprctl -i "$HOST_SIG" dispatch "hl.dsp.window.resize({ x = 1920, y = 1080, exact = true, window = \"address:$a\" })" >/dev/null
  done
  sleep 1
}
# a frameless Electron test app (own title bar + maximize button, like
# Discord); waits until it is mapped
# (class wmtest-electron, title = ID)
espawn() { local id=$1
  (WAYLAND_DISPLAY=$NWL DISPLAY= setsid electron43 --ozone-platform=wayland "$HERE/apps/electron" --wmid="$id" >"$WMTEST_DIR/$id.log" 2>&1 &)
  waitwin wmtest-electron
}
