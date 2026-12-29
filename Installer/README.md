# macOS installer

The installer places **Zone Vibe Mic Guard.app** in the current user's `~/Applications` folder. Open that app, connect the headset, then click **Enable / Update**. The setup app invokes the bundled native helper as the current user; the existing transactional installer configures the rule and login service.

There are no package preinstall/postinstall scripts. Installation is restricted to the current-user home domain. It does not guess a console user, run microphone configuration as root, or activate anything for other accounts. The installer itself does not change a running helper; **Enable / Update** is the explicit activation/upgrade step. No compiler, Python, or Terminal is needed by the recipient.

The setup window also provides timed pause, resume, and helper removal. Removing the helper leaves the setup app in place; remove the app from `~/Applications` as well for a complete removal. Closing the setup window leaves the login helper running.

## Build a local preview

```sh
bash Installer/build-package.sh 0.3.0
```

This cross-compiles the setup app and helper for Apple Silicon and Intel with a macOS 13 deployment target, combines each pair into universal binaries, and packages them with Apple's `pkgbuild`/`productbuild`. Build tools are only needed on the developer's Mac.

Outputs in `dist/`:

- `ZoneVibeMicGuard-0.3.0-universal-preview-unsigned.pkg`
- Its SHA-256 checksum.
- `Zone Vibe Mic Guard.app` for local smoke testing.

The preview uses ad-hoc code signatures, not Developer ID signatures. It is **not notarized** and should not be described as ready for frictionless public distribution. Downloaded copies may be blocked by Gatekeeper. Users who trust the software can choose Apple's per-app Open Anyway exception where available. Do not disable Gatekeeper or strip quarantine. See [the free installation routes](../docs/INSTALL.md); signing/notarization remains an optional future distribution path.

## Sign and notarize a distribution build

Use identities already provisioned in the build keychain:

```sh
export MICGUARD_APPLICATION_IDENTITY='Developer ID Application: YOUR NAME (TEAMID)'
export MICGUARD_INSTALLER_IDENTITY='Developer ID Installer: YOUR NAME (TEAMID)'
export MICGUARD_NOTARY_PROFILE='YOUR_EXISTING_NOTARYTOOL_KEYCHAIN_PROFILE'
bash Installer/build-package.sh 0.3.0
```

Both identities are required when signing is requested. The script signs embedded executable code and the app with the application identity and hardened runtime, signs the package with the installer identity, then submits/staples/verifies notarization when a profile is supplied. Without that profile, `signed` does not imply `notarized`.

Certificates/private keys and notarization credentials must remain outside the repository. The current development machine has no valid signing identity, so a Developer ID-signed build cannot be produced here until those are provided. The clearly labeled unsigned preview can still be distributed through GitHub with manual per-app approval instructions.

## Verification

```sh
pkgutil --expand-full dist/ZoneVibeMicGuard-0.3.0-universal-preview-unsigned.pkg /tmp/micguard-pkg-review
"dist/Zone Vibe Mic Guard.app/Contents/MacOS/MicGuardSetup" --smoke-test
```

Inspect the extracted distribution for home-domain-only installation and the payload for only the setup app, helper, metadata, and license. No local microphone settings or identifiers should be packaged. Test the GUI and actual current-user installation separately from a structural package check.

Public release builds still need physical testing on supported Intel/Apple Silicon and older macOS versions; cross-compilation alone does not prove that coverage.

References: [Apple packaging guidance](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution), [Developer ID/notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution), [installer domains](https://developer.apple.com/library/archive/documentation/DeveloperTools/Reference/DistributionDefinitionRef/Chapters/Distribution_XML_Ref.html).
