import Foundation
import SwiftUI

/// Calm matte-enamel design tokens shared by every surface so the whole board speaks one visual language:
/// cool neutral canvases, crisp asphalt contrast, deep ink text/icons, and calibrated depth.
public enum Theme {
    // Canvases
    public static let meadowTop = Color(red: 0.80, green: 0.88, blue: 0.81)
    public static let meadowBottom = Color(red: 0.75, green: 0.85, blue: 0.77)
    public static let lotTop = Color(red: 0.851, green: 0.875, blue: 0.910)
    public static let lotBottom = Color(red: 0.812, green: 0.839, blue: 0.882)

    // Surfaces
    public static let card = Color(red: 0.980, green: 0.984, blue: 0.992)
    public static let track = Color(red: 0.955, green: 0.962, blue: 0.975)
    public static let trackEdge = Color(red: 0.74, green: 0.79, blue: 0.76)
    public static let slot = Color(red: 0.522, green: 0.565, blue: 0.635)
    public static let slotEdge = Color(red: 0.886, green: 0.906, blue: 0.937)
    public static let road = Color(red: 0.431, green: 0.471, blue: 0.537)

    // Ink & accents
    public static let ink = Color(red: 0.118, green: 0.141, blue: 0.188)
    public static let inkSoft = Color(red: 0.322, green: 0.361, blue: 0.431)
    public static let inkFaint = Color(red: 0.541, green: 0.580, blue: 0.651)
    public static let accent = Color(red: 0.231, green: 0.357, blue: 0.859)
    public static let positive = Color(red: 0.169, green: 0.620, blue: 0.353)
    public static let gold = Color(red: 0.902, green: 0.659, blue: 0.090)

    // Depth: crisp ambient shadow used across surfaces
    public static let ambientShadow = Color(red: 0.086, green: 0.106, blue: 0.149).opacity(0.16)
    public static let dangerAmber = Color(red: 0.878, green: 0.427, blue: 0.106)
}

/// 5 curated pastel architectural district themes that evolve every 2 levels while keeping
/// calm neutral-tinted matte limestone contrast so game pieces always pop cleanly.
public enum WorldTheme: String, CaseIterable, Codable, Sendable {
    case morningMeadow
    case coastalPier
    case sakuraTerrace
    case sunsetPlaza
    case twilightTerminal

    public static func forLevel(_ level: Int) -> WorldTheme {
        let all = Self.allCases
        let chapter = max(0, (max(1, level) - 1) / 2)
        return all[chapter % all.count]
    }

    public var districtName: String {
        switch self {
        case .morningMeadow:    return "Morning Meadow"
        case .coastalPier:      return "Coastal Pier"
        case .sakuraTerrace:    return "Sakura Terrace"
        case .sunsetPlaza:      return "Sunset Plaza"
        case .twilightTerminal: return "Twilight Terminal"
        }
    }

    public var topGradientStart: Color {
        switch self {
        case .morningMeadow:    return Color(red: 0.77, green: 0.88, blue: 0.78) // Calm Sage Meadow
        case .coastalPier:      return Color(red: 0.76, green: 0.88, blue: 0.93) // Calm Coastal Sky
        case .sakuraTerrace:    return Color(red: 0.94, green: 0.84, blue: 0.87) // Soft Sakura Mist
        case .sunsetPlaza:      return Color(red: 0.94, green: 0.86, blue: 0.78) // Warm Sandstone Cream
        case .twilightTerminal: return Color(red: 0.82, green: 0.84, blue: 0.94) // Soft Periwinkle Dusk
        }
    }

    public var topGradientEnd: Color {
        switch self {
        case .morningMeadow:    return Color(red: 0.70, green: 0.83, blue: 0.72)
        case .coastalPier:      return Color(red: 0.69, green: 0.83, blue: 0.89)
        case .sakuraTerrace:    return Color(red: 0.90, green: 0.78, blue: 0.82)
        case .sunsetPlaza:      return Color(red: 0.90, green: 0.80, blue: 0.71)
        case .twilightTerminal: return Color(red: 0.75, green: 0.78, blue: 0.90)
        }
    }

    public var lotTop: Color {
        switch self {
        case .morningMeadow:    return Color(red: 0.855, green: 0.882, blue: 0.875)
        case .coastalPier:      return Color(red: 0.847, green: 0.878, blue: 0.906)
        case .sakuraTerrace:    return Color(red: 0.882, green: 0.863, blue: 0.882)
        case .sunsetPlaza:      return Color(red: 0.886, green: 0.871, blue: 0.855)
        case .twilightTerminal: return Color(red: 0.851, green: 0.863, blue: 0.910)
        }
    }

    public var lotBottom: Color {
        switch self {
        case .morningMeadow:    return Color(red: 0.808, green: 0.843, blue: 0.835)
        case .coastalPier:      return Color(red: 0.800, green: 0.839, blue: 0.875)
        case .sakuraTerrace:    return Color(red: 0.843, green: 0.816, blue: 0.843)
        case .sunsetPlaza:      return Color(red: 0.847, green: 0.827, blue: 0.808)
        case .twilightTerminal: return Color(red: 0.804, green: 0.820, blue: 0.878)
        }
    }

