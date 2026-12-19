#!/bin/bash

# Install the omarchy-screen commands for this user, their rows in the Omarchy
# menu under Trigger > Share > Screen, and Screen Control in the app launcher.
#
#   ./install.sh              install, or update an earlier install
#   ./install.sh --check      say what is missing on this machine; change nothing
#   ./install.sh --dry-run    say what would change; change nothing
#   ./install.sh --uninstall  take out exactly what install put in
#
# Only three places are written: the commands go to ~/.local/bin, the menu
# rows go, between two marker lines, into
# ~/.config/omarchy/extensions/omarchy-menu.jsonc (backed up first), and the
# launcher entry goes to ~/.local/share/applications.

set -euo pipefail

KIT_DIR=$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")
BIN_DIR="${OMARCHY_SCREEN_BIN_DIR:-$HOME/.local/bin}"
MENU_FILE="${OMARCHY_SCREEN_MENU_FILE:-$HOME/.config/omarchy/extensions/omarchy-menu.jsonc}"
APPS_DIR="${OMARCHY_SCREEN_APPS_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/applications}"
DESKTOP_FILE="$APPS_DIR/omarchy-screen-control.desktop"
OMARCHY_DIR="${OMARCHY_PATH:-/usr/share/omarchy}"

COMMANDS=(
  omarchy-screen
  omarchy-screen-control
  omarchy-screen-extend
  omarchy-screen-present
  omarchy-screen-relay
  omarchy-screen-check
  omarchy-screen-machines
)
NEEDED=(gliff gliff-server ssh jq hyprctl systemd-run systemd-escape omarchy-menu-select omarchy-notification-send)

BLOCK_BEGIN="// >>> omarchy-screen-share"
BLOCK_END="// <<< omarchy-screen-share"
CREATED_NOTE="(this file was created for it)"

# Marks the launcher entry as the kit's, so uninstall never takes another one.
DESKTOP_MARK="X-Omarchy-Screen-Share=true"

# The rows hide themselves once Omarchy ships the commands itself.
GUARD="[[ ! -x \${OMARCHY_PATH:-/usr/share/omarchy}/bin/omarchy-screen-control ]]"

mode="install" dry_run=0
invoked_uninstall=0
TMP_FILES=()

cleanup_tmp() {
  if (( ${#TMP_FILES[@]} > 0 )); then
    rm -f -- "${TMP_FILES[@]}"
  fi
}
trap cleanup_tmp EXIT

# make_tmp <variable> [template]: a temporary file, removed on exit, whose path
# goes into the variable. Called in $(...), the list of files to remove would
# be the subshell's, and the file would be left behind.
make_tmp() {
  local f
  f=$(mktemp "${2:-${TMPDIR:-/tmp}/omarchy-screen-install.XXXXXX}") || return 1
  TMP_FILES+=("$f")
  printf -v "$1" '%s' "$f"
}

usage() {
  if (( invoked_uninstall )); then
    echo "Usage: uninstall.sh [--dry-run]"
  else
    echo "Usage: install.sh [--check | --dry-run | --uninstall]"
  fi
}

if [[ ${1:-} == "--invoked-as-uninstall" ]]; then
  invoked_uninstall=1
  mode="uninstall"
  shift
fi

for arg in "$@"; do
  case "$arg" in
  --check)
    if (( invoked_uninstall )); then
      usage >&2
      exit 2
    fi
    mode="check"
    ;;
  --dry-run) dry_run=1 ;;
  --uninstall) mode="uninstall" ;;
  -h | --help)
    usage
    exit 0
    ;;
  *)
    usage >&2
    exit 2
    ;;
  esac
done

say() {
  if (( dry_run )); then
    echo "would: $*"
  else
    echo "$*"
  fi
}

# The file as the Omarchy menu reads it: full-line // comments and trailing
# commas are dropped, and what is left has to be one JSON object.
menu_json() {
  sed -E '/^[[:space:]]*\/\//d' "$1" | sed -Ez 's/,([[:space:]]*[]}])/\1/g'
}

menu_valid() {
  menu_json "$1" | jq -e 'type == "object"' >/dev/null 2>&1
}

