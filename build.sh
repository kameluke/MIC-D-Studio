set -e
cd "$(dirname "$0")"
D=build/MIC-D-Studio-0.6.3.app/Contents
mkdir -p "$D/MacOS"
cat > "$D/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Viewer</string>
<key>CFBundleIconFile</key><string>Studio.icns</string>
<key>CFBundleName</key><string>MIC-D Studio</string>
<key>CFBundleIdentifier</key><string>local.kameluke.MICDStudio063</string>
<key>CFBundleShortVersionString</key><string>0.6.3</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
mkdir -p "$D/Resources"
T=$(mktemp -d)
if [ -f Microscope.png ]; then
mkdir "$T/Studio.iconset"
swiftc -module-cache-path "$T/cache" Icon.swift -o "$T/icon"
"$T/icon" "$T/Studio.iconset"
cp "$T/Studio.iconset/Studio.icns" "$D/Resources/Studio.icns"
cp "$T/Studio.iconset/icon_256x256.png" build/MIC-D-Icon-063.png
else
  /usr/libexec/PlistBuddy -c "Delete :CFBundleIconFile" "$D/Info.plist"
fi
clang -Wall -fobjc-arc -O2 Viewer.m -framework AVFoundation -framework CoreMedia -framework CoreVideo -framework CoreText -framework Cocoa -framework IOUSBHost -framework IOKit -o "$D/MacOS/Viewer"
xattr -d com.apple.FinderInfo build/MIC-D-Studio-0.6.3.app 2>/dev/null || true
codesign -s - --force build/MIC-D-Studio-0.6.3.app
"$D/MacOS/Viewer" --test
