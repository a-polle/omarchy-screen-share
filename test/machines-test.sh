#!/bin/bash

# omarchy-screen-machines: which machines are offered, and under which name.

source "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")/lib.sh"

MACHINES="$KIT_DIR/bin/omarchy-screen-machines"
TAB=$'\t'

tailnet() {
  local magic="$1" dns_mode="${2:-full}"
  if [[ $dns_mode == "empty" ]]; then
    cat >"$WORK/tailscale.json" <<JSON
{
  "CurrentTailnet": {"MagicDNSEnabled": $magic},
  "Self": {"HostName": "Here", "DNSName": "", "TailscaleIPs": ["100.64.0.1"], "OS": "linux", "Online": true},
  "Peer": {
    "a": {"ID": "p1", "HostName": "desk", "DNSName": "", "TailscaleIPs": ["100.64.0.2"], "OS": "linux", "Online": true},
    "b": {"ID": "p2", "HostName": "ghost", "DNSName": "", "TailscaleIPs": [], "OS": "linux", "Online": true}
  }
}
JSON
    return
  fi

  cat >"$WORK/tailscale.json" <<JSON
{
  "MagicDNSSuffix": "tail1234.ts.net",
  "CurrentTailnet": {"MagicDNSEnabled": $magic, "MagicDNSSuffix": "tail1234.ts.net"},
  "Self": {"HostName": "Here", "DNSName": "here.tail1234.ts.net.", "TailscaleIPs": ["100.64.0.1", "fd7a::1"], "OS": "linux", "Online": true},
  "Peer": {
    "a": {"ID": "p1", "HostName": "desk", "DNSName": "desk.tail1234.ts.net.", "TailscaleIPs": ["100.64.0.2", "fd7a::2"], "OS": "linux", "Online": true},
    "b": {"ID": "p2", "HostName": "lap", "DNSName": "lap.tail1234.ts.net.", "TailscaleIPs": ["100.64.0.3"], "OS": "linux", "Online": true},
    "c": {"ID": "p3", "HostName": "phone", "DNSName": "phone.tail1234.ts.net.", "TailscaleIPs": ["100.64.0.4"], "OS": "android", "Online": true},
    "d": {"ID": "p4", "HostName": "attic", "DNSName": "attic.tail1234.ts.net.", "TailscaleIPs": ["100.64.0.5"], "OS": "linux", "Online": false},
    "e": {"ID": "p5", "HostName": "mac", "DNSName": "mac.tail1234.ts.net.", "TailscaleIPs": ["100.64.0.6"], "OS": "macOS", "Online": true},
    "f": {"ID": "p6", "HostName": "desk", "DNSName": "desk.other9999.ts.net.", "TailscaleIPs": ["100.64.0.7"], "OS": "linux", "Online": true},
    "g": {"ID": "p7", "HostName": "noip", "DNSName": "noip.tail1234.ts.net.", "TailscaleIPs": [], "OS": "linux", "Online": true}
  }
}
JSON
}

export HOME="$WORK/home"
mkdir -p "$HOME/.ssh/conf.d"
cat >"$HOME/.ssh/conf.d/extra.conf" <<'CONFIG'
Host=incbox
  HostName incbox.example.net
CONFIG

mkdir -p "$HOME/.ssh/quoted dir"
cat >"$HOME/.ssh/quoted dir/more.conf" <<'CONFIG'
Host quotedinc
  HostName quotedinc.example.net
CONFIG

