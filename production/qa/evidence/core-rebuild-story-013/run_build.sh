#!/usr/bin/env bash
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-013
while tasklist 2>/dev/null | grep -qi "Godot_v4\|scons"; do ping -n 6 127.0.0.1 >/dev/null; done
bash tools/build_native.sh > $E/build.txt 2>&1; echo "build $?" > $E/build_code.txt
