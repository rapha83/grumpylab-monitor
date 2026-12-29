#!/bin/bash
# Build arm64 for Apple devices and Apple Silicon simulators without installing in the system.
set -euo pipefail
umask 077
app=$(cd "$(dirname "$0")/.." && pwd)
for tool in xcodebuild cmake ninja perl make shasum; do command -v "$tool" >/dev/null; done
base=$(mktemp -d "${TMPDIR:-/tmp}/grumpylab-rdp.XXXXXXXX")
trap 'rm -rf "$base"' EXIT
cd "$base"
export IPHONEOS_DEPLOYMENT_TARGET=15.0
export PKG_CONFIG_LIBDIR="$base/empty"
unset PKG_CONFIG_PATH
fetch() {
  local file="$1" url="$2" digest="$3"
  if [[ -n "${DESKTOP_ARCHIVES:-}" ]]; then
    cp "$DESKTOP_ARCHIVES/$file" "$file"
  else
    curl --proto '=https' --proto-redir '=https' --retry 2 -fsSL "$url" -o "$file"
  fi
  printf '%s  %s\n' "$digest" "$file" | shasum -a 256 -c -
  tar -xzf "$file"
}
fetch freerdp-3.35.0.tar.gz https://github.com/FreeRDP/FreeRDP/releases/download/3.35.0/freerdp-3.35.0.tar.gz 573106e98d0a5cc74d7321ac0966bc0a73a5e02f2c0acca72a2de30fbe39acb8
fetch openssl-3.5.10.tar.gz https://github.com/openssl/openssl/releases/download/openssl-3.5.10/openssl-3.5.10.tar.gz 809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03

for sdk in iphoneos iphonesimulator; do
  mkdir -p "ossl-$sdk" "ssl-$sdk"
  (
    cd "ossl-$sdk"
    if [[ "$sdk" = iphoneos ]]; then config=ios64-xcrun; else config=iossimulator-arm64-xcrun; fi
    perl ../openssl-3.5.10/Configure "$config" no-shared no-module no-tests no-docs no-apps no-engine no-dso no-comp no-async --prefix=/usr/local --openssldir=/etc/ssl
    make -j4 build_libs
    make install_dev DESTDIR="$base/prefix-$sdk"
    cp -R "$base/prefix-$sdk/usr/local/" "$base/ssl-$sdk/"
  )
  openssl="$base/ssl-$sdk"
  target="$base/fd-$sdk"
  inst="$base/installed-$sdk"
  cmake -G Ninja -B "$target" -S freerdp-3.35.0 \
   -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_SYSROOT="$sdk" -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 -DCMAKE_BUILD_TYPE=Release \
   -DCMAKE_INSTALL_PREFIX=/usr/local -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=OFF -DCMAKE_C_FLAGS= -DCMAKE_PREFIX_PATH="$openssl" -DOPENSSL_ROOT_DIR="$openssl" -DOPENSSL_SSL_LIBRARY="$openssl/lib/libssl.a" -DOPENSSL_CRYPTO_LIBRARY="$openssl/lib/libcrypto.a" -DOPENSSL_INCLUDE_DIR="$openssl/include" \
   -DCMAKE_IGNORE_PREFIX_PATH="/opt/homebrew;/usr/local" -DOPENSSL_USE_STATIC_LIBS=ON -DBUILD_SHARED_LIBS=OFF -DWITH_CLIENT=OFF -DWITH_CLIENT_COMMON=OFF \
   -DWITH_SERVER=OFF -DWITH_CHANNELS=OFF -DWITH_SAMPLE=OFF -DWITH_WINPR_TOOLS=OFF -DWITH_MANPAGES=OFF -DWITH_CUPS=OFF -DWITH_X11=OFF -DWITH_SWSCALE=OFF -DWITH_FFMPEG=OFF \
   -DWITH_JSON_DISABLED=ON -DWITH_FUSE=OFF -DWITH_URBDRC=OFF -DWITH_PCSC=OFF -DWITH_KRB5=OFF -DWITH_GSSAPI=OFF -DWITH_AAD=OFF -DWITH_PKCS11=OFF -DWITH_SMARTCARD_INSPECT=OFF -DWITH_DSP_FFMPEG=OFF \
   -DWITH_OPENH264=OFF -DWITH_GSM=OFF -DWITH_OPUS=OFF -DWITH_ICU=OFF -DWITH_CAIRO=OFF -DWITH_NEON=ON -DWITH_CCACHE=OFF -DBUILD_TESTING=OFF -DWITH_SSE2=OFF -DWITH_JPEG=OFF -DWITH_GFX_AV1=OFF -DWITH_LIBRARY_VERSIONING=OFF
  cmake --build "$target" --parallel 5
  cmake --install "$target" --prefix "$inst"
done
mkdir -p headers
cp "$app"/Native/DesktopRDP/GLRDP.h headers/
for sdk in iphoneos iphonesimulator; do
  dest="installed-$sdk"
  min=-miphoneos-version-min=15.0
  if [ "$sdk" = iphonesimulator ];then min=-mios-simulator-version-min=15.0;fi
  xcrun --sdk "$sdk" clang -arch arm64 "$min" -Os -I"$dest/include/freerdp3" -I"$dest/include/winpr3" -I"ssl-$sdk/include" -c "$app/Native/DesktopRDP/GLRDP.c" -o "$dest/GLRDP.o"
  xcrun libtool -static -no_warning_for_no_symbols -o "$dest/libGrumpyRDP.a" "$dest/GLRDP.o" "$dest/lib/libfreerdp.a" "$dest/lib/libwinpr.a" ssl-$sdk/lib/{libssl,libcrypto}.a
done
xcodebuild -create-xcframework -library installed-iphoneos/libGrumpyRDP.a -headers headers -library installed-iphonesimulator/libGrumpyRDP.a -headers headers -output "$base/GrumpyRDP.xcframework"
mkdir -p "$app/Vendor"
rm -rf "$app/Vendor/GrumpyRDP.xcframework"
mv "$base/GrumpyRDP.xcframework" "$app/Vendor/"