    public var trackEdge: Color {
        switch self {
        case .morningMeadow:    return Color(red: 0.71, green: 0.78, blue: 0.73)
        case .coastalPier:      return Color(red: 0.68, green: 0.77, blue: 0.81)
        case .sakuraTerrace:    return Color(red: 0.81, green: 0.72, blue: 0.75)
        case .sunsetPlaza:      return Color(red: 0.81, green: 0.74, blue: 0.67)
        case .twilightTerminal: return Color(red: 0.70, green: 0.73, blue: 0.82)
        }
    }
}

/// Selectable visual rendering styles for buses across the parking lot, holding bays, and transit overlay.
public enum BusVisualStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case clayExtruded = "Soft Clay 2.5D"
    case mattePillow = "Matte Pillow 3D"
    case classicSatin = "Classic Satin"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .clayExtruded: return "Tactile 2.5D extruded clay"
        case .mattePillow:  return "Soft pillowy 3D matte"
        case .classicSatin: return "Clean satin enamel finish"
        }
    }
}

/// Calibrated, eye-friendly matte-enamel passenger and bus colors with high perceptual separation.
public enum PassengerColor: String, CaseIterable, Codable, Sendable, Identifiable {
    case crimson = "Red"
    case cyan = "Teal"
    case cobalt = "Blue"
    case emerald = "Green"
    case amber = "Yellow"
    case tangerine = "Orange"
    case amethyst = "Purple"
    case magenta = "Pink"
    case coral = "Charcoal"
    case lime = "Mint"
    case indigo = "Navy"
    case mint = "Peach"

    public var id: String { rawValue }

    /// User-facing color name (keeps `rawValue` unchanged for Codable save compatibility).
    public var displayName: String {
        switch self {
        case .lime:  return "Lime"
        case .mint:  return "Peach"
        case .coral: return "Charcoal"
        default:     return rawValue
        }
    }

    /// Whether this color is a Rare Specialty hue (appears sparingly on 1–2 buses in mid/late levels for strategic hunts).
    public var isRare: Bool {
        switch self {
        case .coral, .lime, .mint, .indigo:
            return true
        default:
            return false
        }
    }

    /// Ordered high-contrast matte-enamel core hues (8 colors) followed by 4 Rare Specialty hues.
    public static let cheerfulCoreOrder: [PassengerColor] = [
        .crimson, .cyan, .tangerine, .emerald, .cobalt, .amethyst, .amber, .magenta
    ]

    public static let rareSpecialtyOrder: [PassengerColor] = [
        .coral, .lime, .mint, .indigo
    ]

    /// Perceptually maximally separated 12-color matte-enamel palette (high hue + luminance contrast, zero neon glare)
    /// so every color block pops cleanly in both the carousel and the 16x16 parking lot.
    private var baseRGB: (Double, Double, Double) {
        switch self {
        case .crimson:   return (0.851, 0.220, 0.282) // Matte Crimson Red
        case .cyan:      return (0.090, 0.647, 0.722) // Calm Lagoon Teal
        case .cobalt:    return (0.180, 0.400, 0.831) // Deep Cobalt Blue
        case .emerald:   return (0.180, 0.620, 0.337) // Botanical Emerald Green
        case .amber:     return (0.922, 0.753, 0.141) // Warm Marigold Yellow
        case .tangerine: return (0.910, 0.447, 0.145) // Matte Tangerine Orange
        case .amethyst:  return (0.549, 0.278, 0.788) // Rich Amethyst Purple
        case .magenta:   return (0.851, 0.302, 0.580) // Berry Rose Pink
        case .coral:     return (0.235, 0.263, 0.322) // Rare: Matte Slate Charcoal
        case .lime:      return (0.490, 0.769, 0.169) // Rare: Crisp Orchard Lime
        case .mint:      return (0.941, 0.580, 0.439) // Rare: Warm Apricot Peach
        case .indigo:    return (0.208, 0.196, 0.549) // Rare: Royal Midnight Indigo
        }
    }

    private func mixed(with target: Double, amount t: Double) -> Color {
        let (r, g, b) = baseRGB
        return Color(red: r + (target - r) * t, green: g + (target - g) * t, blue: b + (target - b) * t)
    }

    public var primaryColor: Color {
        let (r, g, b) = baseRGB
        return Color(red: r, green: g, blue: b)
    }

    /// Lighter tint (roof glaze / specular); extra lift for Charcoal so windshields stay distinct.
    public var highlightColor: Color {
        mixed(with: 1.0, amount: self == .coral ? 0.46 : 0.32)
    }

    /// Slightly deeper tone (depth lip / shoulders).
    public var accentColor: Color { mixed(with: 0.0, amount: 0.18) }

    /// Deep tone used sparingly for 1–2pt depth edges.
    public var deepShadowColor: Color { mixed(with: 0.0, amount: 0.34) }

    public var symbolName: String {
        switch self {
        case .crimson:   return "flame.fill"
        case .cobalt:    return "drop.fill"
        case .emerald:   return "leaf.fill"
        case .amber:     return "bolt.fill"
        case .amethyst:  return "sparkles"
        case .tangerine: return "sun.max.fill"
        case .cyan:      return "snowflake"
        case .magenta:   return "heart.fill"
        case .lime:      return "star.fill"
        case .coral:     return "moon.stars.fill"
        case .indigo:    return "diamond.fill"
        case .mint:      return "cloud.fill"
        }
    }
}

