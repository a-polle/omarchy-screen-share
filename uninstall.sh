#!/bin/bash

# Take out exactly what install.sh put in: the commands in ~/.local/bin and the
# marked rows in the Omarchy menu file. --dry-run says what would go.

exec "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")/install.sh" --invoked-as-uninstall "$@"
