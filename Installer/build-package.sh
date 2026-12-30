#!/bin/bash
set -euo pipefail
project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$project_dir"
version=${1:-$(cat VERSION)}
if [[ $# -gt 1 || ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  printf 'Usage: bash Installer/build-package.sh [major.minor.patch]\n' >&2
  exit 1
fi
# The app and helper compare compiled-in versions, so the package must agree with them.
if [[ "$version" != "$(cat VERSION)" ]]; then
  printf 'VERSION is %s, not %s.\n' "$(cat VERSION)" "$version" >&2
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
app_name='Stereo Guard.app'
app="$work_dir/payload/Applications/$app_name"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" dist
for build_arch in arm64 x86_64; do
  MICGUARD_ARCH="$build_arch" MICGUARD_BUILD_DIR="$work_dir/$build_arch" sh build.sh app
done
xcrun lipo -create "$work_dir/arm64/micguard" "$work_dir/x86_64/micguard" \
  -output "$app/Contents/Resources/micguard"
xcrun lipo -create "$work_dir/arm64/StereoGuardMenu" "$work_dir/x86_64/StereoGuardMenu" \
  -output "$app/Contents/MacOS/StereoGuardMenu"
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
cp Installer/StereoGuard.sdef "$app/Contents/Resources/StereoGuard.sdef"
cat > "$app/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>io.github.mariotutal.stereo-guard</string>
  <key>CFBundleName</key><string>Stereo Guard</string>
  <key>CFBundleDisplayName</key><string>Stereo Guard</string>
  <key>CFBundleExecutable</key><string>StereoGuardMenu</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleScriptEnabled</key><true/>
  <key>OSAScriptingDefinition</key><string>StereoGuard.sdef</string>
  <key>NSBluetoothAlwaysUsageDescription</key><string>Stereo Guard connects or disconnects a Bluetooth device when you ask it to.</string>
  <key>NSUserNotificationsUsageDescription</key><string>Stereo Guard can tell you when playback drops to Call or when the preferred microphone is restored.</string>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key><string>io.github.mariotutal.stereo-guard</string>
      <key>CFBundleURLSchemes</key>
      <array><string>stereoguard</string></array>
    </dict>
  </array>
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
  --identifier io.github.mariotutal.stereo-guard --version "$version" \
  --ownership recommended --install-location / "$work_dir/component.pkg"
package="dist/StereoGuard-$version-universal-$package_suffix.pkg"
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
app_copy="dist/.StereoGuardMenu-$version-$$.app"
cp -R "$app" "$app_copy"
if [[ -d "dist/$app_name" ]]; then rm -rf "dist/$app_name"; fi
mv "$app_copy" "dist/$app_name"
(cd dist && shasum -a 256 "$(basename "$package")" > "$(basename "$package").sha256")
printf '\nBuilt: %s/%s\n' "$project_dir" "$package"
if [[ -z "$application_identity" ]]; then
  printf 'Local preview only: package is unsigned and not notarized.\n'
fi