/// Cardinal directions a bus can face in the parking lot grid.
public enum GridDirection: String, CaseIterable, Codable, Sendable {
    case up
    case down
    case left
    case right

    public var rowDelta: Int {
        switch self {
        case .up: return -1
        case .down: return 1
        case .left, .right: return 0
        }
    }

    public var colDelta: Int {
        switch self {
        case .left: return -1
        case .right: return 1
        case .up, .down: return 0
        }
    }

    public var opposite: GridDirection {
        switch self {
        case .up: return .down
        case .down: return .up
        case .left: return .right
        case .right: return .left
        }
    }

    public var isHorizontal: Bool {
        self == .left || self == .right
    }

    public var arrowSymbol: String {
        switch self {
        case .up: return "chevron.up"
        case .down: return "chevron.down"
        case .left: return "chevron.left"
        case .right: return "chevron.right"
        }
    }

    public var rotationAngle: Angle {
        switch self {
        case .up: return .degrees(0)
        case .right: return .degrees(90)
        case .down: return .degrees(180)
        case .left: return .degrees(270)
        }
    }
}

/// A 0-indexed coordinate on the parking lot grid.
public struct GridCoord: Hashable, Codable, Sendable {
    public var row: Int
    public var col: Int

    public init(row: Int, col: Int) {
        self.row = row
        self.col = col
    }

    public func offset(row dRow: Int, col dCol: Int) -> GridCoord {
        GridCoord(row: row + dRow, col: col + dCol)
    }

    public func step(_ direction: GridDirection, count: Int = 1) -> GridCoord {
        GridCoord(
            row: row + direction.rowDelta * count,
            col: col + direction.colDelta * count
        )
    }

    public func isOrthogonallyAdjacent(to other: GridCoord) -> Bool {
        abs(row - other.row) + abs(col - other.col) == 1
    }
}

/// Lifecycle state of a bus.
public enum BusState: Equatable, Codable, Sendable {
    case inLot
    case drivingToBay(bayIndex: Int)
    case inBay(bayIndex: Int)
    case departing(bayIndex: Int)
    case departed
}

/// Boosters available in Anya's Bus Sorting (100% ad-free).
public enum BoosterType: String, CaseIterable, Codable, Sendable, Identifiable {
    case undoTow = "Tow Back"
    case vipAirlift = "VIP Airlift"
    case sortQueues = "Queue Align"
    case extraBay = "+1 Bay"

    public var id: String { rawValue }

    public var iconName: String {
        switch self {
        case .undoTow:    return "arrow.uturn.backward.circle.fill"
        case .vipAirlift: return "airplane.circle.fill"
        case .sortQueues: return "wand.and.stars"
        case .extraBay:   return "plus.rectangle.on.rectangle.fill"
        }
    }

    public var coinCost: Int {
        switch self {
        case .undoTow:    return 40
        case .vipAirlift: return 90
        case .sortQueues: return 70
        case .extraBay:   return 100
        }
    }

    public var subtitle: String {
        switch self {
        case .undoTow:    return "Return last parked bus to lot"
        case .vipAirlift: return "Tap any bus to airlift past traffic"
        case .sortQueues: return "Bring matching passengers to front"
        case .extraBay:   return "Unlock an extra holding bay"
        }
    }
}

/// Identifies the two station lines: Left Line (drains first) and Right Line (drains once Left is empty).
public enum StationLineSide: Int, CaseIterable, Codable, Sendable {
    case left = 0
    case right = 1

    public var title: String {
        switch self {
        case .left: return "LEFT LINE"
        case .right: return "RIGHT LINE"
        }
    }
}

/// Represents a bus on the parking lot or in a holding bay.
/// Capacity is strictly one of the 3 proportional sizes (Groups of 3):
/// - 3 seats  (1 triad) -> 2 cells (Compact Car)
/// - 9 seats  (3 triads) -> 3 cells (Minibus)
/// - 18 seats (6 triads) -> 4 cells (City Coach)
public struct Bus: Identifiable, Equatable, Codable, Sendable {
    public static let minCapacity = 3
    public static let maxCapacity = 27
    public static let capacityStep = 3
    public static let allValidCapacities: [Int] = [3, 9, 18, 27]

    public let id: UUID
    public var color: PassengerColor
    public var capacity: Int
    public var boardedCount: Int
    public var direction: GridDirection
    public var cells: [GridCoord]
    public var state: BusState
    public var isMystery: Bool
    public var lockRemaining: Int
    /// Optional 2nd color for 2-Color Split Articulated Coaches (Levels 31+): rear half boards `secondaryColor`.
    public var secondaryColor: PassengerColor?
    /// Passengers boarded into the rear half of a 2-Color Split Coach.
    public var secondaryBoardedCount: Int
    /// Optional Rush-Hour Countdown timer (Levels 41+): ticks down on each grid dispatch until this bus is dispatched!
    public var moveDeadline: Int?
    /// VIP Charter Wildcard Shuttle (Levels 12+): adopts the first reachable passenger color upon entering a holding bay.
    public var isWildcard: Bool
    /// Tracks whether a wildcard bus has already locked onto its adopted color.
    public var hasAdoptedWildcardColor: Bool
    /// Deck layer (`0` = surface playable bus, `1` = underground bus that rises once all overlapping surface buses leave).
    public var layer: Int
    /// Optional coupling group ID for Linked Tandem Pairs (Levels 45+): tapping either bus dispatches both together.
    public var linkedGroupID: UUID?

