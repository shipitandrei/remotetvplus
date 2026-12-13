# RemoteTV+

An iPhone remote for Samsung TVs, written in SwiftUI. It finds TVs on the local
network, connects through the TV's WebSocket remote-control channel, and drives
the UI like the physical remote: a swipeable trackpad, a collapsible tray for
the secondary keys, and a text field that types on the TV.

Unofficial project. Not affiliated with Samsung.

## Features

- TV discovery over Bonjour (`_samsungmsf._tcp`) with a subnet-scan fallback
- First-connect approval: the TV asks for permission and issues a token the app
  stores and reuses, so later connections skip the approval
- Reconnects to the last TV on launch
- D-pad with tap, swipe, and hold-on-edge gestures; transport, volume, input,
  and power keys in a bottom tray
- Text input that types on the TV and ends with Enter
- Dark UI, iPhone only, portrait

## Requirements

- iOS 26.0 or later
- A Samsung TV on the same Wi-Fi network

## Building

Open `ios/SamsungRemote.xcodeproj` in Xcode and run the `SamsungRemote` scheme.
Building for the simulator needs no signing; a physical iPhone needs your own
Apple signing credentials.

There is no server component. The app talks to the TV directly over the local
network: HTTP on port 8001 for the status check, WebSocket on 8002 for the
remote-control channel.

## CI

`.github/workflows/ios.yml` compiles the app on GitHub Actions and uploads an
unsigned IPA on every push to `main`, so every commit is verified to build.

## Browser prototype

`index.html` is a standalone mockup of the remote UI. Open it in a browser to
try the trackpad and tray gestures; it does not connect to a TV.

## Credits

TV discovery in `ios/SamsungRemote/SamsungTVConnection.swift` is adapted from
[TVKit](https://github.com/HelgeSverre/couch-remote). See
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for the full notice.

## License

[MIT](LICENSE)
