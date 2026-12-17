import Foundation

extension LevelGenerator {

    // MARK: - Step 4: Construct Circle Passengers First (28), Then Left Queue, Then Right Queue

    static func buildCircleAndSideQueues(
        buses: [Bus],
        solutionOrder: [UUID],
        levelNumber: Int,
        deferCount: Int,
        waveSize: Int,
        windowSize: Int,
        shuffleChunks: Bool,
        deferSplitSecondary: Bool = true,
        rng: inout SeededRandomGenerator
    ) -> (circlePassengers: [Passenger], queues: [[Passenger]]) {
        let busByID = Dictionary(uniqueKeysWithValues: buses.map { ($0.id, $0) })
        let orderedBuses = solutionOrder.compactMap { busByID[$0] }

        // Apply controlled Blocker-Queue Deferrals bounded strictly below regular holding bay capacity
        let passengerOrderBuses = deferBlockersInPassengerOrder(
            orderedBuses: orderedBuses,
            deferCount: deferCount,
            waveSize: waveSize
        )

        // Build the unified passenger stream across all buses
        let allStream = buildHomogeneousFourGroups(
            for: passengerOrderBuses,
            queueIndex: -1,
            levelNumber: levelNumber,
            windowSize: windowSize,
            shuffleChunks: shuffleChunks,
            deferSplitSecondary: deferSplitSecondary,
            rng: &rng
        )

        let circleCount = min(circleTargetPassengers, allStream.count)
        var rawCirclePassengers = Array(allStream.prefix(circleCount))
        for idx in rawCirclePassengers.indices {
            rawCirclePassengers[idx].circleSlot = idx
        }

        let remaining = Array(allStream.dropFirst(circleCount))
        let leftCount = (remaining.count + 1) / 2

        var leftQueue = Array(remaining.prefix(leftCount))
        for idx in leftQueue.indices {
            leftQueue[idx].queueIndex = StationLineSide.left.rawValue
            leftQueue[idx].circleSlot = nil
        }

        var rightQueue = Array(remaining.dropFirst(leftCount))
        for idx in rightQueue.indices {
            rightQueue[idx].queueIndex = StationLineSide.right.rawValue
            rightQueue[idx].circleSlot = nil
        }

        // L24+: Priority VIP Rider (Crowned Passenger):
        // Mark 1 passenger (L24–L39) or 2 passengers (L40+) in the early stream (`queues[0]` first so they enter the circle quickly)
        // with `isVIPRider = true` and `vipMovesRemaining = 5`.
        if levelNumber >= 24 {
            let targetVIPCount = levelNumber >= 40 ? 2 : 1
            var markedCount = 0

            if !leftQueue.isEmpty {
                leftQueue[0].isVIPRider = true
                leftQueue[0].vipMovesRemaining = 5
                markedCount += 1

                if markedCount < targetVIPCount && leftQueue.count > 1 {
                    let firstColor = leftQueue[0].color
                    let searchUpper = min(leftQueue.count, 16)
                    let secondIdx = (1..<searchUpper).first(where: { leftQueue[$0].color != firstColor })
                        ?? min(6, leftQueue.count - 1)
                    leftQueue[secondIdx].isVIPRider = true
                    leftQueue[secondIdx].vipMovesRemaining = 5
                    markedCount += 1
                }
            }

            if markedCount < targetVIPCount {
                for idx in rawCirclePassengers.indices where !rawCirclePassengers[idx].isVIPRider && markedCount < targetVIPCount {
                    rawCirclePassengers[idx].isVIPRider = true
                    rawCirclePassengers[idx].vipMovesRemaining = 5
                    markedCount += 1
                }
            }
        }

        return (rawCirclePassengers, [leftQueue, rightQueue])
    }

