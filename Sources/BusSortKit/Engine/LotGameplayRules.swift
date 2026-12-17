import Foundation

/// High-speed flat-array representation of lot occupancy for O(1) cell checks and allocation-free ray casts.
/// Cell encoding uses `-1` for empty, `-2` for solid obstacles/walls, and `>= 0` for the occupying bus index.
struct FlatLotGrid {
    static let emptyCell = -1
    static let solidCell = -2

    let rows: Int
    let cols: Int
    private(set) var cells: [Int]

    init(rows: Int, cols: Int) {
        self.rows = rows
        self.cols = cols
        self.cells = Array(repeating: Self.emptyCell, count: rows * cols)
    }

    @inline(__always)
    func inBounds(row: Int, col: Int) -> Bool {
        row >= 0 && row < rows && col >= 0 && col < cols
    }

    @inline(__always)
    func value(row: Int, col: Int) -> Int {
        cells[row * cols + col]
    }

    mutating func markSolid(_ coord: GridCoord) {
        guard inBounds(row: coord.row, col: coord.col) else { return }
        cells[coord.row * cols + coord.col] = Self.solidCell
    }

    mutating func clear(_ coord: GridCoord) {
        guard inBounds(row: coord.row, col: coord.col) else { return }
        cells[coord.row * cols + coord.col] = Self.emptyCell
    }

    mutating func markBus(index: Int, busCells: [GridCoord]) {
        for coord in busCells where inBounds(row: coord.row, col: coord.col) {
            cells[coord.row * cols + coord.col] = index
        }
    }

    mutating func clearBus(busCells: [GridCoord]) {
        for coord in busCells where inBounds(row: coord.row, col: coord.col) {
            cells[coord.row * cols + coord.col] = Self.emptyCell
        }
    }

    /// Walks the exit ray of `bus` without allocating intermediate Sets.
    func isPathClear(for bus: Bus, ignoringIndexA: Int = -1, ignoringIndexB: Int = -1) -> Bool {
        let head = bus.headCell
        let dRow = bus.direction.rowDelta
        let dCol = bus.direction.colDelta
        var r = head.row + dRow
        var c = head.col + dCol
        while r >= 0 && r < rows && c >= 0 && c < cols {
            let v = cells[r * cols + c]
            if v == Self.solidCell {
                return false
            }
            if v >= 0 && v != ignoringIndexA && v != ignoringIndexB {
                return false
            }
            r += dRow
            c += dCol
        }
        return true
    }
}

/// Incremental lot simulation board encapsulating `FlatLotGrid`, `busIndexByID`, and dynamic
/// barrier/gate/bridge/underground/tunnel/runway synchronization so generator peel checks and
/// full no-booster verification share a single source of truth.
struct LotSimulationBoard {
    var grid: FlatLotGrid
    var busIndexByID: [UUID: Int]
    let staticObstacles: Set<GridCoord>

    init(
        rows: Int,
        cols: Int,
        buses: [Bus],
        obstacles: [GridCoord],
        tunnels: [GarageTunnel],
        barriers: [ColorBarrier],
        phaseGates: [PhaseGate],
        pressureBridges: [PressureBridge]
    ) {
        self.staticObstacles = Set(obstacles).union(tunnels.map(\.coord))
        self.busIndexByID = Dictionary(uniqueKeysWithValues: buses.enumerated().map { ($1.id, $0) })

        var initialGrid = FlatLotGrid(rows: rows, cols: cols)
        for obs in staticObstacles { initialGrid.markSolid(obs) }
        for barrier in barriers where !barrier.isOpen { initialGrid.markSolid(barrier.coord) }
        for (idx, bus) in buses.enumerated() where bus.state == .inLot && bus.layer == 0 {
            initialGrid.markBus(index: idx, busCells: bus.cells)
        }
        self.grid = initialGrid
        syncDynamicGatesAndBridges(
            buses: buses,
            barriers: barriers,
            phaseGates: phaseGates,
            pressureBridges: pressureBridges
        )
    }

    func isPathClear(for bus: Bus, busIndex: Int) -> Bool {
        grid.isPathClear(for: bus, ignoringIndexA: busIndex)
    }

