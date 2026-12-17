import Foundation

/// Specifications for a single horizontal asphalt road lane in the parking lot.
public struct HorizontalRoadSpec: Equatable, Codable, Sendable {
    public let row: Int
    public let minCol: Int
    public let maxCol: Int
    public let direction: GridDirection

    public init(row: Int, minCol: Int, maxCol: Int, direction: GridDirection) {
        self.row = row
        self.minCol = minCol
        self.maxCol = maxCol
        self.direction = direction
    }
}

/// Distinct parking-lot silhouettes and road topologies inspired by top Car/Bus Loading sorting games
/// (Bus Mania, Car Jam, Bus Out) using a Sawtooth Difficulty Curve (Tutorial -> Ramp -> Hard Spike -> Breather -> Boss).
public enum LevelLayoutArchetype: String, CaseIterable, Codable, Sendable {
    case compactPlaza       // Lvl 1: Compact 2-band central starter plaza + 1 road lane
    case twinIslands        // Lvl 2: Split Left & Right parking islands + asymmetric wing roads
    case steppedPyramid     // Lvl 3: Expanding 4-tier pyramid silhouette + 2 road lanes
    case courtyardRing      // Lvl 4: Perimeter ring around an open central courtyard plaza
    case asymmetricTerminal // Lvl 5 (HARD SPIKE): East-wing top road (like reference screenshot) + dense lower bands
    case hourglassVista     // Lvl 6 (BREATHER): Pinched central waist hourglass silhouette
    case chevronWings       // Lvl 7: Staggered diagonal V-wing formation
    case tripleAvenues      // Lvl 8: 3 vertical 3-column avenues separated by open alleyways
    case diamondFortress    // Lvl 9 (HARD SPIKE): Diamond fortress with heavy 6 & 10 seat buses
    case grandTerminal      // Lvl 10 (SUPER HARD BOSS): Full 4-band / 3-road 12-column terminal gridlock
    case spiralCanyon       // Lvl 11: Coiled nautilus silhouette with staggered inner corridors and central pocket
    case twinChasm          // Lvl 12: Two wide left/right wings separated by a vertical canyon and two causeways
    case pinwheelHub        // Lvl 13: Four asymmetric rotating blades around a central hub with corner cutouts
    case zigzagStaircase    // Lvl 14: Diagonal stepped band sweeping top-left to bottom-right with overhanging ledges
    case archipelago        // Lvl 15: Four compact corner islands separated by a central cross-channel
    case pierDocks          // Lvl 16: Three long parallel piers separated by open water channels

    public static func forLevel(_ level: Int) -> LevelLayoutArchetype {
        let all = Self.allCases
        return all[(max(1, level) - 1) % all.count]
    }

    public var title: String {
        switch self {
        case .compactPlaza:       return "Starter Plaza"
        case .twinIslands:        return "Twin Islands"
        case .steppedPyramid:     return "Pyramid Terrace"
        case .courtyardRing:      return "Courtyard Ring"
        case .asymmetricTerminal: return "East Wing Jam"
        case .hourglassVista:     return "Hourglass Plaza"
        case .chevronWings:       return "Chevron Wings"
        case .tripleAvenues:      return "Triple Avenues"
        case .diamondFortress:    return "Diamond Fortress"
        case .grandTerminal:      return "Grand Terminal"
        case .spiralCanyon:       return "Spiral Canyon"
        case .twinChasm:          return "Twin Chasm"
        case .pinwheelHub:        return "Pinwheel Hub"
        case .zigzagStaircase:    return "Zigzag Terrace"
        case .archipelago:        return "Archipelago"
        case .pierDocks:          return "Pier Docks"
        }
    }

    public var difficultyBadge: String {
        switch self {
        case .compactPlaza:
            return "WARMUP"
        case .twinIslands, .hourglassVista, .zigzagStaircase:
            return "NORMAL"
        case .steppedPyramid, .courtyardRing, .chevronWings, .pinwheelHub, .pierDocks:
            return "MEDIUM"
        case .tripleAvenues, .spiralCanyon:
            return "CHALLENGING"
        case .asymmetricTerminal, .diamondFortress, .twinChasm, .archipelago:
            return "HARD SPIKE"
        case .grandTerminal:
            return "SUPER HARD"
        }
    }

