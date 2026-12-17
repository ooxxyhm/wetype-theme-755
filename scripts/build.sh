#!/usr/bin/env bash
set -euo pipefail

cd "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
mkdir -p dist

common=(Sources/WTTheme.m Sources/WTThemeModel.m Sources/WTCaptionFont.m Sources/WTAppGroupCompatibility.m Sources/WTAppGroupResolver.m Sources/WTSharedStorage.m Sources/WTDiagnostics.m
        Sources/WTKeyLayout.m Sources/WTKeyLayoutModel.m Sources/WTShuangpinHint.m)
appearance=(Sources/WTAssetStore.m Sources/WTAppearanceDefaults.m Sources/WTAssets.m Sources/WTSound.m Sources/WTNativeDiagnostics.m Sources/WTNativeSettingsFile.m Sources/WTSettingsFileTrace.m)
app=(Sources/WTBackupArchive.m Sources/WTAssetSettings.m Sources/WTBackup.m Sources/WTColorSettings.m Sources/WTContentSettings.m
     Sources/WTDetails.m Sources/WTElementSettings.m Sources/WTSettings.m Sources/WTKeyLayoutSettings.m Sources/WTKeyAppearancePreview.m)
keyboard=(Sources/WTKeyboard.m Sources/WTKeyLayoutEditor.m)
libraries=()

build_theme() {
  local name="$1" target="$2"
  shift 2
  local output="dist/$name.dylib"
  xcrun --sdk iphoneos clang \
    -target arm64-apple-ios15.1 -isysroot "$sdk" -fobjc-arc -fapplication-extension \
    -Wall -Wextra -Werror=return-type -O2 -dynamiclib \
    "-DWT_TARGET=$target" "-Wl,-install_name,@rpath/$name.dylib" \
    -framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics \
    -framework CoreText -framework ImageIO -framework UniformTypeIdentifiers -framework AudioToolbox \
    "${common[@]}" "$@" -o "$output"

  xcrun lipo "$output" -verify_arch arm64
  xcrun otool -hv "$output" | grep -q DYLIB
  xcrun otool -D "$output" | grep -Fxq "@rpath/$name.dylib"
  libraries+=("$name.dylib")
}

build_theme WeTypeTheme WT_TARGET_APP "${appearance[@]}" "${app[@]}"
build_theme WeTypeTheme-Keyboard WT_TARGET_KEYBOARD "${appearance[@]}" "${keyboard[@]}"
build_theme WeTypeTheme-Universal WT_TARGET_UNIVERSAL "${appearance[@]}" "${app[@]}" "${keyboard[@]}"
build_theme WeTypeTheme-Share WT_TARGET_SHARE
build_theme WeTypeTheme-Action WT_TARGET_ACTION
build_theme WeTypeTheme-Widget WT_TARGET_WIDGET
build_theme WeTypeTheme-VoiceWidget WT_TARGET_VOICE_WIDGET
(cd dist && shasum -a 256 "${libraries[@]}" > SHA256.txt)
