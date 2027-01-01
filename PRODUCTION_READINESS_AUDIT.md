# Production readiness

Last checked: 2027-01-01, branch `fix/audit-first-six`, including uncommitted changes.

This replaces the report dated 2026-12-31, which contained wrong findings. In particular:
TMDB's v3 API requires its key in the URL, the "stuck" Dune placeholder was the saved badge,
and the tvOS details page can be closed with Back.

## Before releasing

- [ ] Ship a build that contains the watch's TMDB key (`CronicaWatch-Info.plist`). Without it,
      Trending, search and details on the watch cannot load.
- [x] Deploy every field the app sends to CloudKit Production. `CD_numberOfEpisodes` was missing, so
      iCloud rejected uploads from every device from late August 2026 until it was deployed on
      2027-01-01. `testEveryModelFieldIsDeployedToCloudKit` now guards this.
- [ ] Check in CloudKit Console that the error rate is falling back towards 1%, and that Macs upload too.
- [ ] Ship a Mac build with `com.apple.developer.aps-environment`. Mac builds 2.8.1 to 2.8.3 lack
      it, so iCloud can't notify them about changes made on other devices.
- [ ] Merge `fix/ipad-trailer-player` (trailers playing only audio on iPad). It merges cleanly.
- [ ] Check that the Sentry DSN is escaped correctly in `Config/Secrets.xcconfig` on every machine
      that makes release builds. The file is not in git.

## Checked

- Builds: iOS/iPadOS, macOS, tvOS, watchOS and visionOS (Debug).
- Tests: 89 app tests and 46 CronicaCore tests pass.
- Translations: 907 of 907 strings in all 46 languages, with matching placeholders.
- Simulators: iPhone at the largest text size, iPad Air, iPad mini, Apple TV and Apple Watch.

## Not checked

- Real devices, and iCloud sync between them.
- macOS and visionOS beyond building.
- VoiceOver and Reduce Motion in actual use.
- The Share Extension in a language other than English.
- New translations by native speakers.
