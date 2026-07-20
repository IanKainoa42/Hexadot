# hexadot — native iOS app

hexadot is the native SwiftUI edition of the `cascade-hex` browser prototype (which lives in the separate [CascadeGame](https://github.com/IanKainoa42/CascadeGame) repo). It contains no WebView and has no runtime web dependency — the Swift engine is a port, not a wrapper, and the two codebases share nothing.

## Generate and build

```bash
xcodegen generate
DEVELOPER_DIR=/Applications/Xcode-26.6.0.app/Contents/Developer \
  xcodebuild -project CascadeHex.xcodeproj -scheme CascadeHex \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro Max,OS=18.5' build test
```

The native engine preserves the web game's Clash and Instant capture rules, simultaneous wave resolution, terrain collapse, frozen hexes, bulwarks, limited momentum moves, AI seats, hints, turn-memory timer, and winning-move replay.

## Access and multiplayer

- Free players can start three games per calendar day.
- `com.ianrichardson.cascadehex.fullgame` is a $2.99 non-consumable purchase that unlocks unlimited games, additional local human seats, and online play.
- Online play uses Game Center turn-based matches for two to four participants. Game Center stores a versioned `OnlineMatchSnapshot` after each completed turn.
- `Config/hexadot.storekit` is the local StoreKit configuration used by the shared Run scheme.

## Structure

- `Sources/Engine/` — pure board types and deterministic cascade resolution.
- `Sources/Features/Game/GameStore.swift` — turn ownership, AI, timers, animations, and replay.
- `Sources/Features/Game/HexBoardView.swift` — native SwiftUI Canvas renderer and touch hit-testing.
- `Tests/CascadeHexTests/` — engine parity tests for the important capture and terrain rules.
