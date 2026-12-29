#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if [ ! -d Vendor/GrumpyRDP.xcframework ]; then
  echo "Gere a biblioteca com ./scripts/build-desktop.sh antes de compilar." >&2
  exit 1
fi
python="${PYTHON:-python3}"
if [ "${RELEASE_CHECK:-0}" = 1 ]; then
  "$python" -I -B -c 'import asyncssh, psutil, qrcode'
  config=Release
else
  config=Debug
fi
swift test
"$python" -I -B -m unittest discover -s Tests/Collector
build="${DERIVED_DATA:-$PWD/DerivedData}"
xcodebuild -project GrumpyLab.xcodeproj -scheme GrumpyLab -configuration "$config" \
  -destination 'generic/platform=iOS' -derivedDataPath "$build" \
  -clonedSourcePackagesDirPath "${PACKAGES_DIR:-$build/SourcePackages}" \
  -onlyUsePackageVersionsFromResolvedFile -jobs 6 CODE_SIGNING_ALLOWED=NO build
app="$build/Build/Products/$config-iphoneos/GrumpyLab.app"
test "$(plutil -extract MinimumOSVersion raw "$app/Info.plist")" = "15.0"
test "$(plutil -extract UIDeviceFamily.0 raw "$app/Info.plist")" = "1"
test "$(plutil -extract UIDeviceFamily.1 raw "$app/Info.plist")" = "2"
for key in CFBundleShortVersionString CFBundleVersion; do
  test "$(plutil -extract "$key" raw -o - "$app/Info.plist")" = "$(plutil -extract "$key" raw -o - App/Info.plist)"
done
for lang in en pt-BR; do
  test -f "$app/$lang.lproj/Localizable.strings"
done
test -f "$app/Frameworks/RoyalVNCKit.framework/RoyalVNCKit"
xcrun lipo -archs "$app/GrumpyLab" | grep -w arm64
echo "GrumpyLab · iPhone e iPad · iOS 15 arm64 · sem assinatura"
