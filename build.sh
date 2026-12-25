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
mkdir -p .build
work=$(mktemp -d "$PWD/.build/package.XXXXXX")
app="$work/Touchpad Pro.app"
identity=${DEVELOPER_ID:--}
if [[ -n "${NOTARY_PROFILE:-}" && "$identity" == - ]]; then
    echo "Set DEVELOPER_ID for notarization" >&2
    exit 2
fi
if [[ "${APPCAST:-0}" == 1 && ( "${UPDATES:-0}" != 1 || "${1:-}" != --dmg ) ]]; then
    echo "Use UPDATES=1 APPCAST=1 ./build.sh --dmg" >&2
    exit 2
fi
extra=()
if [[ "${UPDATES:-0}" == 1 ]]; then
    sdk="$PWD/.build/sparkle"
    mkdir -p "$sdk"
    if [[ ! -f "$sdk/archive" ]]; then
        curl -fLsS https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-2.11.1.tar.xz -o "$work/archive"
        mv "$work/archive" "$sdk/archive"
    fi
    echo "d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98  $sdk/archive" | shasum -a 256 -c -
    tar xf "$sdk/archive" -C "$sdk"
    extra=(-D RELEASE_UPDATES -F "$sdk" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
fi
mkdir -p .build "$app/Contents/MacOS" "$app/Contents/Resources"
clang -target arm64-apple-macosx15.0 -O2 -c Sources/Input.c -o .build/input.o
swiftc ${extra[@]+"${extra[@]}"} -target arm64-apple-macosx15.0 -O -whole-module-optimization -import-objc-header Sources/Input.h Sources/*.swift .build/input.o -o .build/TouchpadPro
DMG_BACKGROUND="$work/background.png" APP_BUNDLE="$app" swift Resources/Icon.swift
cp Resources/Profiles.json "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/"
sign() {
    if [[ "$identity" == - ]]; then
        codesign --force --sign - "$1"
    else
        codesign --force --timestamp --options runtime --sign "$identity" "$1"
    fi
}
if [[ "${UPDATES:-0}" == 1 ]]; then
    framework="$app/Contents/Frameworks/Sparkle.framework"
    mkdir -p "$app/Contents/Frameworks"
    ditto "$sdk/Sparkle.framework" "$framework"
    cp "$sdk/LICENSE" "$app/Contents/Resources/Sparkle-License.txt"
    feed="${APPCAST_URL:-https://raw.githubusercontent.com/diax2x/Touchpad-pro/main/docs/appcast.xml}"
    [[ "$feed" == https://* ]] || exit 2
    plutil -insert SUFeedURL -string "$feed" "$app/Contents/Info.plist"
    key="${SPARKLE_PUBLIC_KEY:-jLB8v0IdUuYedFdVyvBkCMf9gmgSHro2NhkB4jB4f14=}"
    plutil -insert SUPublicEDKey -string "$key" "$app/Contents/Info.plist"
    plutil -insert SUEnableAutomaticChecks -bool NO "$app/Contents/Info.plist"
    if [[ "$identity" != - ]]; then
        for item in "$framework"/Versions/B/XPCServices/*.xpc "$framework"/Versions/B/{Autoupdate,Updater.app} "$framework"; do
            sign "$item"
        done
    fi
fi
mv .build/TouchpadPro "$app/Contents/MacOS/"
if [[ "$identity" == - ]]; then
    sign "$app"
else
    # Hardened Runtime requires Apple Events for Music and Spotify.
    plutil -create xml1 "$work/automation.plist"
    /usr/libexec/PlistBuddy -c 'Add :com.apple.security.automation.apple-events bool true' "$work/automation.plist"
    codesign --force --timestamp --options runtime --entitlements "$work/automation.plist" --sign "$identity" "$app"
fi
codesign --verify --deep --strict "$app"
notarize() {
    xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$2"
    xcrun stapler validate "$2"
}
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    ditto -c -k --keepParent "$app" "$work/app.zip"
    notarize "$work/app.zip" "$app"
fi
if [[ -e "Touchpad Pro.app" ]]; then mv "Touchpad Pro.app" "$work/previous.app"; fi
mv "$app" .
app="Touchpad Pro.app"
[[ "${1:-}" == --dmg ]] || exit 0
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
file="Touchpad-Pro-$version-arm64.dmg"
if [[ ! -d .build/dmgtools/ds_store ]]; then
    python3 -m pip install --target .build/dmgtools ds_store==1.3.1 mac_alias==2.2.2
fi
mount="$work/volume"
hdiutil create -size 64m -fs HFS+ -volname "Touchpad Pro" "$work/rw.dmg"
hdiutil attach -nobrowse -mountpoint "$mount" "$work/rw.dmg"
trap 'hdiutil detach "$mount"' EXIT
ditto "$app" "$mount/$app"
ln -s /Applications "$mount/Applications"
cp LICENSE "$mount/.LICENSE"
mkdir "$mount/.background"
cp "$work/background.png" "$mount/.background/install.png"
PYTHONPATH=.build/dmgtools python3 - "$mount" <<'PYTHON'
from ds_store import DSStore
from mac_alias import Alias
import sys
root = sys.argv[1]
picture = Alias.for_file(root + '/.background/install.png').to_bytes()
with DSStore.open(root + '/.DS_Store', 'w+') as db:
    db['.']['vSrn'] = ('long', 1)
    db['.']['vstl'] = ('type', b'icnv')
    db['.']['bwsp'] = dict(WindowBounds='{{180, 160}, {640, 416}}', ShowToolbar=False,
        ShowSidebar=False, ShowStatusBar=False, ShowPathbar=False, ShowTabView=False)
    db['.']['icvp'] = dict(backgroundType=2, backgroundImageAlias=picture, iconSize=100.0,
        textSize=13.0, arrangeBy='none', showIconPreview=True, showItemInfo=False,
        labelOnBottom=True, viewOptionsVersion=1, gridSpacing=100.0, gridOffsetX=0.0, gridOffsetY=0.0)
    db['Touchpad Pro.app']['Iloc'] = (150, 193)
    db['Applications']['Iloc'] = (490, 193)
PYTHON
hdiutil detach "$mount"
trap - EXIT
hdiutil convert "$work/rw.dmg" -format UDZO -o "$work/$file"
if [[ "$identity" != - ]]; then codesign --timestamp --sign "$identity" "$work/$file"; fi
if [[ -n "${NOTARY_PROFILE:-}" ]]; then notarize "$work/$file" "$work/$file"; fi
hdiutil verify "$work/$file"
mv "$work/$file" .
shasum -a 256 "$file"
if [[ "${APPCAST:-0}" == 1 ]]; then
    account="${SPARKLE_ACCOUNT:-io.github.touchpadpro.TouchpadPro}"
    [[ "$("$sdk/bin/generate_keys" --account "$account" -p)" == "$key" ]]
    mkdir "$work/feed"
    ln "$file" "$work/feed/"
    "$sdk/bin/generate_appcast" --account "$account" --download-url-prefix "https://github.com/diax2x/Touchpad-pro/releases/download/v$version/" "$work/feed"
    cp "$work/feed/appcast.xml" .build/appcast.xml
fi
