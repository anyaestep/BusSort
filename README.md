# Anya's Bus Sorting

A native, ad-free SwiftUI puzzle game for **iOS 17+** and **macOS 14+** built with Swift 5.9 and zero third-party dependencies.

Untangle gridlocked buses from a 16×16 parking lot, park them into angled curbside holding bays, and load color-matched passenger groups from a revolving station carousel before your bays fill up.

---

## Highlights

- **100% Native SwiftUI & Swift Concurrency** — Runs on iPhone and Mac from a single `BusSortKit` package with `@MainActor` state management and zero external frameworks.
- **Procedural Solvable Levels** — Deterministic level generation across 5 architectural districts (*Morning Meadow*, *Coastal Pier*, *Sakura Terrace*, *Sunset Plaza*, *Twilight Terminal*) with verified booster-free solvability and exact passenger-to-seat parity.
- **Procedural Audio & Taptics** — Built-in pentatonic marimba synthesizer (`AVAudioEngine`) paired with iPhone Taptic Engine haptics — zero bundled audio files, with automatic audio suspension when idle, muted, or backgrounded.
- **Battery & Thermal Friendly** — Single-`Canvas` revolving carousel that pauses automatically when inactive, zero `.repeatForever` animations (avoiding 120Hz ProMotion locks), and pre-cached PCM tone buffers.
- **Customizable Experience** — Switch between 3 bus visual styles (*Clay Extruded*, *Matte Pillow*, *Classic Satin*), filter allowed bus capacities (`3`, `9`, `18`, `27`), or toggle **Zen Mode** (removes countdown loss and grants an extra bay).

---

## Gameplay & Mechanics

Tap any unblocked bus in the lot to drive it into an open curbside bay. Matching 3-person passenger groups board automatically from the central revolving carousel, which refills continuously from the Left (`NEXT`) and Right (`WAIT`) queues. When a bus fills up, it departs and frees its bay.

As levels progress, new mechanics layer in:

- **Mystery Buses** — Hidden color until an adjacent space clears or an exit lane opens.
- **VIP Charter Wildcards** — Dynamically adopt the color of the first reachable passenger group while preserving global seat parity.
- **Color-Bonus Turbo Dock Bay** — Parking a matching-color bus in the highlighted bay awards bonus coins and Fever progress.
- **Ice-Locked Buses** — Unlock after dispatching the required number of other buses.
- **Color-Keyed Barrier Gates** — Block an exit lane until any full matching-color bus departs; tap a closed gate anytime for a quick unlock hint.
- **Priority VIP Riders** — Crowned passengers with move countdowns that award bonus coins when boarded in time.
- **Strict Boarding Gate Boss Levels** — Every 5th level starting at Level 25 restricts boarding to the highlighted 6-row bottom gate.
- **Garage Tunnels** — Queued buses roll out onto the lot once their spawn lane clears.
- **Split Coaches** — Two-tone buses that accept two distinct passenger colors.
- **Multi-Layer Underground Deck** — Lower-deck buses surface automatically once every overlapping upper-deck bus departs.
- **Rush-Hour Countdowns** — Urgent buses that must be dispatched before their move timer hits zero (disabled in Zen Mode).
- **Linked Tandem Pairs** — Coupled buses that require 2 open regular bays and dispatch together atomically.

### Boosters (100% Ad-Free, Earned via Play)

- **Align Stream** — Reorders upcoming passengers to match currently docked buses.
- **Undo Tow** — Reverts the previous move cleanly (including tandem couplings and countdown states).
- **VIP Airlift** — Lifts any surface bus directly into the dedicated VIP parking bay.
- **+1 Bay** — Expands the holding dock up to the maximum bay capacity.
- **Hint** — Highlights the highest-priority valid move (prioritizing urgent countdowns and split-coach matches).

---

## Project Structure

```text
BusSort/
├── Package.swift
├── BusSort.xcodeproj/
├── run.sh                                  # One-command macOS build & launch script
├── Sources/
│   ├── BusSortApp/
│   │   └── BusSortApp.swift                # App entry point
│   └── BusSortKit/
│       ├── Models/
│       │   ├── GameModels.swift            # Core Bus, Passenger, Tunnel, Barrier, GridCoord types
│       │   ├── LevelConfigModels.swift     # Level scaling, layout archetypes & boss rules
│       │   ├── ThemeModels.swift           # Matte-enamel palette, 5 districts & bus styles
│       │   └── PersistenceModels.swift     # Backward-compatible Codable save store
│       ├── Engine/
│       │   ├── GameViewModel.swift         # Core @MainActor state & bus dispatch
│       │   ├── GameViewModel+Boarding.swift
│       │   ├── GameViewModel+Boosters.swift
│       │   ├── GameViewModel+Persistence.swift
│       │   ├── LotGameplayRules.swift      # Shared FlatLotGrid & occupancy rules
│       │   ├── LevelGenerator.swift        # Fast flat-grid DP + bitmask level generator
│       │   ├── LevelGenerator+Features.swift
│       │   ├── LevelGenerator+QueuesAndVerification.swift
│       │   ├── GameStateTypes.swift
│       │   └── TactileFeedbackEngine.swift # Procedural marimba audio & iOS haptics
│       └── Views/
│           ├── BusSortMainView.swift       # Main layout, HUD & modals
│           ├── ParkingLotGridView.swift    # 16×16 lot grid & interactions
│           ├── HoldingBaysView.swift       # Angled echelon bays & progress pills
│           ├── StationQueuesView.swift     # Side chutes & single-Canvas carousel
│           ├── BusSpriteViews.swift        # 3D-styled bus renderers
│           ├── BusDrivingTransitView.swift # Smoothed polyline drive-out animation
│           ├── LotFeatureViews.swift       # Tunnels, barriers, locks & overlays
│           ├── BoardAnchors.swift
│           ├── LevelAndSettingsSheet.swift # Paginated level browser & settings
│           └── GameGuideSheet.swift        # In-game mechanics guide
└── Tests/
    └── BusSortTests/
        └── BusSortTests.swift              # 26 Swift Testing unit, solvability & energy tests
```

---

## Getting Started

### Requirements

- Xcode 16+ (Swift 5.9+)
- macOS 14+ (for Mac builds and `swift test`)
- iOS 17+ device or simulator (for iOS builds)

### Run on macOS

```bash
./run.sh
```

Or using Swift Package Manager directly:

```bash
swift run BusSortApp
```

### Run on iOS

1. Open `BusSort.xcodeproj` in Xcode.
2. Select the `BusSort` scheme and your target iPhone or iOS Simulator.
3. Press **Run** (`⌘R`).

### Run Tests

```bash
swift test
```

The test suite (`26` tests in `BusSortTests`) covers level generation parity, booster-free solvability across Levels 1–55 and 140, every puzzle mechanic, Codable save backward compatibility, animated Linked Tandem boarding, and iOS energy/thermal guardrails.
