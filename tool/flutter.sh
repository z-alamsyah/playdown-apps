#!/bin/bash
# Flutter for this branch: 3.50.4 (iOS 15+, Android 7.0+), with Swift packages
# on (as an environment setting: the other Flutters on this Mac keep their own).
#
#   tool/flutter.sh build ios --release
#
# PD_FLUTTER = where that Flutter is; else tools/flutter-3.50.4 beside the
# checkout, or one folder up (a worktree).
# PD_JDK = a JDK 21 for the Android build (the lint of AGP 9.3 needs it); else
# tools/jdk-21, and without that the one Flutter is set to.
here="$(cd "$(dirname "$0")/.." && pwd)"
tools="$here/../tools"; [[ -d "$tools/flutter-3.50.4" ]] || tools="$here/../../tools"
f="${PD_FLUTTER:-$tools/flutter-3.50.4}/bin/flutter"
[[ -x "$f" ]] || { echo "Flutter 3.50.4 is not at $f (set PD_FLUTTER)"; exit 1; }
export FLUTTER_SWIFT_PACKAGE_MANAGER=true
j="${PD_JDK:-$tools/jdk-21/Contents/Home}"
[[ -x "$j/bin/java" ]] && export GRADLE_OPTS="${GRADLE_OPTS:-} -Dorg.gradle.java.home=$(cd "$j" && pwd)"
exec "$f" "$@"
