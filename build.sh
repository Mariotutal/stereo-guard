#!/bin/sh
set -eu
project_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$project_dir"
# No package resolution is needed: compile a local static core and link the CLI.
# Package.swift remains available for editors and the automated test suite.
mkdir -p .build/native
xcrun swiftc -O -swift-version 5 -emit-library -static -emit-module \
  -module-name MicGuardCore Sources/MicGuardCore/*.swift \
  -emit-module-path .build/native/MicGuardCore.swiftmodule \
  -o .build/native/libMicGuardCore.a
xcrun swiftc -O -swift-version 5 -I .build/native -L .build/native -lMicGuardCore \
  Sources/MicGuard/*.swift -o .build/native/micguard
printf '\nBuilt: %s/.build/native/micguard\n' "$project_dir"
