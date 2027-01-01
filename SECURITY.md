# Security

## Supported versions

The current App Store/TestFlight build is the supported version.

## Reporting a vulnerability

Use GitHub's private vulnerability reporting on this repository. Do not open a public issue for a vulnerability, and do not include passwords, session tokens, private forum content, or signing material in a report.

## What this app is responsible for

- Sanitizing untrusted HTML before it reaches the local reader WebView.
- Refusing path traversal and unsafe archive/image paths.
- Keeping the selected forum's session token in the iOS Keychain and never persisting the password.
- Not sending credentials, drafts, or reading data to a developer-operated server.
- Bounded network responses and bounded image/archive processing.

## What this app is not responsible for

- The security or moderation of LessWrong, the EA Forum, the Alignment Forum, or Hacker News.
- The external pages reached through a post's outbound link.
- A compromised device, OS, or user Apple ID.
- The App Store Connect or Apple signing infrastructure.
