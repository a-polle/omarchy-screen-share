#!/bin/bash

# omarchy-screen-machines: which machines are offered, and under which name.

source "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")/lib.sh"

MACHINES="$KIT_DIR/bin/omarchy-screen-machines"
TAB=$'\t'

tailnet() {
  cat >"$WORK/tailscale.json" <<JSON
{
  "CurrentTailnet": {"MagicDNSEnabled": $1},
  "Self": {"HostName": "Here", "DNSName": "here.tail1234.ts.net.", "TailscaleIPs": ["100.64.0.1", "fd7a::1"], "OS": "linux", "Online": true},
  "Peer": {
    "a": {"HostName": "desk", "DNSName": "desk.tail1234.ts.net.", "TailscaleIPs": ["100.64.0.2", "fd7a::2"], "OS": "linux", "Online": true},
    "b": {"HostName": "lap", "DNSName": "lap.tail1234.ts.net.", "TailscaleIPs": ["100.64.0.3"], "OS": "linux", "Online": true},
    "c": {"HostName": "phone", "DNSName": "phone.tail1234.ts.net.", "TailscaleIPs": ["100.64.0.4"], "OS": "android", "Online": true},
    "d": {"HostName": "attic", "DNSName": "attic.tail1234.ts.net.", "TailscaleIPs": ["100.64.0.5"], "OS": "linux", "Online": false},
    "e": {"HostName": "mac", "DNSName": "mac.tail1234.ts.net.", "TailscaleIPs": ["100.64.0.6"], "OS": "macOS", "Online": true}
  }
}
JSON
}

cat >"$WORK/ssh_config" <<'CONFIG'
Host *
  ServerAliveInterval 30

Host laptop lap-alt
  HostName 100.64.0.3

Host attic-box
  HostName attic

Host server
  HostName server.example.org

Host server-again
  HostName server.example.org

Host github.com
  User git

Host me
  HostName here

Host loop
  HostName 127.0.0.1

Host *.lab !bad
  User someone

Host nas
  HostName 192.168.1.9
CONFIG

stub hostname <<'STUB'
echo here
STUB
stub tailscale <<STUB
cat "$WORK/tailscale.json"
STUB
stub omarchy-runs-tailscale <<STUB
[[ ! -e "$WORK/no-tailscale" ]]
STUB
stub omarchy-i18n <<'STUB'
echo "$1"
STUB
stub omarchy-notification-send <<STUB
printf '%s\n' "\$*" >>"$LOG/notifications"
STUB
stub omarchy-menu-select <<STUB
printf '%s\n' "\$@" >"$LOG/menu"
printf 'desk\ttailnet\n'
STUB

list() {
  PATH="$STUBS:$PATH" XDG_STATE_HOME="$WORK/state" OMARCHY_SCREEN_SSH_CONFIG="${1:-$WORK/ssh_config}" "$MACHINES" "${@:2}"
}

tailnet true
assert_equal "tailnet machines first, then the other ssh hosts" "$(list)" \
  "laptop${TAB}tailnet
desk${TAB}tailnet
server${TAB}ssh
nas${TAB}ssh"

out=$(list)
assert_lacks "a phone is not offered" "$out" "phone"
assert_lacks "a Mac is not offered" "$out" "mac"
assert_lacks "an offline tailnet machine is hidden, under its ssh name too" "$out" "attic"
assert_lacks "this machine is not offered, by name or by loopback" "$out" "me${TAB}"
assert_lacks "loopback is not offered" "$out" "loop"
assert_lacks "a git forge is not offered" "$out" "github"
assert_lacks "a second name for the same host is not offered" "$out" "server-again"
assert_lacks "a pattern is not a machine" "$out" "lab"

tailnet false
assert_contains "without MagicDNS a tailnet machine goes by its address" "$(list)" "100.64.0.2${TAB}tailnet"

touch "$WORK/no-tailscale"
assert_equal "without Tailscale, the ssh hosts alone" "$(list)" \
  "laptop${TAB}ssh
attic-box${TAB}ssh
server${TAB}ssh
nas${TAB}ssh"
rm "$WORK/no-tailscale"

tailnet true
assert_equal "--pick prints the name chosen in the menu" "$(list "" --pick "Control")" "desk"
assert_contains "--pick passes the prompt to the menu" "$(head -n 1 "$LOG/menu")" "Control"
assert_contains "--pick offers name and source" "$(cat "$LOG/menu")" "laptop${TAB}tailnet"

touch "$WORK/no-tailscale"
list /dev/null --pick "Control" >/dev/null
assert_equal "--pick with nothing to offer fails" "$?" "1"
assert_contains "and says why" "$(cat "$LOG/notifications" 2>/dev/null)" "No machines"

rm "$WORK/no-tailscale"
mkdir -p "$WORK/state/omarchy/screen"
echo "server" >"$WORK/state/omarchy/screen/last"
assert_equal "the machine reached last time comes first" "$(list | head -n 2)" \
  "server${TAB}ssh
laptop${TAB}tailnet"
echo "gone" >"$WORK/state/omarchy/screen/last"
assert_equal "a last machine that is not offered changes nothing" "$(list | head -n 1)" "laptop${TAB}tailnet"
rm "$WORK/state/omarchy/screen/last"

list "" --bogus >/dev/null 2>&1
assert_equal "an unknown option is refused" "$?" "2"

finish
