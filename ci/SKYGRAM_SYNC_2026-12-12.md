# Skygram custom integration — 2026-12-12

Imported AyuGram **custom**, through `e8726663`. The standard branch was not used as the update source.

Preserved Skygram branding, service configuration, camera controls, appearance presets, V.Music integration, local chat features and earlier proxy/security/export fixes.

Integration includes upstream sending controls, ghost exceptions, settings import/export, panel layout controls, adaptive icons/font support, profile customization, inline player work and the latest server-side read-all correction. Features depending on the disabled AyuGram relay remain unavailable.

Skygram additions in this integration:

- Search accessory pills for currency and weather, master/per-source toggles and live relayout; forum tags remain available.
- Optional streak recording/display and account-local automatic upload of liked music into Telegram.
- README describing this fork, unsigned IPA workflow and actual external services.

Validation performed on Linux:

- 53 Python unit tests passed.
- Swift syntax parsing passed for all 246 changed Swift files relative to `fdea9b55`.
- Style specification checks passed for the four theme presets.
- No unresolved Git entries or Swift conflict markers.
- Independent agents reviewed settings integration and player/navigation integration.

These checks do not typecheck against the iOS SDK. The receipt source check requires macOS `plutil` and could not run here. No GitHub Actions build was started. Runtime layout, accessibility, audio, notification privacy, and complete visual parity with the supplied design specification still require iOS verification and further work. In particular this sync does not establish that every screen matches Material/Nothing/iMessage or that every feature has a global toggle.
