# Install Stereo Guard

No Apple Developer membership is required. The prebuilt package is unsigned and unnotarized.

The current release is the [Stereo Guard 0.8.0 preview](https://github.com/Mariotutal/stereo-guard/releases/tag/v0.8.0).

## 1. Download the installer

Download the current unsigned package from [GitHub Releases](https://github.com/Mariotutal/stereo-guard/releases). If macOS blocks it, use **System Settings → Privacy & Security → Open Anyway**. [Apple’s instructions](https://support.apple.com/en-gb/102445).

Then:

1. Open the package and complete the current-user installation.
2. Open **Stereo Guard** from the Applications folder inside your home folder.
3. Choose **Enable** from the menu bar.

The installer places files only in your home folder. It does not ask for an administrator password.

## 2. Homebrew

```sh
brew tap mariotutal/tap
brew install --build-from-source mariotutal/tap/stereo-guard
micguard install
micguard status
```

Homebrew compiles the versioned source on your Mac. It does not start the login helper during `brew install`. Run `micguard install` to activate it. The menu bar app is only in the installer.

The formula was called `zone-vibe-mic-guard` before 0.8.0. To move from it, run `brew update`, `brew upgrade mariotutal/tap/stereo-guard`, then `micguard install`.

## 3. Build from source

```sh
git clone https://github.com/Mariotutal/stereo-guard.git
cd stereo-guard
sh build.sh
.build/native/micguard install
.build/native/micguard status
```

## Upgrade from an earlier Stereo Guard

Installing the package replaces the app, not the running helper. Quit the old menu, open Stereo Guard again, and choose **Update Helper**. From Terminal, run `micguard install` with the new helper. Settings, shortcuts, and remembered microphones stay in place.

## Upgrade from Zone Vibe Mic Guard

If the older helper is already running, install Stereo Guard and choose **Enable**, or run `micguard install`. Stereo Guard stops the older login item and copies a valid preferred-microphone choice forward.

## Choose a different microphone

```sh
"$HOME/Library/Application Support/StereoGuard/micguard" devices
"$HOME/Library/Application Support/StereoGuard/micguard" configure \
  --preferred-input-uid 'PREFERRED_MIC_UID_FROM_DEVICES'
```

By default, Stereo Guard blocks Bluetooth headset microphones and restores the preferred microphone. USB and other non-Bluetooth microphones stay available.

You can also set fallbacks, allow a specific headset mic, allow Bluetooth headset microphones, block the iPhone Continuity microphone, lock input volume, or turn notices off:

```sh
"$HOME/Library/Application Support/StereoGuard/micguard" configure \
  --add-fallback-input-uid 'FALLBACK_MIC_UID'
"$HOME/Library/Application Support/StereoGuard/micguard" configure \
  --add-allowed-input-uid 'HEADSET_MIC_UID'
"$HOME/Library/Application Support/StereoGuard/micguard" configure --allow-bluetooth
"$HOME/Library/Application Support/StereoGuard/micguard" configure --block-continuity
"$HOME/Library/Application Support/StereoGuard/micguard" configure --lock-input-volume current
"$HOME/Library/Application Support/StereoGuard/micguard" configure --no-notifications
"$HOME/Library/Application Support/StereoGuard/micguard" use-headset
"$HOME/Library/Application Support/StereoGuard/micguard" listening
"$HOME/Library/Application Support/StereoGuard/micguard" meeting
"$HOME/Library/Application Support/StereoGuard/micguard" pause --until-app 'zoom.us'
"$HOME/Library/Application Support/StereoGuard/micguard" bluetooth
"$HOME/Library/Application Support/StereoGuard/micguard" connect --name 'DEVICE_NAME'
"$HOME/Library/Application Support/StereoGuard/micguard" disconnect --name 'DEVICE_NAME'
"$HOME/Library/Application Support/StereoGuard/micguard" reconnect
```

The menu bar also has Listening and Meeting profiles, pause until a call app quits, reconnect for the last audio headset, and a Settings window. `--remove-fallback-input-uid`, `--remove-allowed-input-uid`, `--add-blocked-input-uid`, and `--remove-blocked-input-uid` work the same way. Settings can change the keyboard shortcuts and choose whether the menu opens at login. Shortcuts and AppleScript can use `stereoguard://pause`, `stereoguard://resume`, `stereoguard://listening`, `stereoguard://meeting`, and `stereoguard://reconnect`.

## Pause and status

```sh
"$HOME/Library/Application Support/StereoGuard/micguard" pause --minutes 30
"$HOME/Library/Application Support/StereoGuard/micguard" resume
"$HOME/Library/Application Support/StereoGuard/micguard" status
```

The menu bar can do the same pause and resume actions. Closing the menu does not stop the helper.

## Remove

```sh
"$HOME/Library/Application Support/StereoGuard/micguard" uninstall
```

This deletes the helper and its settings. Then move **Stereo Guard** from the home Applications folder to Trash if you installed the package.
