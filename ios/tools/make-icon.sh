#!/bin/sh
# 用 App 內同一份標誌圖形（Palette + BrandMark）產生 1024×1024 App 圖示
set -e
cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
sed '/^#Preview/,$d' OurSaving/Design/BrandMark.swift > "$TMP/brand.swift"
cat OurSaving/Design/Palette.swift "$TMP/brand.swift" tools/icon-main.swift > "$TMP/main.swift"
swiftc -O -o "$TMP/make-icon" "$TMP/main.swift" -framework SwiftUI -framework AppKit
"$TMP/make-icon" OurSaving/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png