    public init(
        id: UUID = UUID(),
        color: PassengerColor,
        capacity: Int,
        boardedCount: Int = 0,
        direction: GridDirection,
        cells: [GridCoord],
        state: BusState = .inLot,
        isMystery: Bool = false,
        lockRemaining: Int = 0,
        secondaryColor: PassengerColor? = nil,
        secondaryBoardedCount: Int = 0,
        moveDeadline: Int? = nil,
        isWildcard: Bool = false,
        hasAdoptedWildcardColor: Bool = false,
        layer: Int = 0,
        linkedGroupID: UUID? = nil
    ) {
        self.id = id
        self.color = color
        let normCap = Self.normalizeCapacity(capacity)
        self.capacity = normCap
        self.boardedCount = max(0, min(boardedCount, normCap))
        self.direction = direction
        self.cells = cells
        self.state = state
        self.isMystery = isMystery
        self.lockRemaining = max(0, lockRemaining)
        self.secondaryColor = (secondaryColor == color) ? nil : secondaryColor
        self.secondaryBoardedCount = max(0, secondaryBoardedCount)
        self.moveDeadline = moveDeadline
        self.isWildcard = isWildcard
        self.hasAdoptedWildcardColor = hasAdoptedWildcardColor
        self.layer = max(0, layer)
        self.linkedGroupID = linkedGroupID
    }

    private enum CodingKeys: String, CodingKey {
        case id, color, capacity, boardedCount, direction, cells, state, isMystery, lockRemaining
        case secondaryColor, secondaryBoardedCount, moveDeadline
        case isWildcard, hasAdoptedWildcardColor
        case layer, linkedGroupID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.color = try c.decode(PassengerColor.self, forKey: .color)
        let rawCap = try c.decode(Int.self, forKey: .capacity)
        let normCap = Self.normalizeCapacity(rawCap)
        self.capacity = normCap
        let rawSec = try c.decodeIfPresent(PassengerColor.self, forKey: .secondaryColor)
        self.secondaryColor = (rawSec == self.color) ? nil : rawSec
        self.direction = try c.decode(GridDirection.self, forKey: .direction)
        self.cells = try c.decode([GridCoord].self, forKey: .cells)
        self.state = try c.decode(BusState.self, forKey: .state)
        self.isMystery = try c.decodeIfPresent(Bool.self, forKey: .isMystery) ?? false
        self.lockRemaining = max(0, try c.decodeIfPresent(Int.self, forKey: .lockRemaining) ?? 0)
        self.moveDeadline = try c.decodeIfPresent(Int.self, forKey: .moveDeadline)
        self.isWildcard = try c.decodeIfPresent(Bool.self, forKey: .isWildcard) ?? false
        self.hasAdoptedWildcardColor = try c.decodeIfPresent(Bool.self, forKey: .hasAdoptedWildcardColor) ?? false
        self.layer = max(0, try c.decodeIfPresent(Int.self, forKey: .layer) ?? 0)
        self.linkedGroupID = try c.decodeIfPresent(UUID.self, forKey: .linkedGroupID)
        let rawBoarded = max(0, try c.decode(Int.self, forKey: .boardedCount))
        let rawSecBoarded = max(0, try c.decodeIfPresent(Int.self, forKey: .secondaryBoardedCount) ?? 0)
        self.boardedCount = min(rawBoarded, normCap)
        self.secondaryBoardedCount = min(rawSecBoarded, normCap)
    }

    public static func normalizeCapacity(_ value: Int) -> Int {
        switch value {
        case ...4:    return 3
        case 5...12:  return 9
        case 13...22: return 18
        default:      return 27
        }
    }

    /// Exact 1:1 grid cell footprint length in the parking lot:
    /// - 3 seats  (1 triad)  -> 2 cells (Compact Car)
    /// - 9 seats  (3 triads) -> 3 cells (Minibus)
    /// - 18 seats (6 triads) -> 4 cells (City Coach)
    /// - 27 seats (9 triads) -> 5 cells (XL Articulated Coach, Levels 12+)
    public static func gridLength(forCapacity capacity: Int) -> Int {
        switch normalizeCapacity(capacity) {
        case 3:  return 2
        case 9:  return 3
        case 18: return 4
        default: return 5
        }
    }

    /// Visual length in cell units matches the logical cell footprint 1:1 so what you see is 100% the blocking rule.
    public var visualCellLength: Double {
        Double(max(2, cells.count))
    }

    public static func capacity(forGridLength length: Int) -> Int {
        switch length {
        case ...2: return 3
        case 3:    return 9
        case 4:    return 18
        default:   return 27
        }
    }

    public var isSplitCoach: Bool {
        secondaryColor != nil && capacity >= 18
    }

    /// Seat capacity of the front (`color`) cabin. For non-split buses this equals `capacity`.
    public var primaryCapacity: Int {
        guard isSplitCoach else { return capacity }
        let halfTriads = max(1, (capacity / LevelConfig.groupBatchSize) / 2)
        return halfTriads * LevelConfig.groupBatchSize
    }

    /// Seat capacity of the rear (`secondaryColor`) cabin. Zero for non-split buses.
    public var secondaryCapacity: Int {
        guard isSplitCoach else { return 0 }
        return max(0, capacity - primaryCapacity)
    }