    /// Target number of interlocking vehicles to pack into this 16x16 layout.
    public var targetBusCount: Int {
        switch self {
        case .compactPlaza:       return 22
        case .twinIslands:        return 28
        case .steppedPyramid:     return 32
        case .courtyardRing:      return 34
        case .asymmetricTerminal: return 38
        case .hourglassVista:     return 30
        case .chevronWings:       return 36
        case .tripleAvenues:      return 38
        case .diamondFortress:    return 42
        case .grandTerminal:      return 48
        case .spiralCanyon:       return 36
        case .twinChasm:          return 38
        case .pinwheelHub:        return 34
        case .zigzagStaircase:    return 32
        case .archipelago:        return 36
        case .pierDocks:          return 34
        }
    }

    /// Target number of unblocked vehicles available on the opening move (fewer on harder levels).
    public var targetInitialFreeBuses: Int {
        switch self {
        case .compactPlaza:       return 5
        case .twinIslands:        return 5
        case .steppedPyramid:     return 5
        case .courtyardRing:      return 4
        case .asymmetricTerminal: return 4
        case .hourglassVista:     return 5
        case .chevronWings:       return 4
        case .tripleAvenues:      return 4
        case .diamondFortress:    return 3
        case .grandTerminal:      return 3
        case .spiralCanyon:       return 4
        case .twinChasm:          return 3
        case .pinwheelHub:        return 4
        case .zigzagStaircase:    return 5
        case .archipelago:        return 3
        case .pierDocks:          return 4
        }
    }

    /// Returns whether `(row, col)` belongs to this level's 2D architectural parking pad on a `16x16` grid.
    /// Every shape spans wide across the lot so the grid aligns with the dock width and fills the board.
    public func isCellActive(row: Int, col: Int, rows: Int = 16, cols: Int = 16) -> Bool {
        guard row >= 0 && row < rows && col >= 0 && col < cols else { return false }
        let nr = Double(row) / Double(max(1, rows - 1))
        let nc = Double(col) / Double(max(1, cols - 1))

        switch self {
        case .compactPlaza:
            // Starter Plaza: Generous central plaza with chamfered corners
            guard row >= 2 && row <= rows - 3 && col >= 2 && col <= cols - 3 else { return false }
            let dr = min(row - 2, (rows - 3) - row)
            let dc = min(col - 2, (cols - 3) - col)
            return (dr + dc) >= 2

        case .twinIslands:
            // Twin Plazas: Wide Left & Right wings joined by a central bridge (H-plaza)
            guard row >= 1 && row <= rows - 2 && col >= 0 && col <= cols - 1 else { return false }
            if (nc >= 0.42 && nc <= 0.58) && (nr <= 0.22 || nr >= 0.78) {
                return false
            }
            return true

        case .steppedPyramid:
            // Pyramid Terrace: Stepped ziggurat widening from top to full dock width at bottom
            if nr < 0.25 { return nc >= 0.25 && nc <= 0.75 }
            if nr < 0.55 { return nc >= 0.12 && nc <= 0.88 }
            return true

        case .courtyardRing:
            // Courtyard Ring: Full-width perimeter plaza with an open central garden fountain
            if nr >= 0.36 && nr <= 0.64 && nc >= 0.36 && nc <= 0.64 {
                return false
            }
            return true

        case .asymmetricTerminal:
            // East Wing Jam: L-shaped terminal with upper West terrace and full-width lower deck
            if nr < 0.34 {
                return nc <= 0.64
            }
            return true

        case .hourglassVista:
            // Hourglass Plaza: Wide upper & lower decks pinched at the central waist
            if nr >= 0.36 && nr <= 0.64 {
                return nc >= 0.20 && nc <= 0.80
            }
            return true

        case .chevronWings:
            // Octagonal / Diamond-clipped full-width plaza
            let dr = min(row, rows - 1 - row)
            let dc = min(col, cols - 1 - col)
            return (dr + dc) >= 3

        case .tripleAvenues:
            // Grand Swiss Cross / Crossroads Plaza spanning full width & height
            return (nr >= 0.18 && nr <= 0.82) || (nc >= 0.18 && nc <= 0.82)

        case .diamondFortress:
            // Stepped Diamond Fortress covering the full 16x16 lot
            let cr = abs(nr - 0.5)
            let cc = abs(nc - 0.5)
            return (cr + cc) <= 0.76

        case .grandTerminal:
            // Boss Terminal: Full 16x16 lot with subtle corner chamfers
            let isOuterCorner = (row == 0 || row == rows - 1) && (col == 0 || col == cols - 1)
            return !isOuterCorner

        case .spiralCanyon:
            // Coiled nautilus silhouette with staggered inner canyon walls and central pocket
            let r = row * 16 / max(1, rows)
            let c = col * 16 / max(1, cols)
            let isCanyon =
                (r == 3 && c >= 3) ||
                (c == 3 && r >= 3 && r <= 12) ||
                (r == 12 && c >= 3 && c <= 12) ||
                (c == 12 && r >= 6 && r <= 12) ||
                (r == 6 && c >= 6 && c <= 12)
            return !isCanyon

        case .twinChasm:
            // Two wide left/right wings separated by a 4-column vertical chasm, joined by two horizontal causeways
            let r = row * 16 / max(1, rows)
            let c = col * 16 / max(1, cols)
            if c >= 6 && c <= 9 {
                return (r == 4 || r == 5) || (r == 10 || r == 11)
            }
            return true

        case .pinwheelHub:
            // Four asymmetric rotating blades around a 6x6 central hub with L-shaped corner cutouts
            let r = row * 16 / max(1, rows)
            let c = col * 16 / max(1, cols)
            let inHub = r >= 5 && r <= 10 && c >= 5 && c <= 10
            let inTopBlade = r <= 4 && c >= 5 && c <= 12
            let inRightBlade = c >= 11 && r >= 5 && r <= 12
            let inBottomBlade = r >= 11 && c >= 3 && c <= 10
            let inLeftBlade = c <= 4 && r >= 3 && r <= 10
            return inHub || inTopBlade || inRightBlade || inBottomBlade || inLeftBlade

        case .zigzagStaircase:
            // Diagonal stepped terrace sweeping from top-left to bottom-right with overhanging ledges
            let r = row * 16 / max(1, rows)
            let c = col * 16 / max(1, cols)
            switch r {
            case 0...3:  return c >= 0 && c <= 9
            case 4...7:  return c >= 2 && c <= 11
            case 8...11: return c >= 4 && c <= 13
            default:     return c >= 6 && c <= 15
            }

        case .archipelago:
            // Four compact 7x7 corner islands separated by a central cross-channel with narrow stepping-stone bridges
            let r = row * 16 / max(1, rows)
            let c = col * 16 / max(1, cols)
            let inCrossChannel = (r == 7 || r == 8) || (c == 7 || c == 8)
            if !inCrossChannel { return true }
            let onVerticalBridge = (r == 7 || r == 8) && (c == 3 || c == 12)
            let onHorizontalBridge = (c == 7 || c == 8) && (r == 3 || r == 12)
            return onVerticalBridge || onHorizontalBridge

        case .pierDocks:
            // Shared waterfront promenade at top with three long parallel piers separated by open water channels
            let r = row * 16 / max(1, rows)
            let c = col * 16 / max(1, cols)
            if r <= 2 { return true }
            return (c >= 0 && c <= 3) || (c >= 6 && c <= 9) || (c >= 12 && c <= 15)
        }
    }

