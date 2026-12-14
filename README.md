# Tailwind

A personal iOS flight search app built on Google Flights data. Distributed via TestFlight only.

- `FlightKit/`: the search engine, a Swift port of [fli](https://github.com/punitarani/fli) (MIT, see `FlightKit/FLI-LICENSE.txt`). It runs on the phone and has no server.
- `Tailwind/`: the SwiftUI app, its widget and its price-alert notification extension (see step 4).

## Setup on your Mac

### 1. Check the engine's offline tests

```bash
cd FlightKit
swift test
```

All tests should pass. They check that FlightKit builds the same request tokens as Python fli and decodes a captured Google Flights page the same way.

### 2. Run a live search

```bash
swift run tailwind-cli SJC JFK 2026-12-20
swift run tailwind-cli SJC JFK 2026-12-20 2026-12-27   # round trip
```

### 3. Compare with Python fli

```bash
pip install flights
fli flights SJC JFK 2026-12-20
```

The flights and prices should match. Small differences in which rows appear are normal, because Google varies results slightly between requests.

If a live search fails, save the raw page and send it over:

```bash
swift run tailwind-cli SJC JFK 2026-12-20 --html page.html
```

### 4. Run the app

1. Open `Tailwind/Tailwind.xcodeproj` in Xcode 27 or later. FlightKit comes in as a local package.
2. Pick your team under Signing & Capabilities for the Tailwind, TailwindWidgetExtension and TailwindNotification targets.
3. Plug in your iPhone (iOS 27.0 or later), select it as the run destination, and press Run.

The app also runs in the simulator, including the iPhone Duo simulator for the wide two-page layout.

### 5. Ship a TestFlight build

1. Raise the build number (Tailwind target → General → Build) and, for a new release, the version.
2. Move the "Next build" notes in `CHANGELOG.md` under a heading for that version.
3. Product → Archive, then Distribute App → TestFlight & App Store.

The app declares no tracking and no collected data in `Tailwind/Tailwind/PrivacyInfo.xcprivacy`, and its export compliance answer (no non-exempt encryption) is set in the project, so uploads skip both questions.
