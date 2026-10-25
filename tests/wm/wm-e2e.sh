#!/bin/bash
# End-to-end tests of the Windows-style window management (windows-style.lua,
# winsnap, hyprbars, minimize, Alt+Tab, window memory) in a nested Hyprland
# that never shows on the real desktop:
#   tests/wm/wm-e2e.sh            all tests (starts/stops the nested Hyprland)
#   tests/wm/wm-e2e.sh snap max   only tests whose name contains snap or max
#   KEEP=1 tests/wm/wm-e2e.sh     leave the nested Hyprland running
# Two 1920x1080 monitors side by side; the dock reserves nothing (windows may
# go behind it, down to the bottom edge).
set -u
cd "$(dirname "$0")"
HERE=$PWD
make -s -C ../vptr >/dev/null

if ! { [ -f "$XDG_RUNTIME_DIR/wmtest/env" ] && source "$XDG_RUNTIME_DIR/wmtest/env" && hyprctl -i "$NSIG" version >/dev/null 2>&1; }; then
  ./start.sh >/dev/null || exit 1
  STARTED=1
fi
source ./lib.sh

# --- geometry of a hyprbars window (border 1, title bar 34 above it) ---------
# expected surface boxes "x y w h" on monitor 1 (work area: the whole 1920x1080)
LEFT="1 35 958 1044"; RIGHT="961 35 958 1044"
TOPLEFT="1 35 958 504"; TOPRIGHT="961 35 958 504"
BOTTOMLEFT="1 575 958 504"; BOTTOMRIGHT="961 575 958 504"
MAX="0 34 1920 1046" # maximized: no border
LEFT2="1921 35 958 1044"; RIGHT2="2881 35 958 1044"; MAX2="1920 34 1920 1046"

