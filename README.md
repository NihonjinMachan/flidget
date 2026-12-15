# Flidget

An iOS app + Home Screen widget. Enter a flight number, save it, and the widget shows the route with a green progress arrow that moves toward the destination.

## Requirements
- Xcode 15+ (built with Xcode 27.2)
- iOS 17.0 or later
- No API keys. Data comes from planedata.io (free, non-commercial, credit to The OpenSky Network).

## Run it
1. Install XcodeGen if you do not have it: `brew install xcodegen`
2. Generate the project: `xcodegen generate`
3. Open `Flidget.xcodeproj` in Xcode.
4. Select the `Flidget` scheme and a simulator or your iPhone.
5. Set your Team under Signing & Capabilities for **both** targets and make sure the App Group `group.com.naqeeb.flidget` exists in your developer account. Change the bundle IDs and App Group ID in `project.yml` / `Config/*.entitlements` / `Shared/SharedStore.swift` to your own if needed.
6. Run the app, type a flight number (for example `UA1759`), and tap **Add to Home Screen**.
7. Long-press the Home Screen, tap **+**, choose **Flidget**, add the widget, then long-press it → **Edit Widget** to pick a saved flight.

## What is in the box
- `Flidget/` — app: add a flight number, saved list, how-to guide
- `FlidgetWidget/` — WidgetKit extension (small + medium) with App Intents configuration
- `Shared/` — API client, data models, App Group store, route progress view
- `Config/` — entitlements with the App Group
- `project.yml` — XcodeGen config

## Data notes
- Endpoint: `GET https://planedata.io/api/callsign/{flight}` (accepts IATA like `UA1759` and ICAO like `UAL1759`).
- Progress = 1 − `remaining_km / total_km`. When the plane is out of receiver coverage, the widget shows the arrow in a dashed, faded style.
- No gates, delays, or airline notices: those are not in open ADS-B data.
- WidgetKit controls refresh timing. Expect the arrow to update in steps (about every 15 minutes in flight).