    /// Total boarded passengers across both cabins.
    public var totalBoardedCount: Int {
        boardedCount + secondaryBoardedCount
    }

    /// Number of 3-person triads this bus holds (`1`, `3`, `6`, or `9`).
    public var groupCount: Int {
        max(1, capacity / LevelConfig.groupBatchSize)
    }

    /// Number of 3-person triads already boarded (`0 ... groupCount`).
    public var boardedGroupCount: Int {
        totalBoardedCount / LevelConfig.groupBatchSize
    }

    public var remainingSeats: Int {
        max(0, capacity - totalBoardedCount)
    }

    public var isFull: Bool {
        if isSplitCoach {
            return boardedCount >= primaryCapacity && secondaryBoardedCount >= secondaryCapacity
        }
        return boardedCount >= capacity
    }

    public var isUnassignedWildcard: Bool {
        isWildcard && !hasAdoptedWildcardColor
    }

    public func acceptsColor(_ passengerColor: PassengerColor) -> Bool {
        if isUnassignedWildcard && boardedCount < capacity {
            return true
        }
        if passengerColor == color && boardedCount < primaryCapacity {
            return true
        }
        if let sec = secondaryColor, passengerColor == sec && secondaryBoardedCount < secondaryCapacity {
            return true
        }
        return false
    }

    public var activeAcceptedColors: [PassengerColor] {
        if isUnassignedWildcard && boardedCount < capacity {
            return PassengerColor.allCases
        }
        var result: [PassengerColor] = []
        if boardedCount < primaryCapacity {
            result.append(color)
        }
        if let sec = secondaryColor, secondaryBoardedCount < secondaryCapacity {
            result.append(sec)
        }
        return result
    }

    public var isLocked: Bool {
        lockRemaining > 0
    }

    public var fillFraction: Double {
        guard capacity > 0 else { return 1.0 }
        return Double(totalBoardedCount) / Double(capacity)
    }

    public var headCell: GridCoord {
        guard let first = cells.first else { return GridCoord(row: 0, col: 0) }
        switch direction {
        case .up:
            return cells.min(by: { $0.row < $1.row }) ?? first
        case .down:
            return cells.max(by: { $0.row < $1.row }) ?? first
        case .left:
            return cells.min(by: { $0.col < $1.col }) ?? first
        case .right:
            return cells.max(by: { $0.col < $1.col }) ?? first
        }
    }

    public var gridBounds: (minRow: Int, maxRow: Int, minCol: Int, maxCol: Int) {
        let rows = cells.map(\.row)
        let cols = cells.map(\.col)
        return (
            minRow: rows.min() ?? 0,
            maxRow: rows.max() ?? 0,
            minCol: cols.min() ?? 0,
            maxCol: cols.max() ?? 0
        )
    }

    public var axleCount: Int {
        switch capacity {
        case ...3:  return 2
        case 9:     return 2
        case 18:    return 3
        default:    return 3
        }
    }
}

/// Active visual transit record for a bus currently driving (or VIP airlifting) from the parking lot to a holding bay.
public struct ActiveBusTransit: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let busID: UUID
    public let color: PassengerColor
    public let secondaryColor: PassengerColor?
    public let capacity: Int
    public let direction: GridDirection
    public let cells: [GridCoord]
    public let targetBayIndex: Int
    public let isVIP: Bool
    public let isWildcard: Bool
    public let duration: Double

    public init(
        id: UUID = UUID(),
        busID: UUID,
        color: PassengerColor,
        secondaryColor: PassengerColor? = nil,
        capacity: Int,
        direction: GridDirection,
        cells: [GridCoord],
        targetBayIndex: Int,
        isVIP: Bool = false,
        isWildcard: Bool = false,
        duration: Double = 0.38
    ) {
        self.id = id
        self.busID = busID
        self.color = color
        self.secondaryColor = secondaryColor
        self.capacity = capacity
        self.direction = direction
        self.cells = cells
        self.targetBayIndex = targetBayIndex
        self.isVIP = isVIP
        self.isWildcard = isWildcard
        self.duration = duration
    }
}

/// Floating coin/chain reward toast anchored above a holding bay on departure or VIP Rider boarding.
public struct FloatingCoinReward: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let amount: Int
    public let bayIndex: Int
    public let label: String?
    public let isFever: Bool

    public init(
        id: UUID = UUID(),
        amount: Int,
        bayIndex: Int,
        label: String? = nil,
        isFever: Bool = false
    ) {
        self.id = id
        self.amount = amount
        self.bayIndex = bayIndex
        self.label = label
        self.isFever = isFever
    }
}