    mutating func clearBus(_ bus: Bus) {
        grid.clearBus(busCells: bus.cells)
    }

    mutating func syncDynamicGatesAndBridges(
        buses: [Bus],
        barriers: [ColorBarrier],
        phaseGates: [PhaseGate],
        pressureBridges: [PressureBridge]
    ) {
        for gate in phaseGates {
            if !gate.isOpen {
                grid.markSolid(gate.coord)
            } else if !staticObstacles.contains(gate.coord),
                      !barriers.contains(where: { !$0.isOpen && $0.coord == gate.coord }),
                      grid.value(row: gate.coord.row, col: gate.coord.col) == FlatLotGrid.solidCell {
                grid.clear(gate.coord)
            }
        }
        for bridge in pressureBridges {
            let open = LotGameplayRules.isPressureBridgeOpen(bridge, buses: buses)
            if !open {
                grid.markSolid(bridge.bridgeCoord)
            } else if !staticObstacles.contains(bridge.bridgeCoord),
                      !barriers.contains(where: { !$0.isOpen && $0.coord == bridge.bridgeCoord }),
                      grid.value(row: bridge.bridgeCoord.row, col: bridge.bridgeCoord.col) == FlatLotGrid.solidCell {
                grid.clear(bridge.bridgeCoord)
            }
        }
    }

    mutating func promoteUndergroundAndSync(buses: inout [Bus]) {
        let surfaced = LotGameplayRules.promoteUncoveredUndergroundBuses(buses: &buses)
        for id in surfaced {
            if let idx = busIndexByID[id] {
                grid.markBus(index: idx, busCells: buses[idx].cells)
            }
        }
    }

    mutating func spawnTunnelsAndSync(buses: inout [Bus], tunnels: inout [GarageTunnel]) {
        let beforeCount = buses.count
        _ = LotGameplayRules.spawnReadyTunnelBuses(
            buses: &buses,
            tunnels: &tunnels,
            surfaceOnlyOverlapCheck: false
        )
        if buses.count > beforeCount {
            for newIdx in beforeCount..<buses.count {
                busIndexByID[buses[newIdx].id] = newIdx
                grid.markBus(index: newIdx, busCells: buses[newIdx].cells)
            }
        }
    }

    mutating func openBarriersMatching(colors: Set<PassengerColor>, barriers: inout [ColorBarrier]) {
        guard !colors.isEmpty else { return }
        for bIdx in barriers.indices where !barriers[bIdx].isOpen {
            if colors.contains(barriers[bIdx].color) {
                barriers[bIdx].isOpen = true
                if !staticObstacles.contains(barriers[bIdx].coord) {
                    grid.clear(barriers[bIdx].coord)
                }
            }
        }
    }

    mutating func advanceRunwaysAndSync(
        runways: inout [MovingRunway],
        buses: inout [Bus],
        obstacles: [GridCoord],
        tunnels: [GarageTunnel],
        barriers: [ColorBarrier],
        phaseGates: [PhaseGate],
        pressureBridges: [PressureBridge]
    ) {
        guard !runways.isEmpty else { return }
        var prevCells: [(Int, [GridCoord])] = []
        for (idx, bus) in buses.enumerated() where bus.state == .inLot && bus.layer == 0 {
            prevCells.append((idx, bus.cells))
        }
        let shifted = LotGameplayRules.advanceMovingRunways(
            runways: &runways,
            buses: &buses,
            obstacles: obstacles,
            tunnels: tunnels,
            barriers: barriers,
            phaseGates: phaseGates,
            pressureBridges: pressureBridges
        )
        if !shifted.isEmpty {
            for (idx, oldCells) in prevCells where shifted.contains(buses[idx].id) {
                grid.clearBus(busCells: oldCells)
            }
            for id in shifted {
                if let idx = busIndexByID[id] {
                    grid.markBus(index: idx, busCells: buses[idx].cells)
                }
            }
            syncDynamicGatesAndBridges(
                buses: buses,
                barriers: barriers,
                phaseGates: phaseGates,
                pressureBridges: pressureBridges
            )
        }
    }
}

