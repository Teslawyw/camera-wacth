#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$here/bin"
swiftc -O -parse-as-library "$here/scripts/capture.swift" -o "$here/bin/qtake-capture"
swiftc -O -parse-as-library "$here/scripts/ocr.swift" -o "$here/bin/qtake-ocr"
chmod +x "$here/scripts/qtake-watch.py" "$here/bin/qtake-capture" "$here/bin/qtake-ocr"
echo "QTAKE Monitor Watch helpers built in $here/bin"
