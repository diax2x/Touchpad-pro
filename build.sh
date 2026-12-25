#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ -z "${DEVELOPER_DIR:-}" && -x /Library/Developer/CommandLineTools/usr/bin/swiftc ]]; then
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
fi
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
export MACOSX_DEPLOYMENT_TARGET=15.0

case "${1:-}" in
    ""|--dmg) ;;
    *) echo "Usage: ./build.sh [--dmg]" >&2; exit 2 ;;
esac
app="Touchpad Pro.app"
extra=()
if [[ -n "${SPARKLE_FRAMEWORK:-}" ]]; then
    : "${APPCAST_URL:?Provide your HTTPS appcast URL}" "${SPARKLE_PUBLIC_KEY:?Provide the EdDSA public key}"
    [[ "$APPCAST_URL" == https://* && -d "$SPARKLE_FRAMEWORK" ]] || exit 2
    app=".build/distribution/Touchpad Pro.app"
    extra=(-D RELEASE_UPDATES -F "$(dirname "$SPARKLE_FRAMEWORK")" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
fi
mkdir -p .build "$app/Contents/MacOS" "$app/Contents/Resources"
clang -target arm64-apple-macosx15.0 -O2 -c Sources/Input.c -o .build/input.o
swiftc ${extra[@]+"${extra[@]}"} -target arm64-apple-macosx15.0 -O -whole-module-optimization -import-objc-header Sources/Input.h Sources/*.swift .build/input.o -o .build/TouchpadPro
APP_BUNDLE="$app" swift Resources/Icon.swift
cp Resources/Profiles.json "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/"
if [[ -n "${SPARKLE_FRAMEWORK:-}" ]]; then
    mkdir -p "$app/Contents/Frameworks"
    ditto "$SPARKLE_FRAMEWORK" "$app/Contents/Frameworks/Sparkle.framework"
    plutil -insert SUFeedURL -string "$APPCAST_URL" "$app/Contents/Info.plist"
    plutil -insert SUPublicEDKey -string "$SPARKLE_PUBLIC_KEY" "$app/Contents/Info.plist"
fi
mv .build/TouchpadPro "$app/Contents/MacOS/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"

if [[ "${1:-}" == --dmg ]]; then
    version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
    codesign --verify --strict "$app"
    mkdir -p .build
    stage=$(mktemp -d "$PWD/.build/package.XXXXXX")
    ditto "$app" "$stage/$app"
    ln -s /Applications "$stage/Applications"
    cp LICENSE "$stage/"
    file="Touchpad-Pro-$version-arm64.dmg"
    hdiutil create -volname 'Touchpad Pro' -format UDZO -srcfolder "$stage" "$stage.dmg"
    hdiutil verify "$stage.dmg"
    mv "$stage.dmg" "$file"
    shasum -a 256 "$file"
fi