/// Structured result of inspecting a bus's exit ray across the lot occupancy index.
struct ExitRayInspection {
    let canExit: Bool
    let blockerBus: Bus?
    let blockingBarrier: ColorBarrier?
    let blockingPhaseGate: PhaseGate?
    let blockingPressureBridge: PressureBridge?
}

/// Reusable flat spatial index for runtime exit-path and barrier/gate/bridge inspection across multiple buses.
struct LotOccupancyIndex {
    let rows: Int
    let cols: Int
    private var busByCell: [Int]
    private var isSolidCell: [Bool]
    private var closedBarrierByCell: [Int]
    private var closedPhaseGateByCell: [Int]
    private var retractedBridgeByCell: [Int]

    init(
        rows: Int,
        cols: Int,
        buses: [Bus],
        obstacles: [GridCoord],
        tunnels: [GarageTunnel],
        barriers: [ColorBarrier],
        phaseGates: [PhaseGate] = [],
        pressureBridges: [PressureBridge] = []
    ) {
        let count = rows * cols
        self.rows = rows
        self.cols = cols
        self.busByCell = Array(repeating: -1, count: count)
        self.isSolidCell = Array(repeating: false, count: count)
        self.closedBarrierByCell = Array(repeating: -1, count: count)
        self.closedPhaseGateByCell = Array(repeating: -1, count: count)
        self.retractedBridgeByCell = Array(repeating: -1, count: count)

        for (busIdx, bus) in buses.enumerated() where bus.state == .inLot && bus.layer == 0 {
            for cell in bus.cells where cell.row >= 0 && cell.row < rows && cell.col >= 0 && cell.col < cols {
                busByCell[cell.row * cols + cell.col] = busIdx
            }
        }
        for obs in obstacles where obs.row >= 0 && obs.row < rows && obs.col >= 0 && obs.col < cols {
            isSolidCell[obs.row * cols + obs.col] = true
        }
        for tunnel in tunnels {
            let c = tunnel.coord
            if c.row >= 0 && c.row < rows && c.col >= 0 && c.col < cols {
                isSolidCell[c.row * cols + c.col] = true
            }
        }
        for (bIdx, barrier) in barriers.enumerated() where !barrier.isOpen {
            let c = barrier.coord
            if c.row >= 0 && c.row < rows && c.col >= 0 && c.col < cols {
                closedBarrierByCell[c.row * cols + c.col] = bIdx
            }
        }
        for (gIdx, gate) in phaseGates.enumerated() where !gate.isOpen {
            let c = gate.coord
            if c.row >= 0 && c.row < rows && c.col >= 0 && c.col < cols {
                closedPhaseGateByCell[c.row * cols + c.col] = gIdx
            }
        }
        for (pIdx, bridge) in pressureBridges.enumerated() {
            let p = bridge.plateCoord
            let plateHeld = (p.row >= 0 && p.row < rows && p.col >= 0 && p.col < cols)
                && busByCell[p.row * cols + p.col] >= 0
            if !plateHeld {
                let b = bridge.bridgeCoord
                if b.row >= 0 && b.row < rows && b.col >= 0 && b.col < cols {
                    retractedBridgeByCell[b.row * cols + b.col] = pIdx
                }
            }
        }
    }