    public func activeColumns(forBand bandIndex: Int) -> [Int] {
        switch self {
        case .compactPlaza:
            // Compact 2-band central starter lot (Bands 1 & 2, 6 columns each = 12 vertical + 3 horizontal = ~15 vehicles)
            switch bandIndex {
            case 0: return []
            case 1: return Array(3...8)
            case 2: return Array(3...8)
            default: return []
            }

        case .twinIslands:
            // Left island (cols 1..4) & Right island (cols 7..10) with central open promenade (cols 5..6)
            switch bandIndex {
            case 0: return [1, 2, 3, 4, 7, 8, 9, 10]
            case 1: return [1, 2, 3, 4, 7, 8, 9, 10]
            case 2: return [2, 3, 4, 7, 8, 9]
            default: return []
            }

        case .steppedPyramid:
            // Stepped pyramid widening from top to bottom
            switch bandIndex {
            case 0: return Array(4...7)
            case 1: return Array(2...9)
            case 2: return Array(1...10)
            default: return Array(3...8)
            }

        case .courtyardRing:
            // Open central courtyard surrounded by perimeter stalls
            switch bandIndex {
            case 0: return Array(1...10)
            case 1: return [0, 1, 2, 3, 8, 9, 10, 11]
            case 2: return [0, 1, 2, 3, 8, 9, 10, 11]
            default: return Array(2...9)
            }

        case .asymmetricTerminal:
            // Reference Screenshot Layout: Top band has left stalls (cols 0..5) + right road wing; lower bands are wide
            switch bandIndex {
            case 0: return Array(0...5)
            case 1: return Array(0...11)
            case 2: return Array(0...11)
            default: return Array(1...10)
            }

        case .hourglassVista:
            // Sawtooth Breather: Wide top & bottom, narrow pinched center waist
            switch bandIndex {
            case 0: return Array(1...10)
            case 1: return Array(3...8)
            case 2: return Array(3...8)
            default: return Array(1...10)
            }

        case .chevronWings:
            // Diagonal V-wings with staggered symmetry
            switch bandIndex {
            case 0: return [0, 1, 2, 3, 4, 7, 8, 9, 10, 11]
            case 1: return [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
            case 2: return Array(2...9)
            default: return [0, 1, 2, 4, 5, 6, 7, 9, 10, 11]
            }

        case .tripleAvenues:
            // 3 distinct vertical avenues (cols 0..2, 4..7, 9..11) separated by open vertical lanes
            let ave = [0, 1, 2, 4, 5, 6, 7, 9, 10, 11]
            switch bandIndex {
            case 0: return ave
            case 1: return ave
            case 2: return ave
            default: return [1, 2, 4, 5, 6, 7, 9, 10]
            }

        case .diamondFortress:
            // Expanding then contracting diamond fortress
            switch bandIndex {
            case 0: return Array(3...8)
            case 1: return Array(0...11)
            case 2: return Array(0...11)
            default: return Array(2...9)
            }

        case .grandTerminal:
            // Full 12-column boss terminal
            return Array(0...11)

        case .spiralCanyon:
            switch bandIndex {
            case 0: return Array(0...11)
            case 1: return [0, 1, 2, 4, 5, 6, 7, 8, 9, 10, 11]
            case 2: return [0, 1, 2, 4, 5, 6, 7, 8, 9, 10, 11]
            default: return Array(0...11)
            }

        case .twinChasm:
            switch bandIndex {
            case 0: return [0, 1, 2, 3, 8, 9, 10, 11]
            case 1: return Array(0...11)
            case 2: return [0, 1, 2, 3, 8, 9, 10, 11]
            default: return Array(0...11)
            }

        case .pinwheelHub:
            switch bandIndex {
            case 0: return Array(4...10)
            case 1: return Array(0...11)
            case 2: return Array(0...11)
            default: return Array(1...7)
            }

        case .zigzagStaircase:
            switch bandIndex {
            case 0: return Array(0...7)
            case 1: return Array(1...9)
            case 2: return Array(2...10)
            default: return Array(4...11)
            }

        case .archipelago:
            let islands = [0, 1, 2, 3, 4, 7, 8, 9, 10, 11]
            switch bandIndex {
            case 0: return islands
            case 1: return [0, 1, 2, 3, 4, 7, 8, 9, 10, 11]
            case 2: return islands
            default: return islands
            }

        case .pierDocks:
            switch bandIndex {
            case 0: return Array(0...11)
            default: return [0, 1, 2, 4, 5, 6, 7, 9, 10, 11]
            }
        }
    }

    /// Returns the active horizontal road lane segments (`row`, `minCol`, `maxCol`, `direction`) for this archetype.
    public var horizontalRoads: [HorizontalRoadSpec] {
        switch self {
        case .compactPlaza:
            // Single central road lane between Band 1 and Band 2
            return [
                HorizontalRoadSpec(row: 7, minCol: 2, maxCol: 9, direction: .right)
            ]

        case .twinIslands:
            // Asymmetric right-wing road on Row 3 + left-wing road on Row 7
            return [
                HorizontalRoadSpec(row: 3, minCol: 6, maxCol: 11, direction: .right),
                HorizontalRoadSpec(row: 7, minCol: 0, maxCol: 5, direction: .left)
            ]

        case .steppedPyramid:
            return [
                HorizontalRoadSpec(row: 3, minCol: 3, maxCol: 8, direction: .right),
                HorizontalRoadSpec(row: 7, minCol: 1, maxCol: 10, direction: .left),
                HorizontalRoadSpec(row: 11, minCol: 2, maxCol: 9, direction: .right)
            ]

        case .courtyardRing:
            return [
                HorizontalRoadSpec(row: 3, minCol: 1, maxCol: 10, direction: .right),
                HorizontalRoadSpec(row: 11, minCol: 1, maxCol: 10, direction: .left)
            ]

        case .asymmetricTerminal:
            // Matches reference screenshot: Row 3 road only on right half (cols 6..11), full roads on Rows 7 & 11
            return [
                HorizontalRoadSpec(row: 3, minCol: 6, maxCol: 11, direction: .right),
                HorizontalRoadSpec(row: 7, minCol: 0, maxCol: 11, direction: .left),
                HorizontalRoadSpec(row: 11, minCol: 1, maxCol: 10, direction: .right)
            ]

        case .hourglassVista:
            return [
                HorizontalRoadSpec(row: 3, minCol: 2, maxCol: 9, direction: .left),
                HorizontalRoadSpec(row: 7, minCol: 3, maxCol: 8, direction: .right),
                HorizontalRoadSpec(row: 11, minCol: 2, maxCol: 9, direction: .left)
            ]

        case .chevronWings:
            return [
                HorizontalRoadSpec(row: 3, minCol: 0, maxCol: 5, direction: .left),
                HorizontalRoadSpec(row: 7, minCol: 1, maxCol: 10, direction: .right),
                HorizontalRoadSpec(row: 11, minCol: 6, maxCol: 11, direction: .right)
            ]

        case .tripleAvenues:
            return [
                HorizontalRoadSpec(row: 3, minCol: 0, maxCol: 11, direction: .right),
                HorizontalRoadSpec(row: 7, minCol: 0, maxCol: 11, direction: .left),
                HorizontalRoadSpec(row: 11, minCol: 1, maxCol: 10, direction: .right)
            ]

        case .diamondFortress:
            return [
                HorizontalRoadSpec(row: 3, minCol: 2, maxCol: 9, direction: .right),
                HorizontalRoadSpec(row: 7, minCol: 0, maxCol: 11, direction: .left),
                HorizontalRoadSpec(row: 11, minCol: 0, maxCol: 11, direction: .right)
            ]

        case .grandTerminal:
            return [
                HorizontalRoadSpec(row: 3, minCol: 0, maxCol: 11, direction: .right),
                HorizontalRoadSpec(row: 7, minCol: 0, maxCol: 11, direction: .left),
                HorizontalRoadSpec(row: 11, minCol: 0, maxCol: 11, direction: .right)
            ]

        case .spiralCanyon:
            return [
                HorizontalRoadSpec(row: 3, minCol: 3, maxCol: 11, direction: .left),
                HorizontalRoadSpec(row: 7, minCol: 4, maxCol: 9, direction: .right),
                HorizontalRoadSpec(row: 11, minCol: 3, maxCol: 10, direction: .right)
            ]

        case .twinChasm:
            return [
                HorizontalRoadSpec(row: 4, minCol: 0, maxCol: 11, direction: .right),
                HorizontalRoadSpec(row: 10, minCol: 0, maxCol: 11, direction: .left)
            ]

        case .pinwheelHub:
            return [
                HorizontalRoadSpec(row: 3, minCol: 4, maxCol: 10, direction: .right),
                HorizontalRoadSpec(row: 7, minCol: 1, maxCol: 10, direction: .left),
                HorizontalRoadSpec(row: 11, minCol: 1, maxCol: 7, direction: .left)
            ]

        case .zigzagStaircase:
            return [
                HorizontalRoadSpec(row: 3, minCol: 0, maxCol: 7, direction: .right),
                HorizontalRoadSpec(row: 7, minCol: 2, maxCol: 9, direction: .right),
                HorizontalRoadSpec(row: 11, minCol: 4, maxCol: 11, direction: .right)
            ]

        case .archipelago:
            return [
                HorizontalRoadSpec(row: 3, minCol: 0, maxCol: 11, direction: .right),
                HorizontalRoadSpec(row: 11, minCol: 0, maxCol: 11, direction: .left)
            ]

        case .pierDocks:
            return [
                HorizontalRoadSpec(row: 2, minCol: 0, maxCol: 11, direction: .right)
            ]
        }
    }
}

/// Rotating endgame challenge mutators (Levels 50+) so late levels stay fresh and distinct across hundreds of stages.
public enum LevelMutator: String, CaseIterable, Codable, Sendable {
    case tightDocks
    case chameleonFleet
    case phaseCrossroads
    case splitRush
    case bridgeLockdown
    case blackoutHunt

