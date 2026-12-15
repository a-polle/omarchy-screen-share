#!/bin/bash

# omarchy-screen-relay: the script that runs on the other machine, and the
# toggle and run halves on this one.

source "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")/lib.sh"

RELAY="$KIT_DIR/bin/omarchy-screen-relay"
script=$("$RELAY" remote-script)

mkdir -p "$WORK/home/.config/gliff" "$WORK/home/.config/hypr" "$WORK/run" "$WORK/tmp" "$WORK/empty"
touch "$WORK/home/.config/gliff/config.toml" "$WORK/home/.config/.hidden"

# --- the script for the other machine ---------------------------------------

assert_lacks "the remote script holds no single quote" "$script" "'"
assert_lacks "the remote script holds no backslash" "$script" "\\"
sh -n -c "$script" 2>/dev/null
assert_equal "the remote script parses as sh" "$?" "0"

stub hyprctl <<STUB
case "\$1" in
version) exit 0 ;;
clients)
  if [[ \$2 == "-j" ]]; then
    cat "$WORK/clients.json" 2>/dev/null || echo "[]"
  else
    for p in /proc/[0-9]*; do echo "	pid: \${p#/proc/}"; done
  fi
  ;;
dispatch) printf '%s\n' "\$2" >>"$LOG/dispatch" ;;
monitors)
  if [[ -e "$WORK/screen-made" ]]; then
    echo '[{"name":"eDP-1"},{"name":"gliff-1"},{"name":"gliff-2"}]'
  else
    echo '[{"name":"eDP-1"},{"name":"gliff-1"}]'
  fi
  ;;
output) printf '%s\n' "\$*" >>"$LOG/output" ;;
esac
STUB
stub omarchy-hyprland-session-locked <<STUB
[[ -e "$WORK/locked" ]]
STUB

# Stands in for gliff: asks ssh the question the real one asks first, then
# talks through "ssh" as it would to a gliff-server.
stub gliff <<STUB
printf '%s\n' "\$*" >"$LOG/gliff-args"
printf '%s %s\n' "\$HYPRLAND_INSTANCE_SIGNATURE" "\$WAYLAND_DISPLAY" >"$LOG/gliff-session"
ls -A "\$XDG_CONFIG_HOME" | sort | tr '\n' ' ' >"$LOG/gliff-config"
printf '%s\n' "\$XDG_CACHE_HOME" >"$LOG/gliff-cache"
printf '%s\n' "\$\$" >"$LOG/gliff-pid"
host="\${!#}"
ssh -G -- "\$host" >"$LOG/probe-out" 2>&1 </dev/null
echo "\$?" >"$LOG/probe-status"
if [[ -e "$WORK/remote-dash-g" ]]; then
  coproc FAR { exec ssh -T -o Compression=no -- "\$host" gliff-server -G --stdio; }
else
  coproc FAR { exec ssh -T -o Compression=no -- "\$host" gliff-server --stdio; }
fi
echo "from-gliff" >&"\${FAR[1]}"
read -r line <&"\${FAR[0]}"
echo "\$line" >"$LOG/received"
if [[ -e "$WORK/linger" ]]; then
  exec sleep 30
fi
for _ in {1..400}; do
  [[ \$(wc -l 2>/dev/null <"$LOG/dispatch") == 2 ]] && break
  sleep 0.05
done
touch "$LOG/gliff-done"
STUB

