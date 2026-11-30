# Tailwind

A personal iOS flight search app built on Google Flights data. Distributed via TestFlight only.

- `FlightKit/`: the search engine, a Swift port of [fli](https://github.com/punitarani/fli) (MIT, see `FlightKit/FLI-LICENSE.txt`). It runs on the phone and has no server.
- `Tailwind/`: the SwiftUI app (created in Xcode, see step 4).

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

### 4. Create the app project

1. Xcode → File → New → Project → **iOS App**.
2. Product Name: `Tailwind` · Interface: SwiftUI · Language: Swift · Storage: None · Team: your developer account.
3. Save it in **this repo's root folder**, and uncheck "Create Git repository" (the repo already exists).
4. File → Add Package Dependencies → **Add Local…** → choose the `FlightKit` folder → add the `FlightKit` library to the Tailwind target.
5. In the Tailwind target → General, set Minimum Deployments to **iOS 26.0**.
6. Plug in your iPhone, select it as the run destination, and press Run.
