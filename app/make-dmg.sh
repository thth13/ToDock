#!/bin/zsh
# make-dmg.sh <app> <out.dmg>: a disk image with a laid-out window.
set -e
APP=${1:A}; OUT=${2:A}; HERE=${0:A:h}; NAME="ToDock"
T=$(mktemp -d); MNT=""
trap '[[ -n $MNT ]] && hdiutil detach "$MNT" -quiet; rm -rf "$T"' EXIT
mkdir -p "$T/disk/.background"
ditto "$APP" "$T/disk/$NAME.app"
cp "$HERE/dmg/background.tiff" "$T/disk/.background/"
ln -s /Applications "$T/disk/Applications"
clang -fobjc-arc -framework Foundation -framework CoreServices "$HERE/dmg/layout.m" -o "$T/layout"
hdiutil create -quiet -srcfolder "$T/disk" -volname "$NAME" -fs HFS+ -format UDRW "$T/rw.dmg"
MNT=$(hdiutil attach "$T/rw.dmg" -nobrowse -noautoopen | awk -F'\t' '/\/Volumes\// {print $NF}')
"$T/layout" "$MNT" "$NAME.app"
cp "$HERE/build/AppIcon.icns" "$MNT/.VolumeIcon.icns"
xcrun SetFile -a C "$MNT" 2>/dev/null || true
rm -rf "$MNT/.fseventsd" "$MNT/.Trashes"
sync; hdiutil detach "$MNT" -quiet; MNT=""
rm -f "$OUT"
hdiutil convert "$T/rw.dmg" -quiet -format ULFO -o "$OUT"