has_block() {
  grep -qF -- "$BLOCK_BEGIN" "$1" 2>/dev/null
}

# Prints the file without the block, or with $2 as one line in its place.
# Refuses a block that is not whole, since cutting from a lone marker would
# take rows that are not ours.
without_block() {
  local file="$1" line="${2:-}" begins ends first last

  begins=$(grep -cF -- "$BLOCK_BEGIN" "$file" || true)
  ends=$(grep -cF -- "$BLOCK_END" "$file" || true)

  if (( begins != 1 || ends != 1 )); then
    echo "install.sh: the omarchy-screen-share markers in $file are not a whole block. Fix or remove them by hand." >&2
    return 1
  fi

  first=$(grep -nFm 1 -- "$BLOCK_BEGIN" "$file" | cut -d: -f1)
  last=$(grep -nFm 1 -- "$BLOCK_END" "$file" | cut -d: -f1)

  if (( first >= last )); then
    echo "install.sh: the omarchy-screen-share markers in $file are not a whole block. Fix or remove them by hand." >&2
    return 1
  fi

  head -n "$((first - 1))" "$file"
  if [[ -n $line ]]; then
    printf '%s\n' "$line"
  fi
  tail -n "+$((last + 1))" "$file"
}

# Removes the marked block into $2, restoring a comma if rows added below the
# block leaned on the comma that came with the block.
strip_block() {
  local file="$1" out="$2"

  without_block "$file" >"$out" || return 1
  if menu_valid "$file" && ! menu_valid "$out"; then
    without_block "$file" "  ," >"$out" || return 1
    if ! menu_valid "$out"; then
      return 2
    fi
  fi
}

# Replace $2 atomically with $1 (preserving existing mode if $2 exists).
atomic_write() {
  local src="$1" dst="$2" dir stage
  dir=$(dirname -- "$dst")
  mkdir -p "$dir"
  make_tmp stage "$dir/.omarchy-menu.XXXXXX"
  if [[ -e $dst ]]; then
    chmod --reference="$dst" "$stage" 2>/dev/null || true
  fi
  cat "$src" >"$stage"
  mv -f -- "$stage" "$dst"
}

# $6 names the mode whose row gets a ✓ while it runs.
row() {
  local id="$1" icon="$2" label="$3" description="$4" action="${5:-}" mode="${6:-}" checked=""

  if [[ -n $mode ]]; then
    checked="systemctl --user is-active --quiet 'omarchy-screen-$mode-*.service'"
  fi
  if [[ -n $action ]]; then
    action=$(printf '%q' "$action")
  fi

  printf '  "%s": ' "$id"
  jq -cn --arg icon "$icon" --arg label "$label" --arg description "$description" \
    --arg when "$GUARD" --arg checked "$checked" --arg action "$action" \
    '{icon: $icon, label: $label}
     + (if $description != "" then {description: $description} else {} end)
     + {when: $when}
     + (if $checked != "" then {checked: $checked} else {} end)
     + (if $action != "" then {action: $action} else {} end)' | sed 's/$/,/'
}

# $1 is "comma" when the row before the block does not end with one.
block() {
  local note="${2:-}"

  printf '  %s: added by its install.sh, removed by its uninstall.sh%s\n' "$BLOCK_BEGIN" "${note:+ $note}"
  if [[ ${1:-} == "comma" ]]; then
    printf '  ,\n'
  fi
  row trigger.share.screen-share $'\U000f0379' "Screen" ""
  row trigger.share.screen-share.control $'\U000f08b9' "Control" \
    "Use another machine's desktop from here" "$BIN_DIR/omarchy-screen-control"
  row trigger.share.screen-share.extend $'\U000f037a' "Extend" \
    "Use another machine's display as one more monitor" "$BIN_DIR/omarchy-screen-extend" extend
  row trigger.share.screen-share.present $'\U000f0428' "Present" \
    "Show this screen on another machine's display" "$BIN_DIR/omarchy-screen-present" present
  printf '  %s\n' "$BLOCK_END"
}

