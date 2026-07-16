# App Store screenshots

The sibling `screenshot_sources/` images are exact simulator captures produced by
`CascadeHexUITests.testCaptureAppStoreScreenshots()`. Run the deterministic
exporter from this directory's project root to regenerate the captioned assets:

```sh
swift scripts/make_app_store_screenshots.swift
```

The exporter creates three 1284 x 2778 iPhone 6.5-inch images and three
2064 x 2752 iPad Pro 13-inch images in `en-US/`. Captions are fixed in the
script so the submitted listing can be reproduced from the source captures.