    /// Inspects `bus`'s exit lane in one pass, returning whether it can exit and the first blocking entity.
    func inspectExitRay(
        for bus: Bus,
        buses: [Bus],
        barriers: [ColorBarrier],
        phaseGates: [PhaseGate] = [],
        pressureBridges: [PressureBridge] = [],
        ignoringBusIDs: Set<UUID> = []
    ) -> ExitRayInspection {
        guard bus.state == .inLot else {
            return ExitRayInspection(canExit: false, blockerBus: nil, blockingBarrier: nil, blockingPhaseGate: nil, blockingPressureBridge: nil)
        }

        if bus.layer > 0 {
            for cell in bus.cells where cell.row >= 0 && cell.row < rows && cell.col >= 0 && cell.col < cols {
                let ownerIdx = busByCell[cell.row * cols + cell.col]
                if ownerIdx >= 0 {
                    let owner = buses[ownerIdx]
                    if owner.id != bus.id {
                        return ExitRayInspection(canExit: false, blockerBus: owner, blockingBarrier: nil, blockingPhaseGate: nil, blockingPressureBridge: nil)
                    }
                }
            }
            return ExitRayInspection(canExit: false, blockerBus: nil, blockingBarrier: nil, blockingPhaseGate: nil, blockingPressureBridge: nil)
        }

        let head = bus.headCell
        let dRow = bus.direction.rowDelta
        let dCol = bus.direction.colDelta
        var r = head.row + dRow
        var c = head.col + dCol

        while r >= 0 && r < rows && c >= 0 && c < cols {
            let flatIdx = r * cols + c
            let barrierIdx = closedBarrierByCell[flatIdx]
            if barrierIdx >= 0 {
                return ExitRayInspection(canExit: false, blockerBus: nil, blockingBarrier: barriers[barrierIdx], blockingPhaseGate: nil, blockingPressureBridge: nil)
            }
            let gateIdx = closedPhaseGateByCell[flatIdx]
            if gateIdx >= 0 && gateIdx < phaseGates.count {
                return ExitRayInspection(canExit: false, blockerBus: nil, blockingBarrier: nil, blockingPhaseGate: phaseGates[gateIdx], blockingPressureBridge: nil)
            }
            let bridgeIdx = retractedBridgeByCell[flatIdx]
            if bridgeIdx >= 0 && bridgeIdx < pressureBridges.count {
                return ExitRayInspection(canExit: false, blockerBus: nil, blockingBarrier: nil, blockingPhaseGate: nil, blockingPressureBridge: pressureBridges[bridgeIdx])
            }
            if isSolidCell[flatIdx] {
                return ExitRayInspection(canExit: false, blockerBus: nil, blockingBarrier: nil, blockingPhaseGate: nil, blockingPressureBridge: nil)
            }
            let ownerIdx = busByCell[flatIdx]
            if ownerIdx >= 0 {
                let owner = buses[ownerIdx]
                if owner.id != bus.id && !ignoringBusIDs.contains(owner.id) {
                    return ExitRayInspection(canExit: false, blockerBus: owner, blockingBarrier: nil, blockingPhaseGate: nil, blockingPressureBridge: nil)
                }
            }
            r += dRow
            c += dCol
        }

        return ExitRayInspection(canExit: true, blockerBus: nil, blockingBarrier: nil, blockingPhaseGate: nil, blockingPressureBridge: nil)
    }
}

/// Pure, deterministic gameplay rules shared between `GameViewModel` and `LevelGenerator.verifySolvableWithoutBoosters`
/// so simulation and runtime play never drift out of sync.
enum LotGameplayRules {

    /// Normalizes any in-flight `.departing` -> `.departed` and `.drivingToBay` -> `.inBay` states
    /// so saved/undone/interrupted boards never stall. Returns the count of newly settled departures.
    @discardableResult
    static func normalizeInFlightStates(
        buses: inout [Bus],
        holdingBays: inout [UUID?]
    ) -> Int {
        var extraDeparted = 0
        for idx in buses.indices {
            switch buses[idx].state {
            case .departing(let bayIdx):
                buses[idx].state = .departed
                extraDeparted += 1
                if bayIdx >= 0 && bayIdx < holdingBays.count && holdingBays[bayIdx] == buses[idx].id {
                    holdingBays[bayIdx] = nil
                }
            case .drivingToBay(let bayIdx):
                buses[idx].state = .inBay(bayIndex: bayIdx)
                if bayIdx >= 0 && bayIdx < holdingBays.count {
                    holdingBays[bayIdx] = buses[idx].id
                }
            default:
                break
            }
        }
        return extraDeparted
    }

