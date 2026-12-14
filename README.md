# Tailwind

A personal iOS flight search app built on Google Flights data. Distributed via TestFlight only.

- `FlightKit/`: the search engine, a Swift port of [fli](https://github.com/punitarani/fli) (MIT, see `FlightKit/FLI-LICENSE.txt`). It runs on the phone and has no server.
- `Tailwind/`: the SwiftUI app (open it in Xcode, see step 4).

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

The project is checked in, so there's nothing to create.

1. Open `Tailwind/Tailwind.xcodeproj` in Xcode 27 or later. It already uses `FlightKit` as a local package.
2. The app, its widget and its notification extension target **iOS 27.0**.
3. Pick your team under Signing & Capabilities if Xcode asks (the app and widget share an app group).
4. Plug in your iPhone, or pick the iPhone Duo simulator, and press Run.

### 5. Ship a TestFlight build

1. Run `swift test` in `FlightKit` (step 1).
2. Bump `CURRENT_PROJECT_VERSION` (and `MARKETING_VERSION` for a new version) on all three targets, and commit it as `build(project): version X (build N)` (see `docs/COMMITS.md`).
3. Move the "Next build" notes in `CHANGELOG.md` under the new version.
4. Product → Archive, then Distribute App → TestFlight.