/// A single passenger waiting in the Revolving Circle (`circleSlot != nil`), Left Line (`queueIndex == 0`), or Right Line (`queueIndex == 1`).
public struct Passenger: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var color: PassengerColor
    public var queueIndex: Int
    public var isVIP: Bool
    public var circleSlot: Int?
    /// Priority VIP Rider (Levels 24+): awards bonus coins if boarded before `vipMovesRemaining` hits 0.
    public var isVIPRider: Bool
    public var vipMovesRemaining: Int?

    public init(
        id: UUID = UUID(),
        color: PassengerColor,
        queueIndex: Int,
        isVIP: Bool = false,
        circleSlot: Int? = nil,
        isVIPRider: Bool = false,
        vipMovesRemaining: Int? = nil
    ) {
        self.id = id
        self.color = color
        self.queueIndex = queueIndex
        self.isVIP = isVIP
        self.circleSlot = circleSlot
        self.isVIPRider = isVIPRider
        self.vipMovesRemaining = vipMovesRemaining
    }

    private enum CodingKeys: String, CodingKey {
        case id, color, queueIndex, isVIP, circleSlot, isVIPRider, vipMovesRemaining
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.color = try c.decode(PassengerColor.self, forKey: .color)
        self.queueIndex = try c.decode(Int.self, forKey: .queueIndex)
        self.isVIP = try c.decodeIfPresent(Bool.self, forKey: .isVIP) ?? false
        self.circleSlot = try c.decodeIfPresent(Int.self, forKey: .circleSlot)
        self.isVIPRider = try c.decodeIfPresent(Bool.self, forKey: .isVIPRider) ?? false
        self.vipMovesRemaining = try c.decodeIfPresent(Int.self, forKey: .vipMovesRemaining)
    }
}

/// Visual representation of 1 passenger boarding from the circle or active queue into a bay.
public struct BoardingAnimationEvent: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let passengerColor: PassengerColor
    public let fromQueueIndex: Int
    public let fromCircle: Bool
    public let toBayIndex: Int
    public let busID: UUID
    public let groupSize: Int

    public init(
        id: UUID = UUID(),
        passengerColor: PassengerColor,
        fromQueueIndex: Int,
        fromCircle: Bool = true,
        toBayIndex: Int,
        busID: UUID,
        groupSize: Int = 1
    ) {
        self.id = id
        self.passengerColor = passengerColor
        self.fromQueueIndex = fromQueueIndex
        self.fromCircle = fromCircle
        self.toBayIndex = toBayIndex
        self.busID = busID
        self.groupSize = groupSize
    }
}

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
        }
    }

    public var difficultyBadge: String {
        switch self {
        case .compactPlaza:
            return "WARMUP"
        case .twinIslands, .hourglassVista:
            return "NORMAL"
        case .steppedPyramid, .courtyardRing, .chevronWings:
            return "MEDIUM"
        case .tripleAvenues:
            return "CHALLENGING"
        case .asymmetricTerminal, .diamondFortress:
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

    /// Special Boss/Spike rule (Levels 25, 30, 35, 40, 45...): only the visually highlighted 6-row bottom Boarding Gate can board!
    /// On all normal levels (`false`), 100% of the revolving circle always boards with zero hidden rules.
    public var hasStrictBoardingGate: Bool {
        levelNumber >= 25 && levelNumber % 5 == 0
    }

    /// Number of leading 3-person rows allowed to board (`6` on Strict Gate Boss levels, full `28`-row circle otherwise).
    public var boardingGateWindow: Int {
        hasStrictBoardingGate ? 6 : 28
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
        lockedBusCount: Int = 0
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
    }

    /// Creates a Car/Bus Loading Sawtooth Difficulty Progression where every level has a distinct
    /// architectural silhouette, road topology, color palette size, vehicle length mix, and queue shuffle depth.
    public static func forLevel(_ level: Int) -> LevelConfig {
        let lvl = max(1, level)
        let allArchetypes = LevelLayoutArchetype.allCases
        let archetype = allArchetypes[(lvl - 1) % allArchetypes.count]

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
            // • L31+: 2-Color Split Coaches (9+9 / 12+15)
            // • L41+: Rush-Hour Countdown Buses (⏱)
            let isSpike = (lvl % 5 == 0)
            let isBreather = (lvl % 5 == 1)
            let colors: Int = lvl >= 16 ? (isBreather ? 9 : 10) : (isBreather ? 8 : 9)
            let iceLocks: Int = lvl >= 21 ? min(6, 2 + (lvl - 21) / 3) : 0
            let capacities: [Int] = lvl >= 12 ? [3, 9, 18, 27] : [3, 9, 18]
            let bays: Int = (lvl >= 15 && isSpike) ? 4 : LevelConfig.initialBayCount
            return LevelConfig(
                levelNumber: lvl,
                layoutArchetype: archetype,
                gridRows: 16,
                gridCols: 16,
                holdingBayCount: bays,
                allowedCapacities: capacities,
                colorCount: colors,
                queueShuffleWindow: isBreather ? 3 : (isSpike ? 4 : 3),
                maxColorRunLength: 1,
                targetFillDensity: isSpike ? 0.96 : (isBreather ? 0.84 : 0.92),
                lockedBusCount: iceLocks
            )
        }
    }
}

/// A 1-cell Garage Tunnel spawner on the parking lot (Levels 28+):
/// Whenever the spawn cells immediately in front of `coord` along `direction` clear,
/// the next bus in `queuedBuses` rolls out onto the lot!
public struct GarageTunnel: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let coord: GridCoord
    public let direction: GridDirection
    public var queuedBuses: [Bus]

    public init(
        id: UUID = UUID(),
        coord: GridCoord,
        direction: GridDirection,
        queuedBuses: [Bus]
    ) {
        self.id = id
        self.coord = coord
        self.direction = direction
        self.queuedBuses = queuedBuses
    }
}

