#!/bin/bash

# install.sh and uninstall.sh: the commands, and the rows in the menu file.

source "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")/lib.sh"

BIN="$WORK/home/.local/bin"
MENU="$WORK/home/.config/omarchy/extensions/omarchy-menu.jsonc"
APPS="$WORK/home/.local/share/applications"
ENTRY="$APPS/omarchy-screen-control.desktop"
mkdir -p "$(dirname -- "$MENU")" "$WORK/omarchy/bin"

stub systemctl <<'STUB'
exit 0
STUB

kit() {
  PATH="$STUBS:$PATH" HOME="$WORK/home" OMARCHY_PATH="$WORK/omarchy" OMARCHY_SCREEN_APPS_DIR="$APPS" \
    OMARCHY_SCREEN_BIN_DIR="$BIN" OMARCHY_SCREEN_MENU_FILE="$MENU" "$KIT_DIR/$1" "${@:2}" 2>&1
}

# A key of the launcher entry, as written.
entry_key() {
  sed -n "s/^$1=//p" "$ENTRY"
}

# The rows as the Omarchy menu reads the file.
rows() {
  sed -E '/^[[:space:]]*\/\//d' "$MENU" | sed -Ez 's/,([[:space:]]*[]}])/\1/g' | jq -r 'keys_unsorted | join(" ")' 2>&1
}

OURS="trigger.share.screen-share trigger.share.screen-share.control trigger.share.screen-share.extend trigger.share.screen-share.present"

