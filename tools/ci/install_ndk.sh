#!/usr/bin/env bash
# Installs the Android NDK version that this Flutter version builds with.
# Gradle would download it on its own, but only once: a broken download failed the build of release v1.0.1.
set -euo pipefail
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:?ANDROID_HOME is not set}}"
FLUTTER_ROOT="$(dirname "$(dirname "$(readlink -f "$(command -v flutter)")")")"
NDK=$(grep -rhoE 'ndkVersion[^"]*"[0-9.]+"' "$FLUTTER_ROOT/packages/flutter_tools/gradle/src/main/" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)
[ -n "$NDK" ] || { echo "::warning::NDK version of this Flutter not found, leaving the download to Gradle"; exit 0; }
DIR="$SDK/ndk/$NDK"
for try in 1 2 3; do
  if [ -f "$DIR/source.properties" ]; then echo "NDK $NDK is ready"; exit 0; fi
  rm -rf "$DIR"  # what a broken download leaves behind
  "$SDK/cmdline-tools/latest/bin/sdkmanager" --install "ndk;$NDK" < <(yes) >/dev/null || echo "::warning::NDK download $try failed"
  [ -f "$DIR/source.properties" ] || sleep $((try * 15))
done
[ -f "$DIR/source.properties" ] || { echo "::error::NDK $NDK could not be downloaded"; exit 1; }
