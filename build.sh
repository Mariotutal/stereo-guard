#!/bin/sh
# Usage: sh build.sh          builds the helper
#        sh build.sh app      also builds the menu app executable
#        sh build.sh test     builds and runs the tests without SwiftPM
set -eu
project_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$project_dir"
# No package resolution is needed: compile two local static modules and link
# them. Package.swift remains available for editors and hosted CI.
what=${1:-helper}
case "$what" in helper|app|test) ;; *) printf 'Usage: sh build.sh [app|test]\n' >&2; exit 1 ;; esac
build_dir=${MICGUARD_BUILD_DIR:-.build/native}
build_arch=${MICGUARD_ARCH:-$(uname -m)}
case "$build_arch" in arm64|x86_64) ;; *) printf 'Unsupported architecture: %s\n' "$build_arch" >&2; exit 1 ;; esac
if ! grep -q "static let current = \"$(cat VERSION)\"" Sources/StereoGuardCore/ProductVersion.swift; then
  printf 'VERSION and Sources/StereoGuardCore/ProductVersion.swift disagree.\n' >&2; exit 1
fi
mkdir -p "$build_dir"
target="$build_arch-apple-macos13.0"
optimize=-O
extra=
if [ "$what" = test ]; then
  # Swift Testing needs macOS 14 and testable modules.
  target="$build_arch-apple-macos14.0"; optimize=-Onone; extra=-enable-testing
  build_dir="$build_dir/tests"; mkdir -p "$build_dir"
fi

build_module() {
  module=$1; shift
  xcrun swiftc $optimize $extra -swift-version 5 -parse-as-library -emit-library -static -emit-module \
    -target "$target" -module-name "$module" -I "$build_dir" "Sources/$module"/*.swift \
    -emit-module-path "$build_dir/$module.swiftmodule" -o "$build_dir/lib$module.a" "$@"
}
link_flags="-I $build_dir -L $build_dir -lStereoGuardSystem -lStereoGuardCore -framework IOBluetooth"

build_module StereoGuardCore
build_module StereoGuardSystem

if [ "$what" = test ]; then
  developer=$(xcode-select -p)
  frameworks= plugins= interop=
  for candidate in "$developer/Library/Developer/Frameworks" "$developer/Platforms/MacOSX.platform/Developer/Library/Frameworks"; do
    if [ -d "$candidate/Testing.framework" ]; then frameworks=$candidate; fi
  done
  for candidate in "$developer/usr/lib/swift/host/plugins/testing" "$developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/host/plugins/testing"; do
    if [ -d "$candidate" ]; then plugins=$candidate; fi
  done
  if [ -z "$frameworks" ] || [ -z "$plugins" ]; then
    printf 'Swift Testing was not found in %s.\n' "$developer" >&2; exit 1
  fi
  interop="$(dirname "$frameworks")/usr/lib"
  cat > "$build_dir/main.swift" <<'EOF'
import Testing
@main struct Runner { static func main() async { await Testing.__swiftPMEntryPoint() as Never } }
EOF
  # One executable holds both suites; neither relies on the other.
  xcrun swiftc -Onone -swift-version 5 -parse-as-library -target "$target" \
    -F "$frameworks" -plugin-path "$plugins" $link_flags \
    -Xlinker -rpath -Xlinker "$frameworks" -Xlinker -rpath -Xlinker "$interop" \
    "$build_dir/main.swift" Tests/*/*.swift -o "$build_dir/StereoGuardTests"
  exec "$build_dir/StereoGuardTests" --testing-library swift-testing
fi

xcrun swiftc -O -swift-version 5 -target "$target" Sources/MicGuard/*.swift $link_flags -o "$build_dir/micguard"
printf '\nBuilt: %s/micguard (%s)\n' "$build_dir" "$build_arch"
if [ "$what" = app ]; then
  xcrun swiftc -O -swift-version 5 -target "$target" Sources/StereoGuardApp/*.swift $link_flags \
    -framework Carbon -framework UserNotifications -framework AppIntents -o "$build_dir/StereoGuardMenu"
  printf 'Built: %s/StereoGuardMenu (%s)\n' "$build_dir" "$build_arch"
fi