    public var title: String {
        switch self {
        case .tightDocks:      return "3-Bay Gauntlet"
        case .chameleonFleet:  return "Chameleon Fleet"
        case .phaseCrossroads: return "Phase Crossroads"
        case .splitRush:       return "Split Coach Rush"
        case .bridgeLockdown:  return "Bridge Lockdown"
        case .blackoutHunt:    return "Blackout Hunt"
        }
    }

    public var iconName: String {
        switch self {
        case .tightDocks:      return "rectangle.split.3x1.fill"
        case .chameleonFleet:  return "arrow.triangle.2.circlepath"
        case .phaseCrossroads: return "trafficlight"
        case .splitRush:       return "rectangle.lefthalf.inset.filled"
        case .bridgeLockdown:  return "lock.shield.fill"
        case .blackoutHunt:    return "questionmark.diamond.fill"
        }
    }

    public var summary: String {
        switch self {
        case .tightDocks:
            return "3-Bay Gauntlet — only 3 regular bays open on this terminal!"
        case .chameleonFleet:
            return "Chameleon Fleet — extra buses flip between 2 colors after every move!"
        case .phaseCrossroads:
            return "Phase Crossroads — extra alternating Red/Green gates flip every turn!"
        case .splitRush:
            return "Split Coach Rush — heavy front-first 2-color coaches hold bays across waves!"
        case .bridgeLockdown:
            return "Bridge Lockdown — extra pressure-plate bridges and color-locked coaches!"
        case .blackoutHunt:
            return "Blackout Hunt — extra Mystery coaches alongside 3 rare 1-of-1 color hunts!"
        }
    }
}

/// Configuration parameters for a level.
public struct LevelConfig: Equatable, Codable, Sendable {
    public static let lineCount = 2
    public static let groupBatchSize = 3
    /// 1 VIP bay + 4 initial grey bays + 3 expandable '+' bays = 8 total slots
    public static let initialBayCount = 5
    public static let expandableBaySlotCount = 3
    public static let maxExpandableBays = initialBayCount + expandableBaySlotCount

