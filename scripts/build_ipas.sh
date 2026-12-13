#!/usr/bin/env bash
# يبني FluxTV لـ iOS وtvOS بدون توقيع، ويغلّف كل تطبيق داخل Payload ثم يضغطه كـ .ipa
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "خطأ: بناء .ipa يحتاج macOS مع Xcode." >&2
  exit 1
fi

command -v xcodebuild >/dev/null || { echo "خطأ: xcodebuild غير موجود. ثبّت Xcode." >&2; exit 1; }

# AetherEngine يتطلب Xcode 27؛ نختار أحدث Xcode مثبت على الجهاز إن وُجد
# بدل الافتراضي الذي قد يكون أقدم فيفشل تجميع الحزمة.
best_app=""
best_version=""
for app in /Applications/Xcode*.app; do
  [[ -d "$app" ]] || continue
  version="$(defaults read "$app/Contents/version" CFBundleShortVersionString 2>/dev/null || echo 0)"
  echo "::notice::Xcode متاح: $app ($version)"
  if [[ -z "$best_version" ]] || [[ "$(printf '%s\n%s\n' "$best_version" "$version" | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1)" == "$version" ]]; then
    best_version="$version"
    best_app="$app"
  fi
done
if [[ -n "$best_app" ]]; then
  export DEVELOPER_DIR="$best_app/Contents/Developer"
fi
echo "::notice::Xcode المستخدم: $(xcodebuild -version | tr '\n' ' ')"
if ! command -v xcodegen >/dev/null; then
  echo "xcodegen غير موجود، جارٍ التثبيت عبر Homebrew..."
  brew install xcodegen
fi

echo "==> فك أيقونات Klash إلى كتالوجات الأصول"
TV="Apps/tvOS/Resources/Assets.xcassets/App Icon & Top Shelf Image.brandassets"
openssl base64 -d -in Assets/icon-ios.b64 -out "Apps/iOS/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
openssl base64 -d -in Assets/icon-tvos-back.b64 -out "$TV/App Icon.imagestack/Back.imagestacklayer/Content.imageset/layer.png"
openssl base64 -d -in Assets/icon-tvos-clear.b64 -out "$TV/App Icon.imagestack/Middle.imagestacklayer/Content.imageset/layer.png"
openssl base64 -d -in Assets/icon-tvos-clear.b64 -out "$TV/App Icon.imagestack/Front.imagestacklayer/Content.imageset/layer.png"
openssl base64 -d -in Assets/topshelf.b64 -out "$TV/Top Shelf Image.imageset/topshelf.png"
openssl base64 -d -in Assets/topshelf-wide.b64 -out "$TV/Top Shelf Image Wide.imageset/topshelf.png"

echo "==> توليد FluxTV.xcodeproj من project.yml"
xcodegen generate --spec project.yml

if ! command -v pod >/dev/null; then
  echo "CocoaPods غير موجود، جارٍ التثبيت عبر Homebrew..."
  brew install cocoapods
fi
echo "==> تثبيت VLCKit عبر CocoaPods"
pod install

build_ipa() {
  local scheme="$1" sdk="$2" destination="$3" output_name="$4"
  mkdir -p build
  local derived="build/DerivedData-${scheme}"
  local products="${derived}/Build/Products/Release-${sdk}"
  local app_path="${products}/FluxTV.app"
  local staging="build/staging-${scheme}"

  echo "==> حلّ حزم Swift Package Manager لـ ${scheme}"
  if ! xcodebuild -workspace FluxTV.xcworkspace -scheme "$scheme" \
      -resolvePackageDependencies > "build/resolve-${scheme}.log" 2>&1; then
    tail -n 60 "build/resolve-${scheme}.log"
    grep -m 10 -E "error:|failed|Could not" "build/resolve-${scheme}.log" \
      | while IFS= read -r line; do echo "::error::${line}"; done || true
    exit 1
  fi

  echo "==> بناء ${scheme} (Release، بدون توقيع)"
  if ! xcodebuild \
      -workspace FluxTV.xcworkspace \
      -scheme "$scheme" \
      -configuration Release \
      -sdk "$sdk" \
      -destination "$destination" \
      -derivedDataPath "$derived" \
      CODE_SIGNING_ALLOWED=NO \
      CODE_SIGNING_REQUIRED=NO \
      CODE_SIGN_IDENTITY="" \
      build > "build/build-${scheme}.log" 2>&1; then
    tail -n 80 "build/build-${scheme}.log"
    # إظهار أول أسطر الخطأ كتعليقات حتى تُقرأ دون فتح السجل الكامل
    grep -m 15 "error:" "build/build-${scheme}.log" \
      | while IFS= read -r line; do echo "::error::${line}"; done || true
    exit 1
  fi
  tail -n 5 "build/build-${scheme}.log"

  [[ -d "$app_path" ]] || { echo "خطأ: لم يُنتج البناء ${app_path}" >&2; exit 1; }

  echo "==> تغليف dist/${output_name}"
  rm -rf "$staging"
  mkdir -p "${staging}/Payload" dist
  cp -R "$app_path" "${staging}/Payload/FluxTV.app"
  rm -f "dist/${output_name}"
  (cd "$staging" && zip -qry "${ROOT_DIR}/dist/${output_name}" Payload)
  rm -rf "$staging"
  ls -lh "dist/${output_name}"
}

build_ipa "FluxTV-iOS"  "iphoneos"  "generic/platform=iOS"  "FluxTV-iOS.ipa"
build_ipa "FluxTV-tvOS" "appletvos" "generic/platform=tvOS" "FluxTV-tvOS.ipa"

echo "تم: dist/FluxTV-iOS.ipa و dist/FluxTV-tvOS.ipa (غير موقّعة، جاهزة للتوقيع الجانبي)"
