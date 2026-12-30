#!/bin/zsh
# Builds build/native/Hush.app from the installed WhatsApp, which is only read. For personal use: don't share the result.
# Usage: [HUSH_DEBUG=1] [HUSH_COUNT=1] native/build.sh [path to WhatsApp.app]
set -euo pipefail
cd "${0:A:h}/.."
src=${1:-/Applications/WhatsApp.app}
checked=26.49.75
version=$(plutil -extract CFBundleShortVersionString raw "$src/Contents/Info.plist")
if [[ $version != $checked ]]; then
  echo "WhatsApp $version hasn't been checked with Hush (expected $checked). Nothing was built." >&2; exit 1
fi
codesign --verify --strict -R='anchor apple generic and identifier "net.whatsapp.WhatsApp"' "$src"
[[ -f build/Hush.icns ]] || ./build.sh

out=build/native; new=$out/new; app=$new/Hush.app
rm -rf $new && mkdir -p $new
cp -Rc "$src" $app 2>/dev/null || { rm -rf $app; cp -R "$src" $app; }
chmod -R u+w $app; xattr -cr $app
rm -rf $app/Contents/{PlugIns,_MASReceipt,_CodeSignature}
rm -f $app/Contents/Resources/*.lproj/InfoPlist.strings(N) # these would override the name below

plist=$app/Contents/Info.plist
for key in CFBundleURLTypes CFBundleDocumentTypes NSUserActivityTypes NSServices CFBundleIconName CFBundleIcons; do
  plutil -remove $key $plist >/dev/null 2>&1 || true
done
plutil -replace CFBundleIdentifier -string local.hush.native $plist
for key in CFBundleName CFBundleDisplayName; do plutil -replace $key -string Hush $plist; done
plutil -replace CFBundleIconFile -string Hush $plist
plutil -replace NSFaceIDUsageDescription -string "Unlock your chats." $plist
# WhatsApp's own updater would replace Hush with the plain app.
for key in SUEnableAutomaticChecks SUAutomaticallyUpdate SUAllowsAutomaticUpdates; do plutil -replace $key -bool false $plist; done
plutil -remove SUPublicEDKey $plist >/dev/null 2>&1 || true
cp build/Hush.icns $app/Contents/Resources/

sdk=$(xcrun --sdk macosx --show-sdk-path); support=$sdk/System/iOSSupport
target=arm64-apple-ios16.0-macabi
clang -c -O2 -target $target -isysroot $sdk native/interpose.c -o $new/interpose.o
swiftc -O ${HUSH_DEBUG:+-DDEBUG} ${HUSH_COUNT:+-DCOUNTING} -emit-library -module-name HushNative -target $target -sdk $sdk \
  -Fsystem $support/System/Library/Frameworks -I $support/usr/lib/swift -L $support/usr/lib/swift \
  Sources/HushCore/*.swift native/*.swift $new/interpose.o \
  -Xlinker -install_name -Xlinker @rpath/Hush.dylib -o $app/Contents/Frameworks/Hush.dylib

# WhatsApp's own file has no room for another library, so one that it always loads brings Hush in.
for binary in $app/Contents/MacOS/WhatsApp $app/Contents/Frameworks/SharedModules.framework/Versions/A/SharedModules; do
  lipo -thin arm64 $binary -output $binary.thin
  chmod +x $binary.thin
  mv $binary.thin $binary
done
python3 native/add_library.py $binary @rpath/Hush.dylib
for f in $app/Contents/Frameworks/*; do codesign --force --sign - $f; done
codesign --force --sign - --entitlements native/Hush.entitlements $app
codesign --verify --deep --strict $app

# Only now replace the last good build.
rm -rf $out/old
if [[ -d $out/Hush.app ]]; then mv $out/Hush.app $out/old; fi
mv $app $out/Hush.app
rm -rf $new $out/old
echo "Built $out/Hush.app from WhatsApp $version"
