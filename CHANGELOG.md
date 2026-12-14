# Changelog

Tailwind is a personal iOS app for finding the cheapest flights on Google
Flights, built in SwiftUI with no server. TestFlight only.

## Next build (unreleased)

- Price history: a saved trip keeps every price check and shows it as a
  chart with its low, high and your target line. The "lowest since you
  saved it" alert now only says so when it's true
- Any flight these days: a switch on a watched trip that follows the
  cheapest flight on your dates (keeping your times and stops) instead of
  only the one you saved, so it never goes "unavailable" when a schedule
  changes. It checks right away when you turn it on
- Nonstop only: a switch in Search's options (the sliders button) that
  keeps flights with stops out of results, returns, nearby airports and
  saved-trip price checks
- Nearby days: results show the 3 days either side of your date with
  their cheapest fare, the cheaper ones in green, and "Save $40 on Thu"
  when one beats yours. Tap a day to search it (same length of stay); the Search panel
  moves to the new dates too.
  Try the engine alone with `swift run tailwind-cli SFO RDU 2026-12-20 --dates 3`
- Routes on the map show both ends more often: SFO to JFK, SFO to
  London and New York to Sydney no longer cut an airport off on iPhone
  Duo open, and the map re-frames when you switch to satellite
- On iPhone Duo open, the side column drags down like the panel does
  when closed, showing more of the map
- On iPhone Duo open, the side column uses its full width: city names,
  times and flight details no longer cut off a quarter of the way early
- iPhone Duo held tall gets the map with the panel below it, like a
  phone, instead of a side column that left the map a sliver
- iPhone Duo folded like a book puts the panel on the left page and the
  map on the right; folded like a laptop, the half-height panel stops
  just below the fold
- On iPhone Duo open, the airport, date, options and travelers sheets
  come up on the left page, next to the ticket, instead of across the fold
- On iPhone Duo open, single-column screens such as a trip opened from
  Ask sit on the left page instead of across the fold
- Settings on iPhone Duo open: the list on the left page, the setting
  you tap on the right
- Ask on iPhone Duo open: the intro and suggestions stay on the left
  page while the conversation runs on the right
- Setup on iPhone Duo open reads like a spread: each question on the
  left page, where you answer it on the right
- On iPhone Duo, long routes on the globe fit the part of the map you
  can see, instead of running off under the column and the tab bar
- In a flight row too narrow for both, the "Cheapest" note goes under
  the times instead of cutting them off
- On iPhone Duo open, Search's sheets are opaque, so the orange button
  no longer glows through them
- iPhone Duo closed and turned sideways, or held tall, frames long routes
  in the strip of map above the panel instead of behind it
- A trip's screen always scrolls down to the travel tip and details,
  even when the list behind it is short
- The route drawing is smooth: the line grows right behind the plane as
  it glides, and routes are framed closer in
- Picking a destination plays in order: the panel settles at half
  height, the map moves to show both ends, then the line draws
- Routes no longer come out zoomed far in after typing in the airport
  picker
- Trips shows watched trips in the same big rows as results and Search:
  airline logo, dates and price, the route and the times
- Typing in the airport picker no longer lags, and saving happens in the
  background
- Ask gets the on-device model ready when you open it, so the first
  answer comes sooner
- Search opens on your home airports up close and centered in the map
  above the panel
- The Apple Maps logo and Legal link sit just above the panel Search
  opens with, instead of floating mid-map
- In the airport picker, the return key picks the top row (marked ↩)
- Trip screens opened from the Search list or Ask zoom back into their
  row; the map button's glass no longer stutters
- Clear your recent searches from the "Recent and saved" header (saved
  trips stay)

- When a search fails, results say why and what to do: "You're offline"
  with no connection, "Google Flights is slow" on a timeout, "Too many
  searches" when Google is rate-limiting, instead of a raw system message
- "No flights found" points at the filter that's probably hiding them:
  Nonstop only, your time window, or both
- Google's rate limits (HTTP 429) and server errors are retried like other
  hiccups before a search gives up, and read as plain sentences
- Price checks stop early when the phone is offline instead of timing out
  on every saved trip, and an offline check no longer skips that day's
  nearby-airport look
- Saved trips survive a damaged library file: one unreadable trip is
  skipped instead of emptying Trips, and an unreadable file is kept as a
  backup before the next save
- VoiceOver reads each flight as one line, airline first: "United, UA 481,
  Nonstop, 5 hours, 2 minutes, San Francisco to Raleigh/Durham, …", and
  the home-airport chips in onboarding say "Remove SFO"
- Privacy manifest (UserDefaults, no tracking) for App Store Connect
- FlightKit tests cover the search flow: bad queries, rate limits, server
  errors, a retry that recovers, empty pages and the time and stop filters
- README: the app targets iOS 27.0, opens from the checked-in project, and
  has TestFlight release steps

## 3.0 — Calm (build 5, Dec 2 2026)

