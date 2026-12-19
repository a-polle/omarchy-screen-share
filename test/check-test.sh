#!/bin/bash

# omarchy-screen-check: reach the machine, or say why not, and never wait long.

source "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")/lib.sh"

CHECK="$KIT_DIR/bin/omarchy-screen-check"
mkdir -p "$WORK/run"

# ssh as the scenario file says: lines to print on stderr, seconds to wait,
# then the status to end with.
stub ssh <<STUB
for arg in "\$@"; do
  if [[ \$arg == -G ]]; then
    host="\${!#}"
    if [[ \$host == "lanbox" ]]; then
      echo "hostname 192.168.1.50"
    elif [[ \$host == "cgnat" ]]; then
      echo "hostname 100.64.0.9"
    elif [[ \$host == "jumpbox" ]]; then
      echo "hostname 100.64.0.2"
      echo "proxyjump bastion.example.org"
    else
      echo "hostname 100.64.0.2"
    fi
    echo "stricthostkeychecking ask"
    exit 0
  fi
done
printf '%s\n' "\$*" >"$LOG/ssh"
source "$WORK/scenario"
[[ -n \$says ]] && echo "\$says" >&2
[[ -n \${stdout_says:-} ]] && echo "\$stdout_says"
if [[ \$waits != "0" ]]; then
  if (( ends == 0 )); then
    sleep "\$waits"
    echo /usr/bin/gliff
    exit 0
  else
    exec sleep "\$waits"
  fi
fi
(( ends == 0 )) && echo /usr/bin/gliff
exit "\$ends"
STUB
stub omarchy-runs-tailscale <<STUB
[[ ! -e "$WORK/no-tailscale" ]]
STUB
# Connected to a tailnet whose one peer is 100.64.0.2, unless stopped.
stub tailscale <<STUB
if [[ \$1 == "debug" && \$2 == "prefs" ]]; then
  echo '{"ControlURL":"https://controlplane.tailscale.com"}'
else
  state=Running
  [[ -e "$WORK/tailscale-stopped" ]] && state=Stopped
  printf '{"BackendState":"%s","Peer":{"k":{"DNSName":"desk.tail1234.ts.net.","TailscaleIPs":["100.64.0.2"]}}}\\n' "\$state"
fi
STUB
stub omarchy-notification-send <<STUB
printf '%s\n' "\$*" >>"$LOG/notifications"
STUB
stub omarchy-i18n <<'STUB'
echo "$1"
STUB
stub xdg-open <<STUB
printf '%s\n' "\$1" >"$LOG/opened"
STUB

scenario() {
  printf 'says=%q waits=%q ends=%q stdout_says=%q\n' "$1" "$2" "$3" "${4:-}" >"$WORK/scenario"
}

