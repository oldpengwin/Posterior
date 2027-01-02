# Posterior

![Posterior](Brand/Posterior-Icon-512.png)

A private, native iPhone and iPad reader for **LessWrong**, the **EA Forum**, and the **Alignment Forum**. Built by Frost. Free, open source, and local-first.

Posterior keeps each forum's own reading language instead of flattening them into one invented feed. A source menu and centre tabs switch between the three sites; the feed, account, drafts, and reader follow the selected source. The shared offline library keeps only the pages you choose and removes them when the window you selected ends.

## What it does

- **Three forum worlds.** LessWrong's cream and moss editorial rows, the EA Forum's white/teal card grid with previews, and the Alignment Forum's cream/indigo editorial treatment. ET Book for LessWrong and Alignment display, New York for reading, SF Pro for native UI.
- **Native navigation.** A standard native tab bar for Home, Library, Search, and You; a top source switcher with the selected forum's mark menu and native source tabs.
- **Your accounts, on your device.** Sign-in happens directly with the selected forum. The password is never stored; only the returned session token is kept in the iOS Keychain. Accounts, drafts, and search are separate per source.
- **Offline library.** Save a post for **3, 7, or 30 days**. The app stores a compressed archive of sanitized HTML, extracted text, and downscaled images, rendered by WebKit on the device. Expiry reminders are scheduled locally. "Keep Longer" offers the same three windows. No ZIM; the Markdown/HTML rendering path was explicitly chosen.
- **Listen.** System TTS with the best installed Apple voice by default, enhanced/premium voice selection, speed and pitch, background playback while the phone is locked, lock-screen controls, and three modes: full-text word highlighting, one-word focus, and captions.
- **RSVP.** A silent speed reader with an optimal-recognition-point highlight, punctuation pauses, back/forward five, a draggable words-per-minute slider, and persisted WPM.
- **Reading noise.** White, inverse-A-weighted grey, and brown seamless loops, with volume and a timer. Noise can play alongside narration.
- **Drafts.** Local recovery merged with the selected forum's drafts; Markdown editing and sync.
- **Search and profiles.** Profile search and a profile's posts, using the selected forum's own search surface.
- **EPUB.** DRM-free reflowable EPUB import through the shared reader.
- **Ranking.** The LessWrong `recalculateScore` hot path (base score + frontpage/curated modifiers, age + 2, exponent 1.15) is implemented in `PosteriorCore` with tests; the Recommended feed uses the selected forum's feed data.
- **Privacy.** No developer backend, analytics, ads, tracking, crash SDKs, or in-app purchases. The app talks directly to the selected forum and image hosts.

Hacker News is on the evaluation list, not enabled. It is a link/comment-first model and does not share the ForumMagnum article, account, or draft contract; it will not be added as a source until that contract is genuinely equivalent.

## Privacy

No account is created with Posterior. The developer operates no server, database, or analytics account for the app. The app reads and writes only what you choose, on your device.

Read the full [privacy policy](docs/privacy.html) and [support page](docs/support.html). The working compliance register, with sources and open controls, is [COMPLIANCE.md](COMPLIANCE.md); third-party licences are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Build

Requirements: Xcode 26 or later, iOS 18 SDK simulator, and XcodeGen.

```sh
xcodegen generate
xcodebuild \
  -project Posterior.xcodeproj \
  -scheme Posterior \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  test
```

The core package is independent of UIKit:

```sh
swift test --package-path Packages/PosteriorCore
```

CI uses GitHub's `macos-15-intel` runner, Xcode 26, and the official XcodeGen release binary. The iOS 18 deployment target is forward-compatible with iOS 27.

## Repository map

| Path | What it is |
|---|---|
| `App/Sources/` | SwiftUI app, forum API, reader, library, drafts, narration, RSVP, noise |
| `App/Resources/Reader/` | Local reader HTML/CSS/JS, ET Book webfonts, KaTeX |
| `App/Resources/Noise/` | Generated white/grey/brown reading loops |
| `Packages/PosteriorCore/` | Pure Foundation ranking, expiry, RSVP, narration segmentation |
| `Brand/` | Supplied master mark and derived app icon |
| `tools/` | Reproducible icon and noise generation |
| `Tests/` | Xcode app fixtures and tests |
| `.github/workflows/` | Simulator CI and signed TestFlight archive/upload |

## Releasing

The TestFlight route is `.github/workflows/ios-testflight.yml`: manual App Store distribution signing, archive, export, and `altool` upload. Distribution certificate, private key, provisioning profile, and App Store Connect key are stored only in GitHub Actions secrets.

App Store Connect's API does not support creating app records. An app record for `Posterior` with bundle ID `com.oxfrost.posterior` (SKU `POSTERIOR-001`) must exist in App Store Connect before the upload step can deliver a build.

## License and independence

MIT. © 2027 Frost. See [LICENSE](LICENSE).

Posterior is independent and is not affiliated with LessWrong, the Centre for Effective Altruism, the EA Forum, the Alignment Forum, or Hacker News. The source marks and names belong to their respective owners.
