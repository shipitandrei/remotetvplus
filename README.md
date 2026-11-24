# Samsung TV Remote

The browser prototype lives at `index.html`. The native iPhone implementation lives under `ios/SamsungRemote` and uses Apple frameworks only.

The iOS build runs on GitHub Actions because the local development device does not have an Xcode toolchain. The workflow compiles and tests without signing; installing on a physical iPhone requires Apple signing credentials.