# Prints the menu file with the block placed before the brace that closes it.
with_block() {
  local file="$1" note="${2:-}" close before comma=""

  close=$(grep -nE '^[[:space:]]*\}[[:space:]]*$' "$file" | tail -n 1 | cut -d: -f1)
  if [[ -z $close ]]; then
    echo "install.sh: found no closing brace on a line of its own in $file." >&2
    return 1
  fi

  before=$(head -n "$((close - 1))" "$file" | sed -E '/^[[:space:]]*\/\//d' | tr -d '[:space:]')
  if [[ -n $before && ${before: -1} != "{" && ${before: -1} != "," ]]; then
    comma="comma"
  fi

  head -n "$((close - 1))" "$file"
  block "$comma" "$note"
  tail -n "+$close" "$file"
}

check() {
  local command missing=0

  for command in "${NEEDED[@]}"; do
    if command -v "$command" >/dev/null 2>&1; then
      printf '  ok       %s\n' "$command"
    else
      printf '  missing  %s\n' "$command"
      missing=1
    fi
  done

  if [[ ":$PATH:" != *":$BIN_DIR:"* ]]; then
    printf '  note     %s is not on PATH: the menu rows work, typing the commands needs the full path\n' "$BIN_DIR"
  fi
  if [[ -x $BIN_DIR/omarchy-screen-control ]]; then
    printf '  note     installed in %s\n' "$BIN_DIR"
  fi

  return "$missing"
}

install_commands() {
  local command

  say "copy ${#COMMANDS[@]} commands to $BIN_DIR"
  (( dry_run )) && return 0

  mkdir -p "$BIN_DIR"
  for command in "${COMMANDS[@]}"; do
    install -m 755 -- "$KIT_DIR/bin/$command" "$BIN_DIR/$command"
  done
}

install_menu() {
  local new base note=""

  make_tmp new
  make_tmp base

  if [[ ! -e $MENU_FILE ]]; then
    {
      echo "{"
      block "" "$CREATED_NOTE"
      echo "}"
    } >"$new"
    say "create $MENU_FILE with the Screen rows"
    if (( ! dry_run )); then
      atomic_write "$new" "$MENU_FILE"
    fi
    return 0
  fi

  if has_block "$MENU_FILE"; then
    if grep -qF -- "$CREATED_NOTE" "$MENU_FILE"; then
      note="$CREATED_NOTE"
    fi
    if ! strip_block "$MENU_FILE" "$base"; then
      return 1
    fi
  else
    cat "$MENU_FILE" >"$base"
  fi

  if ! with_block "$base" "$note" >"$new" || ! menu_valid "$new"; then
    echo "install.sh: could not add the rows to $MENU_FILE and keep it readable; it is unchanged." >&2
    echo "The commands work without them. To have them in the menu, add by hand:" >&2
    block "" >&2
    return 1
  fi

  if cmp -s "$new" "$MENU_FILE"; then
    echo "menu rows are already in $MENU_FILE"
    return 0
  fi

  say "add the Screen rows to $MENU_FILE (backup beside it)"
  if (( ! dry_run )); then
    cp -p -- "$MENU_FILE" "$MENU_FILE.bak.$(date +%Y%m%d-%H%M%S)"
    atomic_write "$new" "$MENU_FILE"
  fi
}

uninstall_menu() {
  local new rc=0

  [[ -e $MENU_FILE ]] && has_block "$MENU_FILE" || return 0

  make_tmp new
  strip_block "$MENU_FILE" "$new" || rc=$?
  if (( rc == 2 )); then
    echo "install.sh: could not take the rows out of $MENU_FILE and keep it readable; remove the marked block by hand." >&2
    return 1
  elif (( rc != 0 )); then
    return 1
  fi

  if grep -qF -- "$CREATED_NOTE" "$MENU_FILE" && [[ $(tr -d '[:space:]' <"$new") == "{}" ]]; then
    say "remove $MENU_FILE (install created it, and nothing else is in it)"
    (( dry_run )) || rm -f -- "$MENU_FILE"
  else
    say "remove the Screen rows from $MENU_FILE"
    (( dry_run )) || atomic_write "$new" "$MENU_FILE"
  fi
}

