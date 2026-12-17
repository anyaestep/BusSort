import Foundation
import SwiftUI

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

    /// Computes min/max row and column bounds of `cells` in a single allocation-free pass.
    public static func bounds(of cells: [GridCoord]) -> (minRow: Int, maxRow: Int, minCol: Int, maxCol: Int) {
        guard let first = cells.first else { return (0, 0, 0, 0) }
        var minR = first.row
        var maxR = first.row
        var minC = first.col
        var maxC = first.col
        for cell in cells.dropFirst() {
            if cell.row < minR { minR = cell.row }
            if cell.row > maxR { maxR = cell.row }
            if cell.col < minC { minC = cell.col }
            if cell.col > maxC { maxC = cell.col }
        }
        return (minR, maxR, minC, maxC)
    }
}

/// Lightweight rectangular cell bounds used to memoize static lot stall footprints without tracking mutable `Bus` state.
public struct GridCellBounds: Equatable, Hashable, Sendable {
    public let minRow: Int
    public let maxRow: Int
    public let minCol: Int
    public let maxCol: Int

    public init(minRow: Int, maxRow: Int, minCol: Int, maxCol: Int) {
        self.minRow = minRow
        self.maxRow = maxRow
        self.minCol = minCol
        self.maxCol = maxCol
    }

    public init(cells: [GridCoord]) {
        let b = GridCoord.bounds(of: cells)
        self.minRow = b.minRow
        self.maxRow = b.maxRow
        self.minCol = b.minCol
        self.maxCol = b.maxCol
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
/// Capacity is strictly one of the 4 proportional sizes (Groups of 3):
/// - 3 seats  (1 triad)  -> 2 cells (Compact Car)
/// - 9 seats  (3 triads) -> 3 cells (Minibus)
/// - 18 seats (6 triads) -> 4 cells (City Coach)
/// - 27 seats (9 triads) -> 5 cells (XL Articulated Coach)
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
    /// Optional alternate color for Chameleon Flip Buses (Levels 45+): swaps with `color` after every move while `.inLot`.
    public var chameleonAlternateColor: PassengerColor?
    /// Original generated parity color for a Chameleon Flip Bus so locking onto the alternate color preserves global seat parity.
    public var chameleonParityColor: PassengerColor?
    /// Optional dependency lock color (Levels 36+): this bus stays padlocked until a full bus of `requiredUnlockColor` departs.
    public var requiredUnlockColor: PassengerColor?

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
        linkedGroupID: UUID? = nil,
        chameleonAlternateColor: PassengerColor? = nil,
        chameleonParityColor: PassengerColor? = nil,
        requiredUnlockColor: PassengerColor? = nil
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
        self.chameleonAlternateColor = (chameleonAlternateColor == color) ? nil : chameleonAlternateColor
        self.chameleonParityColor = chameleonParityColor ?? (self.chameleonAlternateColor != nil ? color : nil)
        self.requiredUnlockColor = requiredUnlockColor
    }

    private enum CodingKeys: String, CodingKey {
        case id, color, capacity, boardedCount, direction, cells, state, isMystery, lockRemaining
        case secondaryColor, secondaryBoardedCount, moveDeadline
        case isWildcard, hasAdoptedWildcardColor
        case layer, linkedGroupID
        case chameleonAlternateColor, chameleonParityColor, requiredUnlockColor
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
        let rawChamAlt = try c.decodeIfPresent(PassengerColor.self, forKey: .chameleonAlternateColor)
        self.chameleonAlternateColor = (rawChamAlt == self.color) ? nil : rawChamAlt
        self.chameleonParityColor = try c.decodeIfPresent(PassengerColor.self, forKey: .chameleonParityColor)
            ?? (self.chameleonAlternateColor != nil ? self.color : nil)
        self.requiredUnlockColor = try c.decodeIfPresent(PassengerColor.self, forKey: .requiredUnlockColor)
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

    public var isChameleon: Bool {
        chameleonAlternateColor != nil
    }

    public var isColorLocked: Bool {
        requiredUnlockColor != nil
    }

    /// True when a Split Coach's rear cabin is still sealed behind its front cabin (front must fill 100% first).
    public var isRearCabinLocked: Bool {
        isSplitCoach && boardedCount < primaryCapacity
    }

    /// True when this surface bus has no conflicting modifier stacked on it, making it eligible for
    /// single-mechanic assignment (Tandem, Chameleon, Color-Lock, Wildcard, etc.).
    public var isPlainModifierEligibleSurfaceBus: Bool {
        layer == 0 &&
        !isMystery &&
        lockRemaining == 0 &&
        !isWildcard &&
        secondaryColor == nil &&
        moveDeadline == nil &&
        linkedGroupID == nil &&
        requiredUnlockColor == nil &&
        !isChameleon
    }

    public func acceptsColor(_ passengerColor: PassengerColor) -> Bool {
        if isUnassignedWildcard && boardedCount < capacity {
            return true
        }
        if passengerColor == color && boardedCount < primaryCapacity {
            return true
        }
        // Sequential Front-First Split Coach rule: rear cabin only unlocks once the front cabin is 100% full!
        if let sec = secondaryColor,
           boardedCount >= primaryCapacity,
           passengerColor == sec && secondaryBoardedCount < secondaryCapacity {
            return true
        }
        return false
    }