    /// Promotes any underground `.inLot` bus (`layer > 0`) to `layer = 0` once no surface `.inLot` bus overlaps its cells.
    @discardableResult
    static func promoteUncoveredUndergroundBuses(buses: inout [Bus]) -> Set<UUID> {
        let hasUnderground = buses.contains { $0.state == .inLot && $0.layer > 0 }
        guard hasUnderground else { return [] }

        var surfaceOccupiedCells = Set<GridCoord>()
        for bus in buses where bus.state == .inLot && bus.layer == 0 {
            surfaceOccupiedCells.formUnion(bus.cells)
        }

        var surfacedIDs = Set<UUID>()
        for idx in buses.indices where buses[idx].state == .inLot && buses[idx].layer > 0 {
            if !buses[idx].cells.contains(where: { surfaceOccupiedCells.contains($0) }) {
                buses[idx].layer = 0
                surfacedIDs.insert(buses[idx].id)
            }
        }
        return surfacedIDs
    }

    /// Spawns the next queued bus from each Garage Tunnel whose spawn cells are clear of occupying lot buses.
    @discardableResult
    static func spawnReadyTunnelBuses(
        buses: inout [Bus],
        tunnels: inout [GarageTunnel],
        surfaceOnlyOverlapCheck: Bool = true
    ) -> Set<UUID> {
        let hasQueued = tunnels.contains { !$0.queuedBuses.isEmpty }
        guard hasQueued else { return [] }

        var occupiedCells = Set<GridCoord>()
        for bus in buses where bus.state == .inLot && (!surfaceOnlyOverlapCheck || bus.layer == 0) {
            occupiedCells.formUnion(bus.cells)
        }

        var spawnedTunnelIDs = Set<UUID>()
        for tIdx in tunnels.indices where !tunnels[tIdx].queuedBuses.isEmpty {
            var nextBus = tunnels[tIdx].queuedBuses[0]
            if !nextBus.cells.contains(where: { occupiedCells.contains($0) }) {
                tunnels[tIdx].queuedBuses.removeFirst()
                nextBus.state = .inLot
                nextBus.layer = 0
                buses.append(nextBus)
                occupiedCells.formUnion(nextBus.cells)
                spawnedTunnelIDs.insert(tunnels[tIdx].id)
            }
        }
        return spawnedTunnelIDs
    }

    /// Shifts `.inLot`, `layer == 0` buses riding entirely inside each `MovingRunway` by 1 cell along
    /// `runway.direction`, reversing `runway.direction` off track bumpers when the leading riding bus
    /// would step outside `runway.cells`. Returns the IDs of buses that shifted.
    @discardableResult
    static func advanceMovingRunways(
        runways: inout [MovingRunway],
        buses: inout [Bus],
        obstacles: [GridCoord],
        tunnels: [GarageTunnel],
        barriers: [ColorBarrier],
        phaseGates: [PhaseGate] = [],
        pressureBridges: [PressureBridge] = []
    ) -> Set<UUID> {
        guard !runways.isEmpty else { return [] }

        var staticBlocked = Set<GridCoord>(obstacles)
        for tunnel in tunnels {
            staticBlocked.insert(tunnel.coord)
        }
        for barrier in barriers where !barrier.isOpen {
            staticBlocked.insert(barrier.coord)
        }
        for gate in phaseGates where !gate.isOpen {
            staticBlocked.insert(gate.coord)
        }
        for bridge in pressureBridges where !isPressureBridgeOpen(bridge, buses: buses) {
            staticBlocked.insert(bridge.bridgeCoord)
        }

        var surfaceOwnerByCell: [GridCoord: Int] = [:]
        for (idx, bus) in buses.enumerated() where bus.state == .inLot && bus.layer == 0 {
            for cell in bus.cells {
                surfaceOwnerByCell[cell] = idx
            }
        }

        func frontProjection(for bus: Bus, along dir: GridDirection) -> Int {
            let dRow = dir.rowDelta
            let dCol = dir.colDelta
            var best = Int.min
            for cell in bus.cells {
                let p = cell.row * dRow + cell.col * dCol
                if p > best { best = p }
            }
            return best
        }

        var shiftedBusIDs = Set<UUID>()

        for rIdx in runways.indices {
            let trackSet = Set(runways[rIdx].cells)
            guard !trackSet.isEmpty else { continue }

            let ridingIndices = buses.indices.filter { idx in
                let b = buses[idx]
                return b.state == .inLot &&
                    b.layer == 0 &&
                    !b.cells.isEmpty &&
                    b.cells.allSatisfy { trackSet.contains($0) }
            }
            guard !ridingIndices.isEmpty else { continue }

            var dir = runways[rIdx].direction
            var ordered = ridingIndices.sorted {
                frontProjection(for: buses[$0], along: dir) > frontProjection(for: buses[$1], along: dir)
            }

            if let leadIdx = ordered.first,
               buses[leadIdx].cells.contains(where: { !trackSet.contains($0.step(dir)) }) {
                dir = dir.opposite
                runways[rIdx].direction = dir
                ordered = ridingIndices.sorted {
                    frontProjection(for: buses[$0], along: dir) > frontProjection(for: buses[$1], along: dir)
                }
            }

            for busIdx in ordered {
                let currentCells = buses[busIdx].cells
                let destCells = currentCells.map { $0.step(dir) }
                let canMove = destCells.allSatisfy { dest in
                    guard trackSet.contains(dest), !staticBlocked.contains(dest) else { return false }
                    if let owner = surfaceOwnerByCell[dest], owner != busIdx {
                        return false
                    }
                    return true
                }
                guard canMove else { continue }

                for oldCell in currentCells {
                    if surfaceOwnerByCell[oldCell] == busIdx {
                        surfaceOwnerByCell.removeValue(forKey: oldCell)
                    }
                }
                buses[busIdx].cells = destCells
                for newCell in destCells {
                    surfaceOwnerByCell[newCell] = busIdx
                }
                shiftedBusIDs.insert(buses[busIdx].id)
            }
        }

        return shiftedBusIDs
    }

