#!/bin/bash
# Flutter for this branch (iOS 12): 3.32.8, the last one that runs on it, with
# Swift packages on (as an environment setting: the other Flutter on this Mac
# keeps its own).
#
#   tool/flutter12.sh build ios --release
#
# PD_FLUTTER12 = where that Flutter is; else ../../tools/flutter-3.32.8.
here="$(cd "$(dirname "$0")/.." && pwd)"
f="${PD_FLUTTER12:-$here/../../tools/flutter-3.32.8}/bin/flutter"
[[ -x "$f" ]] || { echo "Flutter 3.32.8 is not at $f (set PD_FLUTTER12)"; exit 1; }
export FLUTTER_SWIFT_PACKAGE_MANAGER=true
exec "$f" "$@"
