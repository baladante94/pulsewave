#!/bin/bash
# Builds dist/Pulsewave-<version>.dmg and the signed appcast.xml for the version in project.yml.
# Both files must be attached to the GitHub release, or installed copies never see the update.
set -euo pipefail
cd "$(dirname "$0")"

derived=/tmp/pw_rel
app="$derived/Build/Products/Release/Pulsewave.app"

xcodegen generate >/dev/null
xcodebuild -project Pulsewave.xcodeproj -scheme Pulsewave -configuration Release \
    -derivedDataPath "$derived" CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=YES build -quiet 2>/dev/null
codesign --verify --deep --strict "$app"

version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$app/Contents/Info.plist")
stage=$(mktemp -d)
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"
mkdir -p dist
hdiutil create -volname Pulsewave -srcfolder "$stage" -ov -format UDZO "dist/Pulsewave-$version.dmg" >/dev/null

notes=$(mktemp -d)
cp "dist/Pulsewave-$version.dmg" "$notes/"
awk -v v="$version" '$1=="##"{p=($2==v)} p && !/^## /' CHANGELOG.md > "$notes/Pulsewave-$version.md"
"$derived/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast" --account pulsewave \
    --download-url-prefix "https://github.com/baladante94/pulsewave/releases/download/v$version/" \
    --embed-release-notes --maximum-deltas 0 -o dist/appcast.xml "$notes"
rm -rf "$stage" "$notes"
echo "dist/Pulsewave-$version.dmg dist/appcast.xml"