    /// True when at least one surface `.inLot` bus currently occupies `bridge.plateCoord`, keeping `bridge.bridgeCoord` passable.
    static func isPressureBridgeOpen(_ bridge: PressureBridge, buses: [Bus]) -> Bool {
        buses.contains { bus in
            bus.state == .inLot && bus.layer == 0 && bus.cells.contains(bridge.plateCoord)
        }
    }

    /// Flips every Alternating Phase Gate between open and closed after a valid dispatch.
    static func togglePhaseGates(_ phaseGates: inout [PhaseGate]) {
        for idx in phaseGates.indices {
            phaseGates[idx].isOpen.toggle()
        }
    }

    /// Swaps `color` and `chameleonAlternateColor` on every `.inLot` Chameleon Flip Bus after a valid dispatch.
    static func advanceChameleonBuses(_ buses: inout [Bus]) {
        for idx in buses.indices where buses[idx].state == .inLot {
            if let alt = buses[idx].chameleonAlternateColor {
                let current = buses[idx].color
                buses[idx].color = alt
                buses[idx].chameleonAlternateColor = current
            }
        }
    }

    /// Rebalances global seat-to-passenger parity when a bus changes its effective color from `oldColor` to `newColor`
    /// (shared by VIP Charter Wildcards and Chameleon Flip Buses locked onto their alternate phase).
    static func rebalanceParityForColorChange(
        busIndex idx: Int,
        oldColor: PassengerColor,
        newColor: PassengerColor,
        buses: inout [Bus],
        circlePassengers: inout [Passenger],
        queues: inout [[Passenger]],
        orderIndexByID: [UUID: Int]
    ) {
        guard newColor != oldColor else { return }

        var bestSwapIdx: Int?
        var bestOrderIdx = -2
        let neededCap = buses[idx].capacity
        for otherIdx in buses.indices where otherIdx != idx {
            let other = buses[otherIdx]
            guard other.state == .inLot,
                  other.color == newColor,
                  !other.isWildcard,
                  !other.isChameleon,
                  other.secondaryColor == nil,
                  !other.color.isRare,
                  other.capacity == neededCap,
                  other.totalBoardedCount == 0 else {
                continue
            }
            let orderVal = orderIndexByID[other.id] ?? -1
            if bestSwapIdx == nil || orderVal > bestOrderIdx {
                bestOrderIdx = orderVal
                bestSwapIdx = otherIdx
            }
        }

        if let swapIdx = bestSwapIdx {
            buses[swapIdx].color = oldColor
        } else {
            // Preserve exact global seat-to-passenger parity by recoloring `capacity / 3` waiting
            // `oldColor` passengers to `newColor` starting from the off-screen back of the queues.
            var triadsRemaining = max(1, buses[idx].capacity / LevelConfig.groupBatchSize)
            for qIdx in stride(from: queues.count - 1, through: 0, by: -1) where triadsRemaining > 0 {
                for pIdx in stride(from: queues[qIdx].count - 1, through: 0, by: -1) where triadsRemaining > 0 {
                    if queues[qIdx][pIdx].color == oldColor {
                        queues[qIdx][pIdx].color = newColor
                        triadsRemaining -= 1
                    }
                }
            }
            if triadsRemaining > 0 {
                let descCircleIndices = circlePassengers.indices.sorted {
                    (circlePassengers[$0].circleSlot ?? -1) > (circlePassengers[$1].circleSlot ?? -1)
                }
                for cIdx in descCircleIndices where triadsRemaining > 0 {
                    if circlePassengers[cIdx].color == oldColor {
                        circlePassengers[cIdx].color = newColor
                        triadsRemaining -= 1
                    }
                }
            }
        }
    }

