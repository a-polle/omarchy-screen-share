#!/bin/bash

# omarchy-screen-control: open a machine's desktop, or go to the window that
# already shows it.

source "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")/lib.sh"

CONTROL="$KIT_DIR/bin/omarchy-screen-control"

stub hyprctl <<STUB
case "\$1" in
clients) cat "$WORK/windows" 2>/dev/null || echo "[]" ;;
monitors) echo '[{"name":"eDP-1","width":1366,"height":768,"focused":true},{"name":"DP-1","width":3840,"height":2160,"focused":false}]' ;;
dispatch) printf '%s\n' "\$2" >>"$LOG/dispatch" ;;
esac
STUB
# A process table: "<pid> <ppid> <command line>" per line.
stub pgrep <<STUB
printf '%s\n' "\$*" >"$LOG/pgrep"
while read -r pid ppid args; do
  [[ \$args =~ \${!#} ]] && echo "\$pid"
done <"$WORK/procs" 2>/dev/null
exit 0
STUB
stub ps <<STUB
while read -r pid ppid args; do
  [[ \$pid == "\$4" ]] || continue
  [[ \$2 == "ppid=" ]] && echo "  \$ppid" || echo "\$args"
done <"$WORK/procs" 2>/dev/null
STUB
stub tailscale <<'STUB'
echo '{"BackendState":"Running","Peer":{"k":{"TailscaleIPs":["100.64.0.2"]}}}'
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
cp "$WORK/opens-procs" "$WORK/procs" 2>/dev/null
exit 0
STUB
stub omarchy-launch-app <<STUB
printf 'launch-app %s\n' "\$*" >"$LOG/launched"
cp "$WORK/opens" "$WORK/windows" 2>/dev/null
cp "$WORK/opens-procs" "$WORK/procs" 2>/dev/null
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
if [[ \${!#} == *no-display* ]]; then
  if [[ -e "$WORK/no-display" ]]; then echo no-display; else echo "display \$(cat "$WORK/far-size" 2>/dev/null || echo 1366x768)"; fi
fi
exit 0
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
  PATH="$STUBS:$PATH" XDG_RUNTIME_DIR="$WORK/run" XDG_STATE_HOME="${STATE:-$WORK/state}" XDG_CONFIG_HOME="$WORK/config" "$CONTROL" "$@" 2>"$LOG/stderr"
}

# This machine's config: Gliff's own, another app's, and a dotfile.
mkdir -p "$WORK/config/gliff" "$WORK/config/omarchy"
echo 'open = ["lap"]' >"$WORK/config/gliff/config.toml"
touch "$WORK/config/.env-like"
# The config each launched Gliff gets: a directory of hw's own.
CFG="XDG_CONFIG_HOME=$WORK/state/omarchy/screen/gliff/m-hw/config"
CFGP="XDG_CONFIG_HOME=$WORK/state/omarchy/screen/gliff/m-hw-private/config"

control hw
assert_equal "a machine not shown yet is opened in Gliff" "$(cat "$LOG/launched")" "-f uwsm-app -- env $CFG gliff -- hw"
assert_equal "and nothing else is touched" "$(cat "$LOG/dispatch" 2>/dev/null)" ""
assert_contains "pgrep is scoped to the current user" "$(cat "$LOG/pgrep")" "-u $(id -u)"

control hw --private
assert_equal "--private asks for a screen of its own" "$(cat "$LOG/launched")" "-f uwsm-app -- env $CFGP gliff --headless -- hw"

touch "$WORK/has-launch-app"
control hw
assert_equal "omarchy-launch-app is used where Omarchy has it" "$(cat "$LOG/launched")" "launch-app -- env $CFG gliff -- hw"
rm "$WORK/has-launch-app"

# A Gliff window, pid 777, holding a session with hw. $1 is "--headless " for
# a private screen.
session() {
  window "hw — Gliff" >"$WORK/windows"
  printf '777 1 /usr/bin/gliff %s-- hw\n4242 777 ssh -T -o Compression=no -- hw gliff-server --stdio --output auto\n' "$1" >"$WORK/procs"
}

session ""
control hw
assert_equal "a machine already shown is focused" "$(cat "$LOG/dispatch")" 'hl.dsp.focus({ window = "address:0xabc" })'
assert_equal "and no second Gliff starts" "$(cat "$LOG/launched" 2>/dev/null)" ""

control hw --fullscreen
log=$(cat "$LOG/dispatch" 2>/dev/null)
assert_contains "--fullscreen on an existing window focuses it" "$log" 'hl.dsp.focus({ window = "address:0xabc" })'
assert_contains "and makes it fullscreen" "$log" 'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "set", window = "address:0xabc" })'
assert_contains "and keeps it awake" "$log" 'hl.dsp.window.tag({ tag = "+noidle", window = "address:0xabc" })'

control hw --private
assert_equal "--private does not reuse a mirrored session" "$(cat "$LOG/dispatch" 2>/dev/null)/$(cat "$LOG/launched")" "/-f uwsm-app -- env $CFGP gliff --headless -- hw"

session "--headless "
control hw --private
assert_equal "--private reuses a private session" "$(cat "$LOG/dispatch")/$(cat "$LOG/launched" 2>/dev/null)" 'hl.dsp.focus({ window = "address:0xabc" })/'
control hw --mirror
assert_equal "and --mirror does not" "$(cat "$LOG/dispatch" 2>/dev/null)/$(cat "$LOG/launched")" "/-f uwsm-app -- env $CFG gliff -- hw"
control hw
assert_equal "a plain control takes either kind" "$(cat "$LOG/dispatch")/$(cat "$LOG/launched" 2>/dev/null)" 'hl.dsp.focus({ window = "address:0xabc" })/'

session ""
window "mbp15 — Gliff" >"$WORK/windows"
control hw
assert_equal "a machine on a background tab is found by its session" "$(cat "$LOG/dispatch")" 'hl.dsp.focus({ window = "address:0xabc" })'

sed -i 's/-- hw gliff-server/-- lap gliff-server/' "$WORK/procs"
control hw
assert_equal "another machine's session does not count" "$(cat "$LOG/launched")" "-f uwsm-app -- env $CFG gliff -- hw"
rm -f "$WORK/windows" "$WORK/procs"

window "hw — Gliff" >"$WORK/opens"
printf '777 1 /usr/bin/gliff --headless -- hw\n4242 777 ssh -T -- hw gliff-server --stdio\n' >"$WORK/opens-procs"
control hw --private --fullscreen
log=$(cat "$LOG/dispatch" 2>/dev/null)
assert_contains "--fullscreen fills this display" "$log" 'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "set", window = "address:0xabc" })'
assert_contains "and keeps it awake" "$log" 'hl.dsp.window.tag({ tag = "+noidle", window = "address:0xabc" })'
rm -f "$WORK/windows" "$WORK/opens" "$WORK/procs" "$WORK/opens-procs"

touch "$WORK/no-display"
control hw
assert_equal "a machine with no monitor gets a screen of its own" "$(cat "$LOG/launched")" "-f uwsm-app -- env $CFGP gliff --headless -- hw"
control hw --mirror
assert_equal "unless --mirror is asked for, which mirrors its 1920x1080 headless screen low-bandwidth" "$(cat "$LOG/launched")" "-f uwsm-app -- env $CFG gliff --server-bin gliff-server --low-bandwidth -- hw"
rm "$WORK/no-display"

# A mirrored screen larger than the monitor here goes as one 4:2:0 stream.
echo 2520x1680 >"$WORK/far-size"
control hw
assert_equal "a mirror larger than this screen is sent low-bandwidth" "$(cat "$LOG/launched")" "-f uwsm-app -- env $CFG gliff --server-bin gliff-server --low-bandwidth -- hw"
control hw --private
assert_equal "a private screen keeps full colour" "$(cat "$LOG/launched")" "-f uwsm-app -- env $CFGP gliff --headless -- hw"
OMARCHY_SCREEN_LOW_BANDWIDTH=0 control hw
assert_equal "OMARCHY_SCREEN_LOW_BANDWIDTH=0 keeps full colour" "$(cat "$LOG/launched")" "-f uwsm-app -- env $CFG gliff -- hw"
echo 1366x768 >"$WORK/far-size"
control hw
assert_equal "a mirror the size of this screen keeps full colour" "$(cat "$LOG/launched")" "-f uwsm-app -- env $CFG gliff -- hw"
OMARCHY_SCREEN_LOW_BANDWIDTH=1 control hw --private
assert_equal "OMARCHY_SCREEN_LOW_BANDWIDTH=1 asks for it always" "$(cat "$LOG/launched")" "-f uwsm-app -- env $CFGP gliff --headless --server-bin gliff-server --low-bandwidth -- hw"
rm "$WORK/far-size"

window "hw — Gliff" >"$WORK/windows"
printf '777 1 /usr/bin/gliff --server-bin gliff-server --low-bandwidth -- hw\n4242 777 ssh -T -o Compression=no -- hw gliff-server --low-bandwidth --stdio --output auto\n' >"$WORK/procs"
control hw
assert_equal "a low-bandwidth session is found too" "$(cat "$LOG/dispatch" 2>/dev/null)/$(cat "$LOG/launched" 2>/dev/null)" 'hl.dsp.focus({ window = "address:0xabc" })/'
rm -f "$WORK/windows" "$WORK/procs"

# Gliff reopens what was open last time, so each machine has its own config.
rm -f "$WORK/windows" "$WORK/procs"
control hw
dir="$WORK/state/omarchy/screen/gliff/m-hw/config"
assert_equal "hw's Gliff gets the config entries here, Gliff's own left out" "$(ls -A "$dir" | tr '\n' ' ')" ".env-like omarchy "
assert_equal "as links to the real ones" "$(readlink "$dir/omarchy")" "$WORK/config/omarchy"
mkdir -p "$dir/gliff" && echo 'open = ["hw"]' >"$dir/gliff/config.toml"
rmdir "$WORK/config/omarchy"; mkdir -p "$WORK/config/hypr"
control hw
assert_equal "links follow the real config on the next run" "$(ls -A "$dir" | tr '\n' ' ')" ".env-like gliff hypr "
assert_equal "and what Gliff wrote there stays" "$(cat "$dir/gliff/config.toml")" 'open = ["hw"]'
assert_equal "the real Gliff config is untouched" "$(cat "$WORK/config/gliff/config.toml")" 'open = ["lap"]'
# A Gliff may be running from the directory: links that are right stay put.
before=$(stat -c %i "$dir/hypr")
control hw
assert_equal "a link that is right is left alone" "$(stat -c %i "$dir/hypr")" "$before"
ln -sfn /nowhere-else "$dir/hypr"
control hw
assert_equal "a link that leads elsewhere is put right" "$(readlink "$dir/hypr")" "$WORK/config/hypr"
# Something wrote a real entry here, and the real config gains one by that name.
mkdir -p "$dir/pulse" && touch "$dir/pulse/cookie"
mkdir -p "$WORK/config/pulse"
control hw
assert_equal "an entry written there stays" "$(ls "$dir/pulse")" "cookie"
assert_equal "and hw's Gliff still gets its own config" "$(cat "$LOG/launched")" "-f uwsm-app -- env $CFG gliff -- hw"
rm -r "$WORK/config/pulse"
control hw --private
assert_equal "a private window has a directory apart" "$(cat "$LOG/launched")" "-f uwsm-app -- env $CFGP gliff --headless -- hw"
assert_equal "with the same links" "$(ls -A "$WORK/state/omarchy/screen/gliff/m-hw-private/config" | tr '\n' ' ')" ".env-like hypr "

control lap
assert_contains "another machine gets a directory of its own" "$(cat "$LOG/launched")" "screen/gliff/m-lap/config gliff -- lap"
touch "$WORK/not-a-dir"
STATE="$WORK/not-a-dir" control hw
assert_equal "where it cannot be made, Gliff starts with the real config" "$(cat "$LOG/launched")" "-f uwsm-app -- gliff -- hw"
rm "$WORK/not-a-dir"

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
