#!/bin/bash
# Camera Wacth test runner.
# On a Command Line Tools-only Mac, Swift Testing.framework lives outside the
# default search path, so pass the CLT framework/runtime paths explicitly.
set -euo pipefail

cd "$(dirname "$0")/.."
CLT="$(xcode-select -p)"
TESTING_FRAMEWORKS="$CLT/Library/Developer/Frameworks"
TESTING_RUNTIME="$CLT/Library/Developer/usr/lib"

if [ -d "$TESTING_FRAMEWORKS/Testing.framework" ]; then
  swift test \
    -Xswiftc -F"$TESTING_FRAMEWORKS" \
    -Xlinker -F"$TESTING_FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$TESTING_FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$TESTING_RUNTIME"
else
  swift test
fi
