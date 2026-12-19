# shellcheck shell=bash
# Shared by the test files: a scratch directory, stub commands, and assertions.

# shellcheck disable=SC2034 # used by the files that source this
KIT_DIR=$(dirname -- "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")")
WORK=$(mktemp -d)
STUBS="$WORK/stubs"
LOG="$WORK/log"
mkdir -p "$STUBS" "$LOG"
trap 'rm -rf "$WORK"' EXIT

# Settings from the machine running the tests must not change what they see.
unset OMARCHY_SCREEN_VIDEO GLIFF_VIDEO OMARCHY_SCREEN_RETRIES OMARCHY_SCREEN_RETRY_SECONDS OMARCHY_SCREEN_LOW_BANDWIDTH
unset OMARCHY_SCREEN_APPS_DIR

# Nothing a test installs may reach this machine's own app launcher.
export XDG_DATA_HOME="$WORK/data"

failures=0

# stub <name> <<'BODY' : a command on the test PATH. $LOG is where stubs write
# what they were called with.
stub() {
  {
    echo "#!/bin/bash"
    cat
  } >"$STUBS/$1"
  chmod +x "$STUBS/$1"
}

pass() {
  echo "  ok    $1"
}

fail() {
  echo "  FAIL  $1"
  shift
  (( $# > 0 )) && printf '        %s\n' "$@"
  failures=$((failures + 1))
}

assert_equal() {
  if [[ $2 == "$3" ]]; then
    pass "$1"
  else
    fail "$1" "expected: $3" "     got: $2"
  fi
}

assert_contains() {
  if [[ $2 == *"$3"* ]]; then
    pass "$1"
  else
    fail "$1" "expected to find: $3" "              in: $2"
  fi
}

assert_lacks() {
  if [[ $2 != *"$3"* ]]; then
    pass "$1"
  else
    fail "$1" "expected not to find: $3" "                  in: $2"
  fi
}

finish() {
  if (( failures > 0 )); then
    echo "$failures failed"
    exit 1
  fi
}
