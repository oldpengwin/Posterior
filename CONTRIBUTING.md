# Contributing

Posterior is a small, auditable SwiftUI app. Contributions that keep it small, local-first, and faithful to each source's interface are welcome.

## Before changing anything

- Open an issue for a new source, a ranking change, or anything that sends data anywhere other than the selected forum.
- Read `PRODUCT.md` and `DESIGN.md`. The product is a local-first multi-forum reader, not a social network.
- Never add analytics, ads, a developer backend, tracking, account mirroring, or a third-party SDK that sends data off the device.

## Build and test

```sh
xcodegen generate
swift test --package-path Packages/PosteriorCore
xcodebuild -project Posterior.xcodeproj -scheme Posterior \
  -destination 'platform=iOS Simulator,name=iPhone 17' test
```

CI uses the official XcodeGen release binary and the GitHub `macos-15-intel` runner with Xcode 26. Do not add Codemagic or a second CI service.

## Code

- Swift 6 strict concurrency; `@MainActor` for UI and UI-owned state; pure logic in `PosteriorCore`.
- Do not add a dependency when Foundation, SwiftUI, or the existing SwiftSoup/ZIPFoundation can do the job.
- Sanitization is a security boundary. Any HTML entering the reader goes through `HTMLProcessor`; any archive/image path is validated; refused paths are refused, not cleaned into something plausible.
- Keep source-specific policy on `Forum` and `ForumTheme`; keep app shell policy in the shell. Do not orphanish the source switcher.
- Comments explain non-obvious invariants, not line-by-line mechanics.
- No secrets in source, logs, UserDefaults, or tests. Signing material lives only in GitHub Actions secrets and locally outside the repository.

## Pull requests

- One concern per PR. Include the command and result for every check you ran, and state what you did not run.
- Add tests when you change ranking, expiry, RSVP/narration segmentation, import parsing, or any boundary that can refuse input.
- Re-review the full diff before opening the PR. Remove scratch scripts, debug output, and local signing files.
- For authentication, data, or security changes, request an independent review.
