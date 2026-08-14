fastlane documentation
----

# Installation

Make sure you have the latest version of the Xcode command line tools installed:

```sh
xcode-select --install
```

For _fastlane_ installation instructions, see [Installing _fastlane_](https://docs.fastlane.tools/#installing-fastlane)

# Available Actions

## iOS

### ios listing

```sh
[bundle exec] fastlane ios listing
```

Upload hexadot 1.0 listing metadata and screenshots without submitting

### ios metadata

```sh
[bundle exec] fastlane ios metadata
```

Refresh listing text and URLs without changing screenshots or submitting

### ios preflight

```sh
[bundle exec] fastlane ios preflight
```

Run App Store metadata checks without submitting

### ios ship_prepare

```sh
[bundle exec] fastlane ios ship_prepare
```

Create/update a version draft: attach an already-uploaded build + push metadata/screenshots. Does NOT submit.

### ios ship_submit

```sh
[bundle exec] fastlane ios ship_submit
```

Submit the prepared draft version for review, auto-release after approval.

----

This README.md is auto-generated and will be re-generated every time [_fastlane_](https://fastlane.tools) is run.

More information about _fastlane_ can be found on [fastlane.tools](https://fastlane.tools).

The documentation of _fastlane_ can be found on [docs.fastlane.tools](https://docs.fastlane.tools).