    /// Locks a dispatched Chameleon Flip Bus onto its currently active `color` and rebalances parity if needed.
    static func lockChameleonOnDispatch(
        busIndex idx: Int,
        buses: inout [Bus],
        circlePassengers: inout [Passenger],
        queues: inout [[Passenger]],
        orderIndexByID: [UUID: Int]
    ) {
        guard buses[idx].isChameleon else { return }
        let lockedColor = buses[idx].color
        let parityColor = buses[idx].chameleonParityColor ?? lockedColor
        buses[idx].chameleonAlternateColor = nil
        buses[idx].chameleonParityColor = lockedColor
        if lockedColor != parityColor {
            rebalanceParityForColorChange(
                busIndex: idx,
                oldColor: parityColor,
                newColor: lockedColor,
                buses: &buses,
                circlePassengers: &circlePassengers,
                queues: &queues,
                orderIndexByID: orderIndexByID
            )
        }
    }

    /// Unlocks any `.inLot` Color-Locked buses whose `requiredUnlockColor` matches any color in `departedColors`.
    @discardableResult
    static func unlockColorLockedBuses(
        departedColors: Set<PassengerColor>,
        buses: inout [Bus]
    ) -> [PassengerColor] {
        guard !departedColors.isEmpty else { return [] }
        var unlockedColors: [PassengerColor] = []
        for idx in buses.indices where buses[idx].state == .inLot {
            if let req = buses[idx].requiredUnlockColor, departedColors.contains(req) {
                buses[idx].requiredUnlockColor = nil
                if !unlockedColors.contains(req) {
                    unlockedColors.append(req)
                }
            }
        }
        return unlockedColors
    }

    /// Returns the currently reachable passenger colors respecting the active queue and progressive boarding arc window.
    static func reachablePassengerColors(
        circlePassengers: [Passenger],
        queues: [[Passenger]],
        config: LevelConfig,
        activeLineIndex: Int
    ) -> Set<PassengerColor> {
        if !circlePassengers.isEmpty {
            if config.hasRestrictedBoardingArc {
                let ordered = circlePassengers.sorted { ($0.circleSlot ?? Int.max) < ($1.circleSlot ?? Int.max) }
                return Set(ordered.prefix(config.boardingGateWindow).map(\.color))
            }
            return Set(circlePassengers.map(\.color))
        }
        guard activeLineIndex < queues.count else { return [] }
        let maxSearch = min(queues[activeLineIndex].count, config.boardingGateWindow)
        var colors = Set<PassengerColor>()
        for i in 0..<maxSearch {
            colors.insert(queues[activeLineIndex][i].color)
        }
        return colors
    }

