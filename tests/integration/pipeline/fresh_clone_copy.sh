#!/usr/bin/env bash
# Test helper for fresh_clone_import_test.gd (core-rebuild story 041): copies <path...> from <repo> into a new
# <dest> without any .godot folder or *.track.res file, i.e. a clean project as a fresh clone has it.
# Usage: fresh_clone_copy.sh <dest> <repo> <path...>. Exit 0 copied, 1 failed, 2 bad usage or <dest> exists.
set -euo pipefail
[ $# -ge 3 ] || { echo "usage: fresh_clone_copy.sh <dest> <repo> <path...>"; exit 2; }
u() { if command -v cygpath > /dev/null 2>&1; then cygpath -u "$1"; else printf '%s' "$1"; fi; }
DEST=$(u "$1"); REPO=$(u "$2"); shift 2
[ ! -e "$DEST" ] || { echo "fresh_clone_copy: $DEST exists"; exit 2; }
mkdir -p "$DEST"
cd "$REPO"
tar -cf - --exclude='*.track.res' --exclude='.godot' "$@" | (cd "$DEST" && tar -xf -)
echo "fresh_clone_copy: copied $* into $DEST"