uninstall_commands() {
  local command units

  mapfile -t units < <(systemctl --user list-units --type=service --state=active,activating --plain --no-legend \
    'omarchy-screen-*' 2>/dev/null | awk '{ print $1 }')
  if (( ${#units[@]} > 0 )); then
    say "stop ${units[*]}"
    (( dry_run )) || systemctl --user stop "${units[@]}" || true
  fi

  for command in "${COMMANDS[@]}"; do
    if [[ -e $BIN_DIR/$command ]]; then
      say "remove $BIN_DIR/$command"
      (( dry_run )) || rm -f -- "$BIN_DIR/$command"
    fi
  done
}

# A path as one argument of a desktop entry's Exec key. Quoted, a backslash
# takes four backslashes and " ` $ take two, since the file's own escapes are
# read before Exec's; a % is doubled.
exec_arg() {
  local path="$1" out="" ch i

  if [[ $path =~ ^[A-Za-z0-9/._+-]+$ ]]; then
    printf '%s' "$path"
    return 0
  fi

  for (( i = 0; i < ${#path}; i++ )); do
    ch="${path:i:1}"
    case "$ch" in
    '\') out+='\\\\' ;;
    '"' | '`' | '$') out+='\\'"$ch" ;;
    '%') out+='%%' ;;
    $'\n' | $'\r') return 1 ;;
    *) out+="$ch" ;;
    esac
  done
  printf '"%s"' "$out"
}

desktop_entry() {
  local exec

  exec=$(exec_arg "$BIN_DIR/omarchy-screen-control") || return 1
  cat <<ENTRY
[Desktop Entry]
Version=1.0
Type=Application
Name=Screen Control
GenericName=Remote Desktop
Comment=Use another machine's desktop from here
Exec=$exec
Icon=gliff
Terminal=false
Categories=Network;RemoteAccess;
Keywords=remote;desktop;screen;control;share;ssh;tailscale;
$DESKTOP_MARK
ENTRY
}

is_ours() {
  grep -qxF -- "$DESKTOP_MARK" "$1" 2>/dev/null
}

install_launcher() {
  local new stage

  if [[ -e $DESKTOP_FILE ]] && ! is_ours "$DESKTOP_FILE"; then
    echo "$DESKTOP_FILE is not this kit's; left as it is, so Screen Control is not in the app launcher."
    return 0
  fi

  make_tmp new || return 1
  if ! desktop_entry >"$new"; then
    echo "install.sh: $BIN_DIR cannot go into a launcher entry, so Screen Control is not in the app launcher." >&2
    return 1
  fi

  if cmp -s "$new" "$DESKTOP_FILE"; then
    echo "Screen Control is already in the app launcher"
    return 0
  fi

  say "add Screen Control to the app launcher ($DESKTOP_FILE)"
  (( dry_run )) && return 0

  mkdir -p "$APPS_DIR" &&
    make_tmp stage "$APPS_DIR/.omarchy-screen-control.XXXXXX" &&
    cat "$new" >"$stage" &&
    chmod 644 "$stage" &&
    mv -f -- "$stage" "$DESKTOP_FILE"
}

uninstall_launcher() {
  [[ -e $DESKTOP_FILE ]] && is_ours "$DESKTOP_FILE" || return 0

  say "remove Screen Control from the app launcher ($DESKTOP_FILE)"
  (( dry_run )) || rm -f -- "$DESKTOP_FILE"
}

case "$mode" in
check)
  check
  ;;
uninstall)
  rc=0
  uninstall_menu || rc=1
  uninstall_launcher || rc=1
  uninstall_commands || rc=1
  exit "$rc"
  ;;
install)
  if [[ -x $OMARCHY_DIR/bin/omarchy-screen-control ]]; then
    echo "Omarchy ships these commands now: use 'omarchy screen control|extend|present'." >&2
    echo "Run ./uninstall.sh if an earlier install of this kit is still here." >&2
    exit 1
  fi

  if ! check >/dev/null; then
    echo "Some of what the commands need is missing here:"
    check | grep missing || true
  fi

  install_commands
  install_menu
  # The commands and menu rows work without it, so a launcher entry that
  # cannot be written is said and the rest kept.
  rc=0
  install_launcher || rc=1
  (( dry_run )) || (( rc )) || echo "Done. Open Screen Control, or try: omarchy-screen control <machine>"
  exit "$rc"
  ;;
esac
