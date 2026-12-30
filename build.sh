#!/bin/sh
set -eu
project_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$project_dir"
# No package resolution is needed: compile a local static core and link the CLI.
# Package.swift remains available for editors and the automated test suite.
build_dir=${MICGUARD_BUILD_DIR:-.build/native}
build_arch=${MICGUARD_ARCH:-$(uname -m)}
case "$build_arch" in arm64|x86_64) ;; *) printf 'Unsupported architecture: %s\n' "$build_arch" >&2; exit 1 ;; esac
mkdir -p "$build_dir"
xcrun swiftc -O -swift-version 5 -emit-library -static -emit-module \
  -target "$build_arch-apple-macos13.0" \
  -module-name MicGuardCore Sources/MicGuardCore/*.swift \
  -emit-module-path "$build_dir/MicGuardCore.swiftmodule" \
  -o "$build_dir/libMicGuardCore.a"
xcrun swiftc -O -swift-version 5 -target "$build_arch-apple-macos13.0" \
  -I "$build_dir" -L "$build_dir" -lMicGuardCore \
  -framework IOBluetooth \
  Sources/MicGuard/*.swift -o "$build_dir/micguard"
printf '\nBuilt: %s/micguard (%s)\n' "$build_dir" "$build_arch"
