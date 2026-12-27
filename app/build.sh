#!/bin/zsh
# Builds "ToDock.app" into ./build (or $OUT).
# VERSION, BUILD, SIGN (signing identity), FEED (address of the appcast) and UPDATE_KEY (public) can be given from outside.
# Without FEED and UPDATE_KEY the copy has no updates.
set -e
cd "${0:A:h}"
VERSION=${VERSION:-$(<VERSION)}
BUILD=${BUILD:-$(<BUILD_NUMBER)}
APP="${OUT:-build}/ToDock.app"
[[ $VERSION =~ '^[0-9]+(\.[0-9]+){1,2}$' ]] || { echo "VERSION must look like 1.2.0"; exit 1 }

# Your Developer ID if this Mac has it; otherwise a local signature.
if [[ -z $SIGN ]]; then SIGN=$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2; exit}'); fi
if [[ -z $SIGN || $SIGN == - ]]; then
  how=(--sign -); app=(-r='designated => identifier "com.hutoflow.todock"')
else
  how=(--sign "$SIGN" --options runtime ${TIMESTAMP:---timestamp=none}); app=()
fi

swift build -c release --arch arm64 --arch x86_64
BIN=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)
if [[ ! -f build/AppIcon.icns || make-icon.swift -nt build/AppIcon.icns ]]; then
  mkdir -p build
  swiftc -parse-as-library make-icon.swift -o build/make-icon
  build/make-icon build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# A fresh file each time: overwriting a program that is running makes macOS stop it.
rm -f "$APP/Contents/MacOS/ToDock" "$APP/Contents/Resources/nowplaying.dylib"
cp "$BIN/ToDock" "$APP/Contents/MacOS/"
clang -dynamiclib -fobjc-arc -O2 -arch arm64 -arch arm64e -arch x86_64 -mmacosx-version-min=14.0 -framework Foundation Helper/nowplaying.m -o "$APP/Contents/Resources/nowplaying.dylib"
cp build/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.hutoflow.todock</string>
<key>CFBundleName</key><string>ToDock</string>
<key>CFBundleExecutable</key><string>ToDock</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHumanReadableCopyright</key><string>© $(date +%Y) HutoFlow</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
</dict></plist>
P
if [[ -n $FEED && -n $UPDATE_KEY ]]; then
  plist() { plutil -insert "$1" "-$2" "$3" "$APP/Contents/Info.plist" }
  plist SUFeedURL string "$FEED"; plist SUPublicEDKey string "$UPDATE_KEY"
  plist SUEnableAutomaticChecks bool YES; plist SUScheduledCheckInterval integer 86400
  plist SUAllowsAutomaticUpdates bool YES; plist SUAutomaticallyUpdate bool YES
fi
rm -rf "$APP/Contents/Frameworks"; mkdir -p "$APP/Contents/Frameworks"
ditto "$BIN/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
# Finder marks files on the Desktop, and a marked app cannot be signed.
xattr -cr "$APP"
# Inside out: Sparkle's helpers, Sparkle, then the app.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
for helper in XPCServices/Installer.xpc XPCServices/Downloader.xpc Autoupdate Updater.app; do
  [[ $helper == *Downloader.xpc ]] && keep=(--preserve-metadata=entitlements) || keep=()
  codesign --force $how $keep "$SPARKLE/Versions/Current/$helper"
done
codesign --force $how "$SPARKLE"
codesign --force $how "$APP/Contents/Resources/nowplaying.dylib"
codesign --force $how $app "$APP"
codesign --verify --strict --deep "$APP"
touch "$APP"
echo "Done: $APP ($VERSION)"
