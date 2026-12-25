#!/bin/bash
# SPDX-License-Identifier: MIT
# Build outside /Applications using a separate defaults domain.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $(uname -s) != Darwin ]]; then echo "This preview requires macOS and Xcode." >&2; exit 1; fi
if ! xcodebuild -version >/dev/null 2>&1; then echo "Select a full Xcode installation and complete first launch." >&2; exit 1; fi
if ! command -v xcodegen >/dev/null; then
  if ! command -v brew >/dev/null; then echo "Install XcodeGen or Homebrew and retry." >&2; exit 1; fi
  brew install xcodegen
fi
git submodule update --init --recursive
spec=$(mktemp "$PWD/.preview.XXXXXXXX")
# XcodeGen chooses YAML by extension. The temporary spec stays beside the original.
mv "$spec" "$spec.yml"
spec="$spec.yml"
sed 's/PRODUCT_BUNDLE_IDENTIFIER: cafe\.opennotch\.app$/PRODUCT_BUNDLE_IDENTIFIER: cafe.opennotch.app.designpreview/' project.yml > "$spec"
grep -q 'PRODUCT_BUNDLE_IDENTIFIER: cafe.opennotch.app.designpreview' "$spec"
xcodegen generate --spec "$spec" --quiet
xcodebuild -project OpenNotch.xcodeproj -scheme OpenNotch -configuration Debug \
  -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath .build/design-preview \
  OPENNOTCH_COMMIT="$(git rev-parse --short HEAD)" ONLY_ACTIVE_ARCH=YES -quiet build
app="$PWD/.build/design-preview/Build/Products/Debug/ILoveNotch.app"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")" == cafe.opennotch.app.designpreview ]]
echo "Built $app"
if [[ "${1:-}" != --build-only ]]; then
  if pgrep -x ILoveNotch >/dev/null; then
    echo "Quit the running ILoveNotch in its menu, then run: open \"$app\""
  else
    open "$app"
  fi
fi
