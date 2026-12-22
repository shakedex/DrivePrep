#!/bin/zsh
# Builds dist/DrivePrep.app. Builds only; never launches the app.
set -e
cd "${0:A:h}/.."
swift build -c release --product DrivePrep
app=dist/DrivePrep.app
rm -rf $app
mkdir -p $app/Contents/MacOS $app/Contents/Resources
cp DrivePrep/Resources/AppIcon.icns $app/Contents/Resources/
cp "$(swift build -c release --show-bin-path)/DrivePrep" $app/Contents/MacOS/DrivePrep
cat > $app/Contents/Info.plist <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>DrivePrep</string>
    <key>CFBundleDisplayName</key><string>DrivePrep</string>
    <key>CFBundleIdentifier</key><string>com.driveprep.app</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleExecutable</key><string>DrivePrep</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
</dict>
</plist>
EOF
codesign --force --sign - $app
echo $app
