# Zone Vibe Mic Guard

A small native macOS helper that restores your preferred microphone when a Bluetooth headset takes over the system input.

Using a Bluetooth headset's microphone can reduce music playback quality. Mic Guard corrects unwanted **system-default input** changes. It leaves output, volume, and EQ alone; it does not record audio or access the network.

## Improvements

- Swift runtime, configuration, installer, status, and uninstaller. **No Python dependency.**
- Local configuration pins stable device IDs; renaming a headset does not break the rule.
- Indefinite or timed pauses survive helper restarts and login.
- Core Audio notifications, wake handling, listener recovery after audio-service resets, and a five-second fallback.
- Verified microphone changes, retry backoff, local health status, and macOS unified logging.
- Staged upgrades with startup verification and rollback if activation fails.

## Requirements

- macOS 13 or newer. Hardware-tested on macOS 27.2.1 with a Zone Vibe 100 and MacBook microphone; earlier macOS compatibility is declared but not hardware-verified.
- For source/Homebrew builds: Swift 6 / compatible Xcode Command Line Tools. Install with `xcode-select --install` if needed. Prebuilt installer users do not need developer tools.
- Run as your normal user, **without sudo**.

No third-party packages or audio drivers are required. The installed executable does not need a compiler to run.

## Choose a free installation option

No Apple Developer account is required to use these routes. [Complete installation, update, and removal instructions](docs/INSTALL.md).

