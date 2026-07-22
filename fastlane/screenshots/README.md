# App Store screenshots

Regenerate everything — capture and captions — with one command from the project root:

```sh
./scripts/capture_app_store_screenshots.sh
```

That runs `CascadeHexUITests.testCaptureAppStoreScreenshots()` on an iPhone and an
iPad simulator, pulls the screenshots out of the `.xcresult`, and composites the
captions. Output: seven 1284 x 2778 iPhone 6.5-inch images and seven 2064 x 2752
iPad Pro 13-inch images in `en-US/`, plus the raw captures in `screenshot_sources/`.

If you only changed the marketing frame, re-composite from the existing sources
without re-running the simulators:

```sh
DEVELOPER_DIR=/Applications/Xcode-26.6.0.app/Contents/Developer \
  xcrun swift scripts/make_app_store_screenshots.swift
```

The first three images are deliberately one continuous lesson: **BUILD → BURST →
CAPTURE**. They show the same board primed, mid-cascade, and after a 29-burst swing.
The remaining shots broaden the story to momentum moves, collapsing terrain,
four-player competition, and victory. Keep that narrative order when changing copy.

## Why the boards look good

Every board comes from `ScreenshotScenario` (`Sources/Features/Game/ScreenshotScenario.swift`),
which replays the real `CascadeEngine` headlessly against a fixed PRNG seed and stops
at a chosen moment — a 28-burst chain waiting to fire, a finished game, a board eroded
by brittle terrain. The app loads one with `-seed-board <scenario>` (DEBUG only).

This exists because the boards cannot be reached by scripting taps: the in-game AI
jitters its scoring with `Double.random`, so the same taps produce a different board
every run, and the victory screen needs a full elimination that takes ~160 turns.

Each scenario is pinned to a verified seed, and the comments above them record what
that seed produces. **Changing a seed, a stop condition, or the AI heuristic in
`GameStore.bestSeedMove` changes the boards** — re-run the capture and look at the
results rather than assuming they still land well.
