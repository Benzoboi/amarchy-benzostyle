#!/bin/bash
# End-to-end test of the desktop widgets with a virtual pointer (tests/vptr).
# Moves the mouse for ~40 s on an empty workspace of HDMI-A-1; puts the
# widgets and the workspace back afterwards.
set -u
cd "$(dirname "$0")"
make -s -C vptr >/dev/null
V=$PWD/vptr/vptr
F=$HOME/.local/state/benzo-dock/widgets.json
BK=$(mktemp)
M=14; CH=106
# columns are stretched to fill the 1920 px screen: (1920 - 2*14 + 6) / 20
CW=94.9
pass=0; fail=0

cx() { awk -v m=$M -v c=$1 -v w=$CW 'BEGIN { printf "%d", m + c * w }'; }
cy() { echo $((M + $1 * CH)); }
sw() { awk -v c=$1 -v w=$CW 'BEGIN { printf "%d", c * w - 6 }'; }
sh_() { echo $(($1 * CH - 6)); }
get() { python3 -c "import json; w=[x for x in json.load(open('$F')) if x['type']=='$1'][0]; print(w['c'],w['r'],w['cols'],w['rows'])"; }
check() {
  if [[ "$2" == "$3" ]]; then echo "  OK   $1 ($3)"; pass=$((pass+1)); else echo "  HIBA $1: várt '$2', kapott '$3'"; fail=$((fail+1)); fi
}

cp "$F" "$BK"
cat > "$F" <<'JSON'
[
  { "id": "t-media", "type": "media", "c": 15, "r": 0, "cols": 4, "rows": 2 },
  { "id": "t-clock", "type": "clock", "c": 15, "r": 2, "cols": 4, "rows": 1 },
  { "id": "t-discord", "type": "discord", "c": 12, "r": 0, "cols": 3, "rows": 3, "config": { "guild": "81384788765712384" } }
]
JSON
prev_ws=$(hyprctl monitors -j | jq -r '.[] | select(.name=="HDMI-A-1") | .activeWorkspace.id')
# the terminal running this asks for attention while it prints, and Hyprland
# would jump back to it: keep the test workspace on screen
hyprctl repl 'hl.config({ misc = { focus_on_activate = false } })' >/dev/null
hyprctl dispatch 'hl.dsp.focus({ workspace = 9 })' >/dev/null
omarchy restart shell >/dev/null 2>&1; sleep 9

echo "1) zenelejátszó ráhúzása a Discord widgetre -> visszaugrik, méretek változatlanok"
$V drag $(( $(cx 15) + 190 )) $(( $(cy 0) + 40 )) $(( $(cx 12) + 140 )) $(( $(cy 0) + 40 )) 25; sleep 1
check "zenelejátszó helye és mérete" "15 0 4 2" "$(get media)"
check "Discord helye és mérete" "12 0 3 3" "$(get discord)"

echo "2) zenelejátszó szabad helyre (4 oszlop balra, 4 sor le) -> oda kerül"
$V drag $(( $(cx 15) + 190 )) $(( $(cy 0) + 40 )) $(( $(cx 11) + 190 )) $(( $(cy 0) + 40 + 4*CH )) 25; sleep 1
check "zenelejátszó új helye" "11 4 4 2" "$(get media)"

echo "3) óra nagyítása egy sorral -> 4x2"
gx=$(( $(cx 15) + $(sw 4) - 15 )); gy=$(( $(cy 2) + $(sh_ 1) - 15 ))
$V move $gx $gy; sleep 0.5
$V drag $gx $gy $gx $(( gy + CH )) 15 200; sleep 1
check "óra mérete" "15 2 4 2" "$(get clock)"

echo "4) zenelejátszó vissza, aztán nyújtás az órába -> megáll"
$V drag $(( $(cx 11) + 190 )) $(( $(cy 4) + 40 )) $(( $(cx 15) + 190 )) $(( $(cy 0) + 40 )) 25; sleep 1
check "zenelejátszó visszakerült" "15 0 4 2" "$(get media)"
gx=$(( $(cx 15) + $(sw 4) - 15 )); gy=$(( $(cy 0) + $(sh_ 2) - 15 ))
$V move $gx $gy; sleep 0.5
$V drag $gx $gy $gx $(( gy + 2*CH )) 15 200; sleep 1
check "zenelejátszó nem nőtt bele az órába" "15 0 4 2" "$(get media)"
check "óra érintetlen" "15 2 4 2" "$(get clock)"

echo
echo "Eredmény: $pass sikeres, $fail hibás"

cp "$BK" "$F"; rm -f "$BK"
hyprctl repl 'hl.config({ misc = { focus_on_activate = true } })' >/dev/null
hyprctl dispatch "hl.dsp.focus({ workspace = $prev_ws })" >/dev/null
omarchy restart shell >/dev/null 2>&1
[[ $fail -eq 0 ]]
