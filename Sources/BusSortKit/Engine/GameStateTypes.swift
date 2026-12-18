import Foundation

/// Structured reason why a level ended in a loss so the UI and rescue logic handle each case accurately.
public enum LossReason: Equatable, Sendable {
    case holdingBaysFull
    case countdownExpired
    case lotDeadlocked
}

/// Overall status of the current level.
public enum GameStatus: Equatable, Sendable {
    case playing
    case won
    case lost(reason: LossReason, message: String)

    public var lossReason: LossReason? {
        if case .lost(let reason, _) = self { return reason }
        return nil
    }

    public var lossMessage: String? {
        if case .lost(_, let message) = self { return message }
        return nil
    }
}

/// Snapshot of game state for Undo / Tow Back functionality.
public struct GameSnapshot: Equatable, Sendable {
    public let buses: [Bus]
    public let holdingBays: [UUID?]
    public let circlePassengers: [Passenger]
    public let queues: [[Passenger]]
    public let totalBoardedCount: Int
    public let departureChainCount: Int
    public let tunnels: [GarageTunnel]
    public let barriers: [ColorBarrier]
    public let runways: [MovingRunway]
    public let phaseGates: [PhaseGate]
    public let pressureBridges: [PressureBridge]
    public let turboBayIndex: Int?
    public let turboBayColor: PassengerColor?

    public init(
        buses: [Bus],
        holdingBays: [UUID?],
        circlePassengers: [Passenger],
        queues: [[Passenger]],
        totalBoardedCount: Int,
        departureChainCount: Int = 0,
        tunnels: [GarageTunnel] = [],
        barriers: [ColorBarrier] = [],
        runways: [MovingRunway] = [],
        phaseGates: [PhaseGate] = [],
        pressureBridges: [PressureBridge] = [],
        turboBayIndex: Int? = nil,
        turboBayColor: PassengerColor? = nil
    ) {
        self.buses = buses
        self.holdingBays = holdingBays
        self.circlePassengers = circlePassengers
        self.queues = queues
        self.totalBoardedCount = totalBoardedCount
        self.departureChainCount = departureChainCount
        self.tunnels = tunnels
        self.barriers = barriers
        self.runways = runways
        self.phaseGates = phaseGates
        self.pressureBridges = pressureBridges
        self.turboBayIndex = turboBayIndex
        self.turboBayColor = turboBayColor
    }
}
