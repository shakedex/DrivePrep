#!/bin/zsh
# Builds dist/DrivePrep.app. Builds only; never launches the app.
#   VERSION        2026.12.0   default 0.0.0, a build that never updates itself
#   SIGN_IDENTITY  Developer ID Application: …   default ad hoc, for this Mac only
#   OUT            folder for the app, default dist
#   FEED_URL       where updates come from, for testing them
set -e
cd "${0:A:h}/.."
version=${VERSION:-0.0.0}
identity=${SIGN_IDENTITY:--}
feed=${FEED_URL:-https://github.com/shakedex/DrivePrep/releases/latest/download/appcast.xml}
app=${OUT:-dist}/DrivePrep.app

swift build -c release --product DrivePrep
rm -rf $app
mkdir -p $app/Contents/{MacOS,Resources,Frameworks}
# The layered icon for macOS 26, and a flat one made from it.
icon=$(mktemp -d)
xcrun actool DrivePrep/Resources/AppIcon.icon --compile $icon --app-icon AppIcon --platform macosx \
    --minimum-deployment-target 26.0 --output-partial-info-plist $icon/partial.plist > $icon/log || { cat $icon/log; exit 1; }
cp $icon/Assets.car $icon/AppIcon.icns $app/Contents/Resources/
rm -r $icon
cp "$(swift build -c release --show-bin-path)/DrivePrep" $app/Contents/MacOS/DrivePrep
sparkle=$app/Contents/Frameworks/Sparkle.framework
ditto .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework $sparkle
# Only sandboxed apps need these.
rm -rf $sparkle/XPCServices $sparkle/Versions/B/XPCServices

cat > $app/Contents/Info.plist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>DrivePrep</string>
    <key>CFBundleDisplayName</key><string>DrivePrep</string>
    <key>CFBundleIdentifier</key><string>com.shakedex.DrivePrep</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIconName</key><string>AppIcon</string>
    <key>CFBundleExecutable</key><string>DrivePrep</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$version</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>© 2026 Shaked Lipszyc</string>
    <key>NSRemovableVolumesUsageDescription</key><string>DrivePrep needs access to create folders, turn off the file-change log and test speed.</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>SUFeedURL</key><string>$feed</string>
    <key>SUPublicEDKey</key><string>jV5nRIFQ7bjf4EAZ0BQlxbGTLEQF7Uc0xXaUw1ANSFw=</string>
    <key>SUEnableAutomaticChecks</key><true/>
    <key>SUAllowsAutomaticUpdates</key><false/>
    <key>SUAllowsPackageUpdates</key><false/>
    <key>SUVerifyUpdateBeforeExtraction</key><true/>
    <key>SURequireSignedFeed</key><true/>
    <key>SURequireFeedBundleIdentifier</key><true/>
</dict>
</plist>
EOF
plutil -lint -s $app/Contents/Info.plist

# Inside out. Library validation would refuse an ad hoc Sparkle, so only a release gets the hardened runtime.
flags=()
[[ $identity != - ]] && flags=(--options runtime --timestamp)
for part in $sparkle/Versions/B/Autoupdate $sparkle/Versions/B/Updater.app $sparkle $app; do
    codesign --force $flags --sign "$identity" $part
done
codesign --verify --strict --deep $app
echo $app