    public var activeAcceptedColors: [PassengerColor] {
        if isUnassignedWildcard && boardedCount < capacity {
            return PassengerColor.allCases
        }
        if boardedCount < primaryCapacity {
            return [color]
        }
        if let sec = secondaryColor, secondaryBoardedCount < secondaryCapacity {
            return [sec]
        }
        return []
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
        GridCoord.bounds(of: cells)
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

/// A 1-cell-wide turn-based shuttle conveyor track on the parking lot (Levels 20+):
/// After every bus dispatch, surface buses riding entirely inside `cells` shift by 1 cell
/// along `direction`, reversing cleanly off track bumpers.
public struct MovingRunway: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    /// Ordered contiguous 1-cell-wide strip along a single row or column.
    public var cells: [GridCoord]
    /// Current shift direction along the runway axis (reverses off track bumpers).
    public var direction: GridDirection

    public init(
        id: UUID = UUID(),
        cells: [GridCoord],
        direction: GridDirection
    ) {
        self.id = id
        self.cells = cells
        self.direction = direction
    }
}

/// An Alternating Phase Gate on the parking lot (Levels 32+):
/// Flips between Open (Green) and Closed (Red) after every valid bus dispatch!
public struct PhaseGate: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let coord: GridCoord
    /// `0` = Phase A (open on even moves), `1` = Phase B (open on odd moves).
    public let phaseGroup: Int
    /// Whether this gate currently allows buses to pass.
    public var isOpen: Bool

    public init(
        id: UUID = UUID(),
        coord: GridCoord,
        phaseGroup: Int = 0,
        isOpen: Bool = true
    ) {
        self.id = id
        self.coord = coord
        self.phaseGroup = phaseGroup
        self.isOpen = isOpen
    }
}

/// A Pressure-Plate Bridge pair on the parking lot (Levels 38+):
/// `bridgeCoord` stays open/passable ONLY while a surface bus occupies `plateCoord`.
public struct PressureBridge: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let plateCoord: GridCoord
    public let bridgeCoord: GridCoord
    public let color: PassengerColor

    public init(
        id: UUID = UUID(),
        plateCoord: GridCoord,
        bridgeCoord: GridCoord,
        color: PassengerColor
    ) {
        self.id = id
        self.plateCoord = plateCoord
        self.bridgeCoord = bridgeCoord
        self.color = color
    }
}

/// Complete generated level layout ready for gameplay.
public struct GeneratedLevel: Equatable, Codable, Sendable {
    public let config: LevelConfig
    public var buses: [Bus]
    public var obstacles: [GridCoord]
    public var tunnels: [GarageTunnel]
    public var barriers: [ColorBarrier]
    public let runways: [MovingRunway]
    public var phaseGates: [PhaseGate]
    public var pressureBridges: [PressureBridge]
    public var circlePassengers: [Passenger]
    public var queues: [[Passenger]]
    public let solutionOrder: [UUID]

    public init(
        config: LevelConfig,
        buses: [Bus],
        obstacles: [GridCoord] = [],
        tunnels: [GarageTunnel] = [],
        barriers: [ColorBarrier] = [],
        runways: [MovingRunway] = [],
        phaseGates: [PhaseGate] = [],
        pressureBridges: [PressureBridge] = [],
        circlePassengers: [Passenger] = [],
        queues: [[Passenger]],
        solutionOrder: [UUID]
    ) {
        self.config = config
        self.buses = buses
        self.obstacles = obstacles
        self.tunnels = tunnels
        self.barriers = barriers
        self.runways = runways
        self.phaseGates = phaseGates
        self.pressureBridges = pressureBridges
        self.circlePassengers = circlePassengers
        self.queues = queues
        self.solutionOrder = solutionOrder
    }

    private enum CodingKeys: String, CodingKey {
        case config, buses, obstacles, tunnels, barriers, runways, phaseGates, pressureBridges, circlePassengers, queues, solutionOrder
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.config = try c.decode(LevelConfig.self, forKey: .config)
        self.buses = try c.decode([Bus].self, forKey: .buses)
        self.obstacles = try c.decodeIfPresent([GridCoord].self, forKey: .obstacles) ?? []
        self.tunnels = try c.decodeIfPresent([GarageTunnel].self, forKey: .tunnels) ?? []
        self.barriers = try c.decodeIfPresent([ColorBarrier].self, forKey: .barriers) ?? []
        self.runways = try c.decodeIfPresent([MovingRunway].self, forKey: .runways) ?? []
        self.phaseGates = try c.decodeIfPresent([PhaseGate].self, forKey: .phaseGates) ?? []
        self.pressureBridges = try c.decodeIfPresent([PressureBridge].self, forKey: .pressureBridges) ?? []
        self.circlePassengers = try c.decodeIfPresent([Passenger].self, forKey: .circlePassengers) ?? []
        self.queues = try c.decode([[Passenger]].self, forKey: .queues)
        self.solutionOrder = try c.decode([UUID].self, forKey: .solutionOrder)
    }
}
