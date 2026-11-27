# AppVolumes

A macOS menu bar app that sets the volume of each app separately, similar to SoundSource. It uses Core Audio process taps to capture each app's audio and scale it.

## Requirements

- macOS 14.2 or later (Core Audio process taps)
- Xcode Command Line Tools (provides `swift`, `swiftc`, `codesign`, `iconutil`):
  ```sh
  xcode-select --install
  ```
  Swift 5.9 or newer is required.

## Compile

```sh
git clone https://github.com/FlaviusA/MacOSAudioRoutingApp.git
cd MacOSAudioRoutingApp
./build.sh
```

`build.sh` does the following:

1. Builds a universal (arm64 + x86_64) release binary with `swift build`.
2. Assembles `build/AppVolumes.app` (binary, `Info.plist`, generated app icon).
3. Ad-hoc code signs the bundle.

The result is `build/AppVolumes.app`.

## Install and run

Either drag `build/AppVolumes.app` into `/Applications`, or run:

```sh
./install.sh
```

which builds, copies the app to `/Applications` and launches it.

To run it without installing: `open build/AppVolumes.app`.

## First launch

The app lives in the menu bar (no Dock icon). When macOS asks for audio capture permission, click **Allow**. Without it, per-app volume cannot work. If you dismissed the prompt, enable it under System Settings > Privacy & Security.

Play audio in an app, then use the slider for that app in the menu bar window.

## Troubleshooting

- `swift: command not found`: install the Command Line Tools (see above).
- Gatekeeper blocks the app: it is ad-hoc signed, so right-click the app and choose Open, or run `xattr -dr com.apple.quarantine build/AppVolumes.app`.
- Rebuilding changes the ad-hoc signature, so macOS may ask for the audio permission again.

## Project layout

- `Sources/AppVolumes/`: app source (`App.swift`, `Mixer.swift`, `TapSession.swift`, `CoreAudioUtil.swift`)
- `tools/icon.swift`: generates the app icon during the build
- `Info.plist`: bundle metadata and the audio capture usage description
- `build.sh`, `install.sh`: build and install scripts