round_trip() {
  local name="$1" before="$2"

  cp "$MENU" "$WORK/original"
  kit install.sh >/dev/null
  assert_equal "$name: the menu reads, with the rows added" "$(rows)" "${before:+$before }$OURS"
  kit install.sh >/dev/null
  assert_equal "$name: installing twice adds them once" "$(grep -c 'trigger.share.screen-share.control' "$MENU")" "1"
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
action=$(sed -E '/^[[:space:]]*\/\//d' "$MENU" | sed -Ez 's/,([[:space:]]*[]}])/\1/g' | jq -r '."trigger.share.screen-share.control".action')
assert_equal "a row runs the installed command by its full path" "$action" "$BIN/omarchy-screen-control"
checked=$(sed -E '/^[[:space:]]*\/\//d' "$MENU" | sed -Ez 's/,([[:space:]]*[]}])/\1/g' | jq -r '."trigger.share.screen-share.extend".checked')
assert_equal "a row that toggles is ticked while its mode runs" "$checked" "systemctl --user is-active --quiet 'omarchy-screen-extend-*.service'"
installed=$(cd "$BIN" && printf '%s ' *)
assert_equal "the commands are installed" "$installed" \
  "omarchy-screen omarchy-screen-check omarchy-screen-control omarchy-screen-extend omarchy-screen-machines omarchy-screen-present omarchy-screen-relay "
assert_equal "the installed command runs" "$("$BIN/omarchy-screen-extend" --help)" "Usage: omarchy-screen-extend [machine] [--stop]"
assert_equal "Screen Control is in the app launcher" "$(entry_key Name)" "Screen Control"
assert_equal "and opens the picker by the command's full path" "$(entry_key Exec)" "$BIN/omarchy-screen-control"
assert_equal "and anyone may read it" "$(stat -c %a "$ENTRY")" "644"
if command -v desktop-file-validate >/dev/null 2>&1; then
  out=$(desktop-file-validate "$ENTRY" 2>&1)
  assert_equal "and it is a valid desktop entry" "$?/$out" "0/"
fi
out=$(kit install.sh)
assert_contains "installing again leaves it as it is" "$out" "Screen Control is already in the app launcher"

kit uninstall.sh --dry-run >/dev/null
assert_equal "uninstall --dry-run leaves the rows" "$(grep -c 'trigger.share.screen-share.control' "$MENU")" "1"
assert_equal "and the commands" "$(cd "$BIN" && printf '%s ' *)" "$installed"
assert_equal "and the launcher entry" "$(ls "$ENTRY" 2>/dev/null)" "$ENTRY"

kit uninstall.sh >/dev/null
assert_equal "uninstall removes the commands" "$(ls -A "$BIN")" ""
assert_equal "and the launcher entry" "$(ls -A "$APPS")" ""
rm -f "$MENU" "$MENU".bak.*

kit install.sh --dry-run >/dev/null
assert_equal "install --dry-run writes nothing" "$(ls -A "$BIN" 2>/dev/null)$(ls "$MENU" 2>/dev/null)$(ls -A "$APPS" 2>/dev/null)" ""

# Created menu file: re-installing is idempotent (no backup, note preserved) and uninstall removes it.
kit install.sh >/dev/null
assert_equal "a missing menu file is created with the rows" "$(rows)" "$OURS"
kit install.sh >/dev/null
assert_equal "re-installing a created menu file makes no backup" "$(ls "$MENU".bak.* 2>/dev/null)" ""
kit uninstall.sh >/dev/null
assert_equal "and uninstall still removes it when nothing else is in it" "$(ls "$MENU" 2>/dev/null)" ""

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
assert_contains "with the rows to add by hand" "$out" "trigger.share.screen-share.control"
kit uninstall.sh >/dev/null
rm -f "$MENU"

# Rows added below the block: both re-installing and uninstalling keep valid JSONC.
cat >"$MENU" <<'MENU'
{
  "personal": {"icon":"x","label":"Personal"}
}
MENU
kit install.sh >/dev/null
sed -i 's|^}$|  "personal.notes": {"icon":"n","label":"Notes","action":"notes"}\n}|' "$MENU"
kit install.sh >/dev/null
assert_equal "re-installing with rows added below the block succeeds" "$?" "0"
assert_equal "and keeps all rows readable" "$(rows)" "personal personal.notes $OURS"
kit uninstall.sh >/dev/null
assert_equal "rows added below the block still read after uninstall" "$(rows)" "personal personal.notes"
rm -f "$MENU" "$MENU".bak.*

# Lone marker: error is printed, file is untouched, commands are still removed.
kit install.sh >/dev/null
printf '{\n  // >>> omarchy-screen-share: half a block\n  "personal.notes": {"icon":"n","label":"Notes","action":"notes"}\n}\n' >"$MENU"
cp "$MENU" "$WORK/original"
out=$(kit uninstall.sh)
assert_equal "a lone marker fails with exit 1" "$?" "1"
assert_contains "and prints its error message" "$out" "not a whole block"
cmp -s "$MENU" "$WORK/original"
assert_equal "a lone marker is not cut from" "$?" "0"
assert_equal "and uninstall still removes the commands" "$(ls -A "$BIN")" ""
rm -f "$MENU"

# BIN_DIR with spaces is shell-quoted in the menu action.
SPACE_BIN="$WORK/bin with spaces"
PATH="$STUBS:$PATH" HOME="$WORK/home" OMARCHY_PATH="$WORK/omarchy" OMARCHY_SCREEN_APPS_DIR="$APPS" \
  OMARCHY_SCREEN_BIN_DIR="$SPACE_BIN" OMARCHY_SCREEN_MENU_FILE="$MENU" "$KIT_DIR/install.sh" >/dev/null
action=$(sed -E '/^[[:space:]]*\/\//d' "$MENU" | sed -Ez 's/,([[:space:]]*[]}])/\1/g' | jq -r '."trigger.share.screen-share.control".action')
assert_contains "a bin dir with spaces is shell-quoted in action" "$action" 'bin\ with\ spaces/omarchy-screen-control'
assert_equal "and quoted in the launcher entry" "$(entry_key Exec)" "\"$SPACE_BIN/omarchy-screen-control\""
PATH="$STUBS:$PATH" HOME="$WORK/home" OMARCHY_PATH="$WORK/omarchy" OMARCHY_SCREEN_APPS_DIR="$APPS" \
  OMARCHY_SCREEN_BIN_DIR="$SPACE_BIN" OMARCHY_SCREEN_MENU_FILE="$MENU" "$KIT_DIR/uninstall.sh" >/dev/null
rm -rf "$SPACE_BIN" "$MENU"

# Exec reads the file's own escapes first, then its quoting: \ takes four
# backslashes, " ` $ take two, and % is doubled.
ODD_BIN="$WORK/a\"b\`c\$d%e\\f"
PATH="$STUBS:$PATH" HOME="$WORK/home" OMARCHY_PATH="$WORK/omarchy" OMARCHY_SCREEN_APPS_DIR="$APPS" \
  OMARCHY_SCREEN_BIN_DIR="$ODD_BIN" OMARCHY_SCREEN_MENU_FILE="$MENU" "$KIT_DIR/install.sh" >/dev/null
assert_equal "characters Exec treats as special are escaped" "$(entry_key Exec)" \
  "\"$WORK/a\\\\\"b\\\\\`c\\\\\$d%%e\\\\\\\\f/omarchy-screen-control\""
PATH="$STUBS:$PATH" HOME="$WORK/home" OMARCHY_PATH="$WORK/omarchy" OMARCHY_SCREEN_APPS_DIR="$APPS" \
  OMARCHY_SCREEN_BIN_DIR="$ODD_BIN" OMARCHY_SCREEN_MENU_FILE="$MENU" "$KIT_DIR/uninstall.sh" >/dev/null
rm -rf "$ODD_BIN" "$MENU"

# A launcher entry of the same name that is not the kit's is never taken.
mkdir -p "$APPS"
printf '[Desktop Entry]\nType=Application\nName=Mine\nExec=mine\n' >"$ENTRY"
cp "$ENTRY" "$WORK/original"
out=$(kit install.sh)
assert_equal "another launcher entry of that name does not fail the install" "$?" "0"
assert_contains "and is named" "$out" "is not this kit's"
cmp -s "$ENTRY" "$WORK/original"
assert_equal "and is left as it was" "$?" "0"
kit uninstall.sh >/dev/null
cmp -s "$ENTRY" "$WORK/original"
assert_equal "and uninstall leaves it too" "$?" "0"
rm -rf "$APPS" "$MENU" "$MENU".bak.*

# A launcher entry that cannot be written fails the install, but the commands
# and menu rows it put in stay and work.
mkdir -p "$(dirname -- "$APPS")"
touch "$APPS"
out=$(kit install.sh)
assert_equal "a launcher entry that cannot be written fails the install" "$?" "1"
assert_lacks "without saying it is done" "$out" "Done."
assert_equal "and keeps the commands and menu rows" "$(ls "$BIN/omarchy-screen-control" 2>/dev/null)/$(rows)" "$BIN/omarchy-screen-control/$OURS"
kit uninstall.sh >/dev/null
assert_equal "which uninstall still removes" "$(ls -A "$BIN")/$(ls "$MENU" 2>/dev/null)" "/"
rm -f "$APPS"

# uninstall.sh flags.
out=$(kit uninstall.sh --help)
assert_equal "uninstall --help exits 0" "$?" "0"
assert_contains "uninstall --help names uninstall.sh" "$out" "Usage: uninstall.sh"
kit uninstall.sh --check >/dev/null
assert_equal "uninstall --check is refused" "$?" "2"

# Omarchy ships its own Trigger > Share > Screen rows. The menu merges a user
# row into a shipped one with the same id, so the kit's rows have ids of their
# own, and their guard hides only them once Omarchy has the commands.
UPSTREAM="trigger.share.screen trigger.share.screen.control trigger.share.screen.extend trigger.share.screen.present"
kit install.sh >/dev/null
shared=""
for id in $(rows); do
  [[ " $UPSTREAM " == *" $id "* ]] && shared+="$id "
done
assert_equal "no row shares an id with Omarchy's own" "$shared" ""
guards=$(sed -E '/^[[:space:]]*\/\//d' "$MENU" | sed -Ez 's/,([[:space:]]*[]}])/\1/g' | jq -r '.[].when' | sort -u)
assert_equal "every row carries the same guard" "$(wc -l <<<"$guards")" "1"
OMARCHY_PATH="$WORK/omarchy" bash -c "$guards"
assert_equal "the rows show while Omarchy lacks the commands" "$?" "0"
mkdir -p "$WORK/shipped/bin"
touch "$WORK/shipped/bin/omarchy-screen-control"
chmod +x "$WORK/shipped/bin/omarchy-screen-control"
OMARCHY_PATH="$WORK/shipped" bash -c "$guards"
assert_equal "and step aside once it ships them" "$?" "1"
kit uninstall.sh >/dev/null
rm -f "$MENU" "$MENU".bak.*

touch "$WORK/omarchy/bin/omarchy-screen-control"
chmod +x "$WORK/omarchy/bin/omarchy-screen-control"
out=$(kit install.sh)
assert_equal "nothing is installed once Omarchy ships the commands" "$?/$(ls -A "$BIN" 2>/dev/null)$(ls -A "$APPS" 2>/dev/null)" "1/"
assert_contains "and the reason is given" "$out" "Omarchy ships these commands now"

finish