| Option | What users need | Start here |
| --- | --- | --- |
| Source build | Free Apple developer tools | Commands below, or the versioned source archive |
| Unsigned graphical installer | Manual per-app macOS approval may be needed | [Download v0.3.0 preview](https://github.com/Mariotutal/zone-vibe-mic-guard/releases/download/v0.3.0/ZoneVibeMicGuard-0.3.0-universal-preview-unsigned.pkg) |
| Homebrew source build | Homebrew and compatible Apple developer tools | `brew install --build-from-source mariotutal/tap/zone-vibe-mic-guard` |

All three routes configure the same per-user helper. They do not turn the project into Apple-notarized software. [Release files and checksums](https://github.com/Mariotutal/zone-vibe-mic-guard/releases/tag/v0.3.0).

## Unsigned graphical installer

A native `.pkg` installer and setup window are now available. The installer adds **Zone Vibe Mic Guard** to your own Applications folder. Open the app with your headset connected and click **Enable / Update**. Pause, resume, and removal also work from this window; recipients need no Terminal or developer tools.

The package is an **unsigned and unnotarized preview**. Download it from the release link above. macOS may block the installer or app; users who trust it can choose Apple's per-app **Privacy & Security → Open Anyway** exception. Managed Macs may restrict this. See [Apple's instructions](https://support.apple.com/en-gb/102445). Do not disable Gatekeeper or strip quarantine attributes.

The setup app installs in your home Applications folder. Connect the headset, open the app, and click **Enable / Update**. [Builder/signing instructions](Installer/README.md) remain available for maintainers; Developer ID signing is optional for a future notarized distribution route, not required for the free routes here.

Developers can build it with:

```sh
bash Installer/build-package.sh 0.3.0
bash Installer/check-package.sh dist/ZoneVibeMicGuard-0.3.0-universal-preview-unsigned.pkg
```

## Build and install from source

```sh
git clone --branch v0.3.0 --depth 1 https://github.com/Mariotutal/zone-vibe-mic-guard.git
cd zone-vibe-mic-guard
sh build.sh
.build/native/micguard install
.build/native/micguard status
```

For first install, connect one Zone Vibe 100. The installer discovers its input UID and the built-in microphone, then saves both locally. To use other devices or resolve ambiguous names, configure explicitly below.

Reinstalling upgrades the helper and preserves valid configuration and pause state. The original Python-installed version can be upgraded by the same command; connect the headset for discovery during that first upgrade. Python is no longer needed.

The helper starts at login through `~/Library/LaunchAgents/local.zonevibe.micguard.plist`. macOS must allow this background item to run. Its executable, configuration, pause state, and health report live in:

```text
~/Library/Application Support/ZoneVibeMicGuard/
```

## Install with Homebrew

```sh
brew tap mariotutal/tap
brew install --build-from-source mariotutal/tap/zone-vibe-mic-guard
micguard install
micguard status
```

The [custom tap](https://github.com/Mariotutal/homebrew-tap) compiles the checksum-pinned source locally. It does not download the unsigned package or activate services during `brew install`. Connect the headset before `micguard install`. After `brew upgrade`, run `micguard install` again to refresh the independent login helper. Remove that helper with `micguard uninstall` before `brew uninstall` if no longer wanted.

After installation, this command works from any directory:

```sh
"$HOME/Library/Application Support/ZoneVibeMicGuard/micguard" status
```

## Configure devices

```sh
.build/native/micguard devices
.build/native/micguard configure \
  --blocked-input-uid 'HEADSET_INPUT_UID_FROM_DEVICES' \
  --preferred-input-uid 'PREFERRED_MIC_UID_FROM_DEVICES'
```

Both options can also be passed to `install`. UIDs are saved locally, never in source. They can identify your hardware: redact them before sharing diagnostic output or configuration files. Settings files have user-only permissions.

Only the configured headset's system-input selection is replaced. Other microphone selections are respected. If the preferred microphone is unavailable, the helper waits rather than choosing an arbitrary fallback.

## Pause and resume

```sh
.build/native/micguard pause --minutes 30
.build/native/micguard pause
.build/native/micguard resume
```

These respectively pause for 30 minutes, pause indefinitely, and resume. Select your headset mic after pausing to use it intentionally. Resuming restores the preferred mic if the headset input is selected. Settings normally apply immediately and otherwise within five seconds.

## Status and troubleshooting

```sh
.build/native/micguard status
log show --last 10m --predicate 'subsystem == "local.zonevibe.micguard"'
```

Status includes service registration, pause state, configured devices, actual routing, and the helper's last health report. Stale health is marked. Runtime diagnostics use unified logging instead of growing text logs. Restore failures back off to at most one attempt every 30 seconds.

A brief downgrade may occur before restoration. This controls **the system default**, not app-specific choices. Set calling/recording apps to **System Default** or your preferred mic. An app explicitly opening the headset microphone can still reduce playback quality. Pause Mic Guard before intentionally choosing the headset mic, and avoid other microphone-priority tools with conflicting rules.

## Uninstall

```sh
.build/native/micguard uninstall
```

Without the clone:

```sh
"$HOME/Library/Application Support/ZoneVibeMicGuard/micguard" uninstall
```

This stops the service and removes its files/settings without changing current audio routing. Old-version files/logs are removed only after a successful upgrade.

## Develop and test

```sh
swift test --disable-xctest
sh build.sh
.build/native/micguard install --stage-root '/tmp/micguard-test-home' \
  --blocked-input-uid test-headset --preferred-input-uid test-microphone
```

Tests use Swift Testing, fake devices, and fake login services. Staging activates no service and changes no audio routing. See [design decisions and validation limits](DESIGN.md).

For a **deliberate live microphone change**, after installation:

```sh
.build/native/micguard test-input
```

This selects the configured headset mic to test automatic restoration. `once` performs one restoration check, respecting pauses. Original `--status`, `--once`, and `--test-zone-input` flags remain aliases.

## References

- [Apple: Bluetooth sound quality reduction](https://support.apple.com/en-ie/102217)
- [Core Audio default input device](https://developer.apple.com/documentation/coreaudio/kaudiohardwarepropertydefaultinputdevice)
- [Core Audio service reset](https://developer.apple.com/documentation/coreaudio/kaudiohardwarepropertyservicerestarted)
- [macOS workspace wake notification](https://developer.apple.com/documentation/appkit/nsworkspace/didwakenotification)

## License

[MIT](LICENSE) — Copyright (c) 2026 Mariotutal.
