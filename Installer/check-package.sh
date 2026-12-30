#!/bin/bash
set -euo pipefail
if [[ $# -ne 1 ]]; then printf 'Usage: bash Installer/check-package.sh PACKAGE.pkg\n' >&2; exit 1; fi
package=$1
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/micguard-check.XXXXXX")
trap 'rm -rf "$work_dir"' EXIT
pkgutil --expand-full "$package" "$work_dir/expanded"
distribution="$work_dir/expanded/Distribution"
payload="$work_dir/expanded/component.pkg/Payload"
app="$payload/Applications/Stereo Guard.app"
test "$(xmllint --xpath 'count(/installer-gui-script/domains[@enable_currentUserHome="true" and @enable_localSystem="false" and @enable_anywhere="false"])' "$distribution")" = 1
test "$(xmllint --xpath 'string(/installer-gui-script/options/@require-scripts)' "$distribution")" = false
test "$(xmllint --xpath 'string(/installer-gui-script/volume-check/allowed-os-versions/os-version/@min)' "$distribution")" = 13.0
test ! -e "$work_dir/expanded/component.pkg/Scripts"
test ! -e "$payload/Library"
test "$(plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist")" = io.github.mariotutal.stereo-guard
test "$(plutil -extract LSMinimumSystemVersion raw -o - "$app/Contents/Info.plist")" = 13.0
test "$(plutil -extract LSUIElement raw -o - "$app/Contents/Info.plist")" = true
test "$(plutil -extract NSAppleScriptEnabled raw -o - "$app/Contents/Info.plist")" = true
test "$(plutil -extract CFBundleURLTypes.0.CFBundleURLSchemes.0 raw -o - "$app/Contents/Info.plist")" = stereoguard
test -f "$app/Contents/Resources/StereoGuard.sdef"
for binary in "$app/Contents/MacOS/StereoGuardMenu" "$app/Contents/Resources/micguard"; do
  architectures=" $(xcrun lipo -archs "$binary") "
  [[ "$architectures" == *' arm64 '* && "$architectures" == *' x86_64 '* ]]
  codesign --verify --strict "$binary"
done
codesign --verify --strict "$app"
"$app/Contents/MacOS/StereoGuardMenu" --smoke-test >/dev/null
# The smoke test proves app and helper match each other; this ties both to the package.
test "$("$app/Contents/Resources/micguard" version)" = "$(plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist")"
if [[ ! -d "$app/Contents/Resources/Metadata.appintents" ]]; then
  printf 'NOTE: no App Intents metadata. The Shortcuts app will not list Stereo Guard actions; do not advertise them.\n'
fi
printf 'PASS: home-only package, no install scripts/settings payload, universal code-signature integrity, matching app and helper versions.\n'
