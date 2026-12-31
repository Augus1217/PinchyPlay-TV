<img src="docs/crab.png" width="96" alt="A crab with a play button for a body">

# PinchyPlay TV

A YouTube app for Apple TV, made for the remote. No ads, your normal YouTube account, and the same quick Rust core as [PinchyPlay for iPhone](https://github.com/TrapNewz/PinchyPlay).

Unofficial. Not connected to YouTube or Google. Its name was RustTube TV until version 0.3.7.

> **Early version.** It was only tried in a simulator so far. Please [tell me](https://github.com/TrapNewz/PinchyPlay-TV/issues) how it runs on your Apple TV.

![Home with topics, videos and Shorts](docs/pictures/home.jpg)

<p>
  <img src="docs/pictures/channel.jpg" width="49%" alt="A channel with its newest videos">
  <img src="docs/pictures/settings.jpg" width="49%" alt="The settings">
</p>

## What it does

- **Your YouTube:** recommendations, subscriptions, history and playlists, or no account at all
- **Signing in** with a code on your phone. The app never sees your password
- **No ads:** they are never asked for
- **Apple's own player:** captions, languages, speed, quality and chapters
- **SponsorBlock:** jumps over paid parts and more, off until you turn it on
- Goes on where you stopped, and plays the next video by itself
- Up to 1080p. YouTube's 4K comes in formats an Apple TV can't play this way

There are no downloads and no comments.

## Install

Needs tvOS 18 or newer, and a computer. Apple does not allow apps like this in the App Store.

**Atvloadly**

1. In [Atvloadly](https://github.com/bitxeno/atvloadly) 0.6 or newer, open **Settings**, **AltStore Sources** and add this one:

   ```
   https://raw.githubusercontent.com/TrapNewz/PinchyPlay-TV/main/apps.json
   ```

2. On its install page choose **Source** and take PinchyPlay TV from there. Atvloadly looks for new versions by itself, and installs them if you allow it.

The list is there once version 0.4.0 is out. It is only for Apple TV, the iPhone app has its own.

**Other tools**

1. Download `PinchyPlayTV.ipa` from the [releases](https://github.com/TrapNewz/PinchyPlay-TV/releases). It is not signed.
2. Install it with a tool that signs apps for Apple TV, for example Sideloadly.

The app tells you when there is a new version. It only looks here, and the iPhone app only looks at its own list, so the two never mix up.

## Build it yourself

Needs a Mac with Xcode 26, [Rust](https://rustup.rs) and [XcodeGen](https://github.com/yonaskolb/XcodeGen). The core and everything without a screen come from the iPhone app, in the folder `shared`.

```bash
git clone --recurse-submodules https://github.com/TrapNewz/PinchyPlay-TV
cd PinchyPlay-TV
cd shared
rustup target add aarch64-apple-tvos aarch64-apple-tvos-sim
cargo build --release --target-dir ../target --target aarch64-apple-tvos --target aarch64-apple-tvos-sim
cd ..
xcodegen
open RustTubeTV.xcodeproj
```

Made with Claude. GPL-3.0.