zone() { nlua "print(hl.plugin.winsnap.state ~= nil and hl.plugin.winsnap.state(hl.get_window('class:$1').address) or '?')"; }
ws() { field "$1" '.workspace.name'; }
active() { N activewindow -j | jq -r '.class // "none"'; }
# the class of the top-most window (last in Hyprland's window list)
topmost() { N clients -j | jq -r '[.[] | select(.workspace.name | startswith("special") | not)] | last | .class'; }
place() { # place CLASS x y w h (exact surface box)
  local a; a=$(addr "$1")
  ndsp "hl.dsp.window.resize({ x = $4, y = $5, exact = true, window = \"address:$a\" })"
  ndsp "hl.dsp.window.move({ x = $2, y = $3, exact = true, window = \"address:$a\" })"
  sleep 0.3
}
# title bar point of a window: x offset from the left (default 200)
barxy() { local g=($(geom "$1")); echo "$((g[0] + ${2:-200})) $((g[1] - 18))"; }
btn() { # btn CLASS close|max|min -> x y of that title-bar button
  local g=($(geom "$1")) d
  case $2 in close) d=30 ;; max) d=64 ;; min) d=98 ;; esac
  echo "$((g[0] + g[2] - d)) $((g[1] - 18))"
}
click() { V click "$1" "$2"; sleep "${3:-0.5}"; }
drag() { V move "$1" "$2"; sleep 0.15; V drag "$1" "$2" "$3" "$4" "${5:-30}" "${6:-60}"; sleep "${7:-0.9}"; }
fresh() { fixsize; closeall; nlua "hl.plugin.winsnap.forget()" >/dev/null; N reload >/dev/null; sleep 0.4; V move 1910 1050; sleep 0.2; }
want() { # run test $1 when it matches the filter
  [ $# -gt 0 ] || return 0
  local t=$1; shift
  [ ${#ARGS[@]} -eq 0 ] && return 0
  for f in "${ARGS[@]}"; do [[ $t == *"$f"* ]] && return 0; done
  return 1
}
ARGS=("$@")
T() { want "$1" || return 1; echo; echo "== $1"; fresh; }

# ---------------------------------------------------------------------------
if T open-basic; then
  spawn a1
  check "lebeg" true "$(field a1 .floating)"
  check "fókuszban van" a1 "$(active)"
  g=($(geom a1))
  near "${g[1]}" 35 200 && [ $((g[1] - 35)) -ge 0 ] && ok=1 || ok=0
  check "címsor a képernyőn belül (felső széle >= 0)" 1 "$([ $((g[1] - 35)) -ge 0 ] && echo 1 || echo 0)"
  check "alja a képernyőn belül" 1 "$([ $((g[1] + g[3] + 1)) -le 1080 ] && echo 1 || echo 0)"
  spawn a2
  check "második ablak fókuszban" a2 "$(active)"
  check "második ablak legfelül" a2 "$(topmost)"
fi

if T open-on-second-monitor; then
  spawn b0
  click 2800 500
  spawn b1
  check "a fókuszált monitoron nyílik" 1 "$(field b1 .monitor)"
  g=($(geom b1))
  check "teljesen a 2. monitoron" 1 "$([ ${g[0]} -ge 1920 ] && [ $((g[0] + g[2])) -le 3840 ] && echo 1 || echo 0)"
fi

if T click-raise; then
  spawn c1; place c1 300 200 800 500
  spawn c2; place c2 500 300 800 500
  check "c2 legfelül" c2 "$(topmost)"
  click 350 250
  check "kattintás után c1 fókuszban" c1 "$(active)"
  check "kattintás után c1 legfelül" c1 "$(topmost)"
  click 1250 750
  check "vissza c2 (kattintás)" c2 "$(active)"
  check "c2 legfelül" c2 "$(topmost)"
fi

if T drag-move; then
  spawn d1; place d1 300 200 800 500
  read x y <<<"$(barxy d1)"
  drag $x $y $((x + 400)) $((y + 150))
  checkgeom "címsorral arrébb húzva" "700 350 800 500" "$(geom d1)" 4
  V move $((x + 700)) $((y + 400)); sleep 0.4
  checkgeom "elengedés után nem követi az egeret" "700 350 800 500" "$(geom d1)" 4
  check "nem snappelt" none "$(zone d1)"
fi

if T bottom-reach; then
  spawn br1; place br1 400 300 800 500
  read x y <<<"$(barxy br1)"
  drag $x $y $x $((y + 470))
  g=($(geom br1))
  check "az ablak lehúzható a dock mögé, a kijelző aljáig" 1 "$([ $((g[1] + g[3])) -gt 1040 ] && echo 1 || echo 0)"
  sleep 0.8
  g2=($(geom br1))
  check "és ott is marad (nem tolja fel semmi)" "${g[1]}" "${g2[1]}"
fi

if T drag-big-keeps; then
  # like Windows 11: grabbing a window that is not snapped never resizes it
  spawn e1 # opens big (1840x920)
  g0=($(geom e1))
  read x y <<<"$(barxy e1 900)"
  drag $x $y $((x + 100)) $((y + 300))
  g=($(geom e1))
  check "nagy (nem maximalizált) ablak megfogva megtartja a méretét" "${g0[2]} ${g0[3]}" "${g[2]} ${g[3]}"
  check "az egér a címsoron marad" 1 "$([ $((x + 100)) -ge ${g[0]} ] && [ $((x + 100)) -le $((g[0] + g[2])) ] && echo 1 || echo 0)"
  # maximized, its normal size about the whole screen: comes loose at the
  # Windows-like default, 70% x 75% of the screen
  spawn e2
  click $(btn e2 max) 0.8
  read x y <<<"$(barxy e2 600)"
  drag $x $y $((x + 50)) $((y + 300))
  g=($(geom e2))
  check "maximalizált (képernyőnyi normál méretű) ablak lehúzva -> 70% x 75%" "1344 810" "${g[2]} ${g[3]}"
  check "és nem maximalizált" none "$(zone e2)"
  check "az egér a címsoron marad (2)" 1 "$([ $((x + 50)) -ge ${g[0]} ] && [ $((x + 50)) -le $((g[0] + g[2])) ] && echo 1 || echo 0)"
  # a normal size too small to be real (old leftovers): the default as well
  spawn e3; place e3 400 300 280 200
  click $(btn e3 max) 0.8
  click $(btn e3 max) 0.8
  g=($(geom e3))
  check "túl kicsi régi méret -> visszaállítva 70% x 75%" "1344 810" "${g[2]} ${g[3]}"
fi

if T snap-drag-halves; then
  spawn f1; place f1 400 300 800 500
  read x y <<<"$(barxy f1)"; drag $x $y 0 500
  checkgeom "bal szél -> bal fele" "$LEFT" "$(geom f1)"
  check "zóna: left" left "$(zone f1)"
  read x y <<<"$(barxy f1 300)"; drag $x $y 1919 500
  checkgeom "jobb szél -> jobb fele" "$RIGHT" "$(geom f1)"
  read x y <<<"$(barxy f1 300)"; drag $x $y 900 0
  checkgeom "felső szél -> teljes képernyő" "$MAX" "$(geom f1)"
  check "zóna: max" max "$(zone f1)"
fi

if T snap-drag-corners; then
  spawn g1; place g1 400 300 800 500
  for z in "0 50 TOPLEFT" "0 1000 BOTTOMLEFT" "1919 50 TOPRIGHT" "1919 1000 BOTTOMRIGHT"; do
    set -- $z
    read x y <<<"$(barxy g1 300)"; drag $x $y $1 $2
    checkgeom "sarok $3" "${!3}" "$(geom g1)"
  done
fi

if T snap-restore-size; then
  spawn h1; place h1 400 300 800 500
  read x y <<<"$(barxy h1)"; drag $x $y 0 500
  checkgeom "bal fele" "$LEFT" "$(geom h1)"
  read x y <<<"$(barxy h1 300)"; drag $x $y 900 400
  g=($(geom h1))
  check "lehúzva visszakapja a régi méretét" "800 500" "${g[2]} ${g[3]}"
  check "zóna törölve" none "$(zone h1)"
  check "az egér a címsoron" 1 "$([ 900 -ge ${g[0]} ] && [ 900 -le $((g[0] + g[2])) ] && [ 400 -le ${g[1]} ] && [ 400 -ge $((g[1] - 35)) ] && echo 1 || echo 0)"
fi

if T max-button; then
  spawn i1; place i1 400 300 800 500
  click $(btn i1 max) 0.8
  checkgeom "maximalizálás gomb -> teljes képernyő" "$MAX" "$(geom i1)"
  check "zóna: max" max "$(zone i1)"
  click 1920 $((34 - 18)) 0.1 # nothing there; just make sure the pointer moves
  click $(btn i1 max) 0.8
  checkgeom "újra -> eredeti méret és hely" "400 300 800 500" "$(geom i1)"
  check "zóna: none" none "$(zone i1)"
fi

if T max-doubleclick; then
  spawn j1; place j1 400 300 800 500
  read x y <<<"$(barxy j1)"
  V click $x $y; sleep 0.1; V click $x $y; sleep 0.9
  checkgeom "dupla kattintás a címsoron -> teljes képernyő" "$MAX" "$(geom j1)"
  read x y <<<"$(barxy j1)"
  V click $x $y; sleep 0.1; V click $x $y; sleep 0.9
  checkgeom "újra dupla kattintás -> eredeti" "400 300 800 500" "$(geom j1)"
fi

if T max-after-snap; then
  spawn k1; place k1 400 300 800 500
  read x y <<<"$(barxy k1)"; drag $x $y 1919 500
  checkgeom "jobb fele" "$RIGHT" "$(geom k1)"
  click $(btn k1 max) 0.8
  checkgeom "félre snappelt ablak maximalizálható" "$MAX" "$(geom k1)"
  click $(btn k1 max) 0.8
  # (the test mouse jumps ~45px on its first step; a real one moves 1-2px)
  checkgeom "visszaállítás -> a snap előtti hely és méret" "400 300 800 500" "$(geom k1)" 50
fi

if T max-resized-snap; then
  spawn l1; place l1 400 300 800 500
  read x y <<<"$(barxy l1)"; drag $x $y 0 500
  place l1 1 35 700 1044 # the user narrowed the snapped window
  click $(btn l1 max) 0.8
  checkgeom "átméretezett snap után is maximalizál" "$MAX" "$(geom l1)"
fi

if T min-button; then
  spawn m1; place m1 400 300 800 500
  a=$(addr m1)
  click $(btn m1 min) 0.8
  check "kis méret gomb -> special:minimized" special:minimized "$(ws m1)"
  nlua "benzo_restore('$a')" >/dev/null; sleep 0.8
  check "visszaállítva az 1-es asztalra" 1 "$(ws m1)"
  checkgeom "ugyanakkora és ugyanott" "400 300 800 500" "$(geom m1)"
  check "fókuszban" m1 "$(active)"
fi

if T min-maximized; then
  spawn n1; place n1 400 300 800 500
  a=$(addr n1)
  click $(btn n1 max) 0.8
  click $(btn n1 min) 0.8
  check "maximalizált ablak letálcázva" special:minimized "$(ws n1)"
  nlua "benzo_restore('$a')" >/dev/null; sleep 0.8
  checkgeom "visszajön maximalizálva" "$MAX" "$(geom n1)"
  check "zóna: max" max "$(zone n1)"
  click $(btn n1 max) 0.8
  checkgeom "és visszaállítható" "400 300 800 500" "$(geom n1)"
fi

if T close-button; then
  spawn o1; place o1 400 300 800 500
  click $(btn o1 close) 0.8
  check "bezárás gomb" "" "$(addr o1)"
fi

if T keys-snap; then
  spawn p1; place p1 400 300 800 500
  key -M logo -k Left -m logo; sleep 0.6
  checkgeom "Win+Bal -> bal fele" "$LEFT" "$(geom p1)"
  key -M logo -k Up -m logo; sleep 0.6
  checkgeom "Win+Fel bal felén -> bal felső negyed" "$TOPLEFT" "$(geom p1)"
  key -M logo -k Down -m logo; sleep 0.6
  checkgeom "Win+Le -> vissza bal fele" "$LEFT" "$(geom p1)"
  key -M logo -k Right -m logo; sleep 0.6
  checkgeom "Win+Jobb bal felén -> visszaáll" "400 300 800 500" "$(geom p1)"
  key -M logo -k Up -m logo; sleep 0.6
  checkgeom "Win+Fel -> teljes képernyő" "$MAX" "$(geom p1)"
  key -M logo -k Down -m logo; sleep 0.6
  checkgeom "Win+Le maximalizáltból -> visszaáll" "400 300 800 500" "$(geom p1)"
  key -M logo -k Down -m logo; sleep 0.8
  check "Win+Le normál ablakon -> letálcáz" special:minimized "$(ws p1)"
fi

if T keys-monitor-jump; then
  spawn q1; place q1 400 300 800 500
  key -M logo -k Right -m logo; sleep 0.6
  key -M logo -k Right -m logo; sleep 0.6
  checkgeom "Win+Jobb kétszer -> a 2. monitor bal fele" "$LEFT2" "$(geom q1)"
  key -M logo -k Right -m logo; sleep 0.6
  checkgeom "Win+Jobb -> visszaáll a 2. monitoron (mint Windowson)" "2320 300 800 500" "$(geom q1)"
  key -M logo -k Right -m logo; sleep 0.6
  checkgeom "Win+Jobb -> 2. monitor jobb fele" "$RIGHT2" "$(geom q1)"
  key -M logo -k Left -m logo; sleep 0.6; key -M logo -k Left -m logo; sleep 0.6; key -M logo -k Left -m logo; sleep 0.6
  checkgeom "Win+Bal háromszor -> vissza az 1. monitor jobb felére" "$RIGHT" "$(geom q1)"
  check "és az 1. monitorhoz tartozik" 0 "$(field q1 .monitor)"
fi

if T keys-shift-monitor; then
  spawn r1; place r1 400 300 800 500
  key -M logo -M shift -k Right -m shift -m logo; sleep 0.6
  checkgeom "Win+Shift+Jobb -> ugyanígy a másik monitorra" "2320 300 800 500" "$(geom r1)"
  key -M logo -k Up -m logo; sleep 0.6
  key -M logo -M shift -k Left -m shift -m logo; sleep 0.6
  checkgeom "maximalizálva marad monitorváltáskor" "$MAX" "$(geom r1)"
fi

if T restore-on-other-monitor; then
  spawn s1; place s1 400 300 800 500
  key -M logo -k Up -m logo; sleep 0.6
  read x y <<<"$(barxy s1 900)"; drag $x $y 2800 0
  checkgeom "áthúzva a 2. monitor tetejére -> ott maximalizált" "$MAX2" "$(geom s1)"
  key -M logo -k Down -m logo; sleep 0.6
  check "visszaállítva a 2. monitoron marad" 1 "$(field s1 .monitor)"
fi

if T reload-keeps-state; then
  spawn u1; place u1 400 300 800 500
  key -M logo -k Up -m logo; sleep 0.6
  N reload >/dev/null; sleep 0.6
  check "újratöltés után is maximalizált" max "$(zone u1)"
  key -M logo -k Down -m logo; sleep 0.6
  checkgeom "és visszaállítható" "400 300 800 500" "$(geom u1)"
fi

if T title-offscreen; then
  spawn v1; place v1 400 300 800 500
  a=$(addr v1)
  ndsp "hl.dsp.window.move({ x = 400, y = -200, exact = true, window = \"address:$a\" })"
  read x y <<<"$(barxy v1 300)"
  V move 3000 900; sleep 0.2
  # a Super+drag would do this; then the release clamps it
  nlua "benzo_clamp_on_screen('$a')" >/dev/null; sleep 0.4
  g=($(geom v1))
  check "kilógó címsor visszahúzva" 1 "$([ $((g[1] - 35)) -ge 0 ] && echo 1 || echo 0)"
fi

if T window-memory; then
  spawn w1; place w1 600 250 900 600
  ndsp "hl.dsp.window.close({ window = \"address:$(addr w1)\" })"; sleep 0.6
  spawn w1; sleep 1.8
  checkgeom "ugyanott nyílik újra, ugyanakkora" "600 250 900 600" "$(geom w1)"
fi

if T open-then-snap-quickly; then
  spawn x1; place x1 600 250 900 600
  ndsp "hl.dsp.window.close({ window = \"address:$(addr x1)\" })"; sleep 0.6
  spawn x1
  key -M logo -k Left -m logo; sleep 1.8
  checkgeom "nyitás után azonnal snappelve marad (nem rántja vissza)" "$LEFT" "$(geom x1)"
fi

if T dialog-size; then
  gspawn test.dlg --dialog; sleep 1.2
  g=($(geomt test.dlg-dialog))
  check "a párbeszédablak a saját méretén nyílik (nem óriási)" 1 "$([ "${g[2]}" -lt 900 ] && [ "${g[3]}" -lt 600 ] && echo 1 || echo 0)"
  m=($(geomt test.dlg))
  check "a főablak nagy méretben nyílik" 1 "$([ "${m[2]}" -ge 1800 ] && echo 1 || echo 0)"
fi

if T alttab; then
  spawn z1; place z1 300 200 800 500
  spawn z2; place z2 500 300 800 500
  nlua 'benzo_alttab_step(1)' >/dev/null; sleep 0.3
  nlua 'benzo_switcher_pick(1)' >/dev/null; sleep 0.5
  check "Alt+Tab -> az előző ablak" z1 "$(active)"
  check "és legfelül" z1 "$(topmost)"
  a=$(addr z2); click $(btn z2 min) 0.8
  nlua 'benzo_alttab_step(1)' >/dev/null; sleep 0.3
  nlua 'benzo_switcher_pick(1)' >/dev/null; sleep 0.8
  check "Alt+Tab letálcázott ablakra -> visszajön" 1 "$(ws z2)"
  checkgeom "eredeti méretben" "500 300 800 500" "$(geom z2)"
fi

if T csd-app; then
  (WAYLAND_DISPLAY=$NWL setsid foot --app-id csd1 -o csd.preferred=client -e sleep 600 >/dev/null 2>&1 &); waitwin csd1
  check "saját címsoros appnak nincs hyprbars sávja" 1 "$(nlua "print(math.floor(hl.plugin.winsnap.deco_top(hl.get_window('class:csd1').address)))")" # (only the 1px border)
  g=($(geom csd1))
  check "a teteje a képernyőn" 1 "$([ ${g[1]} -ge 0 ] && echo 1 || echo 0)"
  nlua "benzo_maximize(hl.get_window('class:csd1').address)" >/dev/null; sleep 0.6
  checkgeom "maximalizál" "0 0 1920 1080" "$(geom csd1)"
  nlua "benzo_maximize(hl.get_window('class:csd1').address)" >/dev/null; sleep 0.6
  checkgeom "visszaállít" "$(echo ${g[@]})" "$(geom csd1)"
fi

if T fullscreen-roundtrip; then
  spawn fs1; place fs1 400 300 800 500
  key -M logo -k Left -m logo; sleep 0.6
  a=$(addr fs1)
  ndsp "hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"toggle\", window = \"address:$a\" })"; sleep 0.6
  check "teljes képernyő" 2 "$(field fs1 .fullscreen)"
  ndsp "hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"toggle\", window = \"address:$a\" })"; sleep 0.6
  checkgeom "kilépés után a snappelt helyére" "$LEFT" "$(geom fs1)"
  check "zóna megmaradt" left "$(zone fs1)"
fi

if T fullscreen-win-down; then
  spawn fd1; place fd1 400 300 800 500
  ndsp "hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"toggle\", window = \"address:$(addr fd1)\" })"; sleep 0.6
  key -M logo -k Down -m logo; sleep 0.8
  check "Win+Le teljes képernyős ablakon -> letálcáz" special:minimized "$(ws fd1)"
fi

if T resize-edge; then
  spawn re1; place re1 400 300 800 500
  drag 1201 801 1401 901
  checkgeom "jobb alsó sarokból átméretezhető" "400 300 1000 600" "$(geom re1)" 6
  key -M logo -k Left -m logo; sleep 0.6
  drag 959 600 759 600
  g=($(geom re1))
  check "snappelt ablak széle húzható (keskenyebb lett)" 1 "$([ ${g[2]} -lt 900 ] && echo 1 || echo 0)"
  check "és már nem számít snappeltnek" none "$(zone re1)"
fi

if T invisible-border; then
  # the invisible resize border of the top window must not swallow the
  # cursor over the window under it, only over the empty desktop
  spawn ib1; place ib1 200 200 800 700
  spawn ib2; place ib2 700 300 500 400
  click 692 500
  check "ablak mellé kattintva az alatta lévő kapja" ib1 "$(active)"
  checkgeom "a felső ablak nem méreteződött át" "700 300 500 400" "$(geom ib2)"
  click 900 500 # ib2 on top again
  drag 692 500 600 500
  checkgeom "a takart ablakon húzva sem méreteződik át" "700 300 500 400" "$(geom ib2)"
  click 900 500
  drag 1208 500 1308 500
  checkgeom "üres asztal fölött a láthatatlan szegély működik" "700 300 600 400" "$(geom ib2)" 6
  # a maximized window's border must not reach onto the other monitor
  key -M logo -k Up -m logo; sleep 0.6
  click 2800 500
  spawn ib3; place ib3 1921 200 800 600
  click 900 500 # the maximized ib2 on top
  check "maximalizált ablak fókuszban" ib2 "$(active)"
  click 1928 500
  check "a 2. monitor szélén a 2. monitor ablaka kapja a kattintást" ib3 "$(active)"
fi

if T electron; then
  # a frameless Electron app (like Discord) must not get an invisible frame:
  # it keeps hearing "maximized", so it never adds its shadow insets
  espawn et1; sleep 1.5
  sid=$(field wmtest-electron .stableId)
  WAYLAND_DISPLAY=$NWL grim -T "$sid" "$WMTEST_DIR/et1.png"
  edge=$(python3 -I -c "
from PIL import Image
im = Image.open('$WMTEST_DIR/et1.png').convert('RGBA'); w, h = im.size
print(min(im.getpixel((x, h // 2))[3] for x in range(0, 12)), min(im.getpixel((w // 2, y))[3] for y in range(0, 12)))")
  check "Electron ablak szélén nincs átlátszó keret (bal, felső)" "255 255" "$edge"
  place wmtest-electron 300 200 900 600; sleep 0.5
  g=($(geom wmtest-electron)); bx=$((g[0] + g[2] - 23)); by=$((g[1] + 16))
  click $bx $by 1.2
  check "saját □ gomb -> maximalizál" "1920 1080" "$(geom wmtest-electron | cut -d' ' -f3-)"
  click 1897 16 1.2
  check "□ újra -> vissza a normál méretre" "300 200 900 600" "$(geom wmtest-electron)"
fi

if T x11-snap; then
  (DISPLAY=:1 WAYLAND_DISPLAY= setsid glxgears >/dev/null 2>&1 &)
  gx() { N clients -j | jq -r '[.[] | select(.title == "glxgears")][0] | "\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"'; }
  for _ in $(seq 1 30); do [ "$(gx)" != "null null null null" ] && break; sleep 0.2; done; sleep 0.5
  g=($(gx)); click $((g[0] + 50)) $((g[1] + 50))
  key -M logo -k Left -m logo; sleep 0.8
  g=($(gx))
  check "X11 ablak is snappel (bal fele)" 1 "$([ ${g[0]} -le 2 ] && near ${g[2]} 958 4 && echo 1 || echo 0)"
  pkill -f "^glxgears" 2>/dev/null
fi

if T csd-buttons; then
  # the app knows it is not maximized: its own maximize button sends
  # set_maximized, its restore button unset_maximized, minimize set_minimized
  gspawn test.csd --csd --maximize-after 900 --minimize-after 2600; g0=($(geom test.csd))
  sleep 0.9
  checkgeom "saját maximalizálás gomb -> teljes képernyő" "0 0 1920 1080" "$(geom test.csd)"
  check "zóna: max" max "$(zone test.csd)"
  sleep 1.6
  check "saját kis méret gomb -> letálcázva" special:minimized "$(ws test.csd)"
fi

if T ssd-gtk-buttons; then
  gspawn test.ssd --maximize-after 900; sleep 1.2
  checkgeom "GTK app (szerveroldali kerettel) maximalizálás kérése" "$MAX" "$(geom test.ssd)"
fi

if T csd-restore; then
  gspawn test.csd2 --csd --maximize-after 1200 --unmaximize-after 3200; g0="$(geom test.csd2)"
  sleep 1.5
  checkgeom "maximalizált" "0 0 1920 1080" "$(geom test.csd2)"
  sleep 2.2
  checkgeom "az app saját visszaállítás gombja -> eredeti" "$g0" "$(geom test.csd2)"
  nlua "benzo_maximize(hl.get_window('class:test.csd2').address)" >/dev/null; sleep 0.6
  checkgeom "benzo_maximize -> újra teljes" "0 0 1920 1080" "$(geom test.csd2)"
fi

if T memory-max; then
  spawn mm1; place mm1 500 200 900 600
  key -M logo -k Up -m logo; sleep 0.6
  ndsp "hl.dsp.window.close({ window = \"address:$(addr mm1)\" })"; sleep 0.6
  spawn mm1; sleep 0.8
  checkgeom "maximalizálva zárva -> maximalizálva nyílik" "$MAX" "$(geom mm1)"
  key -M logo -k Down -m logo; sleep 0.6
  checkgeom "visszaállítva a régi helyére" "500 200 900 600" "$(geom mm1)"
fi

if T memory-cascade; then
  spawn mc1; place mc1 500 200 900 600
  ndsp "hl.dsp.window.close({ window = \"address:$(addr mc1)\" })"; sleep 0.6
  spawn mc1; sleep 0.5
  (WAYLAND_DISPLAY=$NWL DISPLAY= setsid foot --app-id mc1 -T mc1b -e sleep 600 >/dev/null 2>&1 &); sleep 1.5
  g=($(geomt mc1b))
  checkgeom "második ablak lépcsőzetesen eltolva" "530 230 900 600" "${g[*]}"
fi

if T max-no-resize; then
  spawn nr1; place nr1 400 300 800 500
  key -M logo -k Up -m logo; sleep 0.6
  # the maximized window's right edge borders monitor 2: try to resize it from there
  drag 1925 500 1500 500
  checkgeom "maximalizált ablak a szélénél nem méretezhető" "$MAX" "$(geom nr1)"
fi

if T edge-barrier; then
  spawn eb1; place eb1 700 300 800 500
  read x y <<<"$(barxy eb1)"
  drag $x $y 1930 500 40 60
  checkgeom "közös monitorszélen is jobbra snappel" "$RIGHT" "$(geom eb1)"
  spawn eb2; place eb2 700 300 800 500
  read x y <<<"$(barxy eb2)"
  drag $x $y 2600 500 40 60
  check "erősebben tolva átmegy a másik monitorra" 1 "$(field eb2 .monitor)"
  check "és nem snappelt" none "$(zone eb2)"
fi

if T snap-assist-request; then
  spawn sa1; place sa1 400 300 800 500
  : > "$WMTEST_DIR/shell-calls.log"
  key -M logo -k Left -m logo; sleep 0.6
  check "snap assist kérés a jobb félre" 1 "$(grep -c 'snapAssist .*"zone":"right"' "$WMTEST_DIR/shell-calls.log")"
fi

if T snap-assist-minimized; then
  spawn sm1; place sm1 400 300 800 500
  a=$(addr sm1)
  nlua "benzo_minimize('$a')" >/dev/null; sleep 0.8
  check "letálcázva" special:minimized "$(ws sm1)"
  nlua "benzo_snap_to('$a', 'right', 'WAYLAND-1')" >/dev/null; sleep 0.8
  check "Snap Assist: letálcázott ablak visszajön" 1 "$(ws sm1)"
  checkgeom "és a jobb felére kerül" "$RIGHT" "$(geom sm1)"
  key -M logo -k Left -m logo; sleep 0.6
  checkgeom "visszaállítva az igazi méretére (nem a kis dock-téglalapra)" "400 300 800 500" "$(geom sm1)"
fi

if T doubleclick-jitter; then
  spawn dj1; place dj1 400 300 800 500
  read x y <<<"$(barxy dj1)"
  V click $x $y; sleep 0.1; V click $((x + 2)) $((y + 1)); sleep 0.9
  checkgeom "dupla kattintás kis remegéssel -> teljes képernyő" "$MAX" "$(geom dj1)"
  read x y <<<"$(barxy dj1)"
  V click $x $y; sleep 0.1; V click $((x + 3)) $((y - 1)); sleep 0.9
  checkgeom "és vissza (nem lett negyed méretű)" "400 300 800 500" "$(geom dj1)"
fi

if T browser; then
  rm -rf "$WMTEST_DIR/chromium"
  (WAYLAND_DISPLAY=$NWL DISPLAY= setsid chromium --user-data-dir="$WMTEST_DIR/chromium" --ozone-platform=wayland \
     --no-first-run --no-default-browser-check --disable-gpu about:blank >"$WMTEST_DIR/chromium.log" 2>&1 &)
  for _ in $(seq 1 100); do [ -n "$(addr chromium)" ] && break; sleep 0.1; done; sleep 2.5
  check "böngésző lebeg" true "$(field chromium .floating)"
  check "böngészőn nincs második címsor" 1 "$(nlua "print(math.floor(hl.plugin.winsnap.deco_top(hl.get_window('class:chromium').address)))")"
  g0=$(geom chromium); g=($g0)
  check "böngésző teteje a képernyőn" 1 "$([ ${g[1]} -ge 0 ] && echo 1 || echo 0)"
  # the empty part of the tab strip (left of the caption buttons)
  tx=$((g[0] + g[2] - 260)); ty=$((g[1] + 14))
  V click $tx $ty; sleep 0.12; V click $tx $ty; sleep 1
  checkgeom "fülsáv dupla kattintás -> teljes képernyő" "0 0 1920 1080" "$(geom chromium)"
  V click 1660 14; sleep 0.12; V click 1660 14; sleep 1
  checkgeom "újra -> az eredeti méret és hely" "$g0" "$(geom chromium)"
  g=($(geom chromium)); tx=$((g[0] + g[2] - 260)); ty=$((g[1] + 14))
  drag $tx $ty 0 500
  checkgeom "fülsávval bal szélre -> bal fele" "1 1 958 1078" "$(geom chromium)"
  drag 700 14 900 400
  g=($(geom chromium)); g0a=($g0)
  # like Windows 11: the size it had before the snap
  check "lehúzva -> a snap előtti méret" "${g0a[2]} ${g0a[3]}" "${g[2]} ${g[3]}"
  a=$(addr chromium)
  key -k F11; sleep 1.2
  check "F11 -> teljes képernyő" 1 "$([ "$(field chromium .fullscreen)" != 0 ] && echo 1 || echo 0)"
  key -k F11; sleep 1.2
  check "F11 újra -> vissza" 0 "$(field chromium .fullscreen)"
  check "teljes képernyő után a korábbi méret (nem maximalizált)" "${g[2]} ${g[3]}" "$(geom chromium | cut -d' ' -f3-)"
  V click 1663 14; sleep 0.2
  key -M logo -k Up -m logo; sleep 0.8
  key -k F11; sleep 1.2; key -k F11; sleep 1.5
  checkgeom "maximalizáltan F11 ki-be -> maximalizált marad" "0 0 1920 1080" "$(geom chromium)"
  pkill -f "user-data-dir=$WMTEST_DIR/chromium" 2>/dev/null; sleep 1
fi

if T brave-repeat; then
  # Brave's own maximize: many times in a row (it used to work once, then the
  # app thought it was maximized already and sent nothing)
  rm -rf "$WMTEST_DIR/brave"
  (WAYLAND_DISPLAY=$NWL DISPLAY= setsid brave --user-data-dir="$WMTEST_DIR/brave" --ozone-platform=wayland \
     --no-first-run --no-default-browser-check --disable-gpu about:blank >"$WMTEST_DIR/brave.log" 2>&1 &)
  for _ in $(seq 1 100); do [ -n "$(addr brave-browser)" ] && break; sleep 0.2; done; sleep 3
  V move 1910 1050; sleep 0.2
  okd=0; okb=0
  for r in 1 2 3 4 5 6; do # title-bar double-click (empty tab strip)
    g=($(geom brave-browser))
    if [ "${g[2]}" -ge 1900 ]; then tx=1200; ty=18; want=small; else tx=$((g[0] + 400)); ty=$((g[1] + 18)); want=big; fi
    V click $tx $ty; sleep 0.1; V click $tx $ty; sleep 1.3
    n=($(geom brave-browser))
    { [ $want = big ] && [ "${n[2]}" -ge 1900 ]; } || { [ $want = small ] && [ "${n[2]}" -lt 1900 ]; } && okd=$((okd + 1))
  done
  check "Brave dupla kattintás 6x egymás után" 6 "$okd"
  for r in 1 2 3 4 5 6; do # the [] button (Brave: tab search, -, [], x)
    g=($(geom brave-browser))
    if [ "${g[2]}" -ge 1900 ]; then by=$((g[1] + 16)); want=small; else by=$((g[1] + 30)); want=big; fi
    V click $((g[0] + g[2] - 38)) $by; sleep 1.3
    n=($(geom brave-browser))
    { [ $want = big ] && [ "${n[2]}" -ge 1900 ]; } || { [ $want = small ] && [ "${n[2]}" -lt 1900 ]; } && okb=$((okb + 1))
  done
  check "Brave □ gomb 6x egymás után" 6 "$okb"
  pkill -f "user-data-dir=$WMTEST_DIR/brave" 2>/dev/null; sleep 1
fi

if T brave-reopen; then
  # reopen Brave (remembered size) and double-click its tab strip right away:
  # it must maximize and stay maximized (the opening placement used to pull it back)
  rm -rf "$WMTEST_DIR/brave"
  blaunch() { rm -rf "$WMTEST_DIR/brave/Default/Sessions"
    (WAYLAND_DISPLAY=$NWL DISPLAY= setsid brave --user-data-dir="$WMTEST_DIR/brave" --ozone-platform=wayland \
       --no-first-run --no-default-browser-check --disable-gpu about:blank >>"$WMTEST_DIR/brave.log" 2>&1 &)
    for _ in $(seq 1 200); do [ -n "$(addr brave-browser)" ] && break; sleep 0.05; done; }
  bquit() { ndsp "hl.dsp.window.close({ window = \"address:$(addr brave-browser)\" })"; sleep 1.5
    pkill -TERM -f "user-data-dir=$WMTEST_DIR/brave"; sleep 2; }
  blaunch; sleep 3; place brave-browser 300 150 1000 700; sleep 0.5; bquit
  for r in 1 2 3; do
    blaunch; sleep 1
    g=($(geom brave-browser)); tx=$((g[0] + g[2] - 300)); ty=$((g[1] + 18))
    V click $tx $ty; sleep 0.12; V click $((tx + 1)) $ty; sleep 2.2
    check "újranyitott Brave dupla kattintásra maximalizál és úgy marad ($r.)" "1920 1080" "$(geom brave-browser | cut -d' ' -f3-)"
    V click 1600 18; sleep 0.12; V click 1601 18; sleep 1.2 # back to normal, then quit
    bquit
  done
  # like Windows 11: maximized Brave grabbed by its tab strip and pulled down
  # comes loose at its normal size (1000x700 here), not shrunk
  blaunch; sleep 1
  g=($(geom brave-browser)); tx=$((g[0] + g[2] - 300)); ty=$((g[1] + 18))
  V click $tx $ty; sleep 0.12; V click $((tx + 1)) $ty; sleep 2.2
  check "Brave maximalizálva" "1920 1080" "$(geom brave-browser | cut -d' ' -f3-)"
  drag 1500 18 1400 400; sleep 1
  check "maximalizált Brave lehúzva -> a normál mérete (1000x700)" "1000 700" "$(geom brave-browser | cut -d' ' -f3-)"
  bquit
fi

closeall
summary; rc=$?
[ -n "${STARTED:-}" ] && [ -z "${KEEP:-}" ] && ./stop.sh
exit $rc