    public let levelNumber: Int
    public let layoutArchetype: LevelLayoutArchetype
    public let gridRows: Int
    public let gridCols: Int
    public let holdingBayCount: Int
    public let allowedCapacities: [Int]
    public let colorCount: Int
    /// Controls how many consecutive buses' passengers are interleaved in the queue (`1` = pure blocks, `4` = deep interleaving).
    public let queueShuffleWindow: Int
    /// Controls the color run length (`2..3` in early levels = friendly clusters; `1` in hard levels = high color alternation).
    public let maxColorRunLength: Int
    public let targetFillDensity: Double
    public let mysteryBusRatio: Double
    public let lockedBusCount: Int
    /// Optional rotating endgame challenge mutator (Levels 50+, skipping breathers).
    public let levelMutator: LevelMutator?

    /// Special Boss/Spike rule (Levels 25, 30, 35, 40, 45...): only the visually highlighted 6-row bottom Boarding Gate can board!
    public var hasStrictBoardingGate: Bool {
        levelNumber >= 25 && levelNumber % 5 == 0
    }

    /// Progressive boarding arc window (`6` on Boss levels, full `28` on L1–49, shrinking to `16` on L50+, `12` on L100+, `9` on L160+).
    public var boardingGateWindow: Int {
        if hasStrictBoardingGate { return 6 }
        if levelNumber >= 160 { return 9 }
        if levelNumber >= 100 { return 12 }
        if levelNumber >= 50 { return 16 }
        return 28
    }