/// A 1-cell Color-Keyed Barrier gate on the parking lot (Levels 22+):
/// Blocks exit rays until any full bus of `color` departs from the holding dock, then drops open!
public struct ColorBarrier: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let coord: GridCoord
    public let color: PassengerColor
    public var isOpen: Bool

    public init(
        id: UUID = UUID(),
        coord: GridCoord,
        color: PassengerColor,
        isOpen: Bool = false
    ) {
        self.id = id
        self.coord = coord
        self.color = color
        self.isOpen = isOpen
    }
}

/// Complete generated level layout ready for gameplay.
public struct GeneratedLevel: Equatable, Codable, Sendable {
    public let config: LevelConfig
    public var buses: [Bus]
    public var obstacles: [GridCoord]
    public var tunnels: [GarageTunnel]
    public var barriers: [ColorBarrier]
    public var circlePassengers: [Passenger]
    public var queues: [[Passenger]]
    public let solutionOrder: [UUID]

    public init(
        config: LevelConfig,
        buses: [Bus],
        obstacles: [GridCoord] = [],
        tunnels: [GarageTunnel] = [],
        barriers: [ColorBarrier] = [],
        circlePassengers: [Passenger] = [],
        queues: [[Passenger]],
        solutionOrder: [UUID]
    ) {
        self.config = config
        self.buses = buses
        self.obstacles = obstacles
        self.tunnels = tunnels
        self.barriers = barriers
        self.circlePassengers = circlePassengers
        self.queues = queues
        self.solutionOrder = solutionOrder
    }

    private enum CodingKeys: String, CodingKey {
        case config, buses, obstacles, tunnels, barriers, circlePassengers, queues, solutionOrder
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.config = try c.decode(LevelConfig.self, forKey: .config)
        self.buses = try c.decode([Bus].self, forKey: .buses)
        self.obstacles = try c.decodeIfPresent([GridCoord].self, forKey: .obstacles) ?? []
        self.tunnels = try c.decodeIfPresent([GarageTunnel].self, forKey: .tunnels) ?? []
        self.barriers = try c.decodeIfPresent([ColorBarrier].self, forKey: .barriers) ?? []
        self.circlePassengers = try c.decodeIfPresent([Passenger].self, forKey: .circlePassengers) ?? []
        self.queues = try c.decode([[Passenger]].self, forKey: .queues)
        self.solutionOrder = try c.decode([UUID].self, forKey: .solutionOrder)
    }
}

/// Snapshot of an in-progress level so closing/reopening the app resumes right where the player left off.
public struct SavedActiveLevelState: Equatable, Codable, Sendable {
    public let config: LevelConfig
    public let seed: UInt64
    public let buses: [Bus]
    public let obstacles: [GridCoord]?
    public let tunnels: [GarageTunnel]?
    public let barriers: [ColorBarrier]?
    public let turboBayIndex: Int?
    public let turboBayColor: PassengerColor?
    public let holdingBays: [UUID?]
    public let circlePassengers: [Passenger]
    public let queues: [[Passenger]]
    public let solutionOrder: [UUID]
    public let totalPassengersInLevel: Int
    public let totalBoardedPassengers: Int
    public let departedBusCount: Int
    public let boostersUsedInCurrentLevel: Int?
    /// Exact original generated board so tapping Restart always restores the exact initial state!
    public let initialLevel: GeneratedLevel?

    public init(
        config: LevelConfig,
        seed: UInt64,
        buses: [Bus],
        obstacles: [GridCoord]? = [],
        tunnels: [GarageTunnel]? = [],
        barriers: [ColorBarrier]? = [],
        turboBayIndex: Int? = nil,
        turboBayColor: PassengerColor? = nil,
        holdingBays: [UUID?],
        circlePassengers: [Passenger],
        queues: [[Passenger]],
        solutionOrder: [UUID],
        totalPassengersInLevel: Int,
        totalBoardedPassengers: Int,
        departedBusCount: Int,
        boostersUsedInCurrentLevel: Int? = 0,
        initialLevel: GeneratedLevel? = nil
    ) {
        self.config = config
        self.seed = seed
        self.buses = buses
        self.obstacles = obstacles
        self.tunnels = tunnels
        self.barriers = barriers
        self.turboBayIndex = turboBayIndex
        self.turboBayColor = turboBayColor
        self.holdingBays = holdingBays
        self.circlePassengers = circlePassengers
        self.queues = queues
        self.solutionOrder = solutionOrder
        self.totalPassengersInLevel = totalPassengersInLevel
        self.totalBoardedPassengers = totalBoardedPassengers
        self.departedBusCount = departedBusCount
        self.boostersUsedInCurrentLevel = boostersUsedInCurrentLevel
        self.initialLevel = initialLevel
    }
}

/// Persistent player progress across app launches (iOS & macOS).
public struct SavedGameProgress: Equatable, Codable, Sendable {
    public var currentLevel: Int
    public var highestUnlockedLevel: Int
    public var completedLevels: Set<Int>
    public var levelStars: [Int: Int]?
    public var isSoundEnabled: Bool?
    public var isZenMode: Bool
    public var coins: Int
    public var boosterCounts: [String: Int]
    public var customCapacityFilter: [Int]
    public var activeLevel: SavedActiveLevelState?
    public var busVisualStyle: BusVisualStyle?

