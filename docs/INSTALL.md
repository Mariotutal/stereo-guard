# Three free installation options

No Apple Developer membership is required for these routes. The source is public under MIT. The prebuilt package is unsigned and unnotarized; building from source or with Homebrew does not make the project Apple-notarized either.

## 1. Build from source

Requires a compatible Swift compiler and Apple's free Command Line Tools (`xcode-select --install`), or Xcode. The running helper has no Python dependency. Connect the Zone Vibe 100 before the first activation.

```sh
git clone --branch v0.3.0 --depth 1 https://github.com/Mariotutal/zone-vibe-mic-guard.git
cd zone-vibe-mic-guard
sh build.sh
.build/native/micguard install
.build/native/micguard status
```

Inspect the source before running it. Do not use `sudo`. Installation saves the device rule locally and starts a per-user login helper. A source archive with a checksum is also attached to the release.

To update later, check out a newer release, build again, and run `micguard install` from that build. To remove the helper without keeping the clone:

```sh
"$HOME/Library/Application Support/ZoneVibeMicGuard/micguard" uninstall
```

## 2. Download the unsigned installer

Download [the v0.3.0 unsigned installer](https://github.com/Mariotutal/zone-vibe-mic-guard/releases/download/v0.3.0/ZoneVibeMicGuard-0.3.0-universal-preview-unsigned.pkg) and [SHA256SUMS](https://github.com/Mariotutal/zone-vibe-mic-guard/releases/download/v0.3.0/SHA256SUMS) from [the GitHub release](https://github.com/Mariotutal/zone-vibe-mic-guard/releases/tag/v0.3.0).

This is a preview with no Developer ID signature or Apple notarization. macOS may block the package and/or installed app. If you trust the source and choose to proceed, Apple documents a per-app exception in **System Settings → Privacy & Security → Open Anyway** after an opening attempt. The option may be unavailable on a managed Mac. See [Apple's instructions and explanation](https://support.apple.com/en-gb/102445).

Do not disable Gatekeeper globally or remove quarantine attributes to install it. A checksum can detect a changed/corrupted download, but is not a developer signature or Apple approval.

For an optional checksum check in the folder containing the downloaded package:

```sh
shasum -a 256 ZoneVibeMicGuard-0.3.0-universal-preview-unsigned.pkg
```

Compare the full result with the matching package entry in `SHA256SUMS`.

Then:

1. Open the package and complete the current-user installation.
2. Open **Zone Vibe Mic Guard** from the Applications folder inside your home folder.
3. Connect the headset and click **Enable / Update**.

No compiler, Python, or Terminal is required for this route. The package only places the setup app; it does not activate the helper for you or run microphone configuration as root. The setup window also offers pause, resume, and removal.

To remove everything, use **Remove Helper**, close the app, and move the setup app from your home Applications folder to Trash. Installing a newer package updates the setup app; click **Enable / Update** to refresh the running helper.

## 3. Homebrew source build

Requires [Homebrew](https://brew.sh) and a compatible Apple Swift toolchain. This is a custom source-build formula, not an unsigned-binary cask and not a Homebrew/core submission.

```sh
brew tap mariotutal/tap
brew install --build-from-source mariotutal/tap/zone-vibe-mic-guard
micguard install
micguard status
```

Homebrew downloads the versioned source archive, checks its SHA-256, compiles locally, and puts `micguard` on your PATH. The separate `micguard install` step enables the login helper after the headset is connected. There is no automatic service activation during `brew install`, and `brew services` is not needed.

For updates:

```sh
brew update
brew upgrade mariotutal/tap/zone-vibe-mic-guard
micguard install
```

The final command updates the independent copy used by the login helper while preserving settings. To remove both:

```sh
micguard uninstall
brew uninstall mariotutal/tap/zone-vibe-mic-guard
```

## Shared controls and limits

Once enabled, control the installed helper from any directory:

```sh
"$HOME/Library/Application Support/ZoneVibeMicGuard/micguard" pause --minutes 30
"$HOME/Library/Application Support/ZoneVibeMicGuard/micguard" resume
"$HOME/Library/Application Support/ZoneVibeMicGuard/micguard" status
```

The first install normally finds one Zone Vibe 100 and the built-in microphone. To choose devices yourself:

```sh
"$HOME/Library/Application Support/ZoneVibeMicGuard/micguard" devices
"$HOME/Library/Application Support/ZoneVibeMicGuard/micguard" configure \
  --blocked-input-uid 'HEADSET_INPUT_UID_FROM_DEVICES' \
  --preferred-input-uid 'PREFERRED_MIC_UID_FROM_DEVICES'
```

Device IDs stay on your Mac. Redact them before sharing status output.

The helper controls the system default input only. App-specific headset selections can still reduce playback quality; choose System Default or the preferred mic in call apps. macOS 13+ compatibility is declared; physical testing so far covers Apple Silicon on macOS 27.2.1. Intel/older-macOS runtime testing remains outstanding.
