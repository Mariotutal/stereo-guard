#!/bin/bash
set -euo pipefail
project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$project_dir"
version=${1:-$(cat VERSION)}
if [[ $# -gt 1 || ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  printf 'Usage: bash scripts/prepare-release.sh [major.minor.patch]\n' >&2; exit 1
fi
if [[ "$version" != "$(cat VERSION)" ]]; then
  printf 'VERSION must match the requested release.\n' >&2; exit 1
fi
tag="v$version"
if [[ "$(git rev-parse "$tag^{commit}")" != "$(git rev-parse HEAD)" ]]; then
  printf 'Check out the exact release tag before preparing assets.\n' >&2; exit 1
fi
if [[ -n "$(git status --porcelain --untracked-files=normal)" ]]; then
  printf 'Commit or move tracked/untracked source changes before preparing a release.\n' >&2; exit 1
fi
if [[ -n "${MICGUARD_APPLICATION_IDENTITY:-}${MICGUARD_INSTALLER_IDENTITY:-}${MICGUARD_NOTARY_PROFILE:-}" ]]; then
  printf 'This script prepares the free unsigned preview route; omit signing environment variables.\n' >&2; exit 1
fi
bash Installer/build-package.sh "$version"
package="dist/ZoneVibeMicGuard-$version-universal-preview-unsigned.pkg"
bash Installer/check-package.sh "$package"
source_archive="zone-vibe-mic-guard-$version.tar.gz"
git archive --format=tar.gz --prefix="zone-vibe-mic-guard-$version/" "$tag" > "dist/$source_archive"
(cd dist && shasum -a 256 "$(basename "$package")" "$source_archive" > SHA256SUMS)
printf '\nPrepared package, source archive, and SHA256SUMS for %s. Nothing uploaded.\n' "$tag"
