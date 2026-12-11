#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild \
  -project StageCue.xcodeproj \
  -scheme StageCue \
  -configuration Release \
  -destination "platform=macOS,arch=arm64" \
  -derivedDataPath build/DerivedData \
  COMPILER_INDEX_STORE_ENABLE=NO \
  build
APP="build/DerivedData/Build/Products/Release/StageCue.app"
codesign --force --sign - "$APP"
echo "APP $PWD/$APP"