cat >"$WORK/ssh_config" <<'CONFIG'
Include conf.d/*.conf
Include "quoted dir/*.conf"

Host *
  ServerAliveInterval 30

Host laptop lap-alt
  HostName 100.64.0.3

Host attic-box
  HostName attic

Host work-desk
  HostName desk.example.org

Host external-here
  HostName here.example.org

Host server
  HostName server.example.org

Host server-again
  HostName server.example.org

Host alpha beta
  User alex

Host github.com
  User git

Host me
  HostName here

Host loop
  HostName 127.0.0.1

Host *.lab !bad
  User someone

Host "quoted bad"
  HostName 192.168.1.10

Host nas
  HostName 192.168.1.9

Host "quotedhost"
  HostName quotedhost.example.org

Host gw-a
  HostName gateway.example.org
  Port 2222

Host gw-b
  HostName gateway.example.org
  Port 2223

Host gw-a-again
  HostName gateway.example.org
  Port 2222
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
# The menu answers with the next line of $WORK/replies, or with desk.
stub omarchy-menu-select <<STUB
printf '%s\n' "\$@" >"$LOG/menu"
{ printf '%s\n' "\$@"; echo "--"; } >>"$LOG/menus"
if [[ -s "$WORK/replies" ]]; then
  head -n 1 "$WORK/replies"
  sed -i 1d "$WORK/replies"
else
  printf 'desk\ttailnet\n'
fi
STUB

list() {
  PATH="$STUBS:$PATH" XDG_STATE_HOME="$WORK/state" OMARCHY_SCREEN_SSH_CONFIG="${1:-$WORK/ssh_config}" "$MACHINES" "${@:2}"
}

tailnet true
out=$(list)
assert_equal "tailnet machines first, then the other ssh hosts" "$out" \
  "laptop${TAB}tailnet
desk${TAB}tailnet
desk.other9999.ts.net${TAB}tailnet
noip${TAB}tailnet
incbox${TAB}ssh
quotedinc${TAB}ssh
work-desk${TAB}ssh
external-here${TAB}ssh
server${TAB}ssh
alpha${TAB}ssh
beta${TAB}ssh
nas${TAB}ssh
quotedhost${TAB}ssh
gw-a${TAB}ssh
gw-b${TAB}ssh"

assert_lacks "a phone is not offered" "$out" "phone"
assert_lacks "a Mac is not offered" "$out" "mac"
assert_lacks "an offline tailnet machine is hidden, under its ssh name too" "$out" "attic"
assert_lacks "this machine is not offered, by name or by loopback" "$out" "me${TAB}"
assert_lacks "loopback is not offered" "$out" "loop"
assert_lacks "a git forge is not offered" "$out" "github"
assert_lacks "a second name for the same host is not offered" "$out" "server-again"
assert_lacks "a pattern is not a machine" "$out" "lab"
assert_lacks "an alias with a space is skipped" "$out" "quoted bad"
assert_contains "unrelated host sharing a peer first label stays ssh" "$out" "work-desk${TAB}ssh"
assert_contains "unrelated host sharing local hostname stays ssh" "$out" "external-here${TAB}ssh"
assert_contains "external tailnet peer uses full DNSName instead of colliding" "$out" "desk.other9999.ts.net${TAB}tailnet"
assert_contains "Include and Host= syntax are read" "$out" "incbox${TAB}ssh"
assert_contains "multi-host lines with distinct targets keep both" "$out" "beta${TAB}ssh"
assert_contains "a quoted Include path is read" "$out" "quotedinc${TAB}ssh"
assert_contains "a quoted Host alias is offered" "$out" "quotedhost${TAB}ssh"
assert_contains "machines behind one gateway on different ports stay apart" "$out" "gw-b${TAB}ssh"
assert_lacks "and one reached the same way twice is offered once" "$out" "gw-a-again"

tailnet false
out=$(list)
assert_contains "without MagicDNS a tailnet machine goes by its address" "$out" "100.64.0.2${TAB}tailnet"
assert_lacks "a peer with empty TailscaleIPs and no MagicDNS is skipped cleanly" "$out" "${TAB}tailnet
${TAB}"

tailnet false empty
out=$(list /dev/null)
assert_equal "empty DNSName does not crash jq and drops empty-IP peers" "$out" "100.64.0.2${TAB}tailnet"

touch "$WORK/no-tailscale"
assert_equal "without Tailscale, the ssh hosts alone" "$(list)" \
  "incbox${TAB}ssh
quotedinc${TAB}ssh
laptop${TAB}ssh
attic-box${TAB}ssh
work-desk${TAB}ssh
external-here${TAB}ssh
server${TAB}ssh
alpha${TAB}ssh
beta${TAB}ssh
nas${TAB}ssh
quotedhost${TAB}ssh
gw-a${TAB}ssh
gw-b${TAB}ssh"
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

# Machines reached before are set up, and offered alone while any can be
# reached, with a last row that opens the others.
GLYPH=$'\U000f0379'
OTHER=$'\U000f01d8'
state="$WORK/state/omarchy/screen"
pick() {
  rm -f "$LOG/menus"
  printf '%s' "${1:-}" >"$WORK/replies"
  list "" --pick "Control"
}

printf 'server\nlaptop\n' >"$state/known"
out=$(pick "server${TAB}ssh
")
assert_equal "a machine set up before is picked from the short list" "$out" "server"
assert_equal "which holds the set-up machines in the usual order, then a row for the rest" "$(cat "$LOG/menus")" \
  "Control
${GLYPH}${TAB}laptop${TAB}tailnet
${GLYPH}${TAB}server${TAB}ssh
${OTHER}${TAB}Other machines${TAB}13 more
--"

out=$(pick "Other machines${TAB}13 more
nas${TAB}ssh
")
assert_equal "the row for the rest opens the others" "$out" "nas"
others=$(sed -n '/^--$/,$p' "$LOG/menus")
assert_contains "where a machine not set up yet is offered" "$others" "${GLYPH}${TAB}desk${TAB}tailnet"
assert_lacks "and the set-up ones are not offered again" "$others" "${TAB}laptop${TAB}"
assert_lacks "nor the row for the rest" "$others" "Other machines"

pick "Other machines${TAB}13 more

" >/dev/null
assert_equal "closing the second menu picks nothing" "$?" "1"

printf 'attic-box\ngone\n' >"$state/known"
pick >/dev/null
assert_contains "with no set-up machine online, all are offered at once" "$(cat "$LOG/menus")" "${GLYPH}${TAB}gw-b${TAB}ssh"
assert_lacks "and no row for the rest" "$(cat "$LOG/menus")" "Other machines"
assert_lacks "an offline machine stays hidden though it was set up" "$(cat "$LOG/menus")" "attic"

rm "$state/known"
echo "server" >"$state/last"
pick >/dev/null
assert_equal "the machine reached last counts as set up" "$(sed -n 2p "$LOG/menus")/$(sed -n 3p "$LOG/menus")" \
  "${GLYPH}${TAB}server${TAB}ssh/${OTHER}${TAB}Other machines${TAB}14 more"
rm "$state/last"

list >"$WORK/all"
cut -f1 "$WORK/all" >"$state/known"
pick >/dev/null
assert_lacks "with every machine set up there is no row for the rest" "$(cat "$LOG/menus")" "Other machines"
rm "$state/known"

list "" --bogus >/dev/null 2>&1
assert_equal "an unknown option is refused" "$?" "2"

# Use the normal config path in a scratch home to exercise caching.
export HOME="$WORK/home" XDG_RUNTIME_DIR="$WORK/run" PATH="$STUBS:$PATH"
unset OMARCHY_SCREEN_SSH_CONFIG XDG_STATE_HOME
mkdir -p "$HOME/.ssh" "$XDG_RUNTIME_DIR"
stub ssh <<'SH'
echo lookup >>"$XDG_RUNTIME_DIR/lookups"
exec /usr/bin/ssh "$@"
SH
printf 'Host laptop\n  HostName 100.64.0.3\n' >"$HOME/.ssh/config"
touch "$WORK/no-tailscale"
assert_equal "cold route" "$("$MACHINES")" "laptop${TAB}ssh"
rm "$WORK/no-tailscale"
: >"$XDG_RUNTIME_DIR/lookups"
assert_contains "refresh live peers" "$("$MACHINES")" "laptop${TAB}tailnet"
assert_equal "reuse static route" "$(cat "$XDG_RUNTIME_DIR/lookups")" ""
touch "$WORK/no-tailscale"
sed -i 's/laptop/server/' "$HOME/.ssh/config"
assert_equal "same-size edit replaces cache" "$("$MACHINES")" "server${TAB}ssh"
printf 'Match all\n  Port 2222\n' >>"$HOME/.ssh/config"
"$MACHINES" >/dev/null
: >"$XDG_RUNTIME_DIR/lookups"
"$MACHINES" >/dev/null
assert_equal "do not cache Match rules" "$(cat "$XDG_RUNTIME_DIR/lookups")" "lookup"

# Even in a subdirectory, relative user includes start at ~/.ssh.
mkdir -p "$HOME/.ssh/lab hosts" "$HOME/.ssh/conf.d/lab hosts"
echo 'Include "lab hosts/*.conf"' >"$HOME/.ssh/conf.d/extra.conf"
echo 'Host nested' >"$HOME/.ssh/lab hosts/node.conf"
echo 'Host decoy' >"$HOME/.ssh/conf.d/lab hosts/node.conf"
echo 'Include conf.d/*.conf' >"$HOME/.ssh/config"
assert_equal "nested includes use the user SSH directory" "$("$MACHINES")" "nested${TAB}ssh"

finish
