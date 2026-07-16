# hexadot — native iOS app

hexadot is the native SwiftUI edition of `prototypes/cascade-hex.html`. It contains no WebView and has no runtime web dependency.

## Generate and build

```bash
cd native/CascadeHex
xcodegen generate
DEVELOPER_DIR=/Applications/Xcode-26.6.0.app/Contents/Developer \
  xcodebuild -project CascadeHex.xcodeproj -scheme CascadeHex \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro Max,OS=18.5' build test
```

The native engine preserves the web game's Clash and Instant capture rules, simultaneous wave resolution, terrain collapse, frozen hexes, bulwarks, limited momentum moves, AI seats, hints, turn-memory timer, and winning-move replay.

## Structure

- `Sources/Engine/` — pure board types and deterministic cascade resolution.
- `Sources/Features/Game/GameStore.swift` — turn ownership, AI, timers, animations, and replay.
- `Sources/Features/Game/HexBoardView.swift` — native SwiftUI Canvas renderer and touch hit-testing.
- `Tests/CascadeHexTests/` — engine parity tests for the important capture and terrain rules.