    /// Reloads open slots in the revolving circle from `queues` (Left Queue first, then Right Queue).
    @discardableResult
    static func refillOpenCircleSlots(
        circlePassengers: inout [Passenger],
        queues: inout [[Passenger]],
        capacity: Int
    ) -> Bool {
        guard circlePassengers.count < capacity else { return false }

        var slotUsed = Array(repeating: false, count: capacity)
        for p in circlePassengers {
            if let slot = p.circleSlot, slot >= 0 && slot < capacity {
                slotUsed[slot] = true
            }
        }

        var addedCount = 0
        for slot in 0..<capacity where !slotUsed[slot] {
            if let queueIdx = queues.indices.first(where: { !queues[$0].isEmpty }) {
                var nextPassenger = queues[queueIdx].removeFirst()
                nextPassenger.circleSlot = slot
                circlePassengers.append(nextPassenger)
                addedCount += 1
            } else {
                break
            }
        }
        return addedCount > 0
    }

    /// Compacts remaining circle passengers forward toward slot `0` so Strict Boarding Gate rows stay contiguous.
    static func compactCircleSlots(_ circlePassengers: inout [Passenger]) {
        circlePassengers.sort { ($0.circleSlot ?? Int.max) < ($1.circleSlot ?? Int.max) }
        for idx in circlePassengers.indices {
            circlePassengers[idx].circleSlot = idx
        }
    }

    /// Locks any docked unassigned VIP Charter Wildcard Shuttle onto the first reachable passenger color,
    /// swapping an equal-capacity single-color `.inLot` bus when available to preserve global seat parity.
    @discardableResult
    static func adoptWildcardColors(
        buses: inout [Bus],
        dockedBusIndices: [Int],
        circlePassengers: inout [Passenger],
        queues: inout [[Passenger]],
        config: LevelConfig,
        orderIndexByID: [UUID: Int]
    ) -> [PassengerColor] {
        var adoptedColors: [PassengerColor] = []

        for idx in dockedBusIndices {
            guard case .inBay = buses[idx].state, buses[idx].isUnassignedWildcard else { continue }

            let targetColor: PassengerColor?
            if !circlePassengers.isEmpty {
                let ordered = circlePassengers.sorted { ($0.circleSlot ?? Int.max) < ($1.circleSlot ?? Int.max) }
                let reachable = config.hasRestrictedBoardingArc
                    ? Array(ordered.prefix(config.boardingGateWindow))
                    : ordered
                targetColor = reachable.first?.color ?? ordered.first?.color
            } else {
                targetColor = queues.first?.first?.color ?? queues.dropFirst().first?.first?.color
            }

            guard let adoptedColor = targetColor else { continue }
            let oldColor = buses[idx].color
            rebalanceParityForColorChange(
                busIndex: idx,
                oldColor: oldColor,
                newColor: adoptedColor,
                buses: &buses,
                circlePassengers: &circlePassengers,
                queues: &queues,
                orderIndexByID: orderIndexByID
            )

            buses[idx].color = adoptedColor
            buses[idx].hasAdoptedWildcardColor = true
            adoptedColors.append(adoptedColor)
        }

        return adoptedColors
    }

    /// Returns true if a docked bus is full OR has boarded at least 1 group and zero passengers of its
    /// accepted color(s) remain anywhere in the circle or side queues (parity safety net for wildcards).
    static func isBusReadyToDepart(
        _ bus: Bus,
        circlePassengers: [Passenger],
        queues: [[Passenger]]
    ) -> Bool {
        if bus.isFull { return true }
        guard bus.totalBoardedCount > 0 && !bus.isUnassignedWildcard else { return false }
        if circlePassengers.contains(where: { bus.acceptsColor($0.color) }) { return false }
        return !queues.contains { line in
            line.contains { bus.acceptsColor($0.color) }
        }
    }

    /// Boards one 3-passenger triad of `passengerColor` into the appropriate primary or secondary cabin of `bus`.
    /// Enforces Sequential Front-First boarding on Split Coaches (front cabin must fill 100% before rear cabin boards).
    static func applyBoardedTriad(of passengerColor: PassengerColor, to bus: inout Bus) {
        if passengerColor == bus.color && bus.boardedCount < bus.primaryCapacity {
            bus.boardedCount += LevelConfig.groupBatchSize
        } else if let sec = bus.secondaryColor,
                  bus.boardedCount >= bus.primaryCapacity,
                  passengerColor == sec && bus.secondaryBoardedCount < bus.secondaryCapacity {
            bus.secondaryBoardedCount += LevelConfig.groupBatchSize
        }
    }
}
