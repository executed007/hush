#!/bin/zsh
# Builds build/Hush.app. Usage: ./build.sh [debug|release]
set -euo pipefail
cd "${0:A:h}"
config=${1:-release}
swift build -c $config --product Hush
app=build/Hush.app
rm -rf $app && mkdir -p $app/Contents/MacOS $app/Contents/Resources
cp "$(swift build -c $config --show-bin-path)/Hush" $app/Contents/MacOS/
cp Info.plist $app/Contents/
for f in Resources/*.js(N); do cp $f $app/Contents/Resources/; done
if [[ ! -f build/Hush.icns || icon.swift -nt build/Hush.icns ]]; then
  set=build/Hush.iconset; mkdir -p $set
  swift icon.swift build/icon.png
  for n in 16 32 128 256 512; do
    sips -z $n $n build/icon.png --out $set/icon_${n}x$n.png >/dev/null
    sips -z $((n*2)) $((n*2)) build/icon.png --out $set/icon_${n}x$n@2x.png >/dev/null
  done
  iconutil -c icns $set -o build/Hush.icns
fi
cp build/Hush.icns $app/Contents/Resources/
codesign --force --sign - $app
echo "Built $app"
