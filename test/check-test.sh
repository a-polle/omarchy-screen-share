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
    echo "stricthostkeychecking ask"
    exit 0
  fi
done
printf '%s\n' "\$*" >"$LOG/ssh"
source "$WORK/scenario"
[[ -n \$says ]] && echo "\$says" >&2
sleep "\$waits"
(( ends == 0 )) && echo /usr/bin/gliff
exit "\$ends"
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
  printf 'says=%q waits=%q ends=%q\n' "$1" "$2" "$3" >"$WORK/scenario"
}

check() {
  rm -f "$LOG"/*
  PATH="$STUBS:$PATH" XDG_RUNTIME_DIR="$WORK/run" XDG_STATE_HOME="$WORK/state" \
    OMARCHY_SCREEN_ANSWER_SECONDS=1 OMARCHY_SCREEN_CONFIRM_SECONDS="${CONFIRM:-3}" "$CHECK" "$@" 2>"$LOG/stderr"
}

scenario "" 0 0
check hw
assert_equal "a machine with gliff passes" "$?/$(cat "$LOG/notifications" 2>/dev/null)" "0/"
assert_contains "a new host key is trusted, as gliff does" "$(cat "$LOG/ssh")" "StrictHostKeyChecking=accept-new -- hw command -v gliff"
assert_equal "and is remembered as the last one reached" "$(cat "$WORK/state/omarchy/screen/last")" "hw"

scenario "alex@desk: Permission denied (publickey)." 0 255
check desk
assert_equal "a refused key fails" "$?" "1"
assert_contains "and is named, with where to fix it" "$(cat "$LOG/notifications")" "desk does not accept this machine's SSH key Authorize it there under Setup > Security > SSH"
assert_equal "and is not remembered" "$(cat "$WORK/state/omarchy/screen/last")" "hw"

scenario "ssh: connect to host desk port 22: No route to host" 0 255
check desk
assert_contains "an unreachable machine is named, with ssh's reason" "$(cat "$LOG/notifications")" "Could not reach desk ssh: connect to host desk port 22: No route to host"

scenario "" 0 1
check desk
assert_contains "a machine without gliff is named" "$(cat "$LOG/notifications")" "Gliff is not installed on desk"

scenario "" 30 0
started=$SECONDS
check desk
assert_equal "a machine that does not answer fails" "$?" "1"
assert_contains "and is named" "$(cat "$LOG/notifications")" "No answer from desk"
(( SECONDS - started <= 3 ))
assert_equal "without a long wait" "$?" "0"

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

scenario "$banner" 30 0
CONFIRM=1 check desk
assert_equal "a login never confirmed fails" "$?" "1"
assert_contains "and says so" "$(tail -n 1 "$LOG/notifications")" "The login to desk was not confirmed"

for name in "" "-oProxyCommand=x" "a b" "a'b"; do
  check "$name"
  assert_equal "the name [$name] is refused" "$?/$(cat "$LOG/ssh" 2>/dev/null)" "2/"
done

finish