- The map holds still when you move the panel, like Flighty: the route is
  framed once and the panel slides over it
- Search opens calm: just "Where to?", where you fly from, and a few recent
  routes. Dates appear after a destination, Search after the dates
- Your home airports are searched together (SFO + SJC), and any city or
  country with several airports can be searched as one ("All airports")
- The airport picker finds places with no airport too (Lake Tahoe, Banff,
  Disneyland) and flies you to the nearest one
- Travelers, cabin and trip type fold into one line under the ticket
- Bigger, calmer rows for flight results and recent and saved trips: the
  airline's logo, its flight number, "San Francisco to Raleigh/Durham" and
  the times; the loading placeholders match them
- Pills are spaced to look even; the save star pulses; icons crossfade;
  the panel rubber-bands at its ends
- Smoother panel: drag it from anywhere, it slides instead of resizing, and
  the map stays put; Duo layout fixed
- Tapping a price alert no longer crashes the app, and saved trips show
  their latest price
- Removed the Sunday digest, booking nudge, Compare screen and Fastest sort
- Ask understands towns with no airport, arrival and departure times, and
  dates like "December 10–14", and no longer invents places or travelers
- Ask reads dates the way people say them: "out the 20th, back the 23rd",
  "next Friday", "next month", MLK weekend, weekends that leave Friday or
  Saturday, "fly home in the evening". Trips are round trips unless you
  say one way, and stays over 30 nights are capped with a note
- Ask says when a date isn't on sale yet, and tells "Google didn't answer"
  apart from "no flights" and "none at those times"
- Paris and Tokyo search all their airports
- Ask writes its own short answer instead of reading out a list, shows
  up to three options even for fixed dates, and finds landmarks like Lake
  Tahoe
- Ask counts travelers from how you say it ("my wife and our two kids"),
  moves the trip for "a day later", understands typos and short names
  (Pheonix, NYC), only saves when you ask it to, and tells you when a
  place is a drive rather than a flight
- Ask says hi back, says when a question isn't about flights (visas,
  weather), doesn't turn "somewhere warm" into a place, and reads Spanish
  months

## 2.5 — Map-first (build 4, Nov 30 2026)

- The whole Search flow sits on a full-screen Apple Maps map with a draggable
  panel (low, medium, full), Flighty-style
- Picking an origin zooms to it and drops a dot; picking a destination zooms
  out, draws the route with a plane flying along it, and pops the end dot
- Long routes are framed on the globe; the route stays centered above the
  panel as it moves
- Choosing a flight with a stop redraws the route through the layover
- Map / Satellite toggle, remembered
- Trips shows every saved route on the map; tap one to zoom to it
- One-tap ✕ back to search; tapping the Search tab again does the same
- Tab bar always visible (no more lag when going back)
- Ask: "See it in Trips" after saving
- Ask understands more: towns with no airport (Cary → Raleigh–Durham), "land
  before 5 pm" and "fly home in the morning", leave/return dates like
  "December 10–14", months that fall next year, and says plainly when you
  ask for trains, hotels or booking. It no longer invents a destination,
  dates or extra travelers
- Removed the custom night-chart globe in favor of Apple Maps
- Fewer notifications: removed the Sunday digest and the 3-week booking nudge
- Removed the Compare screen for saved trips
- Results sort by Cheapest or Best (Fastest removed; every row still shows flight time)

## 2.0 — Ask Tailwind

- **Ask tab:** plan trips by just saying them; real flights from real
  searches, ballpark price pictures, countries, cabins, travelers, long
  weekends, "check my calendar"; save by tapping or saying yes
- Runs on Apple Intelligence on the phone (Foundation Models)
- Cabin class and travelers in Search; totals plus per-person prices
- Layover check (tight / comfortable / long, airport changes, self-transfers)
- Trip Tip under the boarding pass
- "May be basic economy" hint
- Trips tab (Booked / Watching / Past) replaces Saved; badge for unseen
  price alerts
- Onboarding step for Ask Tailwind

## 1.5 — Livery

- Redesign: airline liveries as color, paper boarding pass, split-flap codes,
  dense editorial lists
- Trip screen with a dark route map and the pass in a sheet; tear-to-book
- Booked trips and target prices
- Notifications: price drops, jumps, target hit, cheaper nearby, booking
  nudge, countdown, check-in, Sunday digest; background price checks
- Home and lock screen widget with airline logos; rich notifications
- Nine app icons; optional sound effects

## 1.0 — First TestFlight

- FlightKit: a Swift port of the fli library (Google Flights page decoding,
  search URLs, booking links) with tests
- Search with time windows, nearby airports, one-way and round trip
- Results: cheapest and best, favorite airlines boosted within a price
  tolerance, separate-ticket warnings
- Onboarding: home airports, favorite airlines, tolerance
- Saved trips with price refresh, compare, recent searches
- Dark design pass, iPhone Duo layouts