check() {
  rm -f "$LOG"/*
  PATH="$STUBS:$PATH" XDG_RUNTIME_DIR="$WORK/run" XDG_STATE_HOME="$WORK/state" \
    OMARCHY_SCREEN_ANSWER_SECONDS=1 OMARCHY_SCREEN_CONFIRM_SECONDS="${CONFIRM:-3}" "$CHECK" "$@" 2>"$LOG/stderr"
}

scenario "" 0 0
check hw
assert_equal "a tailnet machine with gliff passes" "$?/$(cat "$LOG/notifications" 2>/dev/null)" "0/"
assert_contains "a new tailnet host key is trusted" "$(cat "$LOG/ssh")" "StrictHostKeyChecking=accept-new -- hw command -v gliff"
assert_contains "ssh disables forwarding and multiplexing" "$(cat "$LOG/ssh")" "-o ControlMaster=no -o ControlPath=none"
assert_contains "and disables agent forwarding" "$(cat "$LOG/ssh")" "-o ForwardAgent=no -o ForwardX11=no -o ClearAllForwardings=yes -o PermitLocalCommand=no"
assert_equal "and is remembered as the last one reached" "$(cat "$WORK/state/omarchy/screen/last")" "hw"
assert_equal "and as set up" "$(cat "$WORK/state/omarchy/screen/known")" "hw"
assert_equal "and no temp file is left" "$(ls -A "$WORK/run")" ""

scenario "" 0 0
check lanbox
assert_equal "a non-tailnet host passes when trusted" "$?" "0"
assert_lacks "a non-tailnet host does not auto-accept unknown host keys" "$(cat "$LOG/ssh")" "StrictHostKeyChecking=accept-new"

scenario "" 0 0
check cgnat
assert_lacks "an address in Tailscale's range that is no peer keeps ssh's policy" "$(cat "$LOG/ssh")" "StrictHostKeyChecking=accept-new"

touch "$WORK/tailscale-stopped"
check hw
assert_lacks "with Tailscale stopped a peer's address keeps ssh's policy" "$(cat "$LOG/ssh")" "StrictHostKeyChecking=accept-new"
rm "$WORK/tailscale-stopped"

rm -f "$LOG"/*
out=$(PATH="$STUBS:$PATH" "$CHECK" --ssh-options hw)
assert_equal "--ssh-options prints the host key option for a tailnet peer" "$out/$(cat "$LOG/ssh" 2>/dev/null)" "-o
StrictHostKeyChecking=accept-new/"
assert_equal "and nothing for another host" "$(PATH="$STUBS:$PATH" "$CHECK" --ssh-options lanbox)" ""

check hw
assert_equal "a machine is remembered as set up once" "$(cat "$WORK/state/omarchy/screen/known")" "hw
lanbox
cgnat"

scenario "" 0 0
check jumpbox
assert_lacks "a ProxyJump host does not auto-accept unknown host keys" "$(cat "$LOG/ssh")" "StrictHostKeyChecking=accept-new"

scenario "Host key verification failed." 0 255
check lanbox
assert_equal "an untrusted host key fails" "$?" "1"
assert_contains "and tells the user how to verify it" "$(cat "$LOG/notifications")" "lanbox's SSH host key is not trusted yet Run 'ssh lanbox true' once in a terminal to verify it"

scenario "alex@desk: Permission denied (publickey)." 0 255
check desk
assert_equal "a refused key fails" "$?" "1"
assert_contains "and names Setup > Security > SSHD" "$(cat "$LOG/notifications")" "desk does not accept this machine's SSH key Authorize it there under Setup > Security > SSHD"
assert_equal "and is not remembered" "$(cat "$WORK/state/omarchy/screen/last")" "jumpbox"
assert_lacks "or taken for set up" "$(cat "$WORK/state/omarchy/screen/known")" "desk"

scenario "ssh: connect to host desk port 22: No route to host" 0 255
check desk
assert_contains "an unreachable machine is named, with ssh's reason" "$(cat "$LOG/notifications")" "Could not reach desk ssh: connect to host desk port 22: No route to host"

scenario "--urgency=low" 0 255
check desk
assert_contains "a dash-prefixed ssh error cannot spoof notification flags" "$(cat "$LOG/notifications")" "Could not reach desk ssh: --urgency=low"

scenario "" 0 1
check desk
assert_contains "a machine without gliff is named" "$(cat "$LOG/notifications")" "Gliff is not installed on desk"

scenario "" 30 1
started_us=${EPOCHREALTIME//[!0-9]/}
check desk
assert_equal "a machine that does not answer fails" "$?" "1"
assert_contains "and is named" "$(cat "$LOG/notifications")" "No answer from desk"
elapsed_us=$(( ${EPOCHREALTIME//[!0-9]/} - started_us ))
(( elapsed_us >= 1000000 && elapsed_us <= 4000000 ))
assert_equal "wait for the full answer timeout without a long wait" "$?" "0"

banner="# Tailscale SSH requires an additional check.
# To authenticate, visit: https://login.tailscale.com/a/abc123"

scenario "$banner" 2 0
check desk
assert_equal "a login confirmed in the browser passes" "$?" "0"
for _ in {1..20}; do
  [[ -e $LOG/opened ]] && break
  sleep 0.05
done
assert_equal "the page Tailscale names is opened" "$(cat "$LOG/opened" 2>/dev/null)" "https://login.tailscale.com/a/abc123"
assert_contains "and the wait is explained" "$(cat "$LOG/notifications")" "Tailscale asks you to confirm the login to desk"

spoof_banner="# To authenticate, visit: https://evil.example/phish"
scenario "$spoof_banner" 30 1
check desk
assert_equal "a non-Tailscale URL in the banner is never opened" "$(cat "$LOG/opened" 2>/dev/null)" ""

scenario "$banner" 30 1
check lanbox
assert_equal "a non-tailnet host cannot trigger browser opening" "$(cat "$LOG/opened" 2>/dev/null)" ""

scenario "" 30 1 "$banner"
check desk
assert_equal "a banner printed on stdout is ignored" "$(cat "$LOG/opened" 2>/dev/null)" ""

scenario "$banner" 30 1
CONFIRM=1 check desk
assert_equal "a login never confirmed fails" "$?" "1"
assert_contains "and says so" "$(tail -n 1 "$LOG/notifications")" "The login to desk was not confirmed"

# SIGTERM cleans up temp file and ssh child.
scenario "" 30 1
PATH="$STUBS:$PATH" XDG_RUNTIME_DIR="$WORK/run" XDG_STATE_HOME="$WORK/state" \
  OMARCHY_SCREEN_ANSWER_SECONDS=10 "$CHECK" desk 2>/dev/null &
cpid=$!
sleep 0.3
kill -TERM "$cpid"
wait "$cpid" 2>/dev/null
assert_equal "SIGTERM leaves no temp file" "$(ls -A "$WORK/run")" ""

for name in "" "-oProxyCommand=x" "a b" "a'b" "a;b" "a&b"; do
  check "$name"
  assert_equal "the name [$name] is refused" "$?/$(cat "$LOG/ssh" 2>/dev/null)" "2/"
done

check hw extra
assert_equal "extra arguments are refused" "$?" "2"

scenario "" 0 0
out=$(check --report-display hw)
assert_equal "--report-display says display where it cannot tell a size" "$?/$out" "0/display"
assert_contains "and asks the machine for its monitors" "$(cat "$LOG/ssh")" "/sys/class/drm/card*-*/status"

# The question itself, run against made-up connectors: what counts as a monitor.
# An entry is <connector>=<status>[:<preferred mode>].
stub gliff <<<'exit 0'
probe=$(sed -n 's/.* -- hw \(command -v gliff >.*\)$/\1/p' "$LOG/ssh")
sysfs() {
  rm -rf "$WORK/drm"
  local entry
  for entry in "$@"; do
    local name="${entry%%=*}" rest="${entry#*=}"
    mkdir -p "$WORK/drm/card0-$name"
    echo "${rest%%:*}" >"$WORK/drm/card0-$name/status"
    [[ $rest == *:* ]] && printf '%s\n1280x720\n' "${rest#*:}" >"$WORK/drm/card0-$name/modes"
  done
  PATH="$STUBS:$PATH" bash -c "${probe//\/sys\/class\/drm/$WORK/drm}"
}
assert_equal "a connected HDMI monitor counts, with its preferred mode" "$(sysfs HDMI-A-1=connected:1920x1080 DP-1=disconnected:2560x1440)" "display 1920x1080"
assert_equal "a laptop panel counts" "$(sysfs eDP-1=connected:2520x1680)" "display 2520x1680"
assert_equal "a monitor without modes still counts" "$(sysfs DP-1=connected)" "display "
assert_equal "only disconnected ports is no display" "$(sysfs HDMI-A-1=disconnected DP-1=disconnected)" "no-display"
assert_equal "a vkms or VM virtual connector is no display" "$(sysfs Virtual-1=connected HDMI-A-1=disconnected)" "no-display"
assert_equal "no connectors at all is no display" "$(mkdir -p "$WORK/empty"; PATH="$STUBS:$PATH" bash -c "${probe//\/sys\/class\/drm/$WORK/empty}")" "no-display"

scenario "" 0 0 no-display
out=$(check --report-display hw)
assert_equal "and says when none is" "$?/$out" "0/no-display"

scenario "" 0 0 $'display 1920x1080\ndisplay 2520x1680\ndisplay 1280x1024'
out=$(check --report-display hw)
assert_equal "of several monitors it names the largest" "$?/$out" "0/display 2520x1680"

scenario "" 0 0 $'display 1920x1080i\ndisplay \e[31m9x9;rm\ndisplay 99999999x2'
out=$(check --report-display hw)
assert_equal "and takes only well-formed sizes" "$out" "display 1920x1080"
assert_equal "and leaves no temp file" "$(ls -A "$WORK/run")" ""

out=$(check hw)
assert_equal "without --report-display it says nothing" "$out" ""
assert_contains "and asks only for gliff" "$(cat "$LOG/ssh")" "-- hw command -v gliff"

finish
