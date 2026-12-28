#!/bin/zsh
# Builds .build/Limit.app, with the server inside. Signed with your own Apple Development certificate, a free account is enough.
# The signature stays the same between builds, so macOS remembers what you allowed.
set -e
cd ${0:A:h:h}
products=.build/mac/Build/Products/Release app=.build/Limit.app
swift build -c release &
server=$!
xcodebuild -project Limit.xcodeproj -scheme LimitMac -configuration Release -destination 'generic/platform=macOS' -derivedDataPath .build/mac -quiet CODE_SIGNING_ALLOWED=NO ARCHS=$(uname -m)
wait $server
rm -rf $app
cp -R $products/LimitMac.app $app
mkdir -p $app/Contents/Helpers
cp .build/release/limit-server $app/Contents/Helpers/
identity=${LIMIT_IDENTITY:-Apple Development}
codesign --force --options runtime --timestamp=none --identifier dev.w1zard.limit.server --sign $identity $app/Contents/Helpers/limit-server
codesign --force --options runtime --timestamp=none --entitlements Config/Mac.entitlements --sign $identity $app
codesign --verify --deep --strict $app
print "Ready: $PWD/$app"
