#!/bin/bash

# install.sh and uninstall.sh: the commands, and the rows in the menu file.

source "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")/lib.sh"

BIN="$WORK/home/.local/bin"
MENU="$WORK/home/.config/omarchy/extensions/omarchy-menu.jsonc"
mkdir -p "$(dirname -- "$MENU")" "$WORK/omarchy/bin"

stub systemctl <<'STUB'
exit 0
STUB

kit() {
  PATH="$STUBS:$PATH" HOME="$WORK/home" OMARCHY_PATH="$WORK/omarchy" \
    OMARCHY_SCREEN_BIN_DIR="$BIN" OMARCHY_SCREEN_MENU_FILE="$MENU" "$KIT_DIR/$1" "${@:2}" 2>&1
}

# The rows as the Omarchy menu reads the file.
rows() {
  sed -E '/^[[:space:]]*\/\//d' "$MENU" | sed -Ez 's/,([[:space:]]*[]}])/\1/g' | jq -r 'keys_unsorted | join(" ")' 2>&1
}

OURS="trigger.share.screen trigger.share.screen.control trigger.share.screen.extend trigger.share.screen.present"

round_trip() {
  local name="$1" before="$2"

  cp "$MENU" "$WORK/original"
  kit install.sh >/dev/null
  assert_equal "$name: the menu reads, with the rows added" "$(rows)" "${before:+$before }$OURS"
  kit install.sh >/dev/null
  assert_equal "$name: installing twice adds them once" "$(grep -c 'trigger.share.screen.control' "$MENU")" "1"
  kit uninstall.sh >/dev/null
  if cmp -s "$MENU" "$WORK/original"; then
    pass "$name: uninstall gives the file back byte for byte"
  else
    fail "$name: uninstall gives the file back byte for byte" "$(diff "$WORK/original" "$MENU" | head -n 5)"
  fi
  rm -f "$MENU".bak.*
}

cat >"$MENU" <<'MENU'
{
  // Extend the Omarchy menu.
  // "personal": {"icon":"x","label":"Personal"},

  "personal.notes": {
    "icon": "n",
    "label": "Notes",
    "action": "notes https://example.org/a,b"
  }
}
MENU
round_trip "a last row without a comma" "personal.notes"

cat >"$MENU" <<'MENU'
{
  "personal": {"icon":"x","label":"Personal"},
  "personal.notes": {"icon":"n","label":"Notes","action":"notes"},
  // more to come
}
MENU
round_trip "a last row with a comma" "personal personal.notes"

printf '{\n  // nothing yet\n}' >"$MENU"
round_trip "no rows and no final newline" ""

cat >"$MENU" <<'MENU'
{
  "personal.notes": {"icon":"n","label":"Notes","action":"notes"}
}
MENU
kit install.sh >/dev/null
assert_equal "the file as it was is kept beside it" "$(cat "$MENU".bak.* | jq -r 'keys | join(" ")')" "personal.notes"
action=$(sed -E '/^[[:space:]]*\/\//d' "$MENU" | sed -Ez 's/,([[:space:]]*[]}])/\1/g' | jq -r '."trigger.share.screen.control".action')
assert_equal "a row runs the installed command by its full path" "$action" "$BIN/omarchy-screen-control"
checked=$(sed -E '/^[[:space:]]*\/\//d' "$MENU" | sed -Ez 's/,([[:space:]]*[]}])/\1/g' | jq -r '."trigger.share.screen.extend".checked')
assert_equal "a row that toggles is ticked while its mode runs" "$checked" "systemctl --user is-active --quiet 'omarchy-screen-extend-*.service'"
installed=$(cd "$BIN" && ls | tr '\n' ' ')
assert_equal "the commands are installed" "$installed" \
  "omarchy-screen omarchy-screen-check omarchy-screen-control omarchy-screen-extend omarchy-screen-machines omarchy-screen-present omarchy-screen-relay "
assert_equal "the installed command runs" "$("$BIN/omarchy-screen-extend" --help)" "Usage: omarchy-screen-extend [machine] [--stop]"

kit uninstall.sh --dry-run >/dev/null
assert_equal "uninstall --dry-run leaves the rows" "$(grep -c 'trigger.share.screen.control' "$MENU")" "1"
assert_equal "and the commands" "$(cd "$BIN" && ls | tr '\n' ' ')" "$installed"

kit uninstall.sh >/dev/null
assert_equal "uninstall removes the commands" "$(ls -A "$BIN")" ""
rm -f "$MENU" "$MENU".bak.*

kit install.sh --dry-run >/dev/null
assert_equal "install --dry-run writes nothing" "$(ls -A "$BIN" 2>/dev/null)$(ls "$MENU" 2>/dev/null)" ""

kit install.sh >/dev/null
assert_equal "a missing menu file is created with the rows" "$(rows)" "$OURS"
kit uninstall.sh >/dev/null
assert_equal "and removed again when nothing else is in it" "$(ls "$MENU" 2>/dev/null)" ""

kit install.sh >/dev/null
sed -i 's|^}$|  "personal.notes": {"icon":"n","label":"Notes","action":"notes"}\n}|' "$MENU"
kit uninstall.sh >/dev/null
assert_equal "a created file that gained rows is kept" "$(rows)" "personal.notes"
rm -f "$MENU"

printf '{"personal.notes": {"icon":"n","label":"Notes","action":"notes"}}\n' >"$MENU"
cp "$MENU" "$WORK/original"
out=$(kit install.sh)
assert_equal "a file it cannot place the rows in fails" "$?" "1"
cmp -s "$MENU" "$WORK/original"
assert_equal "and is left as it was" "$?" "0"
assert_contains "with the rows to add by hand" "$out" "trigger.share.screen.control"
kit uninstall.sh >/dev/null
rm -f "$MENU"

cat >"$MENU" <<'MENU'
{
  "personal": {"icon":"x","label":"Personal"}
}
MENU
kit install.sh >/dev/null
sed -i 's|^}$|  "personal.notes": {"icon":"n","label":"Notes","action":"notes"}\n}|' "$MENU"
kit uninstall.sh >/dev/null
assert_equal "rows added below the block still read after uninstall" "$(rows)" "personal personal.notes"
rm -f "$MENU" "$MENU".bak.*

printf '{\n  // >>> omarchy-screen-share: half a block\n  "personal.notes": {"icon":"n","label":"Notes","action":"notes"}\n}\n' >"$MENU"
cp "$MENU" "$WORK/original"
kit uninstall.sh >/dev/null
cmp -s "$MENU" "$WORK/original"
assert_equal "a lone marker is not cut from" "$?" "0"
rm -f "$MENU"

touch "$WORK/omarchy/bin/omarchy-screen-control"
chmod +x "$WORK/omarchy/bin/omarchy-screen-control"
out=$(kit install.sh)
assert_equal "nothing is installed once Omarchy ships the commands" "$?/$(ls -A "$BIN" 2>/dev/null)" "1/"
assert_contains "and the reason is given" "$out" "Omarchy ships these commands now"

finish