# remote <mode> [tmpdir] : run the script as sshd would, a gliff-server's first
# words on its stdin, which stays open until the gliff has heard them and has
# ended by itself. Closing it sooner ends the gliff from the stream's side.
remote() {
  local mode="$1" tmpdir="${2:-$WORK/tmp}"
  rm -f "$LOG"/*
  {
    printf 'from-server\n'
    for _ in {1..400}; do
      if [[ -e $LOG/received ]] && { [[ -e $WORK/linger ]] || { [[ -e $LOG/gliff-done ]] && ! kill -0 "$(<"$LOG/gliff-pid")" 2>/dev/null; }; }; then
        break
      fi
      sleep 0.05
    done
  } | env "${session[@]}" PATH="$STUBS:$PATH" HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/home/.config" \
    TMPDIR="$tmpdir" sh -c "$script" omarchy-screen "$mode" here
}

dispatched() {
  for _ in {1..400}; do
    [[ $(wc -l <"$LOG/dispatch" 2>/dev/null) == 2 ]] && break
    sleep 0.05
  done
  cat "$LOG/dispatch" 2>/dev/null
}

session=(HYPRLAND_INSTANCE_SIGNATURE=abc WAYLAND_DISPLAY=wayland-7 XDG_RUNTIME_DIR="$WORK/run")

out=$(remote extend)
assert_equal "extend: the script ends as the gliff does" "$?" "0"
assert_equal "ssh -G is answered at once, with nothing" "$(cat "$LOG/probe-status")/$(cat "$LOG/probe-out")" "0/"
assert_equal "the gliff hears the gliff-server" "$(cat "$LOG/received")" "from-server"
assert_equal "the gliff-server hears the gliff" "$out" "from-gliff"
assert_equal "extend asks for a screen of its own" "$(cat "$LOG/gliff-args")" "--headless -- here"
assert_equal "the gliff sees the config without its own" "$(cat "$LOG/gliff-config")" ".hidden hypr "
assert_contains "the gliff gets its own cache dir" "$(cat "$LOG/gliff-cache")" "$WORK/tmp/"
log=$(dispatched)
assert_contains "the window goes fullscreen" "$log" "hl.dsp.window.fullscreen({ mode = [[fullscreen]], action = [[set]], window = [[pid:"
assert_contains "the window is kept awake" "$log" "hl.dsp.window.tag({ tag = [[+noidle]], window = [[pid:"
assert_equal "nothing is left in the temp directory" "$(ls -A "$WORK/tmp")" ""
assert_equal "the real gliff config is untouched" "$(ls -A "$WORK/home/.config/gliff")" "config.toml"

out=$(remote present)
assert_equal "present mirrors without clipboard" "$(cat "$LOG/gliff-args")" "--no-clipboard -- here"

# -G appearing after -- belongs to the remote command and must be relayed, not treated as a probe.
touch "$WORK/remote-dash-g"
out=$(remote extend)
assert_equal "-G after --: the script ends as the gliff does" "$?" "0"
assert_equal "-G after --: the gliff hears the gliff-server" "$(cat "$LOG/received")" "from-server"
assert_equal "-G after --: the gliff-server hears the gliff" "$out" "from-gliff"
rm -f "$WORK/remote-dash-g"

# TMPDIR with spaces is cleaned up safely (no word-splitting in EXIT trap).
mkdir -p "$WORK/dir with space" "$WORK/dir"
touch "$WORK/dir/sentinel"
remote extend "$WORK/dir with space" >/dev/null
assert_equal "TMPDIR with spaces cleans up its own temp dir" "$(ls -A "$WORK/dir with space")" ""
assert_equal "and does not touch unrelated paths" "$(ls "$WORK/dir/sentinel" 2>/dev/null)" "$WORK/dir/sentinel"
rm -rf "$WORK/dir with space" "$WORK/dir"

# SIGHUP to remote script kills gliff and cleans temp dir.
touch "$WORK/linger"
rm -f "$LOG"/*
{
  printf 'from-server\n'
  sleep 10
} | env "${session[@]}" PATH="$STUBS:$PATH" HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/home/.config" \
  TMPDIR="$WORK/tmp" sh -c "$script" omarchy-screen extend here >/dev/null &
rpid=$!
for _ in {1..100}; do
  [[ -s $LOG/received ]] && break
  sleep 0.05
done
gpid=$(cat "$LOG/gliff-pid")
kill -HUP "$rpid"
wait "$rpid" 2>/dev/null
sleep 0.1
kill -0 "$gpid" 2>/dev/null
assert_equal "SIGHUP to remote script kills gliff" "$?" "1"
assert_equal "and removes the temp directory" "$(ls -A "$WORK/tmp")" ""

# Stream ending closes gliff and removes temp dir.
remote extend >/dev/null
assert_equal "when the stream ends, the gliff is closed" "$?" "143"
assert_equal "and nothing is left in the temp directory" "$(ls -A "$WORK/tmp")" ""
rm "$WORK/linger"

touch "$WORK/locked"
remote extend >/dev/null
assert_equal "a locked machine refuses with status 3" "$?" "3"
assert_equal "and starts no gliff" "$(ls "$LOG")" ""
rm "$WORK/locked"

env -u HYPRLAND_INSTANCE_SIGNATURE -u WAYLAND_DISPLAY XDG_RUNTIME_DIR="$WORK/empty" PATH="$STUBS:$PATH" \
  sh -c "$script" omarchy-screen extend here </dev/null >/dev/null
assert_equal "no Hyprland session: status 4" "$?" "4"

if command -v python3 >/dev/null 2>&1; then
  mkdir -p "$WORK/found/hypr/xyz"
  python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$WORK/found/hypr/xyz/.socket.sock"
  printf '1234\nwayland-3\n' >"$WORK/found/hypr/xyz/hyprland.lock"
  rm -f "$LOG"/*
  {
    printf 'from-server\n'
    for _ in {1..100}; do
      [[ -e $LOG/received ]] && break
      sleep 0.05
    done
  } | env -u HYPRLAND_INSTANCE_SIGNATURE -u WAYLAND_DISPLAY XDG_RUNTIME_DIR="$WORK/found" PATH="$STUBS:$PATH" \
    HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/home/.config" TMPDIR="$WORK/tmp" \
    sh -c "$script" omarchy-screen present here >/dev/null
  assert_equal "over ssh the running session is found" "$(cat "$LOG/gliff-session" 2>/dev/null)" "xyz wayland-3"
fi

# --- toggle ------------------------------------------------------------------

stub systemctl <<STUB
printf '%s\n' "\$*" >>"$LOG/systemctl"
case "\$*" in
*show*-P*ActiveState*)
  if [[ -e "$WORK/active" ]]; then
    echo "active"
  else
    echo "inactive"
  fi
  ;;
*is-active*) [[ -e "$WORK/active" ]] ;;
*list-units*) [[ -e "$WORK/active" ]] && echo "omarchy-screen-extend-hw.service loaded active running Omarchy screen" ;;
esac
STUB
stub systemd-run <<STUB
printf '%s\n' "\$*" >"$LOG/systemd-run"
STUB
stub omarchy-runs-tailscale <<'STUB'
exit 0
STUB
# Connected to a tailnet whose peer at 100.64.0.2 is hw.
stub tailscale <<'STUB'
echo '{"BackendState":"Running","Peer":{"k":{"DNSName":"hw.tail1234.ts.net.","TailscaleIPs":["100.64.0.2"]}}}'
STUB
stub ssh <<STUB
for arg in "\$@"; do
  if [[ \$arg == -G ]]; then
    echo "hostname 100.64.0.2"
    echo "stricthostkeychecking ask"
    exit 0
  fi
done
printf '%s\n' "\$*" >>"$LOG/ssh"
if [[ -e "$WORK/ssh-run" ]]; then
  read -r line
  echo "\$line" >"$LOG/far-received"
  echo "far-hello"
fi
if [[ -e "$WORK/ssh-output" ]]; then
  cat "$WORK/ssh-output" >&2
fi
exit "\$(cat "$WORK/ssh-status" 2>/dev/null || echo 0)"
STUB
stub pgrep <<STUB
[[ -e "$WORK/viewing" ]]
STUB
stub omarchy-notification-send <<STUB
printf '%s\n' "\$*" >>"$LOG/notifications"
STUB
stub omarchy-i18n <<STUB
if [[ -e "$WORK/catalog" ]]; then
  key="\$1"
  shift
  echo "translated \$key \$*"
else
  echo "\$1"
fi
STUB
stub hostname <<'STUB'
echo here
STUB

relay() {
  rm -f "$LOG"/*
  PATH="$STUBS:$PATH" XDG_RUNTIME_DIR="$WORK/run" XDG_STATE_HOME="$WORK/state" "$RELAY" "$@" 2>"$LOG/stderr"
}

relay toggle extend hw
assert_equal "toggle starts" "$?" "0"
assert_contains "in a unit named for the mode and machine" "$(cat "$LOG/systemd-run")" "--unit=omarchy-screen-extend-hw.service"
assert_contains "that runs the relay" "$(cat "$LOG/systemd-run")" "omarchy-screen-relay run extend hw"
assert_contains "after asking the machine for gliff" "$(cat "$LOG/ssh")" "-- hw command -v gliff"
assert_contains "trusting a new tailnet host key" "$(cat "$LOG/ssh")" "StrictHostKeyChecking=accept-new"

OMARCHY_SCREEN_VIDEO=cpu relay toggle extend hw
assert_contains "OMARCHY_SCREEN_VIDEO is forwarded to systemd-run" "$(cat "$LOG/systemd-run")" "--setenv=OMARCHY_SCREEN_VIDEO=cpu"

relay toggle present my-desk.lan
assert_contains "a machine name is escaped for the unit" "$(cat "$LOG/systemd-run")" '--unit=omarchy-screen-present-my\x2ddesk.lan.service'

touch "$WORK/active"
relay toggle extend hw
assert_contains "toggle stops what runs" "$(cat "$LOG/systemctl")" "--user stop omarchy-screen-extend-hw.service"
assert_equal "and starts nothing" "$(cat "$LOG/systemd-run" 2>/dev/null)" ""
relay toggle extend
assert_contains "without a machine it stops whatever runs in that mode" "$(cat "$LOG/systemctl")" "--user stop omarchy-screen-extend-hw.service"
rm "$WORK/active"

relay toggle extend hw --stop
assert_equal "--stop with nothing running is quiet" "$?/$(cat "$LOG/systemd-run" 2>/dev/null)" "0/"

echo 255 >"$WORK/ssh-status"
echo "alex@hw: Permission denied (publickey)." >"$WORK/ssh-output"
relay toggle extend hw
assert_equal "a refused key fails" "$?" "1"
assert_contains "and is named" "$(cat "$LOG/notifications")" "hw does not accept this machine's SSH key"
assert_equal "and starts nothing" "$(cat "$LOG/systemd-run" 2>/dev/null)" ""

echo "ssh: connect to host hw port 22: Connection timed out" >"$WORK/ssh-output"
relay toggle extend hw
assert_contains "an unreachable machine is named, with ssh's reason" "$(cat "$LOG/notifications")" "Could not reach hw ssh: connect to host hw port 22: Connection timed out"

echo 1 >"$WORK/ssh-status"
rm "$WORK/ssh-output"
relay toggle extend hw
assert_contains "a machine without gliff is named" "$(cat "$LOG/notifications")" "Gliff is not installed on hw"
echo 0 >"$WORK/ssh-status"

touch "$WORK/viewing"
relay toggle present hw
assert_equal "a machine shown in a window here is refused" "$?" "1"
assert_contains "with the reason" "$(cat "$LOG/notifications")" "hw is shown in a window here"
rm "$WORK/viewing"

printf '[{"class":"gliff","title":"hw — Gliff"}]\n' >"$WORK/clients.json"
relay toggle extend hw
assert_equal "a pushed gliff window from hw also blocks sending back" "$?" "1"
rm -f "$WORK/clients.json"

touch "$WORK/catalog" "$WORK/viewing"
relay toggle present hw
assert_contains "the catalog's words are used when it has them" "$(cat "$LOG/notifications")" "translated screen.insideItself hw"
rm "$WORK/catalog" "$WORK/viewing"

for name in "" "-oProxyCommand=x" "a b" "a'b" 'a\b' "a;b"; do
  relay toggle extend "$name"
  assert_equal "the name [$name] is refused" "$?/$(cat "$LOG/systemd-run" 2>/dev/null)" "2/"
done
assert_contains "usage names the command that was typed" "$(cat "$LOG/stderr")" "omarchy-screen-extend [machine] [--stop]"

relay toggle extend hw extra
assert_equal "extra positional args are refused" "$?" "2"

# --- run ---------------------------------------------------------------------

stub gliff-server <<STUB
printf '%s\n' "\$*" >"$LOG/server-args"
echo "server-hello"
cat >"$LOG/server-heard"
STUB
touch "$WORK/ssh-run"

run_with_status() {
  echo "$1" >"$WORK/ssh-status"
  OMARCHY_SCREEN_RETRIES=0 relay run "${2:-extend}" hw
}

run_with_status 0
assert_equal "run ends with ssh's status" "$?" "0"
assert_equal "extend serves a screen of its own" "$(cat "$LOG/server-args")" "--stdio --headless"
assert_equal "the far side hears the server" "$(cat "$LOG/far-received")" "server-hello"
assert_equal "the server hears the far side, then ends" "$(cat "$LOG/server-heard")" "far-hello"
assert_contains "the far side is told the mode and this machine's name" "$(cat "$LOG/ssh")" "omarchy-screen extend here"
assert_contains "ssh disables forwarding on the stream" "$(cat "$LOG/ssh")" "-o ForwardAgent=no -o ForwardX11=no -o ClearAllForwardings=yes -o PermitLocalCommand=no"
assert_contains "a window closed there is reported" "$(cat "$LOG/notifications")" "The screen on hw was closed"

run_with_status 0 present
assert_equal "present serves the screen in use" "$(cat "$LOG/server-args")" "--stdio --output auto"

OMARCHY_SCREEN_VIDEO=cpu run_with_status 0
assert_equal "OMARCHY_SCREEN_VIDEO picks the server's encoder" "$(cat "$LOG/server-args")" "--stdio --headless --video cpu"
OMARCHY_SCREEN_VIDEO="cpu --listen 0.0.0.0:1" run_with_status 0
assert_equal "and nothing else gets through it" "$(cat "$LOG/server-args")" "--stdio --headless"

run_with_status 3
assert_contains "a locked machine is reported" "$(cat "$LOG/notifications")" "hw is locked"
run_with_status 4
assert_contains "a machine nobody is logged in on is reported" "$(cat "$LOG/notifications")" "Nobody is logged in on hw"
echo "Connection to hw closed by remote host." >"$WORK/ssh-output"
run_with_status 255
assert_contains "a lost connection is reported, with ssh's reason" "$(cat "$LOG/notifications")" "Lost the connection to hw Connection to hw closed by remote host."
assert_equal "no error file is left behind" "$(ls -A "$WORK/run")" ""

# Immediate gliff-server exit does not crash with unbound SERVER_PID.
stub gliff-server <<'STUB'
exit 1
STUB
# Whether bash still holds the coprocess when it ends decides between "stopped"
# and "was closed"; either is fine, an unbound variable is not.
run_with_status 0
rc=$?
(( rc != 127 )) && ! grep -q "unbound variable" "$LOG/stderr"
assert_equal "immediate gliff-server exit ends cleanly" "$?" "0"
assert_contains "and notifies the user" "$(cat "$LOG/notifications")" "The screen on hw "
assert_equal "and leaves no temp file" "$(ls -A "$WORK/run")" ""

# Restore gliff-server stub.
stub gliff-server <<STUB
printf '%s\n' "\$*" >"$LOG/server-args"
echo "server-hello"
cat >"$LOG/server-heard"
STUB

# A link that drops is tried again, and said once.
stub ssh <<STUB
for arg in "\$@"; do
  if [[ \$arg == -G ]]; then
    echo "hostname 100.64.0.2"
    echo "stricthostkeychecking ask"
    exit 0
  fi
done
printf '%s\n' "\$*" >>"$LOG/ssh"
echo "far-hello"
echo try >>"$LOG/tries"
tries=\$(wc -l <"$LOG/tries")
if (( tries < \$(cat "$WORK/good-try") )); then
  echo "Connection to hw closed by remote host." >&2
  exit 255
fi
exit 0
STUB
echo 3 >"$WORK/good-try"
OMARCHY_SCREEN_RETRY_SECONDS=0 relay run extend hw
assert_equal "a dropped link is tried again until it holds" "$?/$(wc -l <"$LOG/tries")" "0/3"
assert_equal "and said once" "$(grep -c "Lost the connection to hw Trying again" "$LOG/notifications")" "1"
assert_contains "the stream has a connection of its own" "$(head -n 1 "$LOG/ssh")" "-o ControlMaster=no -o ControlPath=none"
assert_contains "and trusts a new host key of a tailnet peer" "$(head -n 1 "$LOG/ssh")" "-o StrictHostKeyChecking=accept-new --"

echo 99 >"$WORK/good-try"
OMARCHY_SCREEN_RETRY_SECONDS=0 OMARCHY_SCREEN_RETRIES=2 relay run extend hw
assert_equal "after the last try it gives up" "$?/$(wc -l <"$LOG/tries")" "255/3"
assert_contains "and says so" "$(tail -n 1 "$LOG/notifications")" "-u critical Lost the connection to hw Connection to hw closed by remote host."

# A stop: the server is ended, and ssh is left to see the stream end.
stub gliff-server <<STUB
echo "server-hello"
while read -r line; do
  echo "\$line" >>"$LOG/server-heard"
done
STUB
stub ssh <<STUB
for arg in "\$@"; do
  if [[ \$arg == -G ]]; then
    echo "hostname 100.64.0.2"
    exit 0
  fi
done
echo "far-hello"
cat >/dev/null
echo "stream ended" >"$LOG/ssh-ended"
exit 143
STUB
rm -f "$LOG"/*
PATH="$STUBS:$PATH" XDG_RUNTIME_DIR="$WORK/run" XDG_STATE_HOME="$WORK/state" "$RELAY" run extend hw 2>/dev/null &
relay_pid=$!
for _ in {1..100}; do
  [[ -s $LOG/server-heard ]] && break
  sleep 0.05
done
sleep 3.3
started=$(cat "$LOG/notifications" 2>/dev/null)
kill -TERM "$relay_pid"
wait "$relay_pid"
assert_equal "a stop ends quietly" "$?/$(cat "$LOG/notifications" 2>/dev/null)" "0/$started"
assert_contains "a session that holds is announced, with how to stop it" "$started" "Extending onto hw Run it again to stop"
assert_equal "and lets ssh pass the end of the stream on" "$(cat "$LOG/ssh-ended" 2>/dev/null)" "stream ended"

# A server stuck for good: killed, and the screen it made taken away.
stub gliff-server <<STUB
trap '' TERM
touch "$WORK/screen-made"
echo "server-hello"
exec sleep 60 <&- >&-
STUB
stub ssh <<STUB
for arg in "\$@"; do
  if [[ \$arg == -G ]]; then
    echo "hostname 100.64.0.2"
    exit 0
  fi
done
read -r line
echo "\$line" >"$LOG/far-received"
exec sleep 60
STUB
rm -f "$LOG"/*
PATH="$STUBS:$PATH" XDG_RUNTIME_DIR="$WORK/run" XDG_STATE_HOME="$WORK/state" "$RELAY" run extend hw 2>"$LOG/stderr" &
relay_pid=$!
for _ in {1..100}; do
  [[ -s $LOG/far-received ]] && break
  sleep 0.05
done
kill -TERM "$relay_pid"
wait "$relay_pid"
assert_equal "a stop with a stuck server still ends" "$?" "0"
assert_contains "the stuck server is killed" "$(cat "$LOG/stderr")" "did not end by itself"
assert_equal "its screen is removed, and only its own" "$(cat "$LOG/output" 2>/dev/null)" "output remove gliff-2"
rm -f "$WORK/screen-made"

finish