    /// Defers outer blocker buses per wave toward the back of a bounded passenger wave so that
    /// unblocking an inner bus requires buffering non-matching blockers without ever exceeding regular bays.
    static func deferBlockersInPassengerOrder(
        orderedBuses: [Bus],
        deferCount: Int,
        waveSize: Int
    ) -> [Bus] {
        guard deferCount > 0, orderedBuses.count >= 6 else { return orderedBuses }
        let safeWaveSize = max(5, waveSize)

        var result: [Bus] = []
        result.reserveCapacity(orderedBuses.count)
        var idx = 0

        while idx < orderedBuses.count {
            let end = min(orderedBuses.count, idx + safeWaveSize)
            var wave = Array(orderedBuses[idx..<end])
            if wave.count >= 5 {
                var deferred: [Bus] = []
                let countToDefer = min(deferCount, max(0, wave.count - 3))
                for _ in 0..<countToDefer {
                    let removed = wave.remove(at: 1)
                    deferred.append(removed)
                }
                wave.append(contentsOf: deferred)
            }
            result.append(contentsOf: wave)
            idx = end
        }
        return result
    }

    static func buildHomogeneousFourGroups(
        for lineBuses: [Bus],
        queueIndex: Int,
        levelNumber: Int,
        windowSize: Int,
        shuffleChunks: Bool,
        deferSplitSecondary: Bool = true,
        rng: inout SeededRandomGenerator
    ) -> [Passenger] {
        var result: [Passenger] = []
        let safeWindow = max(1, windowSize)
        var index = 0
        // Rear-cabin triads carried forward by 1 wave so Sequential Split Coaches genuinely hold bays across waves
        var carriedSplitSecondary: [(color: PassengerColor, blocks: Int)] = []

        while index < lineBuses.count || !carriedSplitSecondary.isEmpty {
            let endIndex = min(lineBuses.count, index + safeWindow)

            // Group same-color rows inside this wave into solid contiguous color chunks (3–7 rows each)
            // instead of 1-row rainbow confetti, so both the carousel and side queues read as bold color arcs!
            var countsByColor: [PassengerColor: Int] = [:]
            var colorOrder: [PassengerColor] = []

            for carried in carriedSplitSecondary {
                if countsByColor[carried.color] == nil {
                    colorOrder.append(carried.color)
                }
                countsByColor[carried.color, default: 0] += carried.blocks
            }
            carriedSplitSecondary.removeAll(keepingCapacity: true)

            if index < endIndex {
                for bIdx in index..<endIndex {
                    let bus = lineBuses[bIdx]
                    let primaryColor = bus.chameleonParityColor ?? bus.color
                    let primaryBlocks = max(1, bus.primaryCapacity / LevelConfig.groupBatchSize)
                    if countsByColor[primaryColor] == nil {
                        colorOrder.append(primaryColor)
                    }
                    countsByColor[primaryColor, default: 0] += primaryBlocks

                    if let sec = bus.secondaryColor, bus.secondaryCapacity > 0 {
                        let secBlocks = max(1, bus.secondaryCapacity / LevelConfig.groupBatchSize)
                        if deferSplitSecondary && endIndex < lineBuses.count {
                            carriedSplitSecondary.append((color: sec, blocks: secBlocks))
                        } else {
                            if countsByColor[sec] == nil {
                                colorOrder.append(sec)
                            }
                            countsByColor[sec, default: 0] += secBlocks
                        }
                    }
                }
            }

            var colorChunks: [(color: PassengerColor, count: Int)] = []
            for color in colorOrder {
                var remaining = countsByColor[color, default: 0]
                while remaining > 0 {
                    // Keep chunks in the sweet spot of 3–7 consecutive rows (never > 7 in one giant wall)
                    let chunk = remaining > 8 ? min(6, remaining) : remaining
                    colorChunks.append((color: color, count: chunk))
                    remaining -= chunk
                }
            }

            if shuffleChunks && colorChunks.count > 1 {
                colorChunks.shuffle(using: &rng)
            }

            // Avoid starting this wave with the exact same color that ended the previous wave if avoidable
            if shuffleChunks, let lastColor = result.last?.color, colorChunks.count > 1, colorChunks[0].color == lastColor {
                if let swapIdx = colorChunks.firstIndex(where: { $0.color != lastColor }) {
                    colorChunks.swapAt(0, swapIdx)
                }
            }

            // Emit each solid color chunk contiguously
            var blockIdx = 0
            for chunk in colorChunks {
                for _ in 0..<chunk.count {
                    let isVIP = levelNumber >= 2 && blockIdx == 0 && (index % 3 == 0)
                    result.append(
                        Passenger(
                            color: chunk.color,
                            queueIndex: queueIndex,
                            isVIP: isVIP
                        )
                    )
                    blockIdx += 1
                }
            }

            index = endIndex
        }

        return result
    }

