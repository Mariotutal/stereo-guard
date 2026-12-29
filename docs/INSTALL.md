# Install Stereo Guard

No Apple Developer membership is required. The prebuilt package is unsigned and unnotarized.

Stereo Guard 0.4.0 is the current source in this repository. The latest published GitHub release may still be Zone Vibe Mic Guard 0.3.0 until a Stereo Guard package is uploaded.

## 1. Download the installer

Download the current unsigned package from [GitHub Releases](https://github.com/Mariotutal/stereo-guard/releases). If macOS blocks it, use **System Settings → Privacy & Security → Open Anyway**. [Apple’s instructions](https://support.apple.com/en-gb/102445).

Then:

1. Open the package and complete the current-user installation.
2. Open **Stereo Guard** from the Applications folder inside your home folder.
3. Choose **Enable** from the menu bar.

The installer places files only in your home folder. It does not ask for an administrator password.

## 2. Homebrew

Until a Stereo Guard release is published, Homebrew still installs the earlier formula:

```sh
brew tap mariotutal/tap
brew install --build-from-source mariotutal/tap/zone-vibe-mic-guard
micguard install
micguard status
```

Homebrew compiles the versioned source on your Mac. It does not start the login helper during `brew install`. Run `micguard install` to activate it.

## 3. Build from source

```sh
git clone https://github.com/Mariotutal/stereo-guard.git
cd stereo-guard
sh build.sh
.build/native/micguard install
.build/native/micguard status
```

## Upgrade from Zone Vibe Mic Guard

If the older helper is already running, install Stereo Guard and choose **Enable**, or run `micguard install`. Stereo Guard stops the older login item and copies a valid preferred-microphone choice forward.

## Choose a different microphone

```sh
"$HOME/Library/Application Support/StereoGuard/micguard" devices
"$HOME/Library/Application Support/StereoGuard/micguard" configure \
  --preferred-input-uid 'PREFERRED_MIC_UID_FROM_DEVICES'
```

By default, Stereo Guard blocks Bluetooth headset microphones and restores the preferred microphone. USB and other non-Bluetooth microphones stay available.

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

Then move **Stereo Guard** from the home Applications folder to Trash if you installed the package.