    public init(
        currentLevel: Int = 1,
        highestUnlockedLevel: Int = 1,
        completedLevels: Set<Int> = [],
        levelStars: [Int: Int]? = nil,
        isSoundEnabled: Bool? = true,
        isZenMode: Bool = false,
        coins: Int = 250,
        boosterCounts: [String: Int] = [:],
        customCapacityFilter: [Int] = Bus.allValidCapacities,
        activeLevel: SavedActiveLevelState? = nil,
        busVisualStyle: BusVisualStyle? = nil
    ) {
        self.currentLevel = max(1, currentLevel)
        self.highestUnlockedLevel = max(self.currentLevel, highestUnlockedLevel)
        self.completedLevels = completedLevels
        self.levelStars = levelStars
        self.isSoundEnabled = isSoundEnabled
        self.isZenMode = isZenMode
        self.coins = max(0, coins)
        self.boosterCounts = boosterCounts
        self.customCapacityFilter = customCapacityFilter
        self.activeLevel = activeLevel
        self.busVisualStyle = busVisualStyle
    }

    private enum CodingKeys: String, CodingKey {
        case currentLevel, highestUnlockedLevel, completedLevels, levelStars, isSoundEnabled
        case isZenMode, coins, boosterCounts, customCapacityFilter, activeLevel, busVisualStyle
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let lvl = try c.decodeIfPresent(Int.self, forKey: .currentLevel) ?? 1
        let hi = try c.decodeIfPresent(Int.self, forKey: .highestUnlockedLevel) ?? lvl
        self.currentLevel = max(1, lvl)
        self.highestUnlockedLevel = max(self.currentLevel, hi)
        self.completedLevels = try c.decodeIfPresent(Set<Int>.self, forKey: .completedLevels) ?? []
        self.levelStars = try c.decodeIfPresent([Int: Int].self, forKey: .levelStars)
        self.isSoundEnabled = try c.decodeIfPresent(Bool.self, forKey: .isSoundEnabled) ?? true
        self.isZenMode = try c.decodeIfPresent(Bool.self, forKey: .isZenMode) ?? false
        self.coins = max(0, try c.decodeIfPresent(Int.self, forKey: .coins) ?? 250)
        self.boosterCounts = try c.decodeIfPresent([String: Int].self, forKey: .boosterCounts) ?? [:]
        self.customCapacityFilter = try c.decodeIfPresent([Int].self, forKey: .customCapacityFilter) ?? Bus.allValidCapacities
        self.activeLevel = try c.decodeIfPresent(SavedActiveLevelState.self, forKey: .activeLevel)
        self.busVisualStyle = try c.decodeIfPresent(BusVisualStyle.self, forKey: .busVisualStyle)
    }
}

/// Lightweight JSON persistence backed by `UserDefaults` (works identically on iOS and macOS).
public enum GameProgressStore {
    public static let defaultKey = "com.anya.BusSorting.savedProgress.v2"
    private static let legacyV1Key = "com.anya.BusSorting.savedProgress.v1"

    public static func load(
        key: String = defaultKey,
        defaults: UserDefaults = .standard
    ) -> SavedGameProgress? {
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode(SavedGameProgress.self, from: data) {
            return decoded
        }
        // Seamless v1 -> v2 migration: preserve level progression, coins, stars & boosters; drop old activeLevel format
        if key == defaultKey,
           let legacyData = defaults.data(forKey: legacyV1Key),
           var legacy = try? JSONDecoder().decode(SavedGameProgress.self, from: legacyData) {
            legacy.activeLevel = nil
            legacy.customCapacityFilter = Bus.allValidCapacities
            return legacy
        }
        return nil
    }

    public static func save(
        _ progress: SavedGameProgress,
        key: String = defaultKey,
        defaults: UserDefaults = .standard
    ) {
        guard let data = try? JSONEncoder().encode(progress) else { return }
        defaults.set(data, forKey: key)
    }

    public static func clear(
        key: String = defaultKey,
        defaults: UserDefaults = .standard
    ) {
        defaults.removeObject(forKey: key)
    }
}

/// Shared board-space geometric anchors reported via `BoardAnchorsPreferenceKey` so
/// lot-to-bay driving animations and boarding flights align pixel-for-pixel across subviews.
public struct BoardAnchors: Equatable {
    public var lotGridFrame: CGRect?
    public var bayFrames: [Int: CGRect]
    public var bayScale: CGFloat?
    public var gatePoint: CGPoint?

    public init(
        lotGridFrame: CGRect? = nil,
        bayFrames: [Int: CGRect] = [:],
        bayScale: CGFloat? = nil,
        gatePoint: CGPoint? = nil
    ) {
        self.lotGridFrame = lotGridFrame
        self.bayFrames = bayFrames
        self.bayScale = bayScale
        self.gatePoint = gatePoint
    }
}

public struct BoardAnchorsPreferenceKey: PreferenceKey {
    public static var defaultValue: BoardAnchors = BoardAnchors()

    public static func reduce(value: inout BoardAnchors, nextValue: () -> BoardAnchors) {
        let next = nextValue()
        if let lot = next.lotGridFrame {
            value.lotGridFrame = lot
        }
        if !next.bayFrames.isEmpty {
            value.bayFrames.merge(next.bayFrames) { _, new in new }
        }
        if let scale = next.bayScale {
            value.bayScale = scale
        }
        if let gate = next.gatePoint {
            value.gatePoint = gate
        }
    }
}
