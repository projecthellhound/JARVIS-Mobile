#!/usr/bin/env bash
# Builds J.A.R.V.I.S. Mobile and emits a shareable dist/jarvis.apk.
#
# The Flutter and Android SDKs are not on PATH on this machine, so they are
# exported here rather than expecting the caller to have done it.
#
# Renaming is done here rather than in Gradle on purpose: the old
# applicationVariants/outputFileName hook was removed in AGP 8+, and this
# project is on AGP 9.1.
#
#   ./build_apk.sh            universal APK  -> dist/jarvis.apk  (any phone)
#   ./build_apk.sh --split    per-ABI APKs   -> dist/jarvis-<abi>.apk (smaller)
set -euo pipefail

export PATH="$PATH:${FLUTTER_HOME:-$HOME/flutter}/bin:${ANDROID_HOME:-$HOME/Android/Sdk}/platform-tools"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Android/Sdk}"

cd "$(dirname "$0")"
OUT=build/app/outputs/flutter-apk
DIST=dist
mkdir -p "$DIST"

if ! command -v flutter >/dev/null 2>&1; then
  echo "error: flutter not found. Set FLUTTER_HOME to your Flutter checkout." >&2
  exit 1
fi

if [[ "${1:-}" == "--split" ]]; then
  flutter build apk --release --split-per-abi
  for abi in arm64-v8a armeabi-v7a x86_64; do
    src="$OUT/app-$abi-release.apk"
    [[ -f "$src" ]] && cp -f "$src" "$DIST/jarvis-$abi.apk"
  done
else
  # Universal APK: one file that installs on any phone, which is what you want
  # when handing the build to someone else.
  flutter build apk --release
  cp -f "$OUT/app-release.apk" "$DIST/jarvis.apk"
fi

echo
echo "Ready to share:"
du -h "$DIST"/jarvis*.apk | sed 's/^/  /'
