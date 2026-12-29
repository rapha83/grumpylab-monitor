#!/bin/sh
# Informar estes valores apenas no ambiente do terminal local.
set -eu
cd "$(dirname "$0")/.."
if [ ! -d Vendor/GrumpyRDP.xcframework ]; then
  echo "Gere a biblioteca com ./scripts/build-desktop.sh antes de compilar." >&2
  exit 1
fi
: "${DEVICE_UDID:?Informe o identificador do aparelho em DEVICE_UDID}"
: "${DEVELOPMENT_TEAM:?Informe a equipe pessoal do Xcode em DEVELOPMENT_TEAM}"
: "${BUNDLE_ID:?Informe o identificador escolhido no Xcode em BUNDLE_ID}"
build="${DERIVED_DATA:-$PWD/DerivedData}"
xcodebuild -project GrumpyLab.xcodeproj -scheme GrumpyLab -configuration Debug \
  -destination "id=$DEVICE_UDID" -derivedDataPath "$build" -allowProvisioningUpdates \
  -onlyUsePackageVersionsFromResolvedFile CODE_SIGN_STYLE=Automatic \
  DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" GRUMPYLAB_APP_ID="$BUNDLE_ID" build
xcrun devicectl device install app --device "$DEVICE_UDID" "$build/Build/Products/Debug-iphoneos/GrumpyLab.app"
