#!/bin/bash
# REL-2: compile the PdIosCore block of the iOS AppDelegate.swift for the Mac
# and check it (seal format, permission answers, fixed answers, capabilities),
# then cross-check the sealed format against Android's javax.crypto calls.
#
#   test/ios/swift/run_core_test.sh [path/to/AppDelegate.swift]
#
# Default Swift file: ios/Runner/AppDelegate.swift once it has the PdIosCore
# block (after integration), else native_wip/W7-B/ios/Runner/AppDelegate.swift.
# Scratch files go to <project>/../wip-check-W7-B/swiftcore (not /tmp) and are
# removed at the end. Needs xcrun swiftc; the Java cross-check runs when a JDK
# 17+ is found (skipped otherwise, with a note).
set -euo pipefail
export LC_ALL=en_US.UTF-8 LANG=en_US.UTF-8

here="$(cd "$(dirname "$0")" && pwd)"
proj="$(cd "$here/../../.." && pwd)"
swift_file="${1:-}"
if [[ -z "$swift_file" ]]; then
  if grep -q "BEGIN PdIosCore" "$proj/ios/Runner/AppDelegate.swift" 2>/dev/null; then
    swift_file="$proj/ios/Runner/AppDelegate.swift"
  else
    swift_file="$proj/native_wip/W7-B/ios/Runner/AppDelegate.swift"
  fi
fi
echo "swift: $swift_file"

work="$(cd "$proj/.." && pwd)/wip-check-W7-B/swiftcore"
rm -rf "$work"
mkdir -p "$work"
trap 'rm -rf "$work"; rmdir "$(dirname "$work")" 2>/dev/null || true' EXIT

# The block between the markers, plus the imports it needs.
{
  echo "import CommonCrypto"
  echo "import CryptoKit"
  echo "import Foundation"
  echo "import Security"
  sed -n '/MARK: - BEGIN PdIosCore/,/MARK: - END PdIosCore/p' "$swift_file"
} > "$work/core.swift"
if ! grep -q "enum PdIosPolicy" "$work/core.swift"; then
  echo "FAIL no PdIosCore block in $swift_file"
  exit 1
fi
if grep -nE '^import (Flutter|UIKit)|FlutterMethodCall|UIApplication' "$work/core.swift"; then
  echo "FAIL PdIosCore must stay free of Flutter / UIKit"
  exit 1
fi

# Top-level code is only allowed in a file named main.swift.
cp "$here/core_main.swift" "$work/main.swift"
xcrun swiftc -swift-version 5 -o "$work/core_test" "$work/core.swift" "$work/main.swift"
"$work/core_test" selftest

# Cross-check with Android's format.
java=""
for j in "${JAVA_HOME:-}/bin/java" /opt/homebrew/opt/openjdk@21/bin/java /opt/homebrew/opt/openjdk@17/bin/java /opt/homebrew/opt/openjdk/bin/java; do
  if [[ -x "$j" ]] && "$j" -version >/dev/null 2>&1; then java="$j"; break; fi
done
if [[ -z "$java" ]]; then
  echo "skip java cross-check (no JDK found)"
  exit 0
fi
jrun() { "$java" -Dfile.encoding=UTF-8 -Dstdout.encoding=UTF-8 -Dsun.jnu.encoding=UTF-8 "$here/GcmInterop.java" "$@"; }

key="000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"
bad="ff0102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"
n=0
for plain in "pdt_live_token_0123456789" "x" "tökén ✓"; do
  boxed="$("$work/core_test" seal "$key" "$plain")"
  got="$(jrun unseal "$key" "$boxed")"
  [[ "$got" == "$plain" ]] || { echo "FAIL swift seal -> android unseal: '$got' != '$plain'"; exit 1; }
  got="$(jrun unseal "$bad" "$boxed")"
  [[ "$got" == "<nil>" ]] || { echo "FAIL android unseal with another key should fail"; exit 1; }
  boxed="$(jrun seal "$key" "$plain")"
  got="$("$work/core_test" unseal "$key" "$boxed")"
  [[ "$got" == "$plain" ]] || { echo "FAIL android seal -> swift unseal: '$got' != '$plain'"; exit 1; }
  got="$("$work/core_test" unseal "$bad" "$boxed")"
  [[ "$got" == "<nil>" ]] || { echo "FAIL swift unseal with another key should fail"; exit 1; }
  n=$((n + 4))
done
echo "ok $n interop checks (swift <-> android javax.crypto)"