    // MARK: - Deterministic No-Booster Solvability Verification

    /// Simulates playing `level` strictly along `level.solutionOrder` using ONLY regular holding bays
    /// (zero boosters, zero VIP bay) to guarantee 100% no-booster solvability including locks, split coaches,
    /// strict boarding gates, rush-hour countdown timers, underground buses, garage tunnels, color barriers,
    /// and linked tandem pairs.
    public static func verifySolvableWithoutBoosters(_ level: GeneratedLevel) -> Bool {
        let config = level.config
        var buses = level.buses
        let staticObstacles = Set(level.obstacles).union(level.tunnels.map(\.coord))
        var tunnels = level.tunnels
        var barriers = level.barriers
        var runways = level.runways
        var phaseGates = level.phaseGates
        let pressureBridges = level.pressureBridges
        var bays: [UUID?] = Array(repeating: nil, count: config.holdingBayCount)
        var bayBusIndices: [Int?] = Array(repeating: nil, count: config.holdingBayCount)
        var circle = level.circlePassengers
        var queues = level.queues.count >= 2
            ? Array(level.queues.prefix(2))
            : Array((level.queues + [[], []]).prefix(2))

        var busIndexByID: [UUID: Int] = [:]
        busIndexByID.reserveCapacity(buses.count + tunnels.count * 2)
        for (idx, bus) in buses.enumerated() {
            busIndexByID[bus.id] = idx
        }

        // Maintain flat surface occupancy grid incrementally for O(1) ray checks
        var grid = FlatLotGrid(rows: config.gridRows, cols: config.gridCols)
        for obs in staticObstacles { grid.markSolid(obs) }
        for barrier in barriers where !barrier.isOpen { grid.markSolid(barrier.coord) }
        for gate in phaseGates where !gate.isOpen { grid.markSolid(gate.coord) }
        for (idx, bus) in buses.enumerated() where bus.state == .inLot && bus.layer == 0 {
            grid.markBus(index: idx, busCells: bus.cells)
        }

        func syncDynamicGateAndBridgeCells() {
            for gate in phaseGates {
                if !gate.isOpen {
                    grid.markSolid(gate.coord)
                } else if !staticObstacles.contains(gate.coord) && !barriers.contains(where: { !$0.isOpen && $0.coord == gate.coord }) {
                    if grid.value(row: gate.coord.row, col: gate.coord.col) == FlatLotGrid.solidCell {
                        grid.clear(gate.coord)
                    }
                }
            }
            for bridge in pressureBridges {
                let open = LotGameplayRules.isPressureBridgeOpen(bridge, buses: buses)
                if !open {
                    grid.markSolid(bridge.bridgeCoord)
                } else if !staticObstacles.contains(bridge.bridgeCoord) && !barriers.contains(where: { !$0.isOpen && $0.coord == bridge.bridgeCoord }) {
                    if grid.value(row: bridge.bridgeCoord.row, col: bridge.bridgeCoord.col) == FlatLotGrid.solidCell {
                        grid.clear(bridge.bridgeCoord)
                    }
                }
            }
        }
        syncDynamicGateAndBridgeCells()

        func promoteAndSyncGrid() {
            let surfaced = LotGameplayRules.promoteUncoveredUndergroundBuses(buses: &buses)
            for id in surfaced {
                if let idx = busIndexByID[id] {
                    grid.markBus(index: idx, busCells: buses[idx].cells)
                }
            }
        }

        func spawnTunnelsAndSyncGrid() {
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

        promoteAndSyncGrid()
        spawnTunnelsAndSyncGrid()

        let orderIndexByID = Dictionary(uniqueKeysWithValues: level.solutionOrder.enumerated().map { ($1, $0) })

        func dockedIndices() -> [Int] {
            var indices: [Int] = []
            indices.reserveCapacity(bayBusIndices.count)
            for idx in bayBusIndices.compactMap({ $0 }) {
                indices.append(idx)
            }
            return indices
        }

        func boardOne() -> Bool {
            if circle.isEmpty {
                _ = LotGameplayRules.refillOpenCircleSlots(
                    circlePassengers: &circle,
                    queues: &queues,
                    capacity: circleTargetPassengers
                )
            }

            let docked = dockedIndices()
            guard !docked.isEmpty else { return false }

            if docked.contains(where: { buses[$0].isUnassignedWildcard }) {
                _ = LotGameplayRules.adoptWildcardColors(
                    buses: &buses,
                    dockedBusIndices: docked,
                    circlePassengers: &circle,
                    queues: &queues,
                    config: config,
                    orderIndexByID: orderIndexByID
                )
            }

            let candidateOffsets: [Int]
            if config.hasRestrictedBoardingArc {
                let ordered = circle.indices.sorted { (circle[$0].circleSlot ?? Int.max) < (circle[$1].circleSlot ?? Int.max) }
                candidateOffsets = Array(ordered.prefix(config.boardingGateWindow))
            } else {
                candidateOffsets = Array(circle.indices)
            }

            for offset in candidateOffsets {
                let p = circle[offset]
                var bestIdx: Int?
                var bestBoarded = -1
                for idx in docked {
                    if case .inBay = buses[idx].state, buses[idx].acceptsColor(p.color),
                       buses[idx].totalBoardedCount > bestBoarded {
                        bestBoarded = buses[idx].totalBoardedCount
                        bestIdx = idx
                    }
                }
                if let bestIdx {
                    circle.remove(at: offset)
                    if config.hasRestrictedBoardingArc {
                        LotGameplayRules.compactCircleSlots(&circle)
                    }
                    LotGameplayRules.applyBoardedTriad(of: p.color, to: &buses[bestIdx])
                    return true
                }
            }
            return false
        }

        func departFull() {
            var departedColors = Set<PassengerColor>()
            for bayIdx in bayBusIndices.indices {
                guard let idx = bayBusIndices[bayIdx] else { continue }
                if case .inBay = buses[idx].state,
                   LotGameplayRules.isBusReadyToDepart(buses[idx], circlePassengers: circle, queues: queues) {
                    let departingColor = buses[idx].color
                    let departingSecondary = buses[idx].secondaryColor
                    departedColors.insert(departingColor)
                    if let sec = departingSecondary { departedColors.insert(sec) }
                    buses[idx].state = .departed
                    bays[bayIdx] = nil
                    bayBusIndices[bayIdx] = nil
                    for bIdx in barriers.indices where !barriers[bIdx].isOpen {
                        if barriers[bIdx].color == departingColor || barriers[bIdx].color == departingSecondary {
                            barriers[bIdx].isOpen = true
                            if !staticObstacles.contains(barriers[bIdx].coord) {
                                grid.clear(barriers[bIdx].coord)
                            }
                        }
                    }
                }
            }
            if !departedColors.isEmpty {
                _ = LotGameplayRules.unlockColorLockedBuses(departedColors: departedColors, buses: &buses)
            }
        }

        var dispatchedViaLink = Set<UUID>()

        for busID in level.solutionOrder {
            if dispatchedViaLink.contains(busID) {
                continue
            }

            guard let busIdx = busIndexByID[busID],
                  buses[busIdx].state == .inLot,
                  buses[busIdx].layer == 0,
                  !buses[busIdx].isLocked,
                  !buses[busIdx].isColorLocked else {
                return false
            }

            guard grid.isPathClear(for: buses[busIdx], ignoringIndexA: busIdx) else {
                return false
            }

            var dispatchIndices = [busIdx]
            if let groupID = buses[busIdx].linkedGroupID,
               let partnerIdx = buses.indices.first(where: { $0 != busIdx && buses[$0].linkedGroupID == groupID && buses[$0].state == .inLot }) {
                guard buses[partnerIdx].layer == 0,
                      !buses[partnerIdx].isLocked,
                      !buses[partnerIdx].isColorLocked,
                      grid.isPathClear(for: buses[partnerIdx], ignoringIndexA: partnerIdx) else {
                    return false
                }
                dispatchIndices.append(partnerIdx)
                dispatchedViaLink.insert(buses[partnerIdx].id)
            }

            // Must fit in regular bays (indices 1..<bays.count)
            let freeBays = (1..<bays.count).filter { bays[$0] == nil }
            guard freeBays.count >= dispatchIndices.count else {
                return false
            }

            for (offset, dIdx) in dispatchIndices.enumerated() {
                let targetBay = freeBays[offset]
                grid.clearBus(busCells: buses[dIdx].cells)
                LotGameplayRules.lockChameleonOnDispatch(
                    busIndex: dIdx,
                    buses: &buses,
                    circlePassengers: &circle,
                    queues: &queues,
                    orderIndexByID: orderIndexByID
                )
                buses[dIdx].isMystery = false
                buses[dIdx].lockRemaining = 0
                buses[dIdx].moveDeadline = nil
                buses[dIdx].state = .inBay(bayIndex: targetBay)
                bays[targetBay] = buses[dIdx].id
                bayBusIndices[targetBay] = dIdx
            }

            promoteAndSyncGrid()
            spawnTunnelsAndSyncGrid()

            if !phaseGates.isEmpty {
                LotGameplayRules.togglePhaseGates(&phaseGates)
            }
            LotGameplayRules.advanceChameleonBuses(&buses)
            syncDynamicGateAndBridgeCells()

            if !runways.isEmpty {
                var prevCells: [(Int, [GridCoord])] = []
                for (idx, bus) in buses.enumerated() where bus.state == .inLot && bus.layer == 0 {
                    prevCells.append((idx, bus.cells))
                }
                let shifted = LotGameplayRules.advanceMovingRunways(
                    runways: &runways,
                    buses: &buses,
                    obstacles: level.obstacles,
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
                    syncDynamicGateAndBridgeCells()
                }
            }

            for idx in buses.indices where buses[idx].state == .inLot {
                if buses[idx].lockRemaining > 0 {
                    buses[idx].lockRemaining -= 1
                }
                if let deadline = buses[idx].moveDeadline {
                    let next = max(0, deadline - 1)
                    buses[idx].moveDeadline = next
                    if next == 0 {
                        return false
                    }
                }
            }

            _ = LotGameplayRules.refillOpenCircleSlots(
                circlePassengers: &circle,
                queues: &queues,
                capacity: circleTargetPassengers
            )
            while true {
                if boardOne() {
                    departFull()
                    continue
                }
                let prevCount = circle.count
                _ = LotGameplayRules.refillOpenCircleSlots(
                    circlePassengers: &circle,
                    queues: &queues,
                    capacity: circleTargetPassengers
                )
                if circle.count > prevCount && boardOne() {
                    departFull()
                    continue
                }
                break
            }
            _ = LotGameplayRules.refillOpenCircleSlots(
                circlePassengers: &circle,
                queues: &queues,
                capacity: circleTargetPassengers
            )
            departFull()
        }

        return circle.isEmpty &&
            queues.allSatisfy(\.isEmpty) &&
            buses.allSatisfy { $0.state == .departed } &&
            tunnels.allSatisfy { $0.queuedBuses.isEmpty }
    }
}
