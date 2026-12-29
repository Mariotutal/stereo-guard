#!/bin/bash
set -euo pipefail
project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$project_dir"
version=${1:-$(cat VERSION)}
if [[ $# -gt 1 || ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  printf 'Usage: bash Installer/build-package.sh [major.minor.patch]\n' >&2
  exit 1
fi
application_identity=${MICGUARD_APPLICATION_IDENTITY:-}
installer_identity=${MICGUARD_INSTALLER_IDENTITY:-}
notary_profile=${MICGUARD_NOTARY_PROFILE:-}
if [[ -n "$application_identity" || -n "$installer_identity" || -n "$notary_profile" ]]; then
  if [[ -z "$application_identity" || -z "$installer_identity" ]]; then
    printf 'Signing requires both Developer ID Application and Developer ID Installer identities.\n' >&2
    exit 1
  fi
fi
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/micguard-package.XXXXXX")
trap 'rm -rf "$work_dir"' EXIT
app_name='Zone Vibe Mic Guard.app'
app="$work_dir/payload/Applications/$app_name"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" dist
for build_arch in arm64 x86_64; do
  MICGUARD_ARCH="$build_arch" MICGUARD_BUILD_DIR="$work_dir/$build_arch" sh build.sh
  xcrun swiftc -O -swift-version 5 -target "$build_arch-apple-macos13.0" \
    Installer/Setup.swift -o "$work_dir/$build_arch/MicGuardSetup"
done
xcrun lipo -create "$work_dir/arm64/micguard" "$work_dir/x86_64/micguard" \
  -output "$app/Contents/Resources/micguard"
xcrun lipo -create "$work_dir/arm64/MicGuardSetup" "$work_dir/x86_64/MicGuardSetup" \
  -output "$app/Contents/MacOS/MicGuardSetup"
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
cat > "$app/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>io.github.mariotutal.zone-vibe-mic-guard.setup</string>
  <key>CFBundleName</key><string>Zone Vibe Mic Guard</string>
  <key>CFBundleDisplayName</key><string>Zone Vibe Mic Guard</string>
  <key>CFBundleExecutable</key><string>MicGuardSetup</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
EOF
plutil -lint "$app/Contents/Info.plist"
package_suffix=preview-unsigned
if [[ -n "$application_identity" ]]; then
  codesign --force --sign "$application_identity" --options runtime --timestamp \
    "$app/Contents/Resources/micguard"
  codesign --force --sign "$application_identity" --options runtime --timestamp "$app"
  package_suffix=signed
else
  # Ad-hoc code signatures allow local execution, but do not establish Developer ID trust.
  codesign --force --sign - --timestamp=none "$app/Contents/Resources/micguard"
  codesign --force --sign - --timestamp=none "$app"
fi
codesign --verify --strict "$app/Contents/Resources/micguard"
codesign --verify --strict "$app"
cat > "$work_dir/components.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><array><dict>
  <key>RootRelativeBundlePath</key><string>Applications/$app_name</string>
  <key>BundleIsRelocatable</key><false/>
  <key>BundleHasStrictIdentifier</key><true/>
  <key>BundleOverwriteAction</key><string>upgrade</string>
</dict></array></plist>
EOF
pkgbuild --root "$work_dir/payload" --component-plist "$work_dir/components.plist" \
  --identifier io.github.mariotutal.zone-vibe-mic-guard --version "$version" \
  --ownership recommended --install-location / "$work_dir/component.pkg"
package="dist/ZoneVibeMicGuard-$version-universal-$package_suffix.pkg"
if [[ -n "$installer_identity" ]]; then
  productbuild --distribution Installer/Distribution.xml --resources Installer/Resources \
    --package-path "$work_dir" --sign "$installer_identity" --timestamp "$package"
else
  productbuild --distribution Installer/Distribution.xml --resources Installer/Resources \
    --package-path "$work_dir" "$package"
fi
if [[ -n "$notary_profile" ]]; then
  xcrun notarytool submit "$package" --keychain-profile "$notary_profile" --wait
  xcrun stapler staple "$package"
  xcrun stapler validate "$package"
fi
app_copy="dist/.MicGuardSetup-$version-$$.app"
cp -R "$app" "$app_copy"
if [[ -d "dist/$app_name" ]]; then rm -rf "dist/$app_name"; fi
mv "$app_copy" "dist/$app_name"
(cd dist && shasum -a 256 "$(basename "$package")" > "$(basename "$package").sha256")
printf '\nBuilt: %s/%s\n' "$project_dir" "$package"
if [[ -z "$application_identity" ]]; then
  printf 'Local preview only: package is unsigned and not notarized.\n'
fi