    /// True whenever only a restricted arc (`< 28` slots) at the bottom of the circle can actively board.
    public var hasRestrictedBoardingArc: Bool {
        boardingGateWindow < 28
    }

    public init(
        levelNumber: Int,
        layoutArchetype: LevelLayoutArchetype = .compactPlaza,
        gridRows: Int,
        gridCols: Int,
        holdingBayCount: Int = LevelConfig.initialBayCount,
        allowedCapacities: [Int],
        colorCount: Int,
        queueShuffleWindow: Int = 2,
        maxColorRunLength: Int = 2,
        targetFillDensity: Double,
        mysteryBusRatio: Double = 0.0,
        lockedBusCount: Int = 0,
        levelMutator: LevelMutator? = nil
    ) {
        self.levelNumber = levelNumber
        self.layoutArchetype = layoutArchetype
        self.gridRows = max(12, gridRows)
        self.gridCols = max(10, gridCols)
        self.holdingBayCount = holdingBayCount
        self.allowedCapacities = allowedCapacities.map(Bus.normalizeCapacity)
        self.colorCount = max(2, min(PassengerColor.allCases.count, colorCount))
        self.queueShuffleWindow = max(1, min(5, queueShuffleWindow))
        self.maxColorRunLength = max(1, min(4, maxColorRunLength))
        self.targetFillDensity = targetFillDensity
        self.mysteryBusRatio = mysteryBusRatio
        self.lockedBusCount = lockedBusCount
        self.levelMutator = levelMutator
    }

