# Maintaining the free distribution routes

Publish source and the clearly labeled unsigned installer together. Do not describe these builds as notarized or Apple-approved. The Homebrew tap builds from the exact source asset and checksum; it does not download the package.

## Prepare a release

1. Update `VERSION`, versioned links in installation docs, and release notes. Run the native test suite and package checks. Record untested hardware and any CI infrastructure limitations.
2. Commit changes and create an annotated `vVERSION` tag. Do not move an already published release tag.
3. From that exact clean checkout, run:

```sh
bash scripts/prepare-release.sh 0.3.0
```

This builds and validates the unsigned package, creates a source tarball from the Git tag, and writes `dist/SHA256SUMS`. No signing credentials or Apple account are used. No files are uploaded by the script.

## Review and publish

```sh
git push origin main v0.3.0
gh release create v0.3.0 --verify-tag --prerelease --latest=false \
  --title 'v0.3.0 — free installation preview' \
  --notes-file docs/releases/v0.3.0.md \
  dist/ZoneVibeMicGuard-0.3.0-universal-preview-unsigned.pkg \
  dist/zone-vibe-mic-guard-0.3.0.tar.gz dist/SHA256SUMS
```

Keep preview releases marked as prereleases while hardware coverage is incomplete. Inspect the uploaded assets and download/check their checksums before announcing.

## Update the Homebrew tap

```sh
ruby Homebrew/render-formula.rb 0.3.0 dist/zone-vibe-mic-guard-0.3.0.tar.gz \
  > /path/to/homebrew-tap/Formula/zone-vibe-mic-guard.rb
```

Review and commit the resulting formula to [Mariotutal/homebrew-tap](https://github.com/Mariotutal/homebrew-tap). Test the exact published archive:

```sh
brew install --build-from-source mariotutal/tap/zone-vibe-mic-guard
brew test mariotutal/tap/zone-vibe-mic-guard
```

The formula deliberately avoids activating the login helper during Homebrew install/upgrade. Users activate or update that independent per-user copy using `micguard install`. This preserves a single service owner across source, installer, and Homebrew routes.

Unsigned downloads may require the recipient to approve a per-app Gatekeeper exception. Link to Apple's supported instructions rather than shipping commands that disable Gatekeeper or strip quarantine.
