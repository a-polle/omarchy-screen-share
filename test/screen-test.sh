#!/bin/bash

# omarchy-screen: top-level dispatcher and usage behavior.

source "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")/lib.sh"

SCREEN="$KIT_DIR/bin/omarchy-screen"

out=$("$SCREEN" --help 2>"$LOG/stderr")
assert_equal "--help exits 0" "$?" "0"
assert_contains "--help prints usage to stdout" "$out" "Usage: omarchy-screen <command>"
assert_equal "--help prints nothing to stderr" "$(cat "$LOG/stderr")" ""

out=$("$SCREEN" 2>"$LOG/stderr")
assert_equal "no args exits 0 with usage" "$?" "0"
assert_contains "no args prints usage" "$out" "control [machine]"

out=$("$SCREEN" bogus 2>"$LOG/stderr")
assert_equal "unknown subcommand exits 2" "$?" "2"
assert_equal "unknown subcommand prints nothing to stdout" "$out" ""
assert_contains "unknown subcommand prints usage to stderr" "$(cat "$LOG/stderr")" "Usage: omarchy-screen <command>"

out=$("$SCREEN" extend --help 2>"$LOG/stderr")
assert_equal "subcommand dispatch works" "$?/$out" "0/Usage: omarchy-screen-extend [machine] [--stop]"

finish