    /// Creates a Car/Bus Loading Sawtooth Difficulty Progression where every level has a distinct
    /// architectural silhouette, road topology, color palette size, vehicle length mix, and queue shuffle depth.
    public static func forLevel(_ level: Int) -> LevelConfig {
        let lvl = max(1, level)
        let archetype = LevelLayoutArchetype.forLevel(lvl)

        switch lvl {
        case 1:
            // Level 1 (Warmup / Starter Plaza): Compact central lot, 4 high-contrast colors, unshuffled blocks
            return LevelConfig(
                levelNumber: 1,
                layoutArchetype: .compactPlaza,
                gridRows: 16,
                gridCols: 16,
                holdingBayCount: LevelConfig.initialBayCount,
                allowedCapacities: [3, 9],
                colorCount: 4,
                queueShuffleWindow: 1,
                maxColorRunLength: 3,
                targetFillDensity: 0.45
            )
        case 2:
            // Level 2 (Twin Islands): Split left/right islands + opposing wing roads, 5 cheerful colors
            return LevelConfig(
                levelNumber: 2,
                layoutArchetype: .twinIslands,
                gridRows: 16,
                gridCols: 16,
                holdingBayCount: LevelConfig.initialBayCount,
                allowedCapacities: [3, 9],
                colorCount: 5,
                queueShuffleWindow: 1,
                maxColorRunLength: 2,
                targetFillDensity: 0.58
            )
        case 3:
            // Level 3 (Pyramid Terrace): Stepped pyramid silhouette, introduces 18-seat express coaches & 6 colors
            return LevelConfig(
                levelNumber: 3,
                layoutArchetype: .steppedPyramid,
                gridRows: 16,
                gridCols: 16,
                holdingBayCount: LevelConfig.initialBayCount,
                allowedCapacities: [3, 9, 18],
                colorCount: 6,
                queueShuffleWindow: 2,
                maxColorRunLength: 2,
                targetFillDensity: 0.68
            )
        case 4:
            // Level 4 (Courtyard Ring): Open central plaza surrounded by perimeter buses, 6 colors, window = 2
            return LevelConfig(
                levelNumber: 4,
                layoutArchetype: .courtyardRing,
                gridRows: 16,
                gridCols: 16,
                holdingBayCount: LevelConfig.initialBayCount,
                allowedCapacities: [3, 9, 18],
                colorCount: 6,
                queueShuffleWindow: 2,
                maxColorRunLength: 2,
                targetFillDensity: 0.72
            )
        case 5:
            // Level 5 (HARD SPIKE - East Wing Jam): 7 colors (6 core + 1 Rare Color!), deeper blocker deferral
            return LevelConfig(
                levelNumber: 5,
                layoutArchetype: .asymmetricTerminal,
                gridRows: 16,
                gridCols: 16,
                holdingBayCount: LevelConfig.initialBayCount,
                allowedCapacities: [3, 9, 18],
                colorCount: 7,
                queueShuffleWindow: 3,
                maxColorRunLength: 1,
                targetFillDensity: 0.84
            )
        case 6:
            // Level 6 (BREATHER - Hourglass Plaza): Sawtooth dip after Level 5 spike! 7 colors (1 Rare)
            return LevelConfig(
                levelNumber: 6,
                layoutArchetype: .hourglassVista,
                gridRows: 16,
                gridCols: 16,
                holdingBayCount: LevelConfig.initialBayCount,
                allowedCapacities: [3, 9, 18],
                colorCount: 7,
                queueShuffleWindow: 2,
                maxColorRunLength: 2,
                targetFillDensity: 0.70
            )
        case 7:
            // Level 7 (Chevron Wings): Diagonal V-formation, 8 colors (7 core + 1 Rare)
            return LevelConfig(
                levelNumber: 7,
                layoutArchetype: .chevronWings,
                gridRows: 16,
                gridCols: 16,
                holdingBayCount: LevelConfig.initialBayCount,
                allowedCapacities: [3, 9, 18],
                colorCount: 8,
                queueShuffleWindow: 3,
                maxColorRunLength: 2,
                targetFillDensity: 0.80
            )
        case 8:
            // Level 8 (Triple Avenues): 3 vertical avenues, 8 colors (7 core + 1 Rare)
            return LevelConfig(
                levelNumber: 8,
                layoutArchetype: .tripleAvenues,
                gridRows: 16,
                gridCols: 16,
                holdingBayCount: LevelConfig.initialBayCount,
                allowedCapacities: [3, 9, 18],
                colorCount: 8,
                queueShuffleWindow: 3,
                maxColorRunLength: 1,
                targetFillDensity: 0.86
            )
        case 9:
            // Level 9 (HARD SPIKE - Diamond Fortress): Heavy coaches, 8 colors (1 Rare), tight deferral
            return LevelConfig(
                levelNumber: 9,
                layoutArchetype: .diamondFortress,
                gridRows: 16,
                gridCols: 16,
                holdingBayCount: LevelConfig.initialBayCount,
                allowedCapacities: [3, 9, 18],
                colorCount: 8,
                queueShuffleWindow: 4,
                maxColorRunLength: 1,
                targetFillDensity: 0.88
            )
        case 10:
            // Level 10 (SUPER HARD BOSS - Grand Terminal): Full terminal, 9 colors (7 core + 2 Rare Colors!)
            return LevelConfig(
                levelNumber: 10,
                layoutArchetype: .grandTerminal,
                gridRows: 16,
                gridCols: 16,
                holdingBayCount: LevelConfig.initialBayCount,
                allowedCapacities: [3, 9, 18],
                colorCount: 9,
                queueShuffleWindow: 4,
                maxColorRunLength: 1,
                targetFillDensity: 0.95
            )
        default:
            // Levels 11+: Escalating Chapters —
            // • L11+: Mystery Buses (?)
            // • L12+: Extra-Large 5-cell 27-seat Coaches!
            // • L15+ (every 5th): 3-Bay Boss Mode (3 regular + 1 VIP bay!)
            // • L21+: Ice-Locked Buses (🔒 2–4)
            // • L31+: Sequential 2-Color Split Coaches (front cabin locks rear cabin)
            // • L32+: Alternating Phase Gates (Red/Green flip every move)
            // • L36+: Color-Locked Dependency Buses
            // • L38+: Pressure-Plate Bridges
            // • L41+: Rush-Hour Countdown Buses (⏱)
            // • L45+: Chameleon Flip Buses & Linked Tandem Pairs
            // • L50+: Shrinking Boarding Arc (16 -> 12 -> 9) & Rotating Endgame Level Mutators!
            let isSpike = (lvl % 5 == 0)
            let isBreather = (lvl % 5 == 1)
            let mutator: LevelMutator?
            if lvl >= 50 && !isBreather {
                let allMutators = LevelMutator.allCases
                // Coprime stride (5 vs 6 mutators and 16 layouts) maximizes (layout, mutator) novelty across 96+ levels
                let mutatorIdx = ((lvl - 50) * 5) % allMutators.count
                mutator = allMutators[mutatorIdx]
            } else {
                mutator = nil
            }
            let colors: Int
            if lvl >= 120 {
                colors = isBreather ? 10 : 11
            } else if lvl >= 16 {
                colors = isBreather ? 9 : 10
            } else {
                colors = isBreather ? 8 : 9
            }
            let iceLocks: Int = lvl >= 21 ? min(7, 2 + (lvl - 21) / 3) : 0
            let capacities: [Int] = lvl >= 12 ? [3, 9, 18, 27] : [3, 9, 18]
            let bays: Int = ((lvl >= 15 && isSpike) || mutator == .tightDocks) ? 4 : LevelConfig.initialBayCount
            return LevelConfig(
                levelNumber: lvl,
                layoutArchetype: archetype,
                gridRows: 16,
                gridCols: 16,
                holdingBayCount: bays,
                allowedCapacities: capacities,
                colorCount: colors,
                queueShuffleWindow: isBreather ? 3 : ((isSpike || lvl >= 100) ? 4 : 3),
                maxColorRunLength: 1,
                targetFillDensity: isSpike ? 0.96 : (isBreather ? 0.84 : (lvl >= 100 ? 0.95 : 0.92)),
                lockedBusCount: iceLocks,
                levelMutator: mutator
            )
        }
    }
}
