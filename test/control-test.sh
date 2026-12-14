#!/bin/bash

# omarchy-screen-control: open a machine's desktop, or go to the window that
# already shows it.

source "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")/lib.sh"

CONTROL="$KIT_DIR/bin/omarchy-screen-control"

stub hyprctl <<STUB
case "\$1" in
clients) cat "$WORK/windows" 2>/dev/null || echo "[]" ;;
dispatch) printf '%s\n' "\$2" >>"$LOG/dispatch" ;;
esac
STUB
stub pgrep <<STUB
printf '%s\n' "\$*" >"$LOG/pgrep"
[[ -e "$WORK/session" ]] && echo 4242
STUB
stub ps <<'STUB'
echo "  777"
STUB
stub systemctl <<STUB
case "\$*" in
*is-active*omarchy-screen-extend-hw.service*) [[ -e "$WORK/sharing" ]] ;;
*) exit 1 ;;
esac
STUB
stub gliff <<'STUB'
exit 0
STUB
stub omarchy-cmd-present <<STUB
[[ -e "$WORK/has-launch-app" ]]
STUB
# Both launchers "open the window" by making it appear in the client list.
stub setsid <<STUB
printf '%s\n' "\$*" >"$LOG/launched"
cp "$WORK/opens" "$WORK/windows" 2>/dev/null
exit 0
STUB
stub omarchy-launch-app <<STUB
printf 'launch-app %s\n' "\$*" >"$LOG/launched"
cp "$WORK/opens" "$WORK/windows" 2>/dev/null
exit 0
STUB

stub ssh <<STUB
for arg in "\$@"; do
  if [[ \$arg == -G ]]; then
    echo "hostname 100.64.0.2"
    echo "stricthostkeychecking ask"
    exit 0
  fi
done
if [[ -e "$WORK/unreachable" ]]; then
  echo "ssh: connect to host hw port 22: Connection timed out" >&2
  exit 255
fi
echo /usr/bin/gliff
STUB
stub omarchy-runs-tailscale <<'STUB'
exit 0
STUB
stub omarchy-notification-send <<STUB
printf '%s\n' "\$*" >>"$LOG/notifications"
STUB
stub omarchy-i18n <<'STUB'
echo "$1"
STUB
mkdir -p "$WORK/run"

window() {
  printf '[{"class":"foot","title":"hw — Gliff","address":"0x111","pid":5},{"class":"gliff","title":"%s","address":"0xabc","pid":777}]\n' "$1"
}

control() {
  rm -f "$LOG"/*
  PATH="$STUBS:$PATH" XDG_RUNTIME_DIR="$WORK/run" XDG_STATE_HOME="$WORK/state" "$CONTROL" "$@" 2>"$LOG/stderr"
}

control hw
assert_equal "a machine not shown yet is opened in Gliff" "$(cat "$LOG/launched")" "-f uwsm-app -- gliff -- hw"
assert_equal "and nothing else is touched" "$(cat "$LOG/dispatch" 2>/dev/null)" ""
assert_contains "pgrep is scoped to the current user" "$(cat "$LOG/pgrep")" "-u $(id -u)"

control hw --private
assert_equal "--private asks for a screen of its own" "$(cat "$LOG/launched")" "-f uwsm-app -- gliff --headless -- hw"

touch "$WORK/has-launch-app"
control hw
assert_equal "omarchy-launch-app is used where Omarchy has it" "$(cat "$LOG/launched")" "launch-app -- gliff -- hw"
rm "$WORK/has-launch-app"

window "hw — Gliff" >"$WORK/windows"
control hw
assert_equal "a machine already shown is focused" "$(cat "$LOG/dispatch")" 'hl.dsp.focus({ window = "address:0xabc" })'
assert_equal "and no second Gliff starts" "$(cat "$LOG/launched" 2>/dev/null)" ""

control hw --fullscreen
log=$(cat "$LOG/dispatch" 2>/dev/null)
assert_contains "--fullscreen on an existing window focuses it" "$log" 'hl.dsp.focus({ window = "address:0xabc" })'
assert_contains "and makes it fullscreen" "$log" 'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "set", window = "address:0xabc" })'
assert_contains "and keeps it awake" "$log" 'hl.dsp.window.tag({ tag = "+noidle", window = "address:0xabc" })'

window "mbp15 — Gliff" >"$WORK/windows"
touch "$WORK/session"
control hw
assert_equal "a machine on a background tab is found by its session" "$(cat "$LOG/dispatch")" 'hl.dsp.focus({ window = "address:0xabc" })'
rm "$WORK/session"

control hw
assert_equal "another machine's window does not count" "$(cat "$LOG/launched")" "-f uwsm-app -- gliff -- hw"

rm "$WORK/windows"
window "hw — Gliff" >"$WORK/opens"
control hw --private --fullscreen
log=$(cat "$LOG/dispatch" 2>/dev/null)
assert_contains "--fullscreen fills this display" "$log" 'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "set", window = "address:0xabc" })'
assert_contains "and keeps it awake" "$log" 'hl.dsp.window.tag({ tag = "+noidle", window = "address:0xabc" })'
rm "$WORK/windows" "$WORK/opens"

touch "$WORK/sharing"
control hw
assert_equal "controlling a machine currently extended/presented to is refused" "$?/$(cat "$LOG/launched" 2>/dev/null)" "1/"
assert_contains "with a clear reason" "$(cat "$LOG/notifications")" "This screen is being shown on hw"
rm "$WORK/sharing"

touch "$WORK/unreachable"
control hw
assert_equal "a machine that cannot be reached opens no window" "$?/$(cat "$LOG/launched" 2>/dev/null)" "1/"
assert_contains "and the reason is given" "$(cat "$LOG/notifications")" "Could not reach hw"
rm "$WORK/unreachable"

for name in "" "-oProxyCommand=x" "a b" "a'b" "a;b"; do
  control "$name"
  assert_equal "the name [$name] is refused" "$?/$(cat "$LOG/launched" 2>/dev/null)" "2/"
done

control hw extra
assert_equal "extra machine arguments are refused" "$?/$(cat "$LOG/launched" 2>/dev/null)" "2/"

finish
