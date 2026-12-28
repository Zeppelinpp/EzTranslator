# macOS architecture

`Sources/main.swift` starts the application. `Sources/App/AppDelegate.swift` registers macOS events, owns the menu and Settings window, and connects the modules below.

| Change | Start here |
| --- | --- |
| Right Option timing, text precedence, or release cleanup | `Sources/Interaction/` |
| OCR, screenshots, or clipboard capture | `Sources/TextCapture/` |
| Translation requests, retries, caching, or provider transport | `Sources/Translation/` |
| Saved preferences, provider discovery, or Settings | `Sources/Settings/` |
| Floating panel content, sizing, or screen placement | `Sources/Presentation/` |

1. `RightOptionController` forwards modifier events to `RightOptionSession` and performs its timer, capture, and presentation effects.
2. `SelectionMonitor` submits captured text to `TranslatorService` and publishes the result. The translation module snapshots settings once per request, so retries and cache entries use the same language and provider.
3. `FloatingPanelController` measures the SwiftUI content it displays and repositions the panel on visible updates.

`build.sh` compiles all Swift files under `Sources/` together. Run `./Scripts/test.sh` on macOS to check request handling, hold behavior, and panel layout without installing the app. The test executable uses `Tests/main.swift` in place of the app entry point.

The [glossary](../GLOSSARY.md) defines the interaction terms used here.
