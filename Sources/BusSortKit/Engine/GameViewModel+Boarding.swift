import Foundation
import SwiftUI

extension GameViewModel {

    // MARK: - Circle Loads Buses First -> Reloads Open Circle Slots From Active Queue

    /// Synchronously resolves all possible boarding waves (loading from Circle first, reloading open Circle slots from Queue).
    public func resolveAllBoardingWavesSynchronously(decrementVIPRidersAfterTurn: Bool = false) {
        _ = refillOpenCircleSlotsFromActiveQueue()
        var anyBoarded = false
        var anyDeparted = false
        while performSingleBoardingWave().boardedAny {
            anyBoarded = true
            if departFullBusesInBays() > 0 {
                anyDeparted = true
            }
        }
        _ = refillOpenCircleSlotsFromActiveQueue()
        if departFullBusesInBays() > 0 {
            anyDeparted = true
        }
        if decrementVIPRidersAfterTurn {
            decrementVIPRidersInCircle()
        }
        if !anyBoarded && !anyDeparted {
            comboStreak = 0
            departureChainCount = 0
            isFeverMode = false
            feverProgress = max(0, feverProgress - 0.25)
        }
        PerformanceTelemetryManager.shared.recordEvent(
            category: "boardingEnd",
            detail: "boarded=\(anyBoarded) departed=\(anyDeparted)"
        )
        evaluateWinOrLossState()
        saveProgress()
    }

    /// Reloads ANY open slots in the 28-passenger circle (`circlePassengers.count < 28`) from the active queue
    /// (`queues[0]` Left Queue first, then `queues[1]` Right Queue) so the circle never stays partially drained!
    @discardableResult
    public func refillOpenCircleSlotsFromActiveQueue() -> Bool {
        LotGameplayRules.refillOpenCircleSlots(
            circlePassengers: &circlePassengers,
            queues: &queues,
            capacity: Self.revolvingCircleGroupCapacity
        )
    }

    /// Schedules an animated boarding wave (or queues a follow-up pass if one is already running or queued).
    func scheduleBoardingWaves() {
        guard status == .playing else { return }
        if isProcessingWave || boardingTask != nil {
            needsAdditionalBoardingPass = true
            return
        }
        let gen = sessionGenerationID
        boardingTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.runAnimatedBoardingWaves(generation: gen)
        }
    }

    /// Runs boarding waves with fast, snappy animations and reloads open circle slots from the queue!
    private func runAnimatedBoardingWaves(generation gen: UUID) async {
        guard !Task.isCancelled, !isProcessingWave, gen == sessionGenerationID, status == .playing else {
            if sessionGenerationID == gen && !isProcessingWave {
                boardingTask = nil
            }
            return
        }
        isProcessingWave = true
        defer {
            if self.sessionGenerationID == gen {
                self.isProcessingWave = false
                self.boardingTask = nil
            }
        }

        // Brief settle beat after bay arrival
        PerformanceTelemetryManager.shared.recordEvent(category: "boardingStart", detail: "docked=\(dockedBusIndices.count)")
        let baseDelay: UInt64 = isFeverMode ? 35_000_000 : 55_000_000
        try? await Task.sleep(nanoseconds: baseDelay)
        guard !Task.isCancelled, gen == sessionGenerationID, status == .playing else { return }

        var anyBoardedDuringTurn = false
        var anyDepartedDuringTurn = false
        var didEmitBoardingHapticThisTurn = false
        var boardingNoteIndex = 0

        repeat {
            needsAdditionalBoardingPass = false

            if circlePassengers.isEmpty {
                _ = refillOpenCircleSlotsFromActiveQueue()
            }

            while !Task.isCancelled && gen == sessionGenerationID && status == .playing {
                // 1. First, board a matching passenger currently in the Circle!
                var waveResult = performSingleBoardingWave(allowQueueReloadIfNoCircleMatch: false)

                // 2. Once all current matches in the Circle have boarded, reload any open Circle slots from the active Queue!
                if !waveResult.boardedAny {
                    let wasLeftBefore = !isLeftLineDrained
                    let preRefillCount = circlePassengers.count
                    let didReloadCircle = refillOpenCircleSlotsFromActiveQueue()
                    if didReloadCircle {
                        if wasLeftBefore && isLeftLineDrained && !(queues.last?.isEmpty ?? true) {
                            showBanner("🔄 Left Queue Loaded into Circle! Right Queue Next!")
                        }
                        let canRevealReachableMatch = !levelConfig.hasRestrictedBoardingArc || preRefillCount < levelConfig.boardingGateWindow
                        if canRevealReachableMatch {
                            try? await Task.sleep(nanoseconds: 65_000_000)
                            guard !Task.isCancelled, gen == sessionGenerationID, status == .playing else { return }
                            // Try boarding again now that fresh passengers from the queue have loaded into the Circle
                            waveResult = performSingleBoardingWave(allowQueueReloadIfNoCircleMatch: false)
                        }
                    }
                }

                if !waveResult.boardedAny {
                    break
                }
                anyBoardedDuringTurn = true
                PerformanceTelemetryManager.shared.recordRender(.boardingWave)
                TactileFeedbackEngine.shared.playPassengerBoard(
                    stepIndex: boardingNoteIndex,
                    emitHaptic: !didEmitBoardingHapticThisTurn
                )
                didEmitBoardingHapticThisTurn = true
                boardingNoteIndex += 1

                activeBoardingEvents = waveResult.events

                try? await Task.sleep(nanoseconds: isFeverMode ? 105_000_000 : 140_000_000)
                guard !Task.isCancelled, gen == sessionGenerationID, status == .playing else { return }

                activeBoardingEvents = []

                try? await Task.sleep(nanoseconds: 25_000_000)
                guard !Task.isCancelled, gen == sessionGenerationID, status == .playing else { return }

                if await animateDepartingReadyBuses(generation: gen) {
                    anyDepartedDuringTurn = true
                    boardingNoteIndex = 0
                    _ = refillOpenCircleSlotsFromActiveQueue()
                }
            }
        } while needsAdditionalBoardingPass && !Task.isCancelled && gen == sessionGenerationID && status == .playing

        guard !Task.isCancelled, gen == sessionGenerationID, status == .playing else { return }

        // Always reload any open slots in the circle from the active queue at the end of the wave!
        _ = refillOpenCircleSlotsFromActiveQueue()

        if await animateDepartingReadyBuses(generation: gen) {
            anyDepartedDuringTurn = true
        }
        guard !Task.isCancelled, gen == sessionGenerationID, status == .playing else { return }

        while pendingVIPRiderTicks > 0 {
            pendingVIPRiderTicks -= 1
            decrementVIPRidersInCircle()
        }

        if !anyBoardedDuringTurn && !anyDepartedDuringTurn {
            withAnimation(.easeOut(duration: 0.15)) {
                comboStreak = 0
                departureChainCount = 0
                isFeverMode = false
                feverProgress = max(0, feverProgress - 0.25)
            }
        }

        PerformanceTelemetryManager.shared.recordEvent(
            category: "boardingEnd",
            detail: "boarded=\(anyBoardedDuringTurn) departed=\(anyDepartedDuringTurn)"
        )
        evaluateWinOrLossState()
        saveProgress()
    }

    /// Plays the departure audio chime, smoothly fades ready buses out (`0.24s`) before clearing
    /// their holding bays (`255 ms` wait) so replacement bay chrome never crossfades against a departing sprite.
    private func animateDepartingReadyBuses(generation gen: UUID) async -> Bool {
        let readyBusIndices = dockedBusIndices.filter { idx in
            if case .inBay = buses[idx].state,
               LotGameplayRules.isBusReadyToDepart(buses[idx], circlePassengers: circlePassengers, queues: queues) {
                return true
            }
            return false
        }
        guard !readyBusIndices.isEmpty else { return false }

        TactileFeedbackEngine.shared.playBusDepart()
        PerformanceTelemetryManager.shared.recordEvent(category: "busDepart", detail: "count=\(readyBusIndices.count)")
        try? await Task.sleep(nanoseconds: 75_000_000)
        guard !Task.isCancelled, gen == sessionGenerationID, status == .playing else { return false }

        withAnimation(.easeIn(duration: 0.24)) {
            for idx in readyBusIndices {
                if case .inBay(let bayIdx) = buses[idx].state {
                    buses[idx].state = .departing(bayIndex: bayIdx)
                }
            }
        }

        try? await Task.sleep(nanoseconds: 255_000_000)
        guard !Task.isCancelled, gen == sessionGenerationID, status == .playing else { return false }

        _ = departFullBusesInBays()
        return true
    }

    /// Boards 1 passenger at a time strictly from `circlePassengers`:
    /// - Drains all matching passengers currently in `circlePassengers` first.
    /// - Once current circle matches are exhausted, reloads open circle slots (`< 28`) from the active queue.
    private func performSingleBoardingWave(allowQueueReloadIfNoCircleMatch: Bool = true) -> (boardedAny: Bool, events: [BoardingAnimationEvent]) {
        if circlePassengers.isEmpty {
            _ = refillOpenCircleSlotsFromActiveQueue()
        }

        if let result = tryBoardOneFromCircle() {
            return (true, [result])
        }

        if allowQueueReloadIfNoCircleMatch && refillOpenCircleSlotsFromActiveQueue() {
            if let result = tryBoardOneFromCircle() {
                return (true, [result])
            }
        }

        return (false, [])
    }

    private func tryBoardOneFromCircle() -> BoardingAnimationEvent? {
        adoptWildcardColorsForDockedBuses()

        let bayIndices = dockedBusIndices
        guard !bayIndices.isEmpty else { return nil }

        // Progressive Shrinking Boarding Arc (L1-49: full 28-row circle; L50+: 16 -> 12 -> 9; Boss L25+ lvl%5==0: 6-row Gate).
        let candidateOffsets: [Int]
        if levelConfig.hasRestrictedBoardingArc {
            let orderedOffsets = circlePassengers.indices.sorted { a, b in
                (circlePassengers[a].circleSlot ?? Int.max) < (circlePassengers[b].circleSlot ?? Int.max)
            }
            candidateOffsets = Array(orderedOffsets.prefix(levelConfig.boardingGateWindow))
        } else {
            candidateOffsets = Array(circlePassengers.indices)
        }

        for offset in candidateOffsets {
            let passenger = circlePassengers[offset]
            var bestBusIdx: Int?
            var bestBoardedCount = -1
            for idx in bayIndices {
                guard case .inBay = buses[idx].state, buses[idx].acceptsColor(passenger.color) else { continue }
                if buses[idx].totalBoardedCount > bestBoardedCount {
                    bestBoardedCount = buses[idx].totalBoardedCount
                    bestBusIdx = idx
                }
            }

            if let bestIdx = bestBusIdx, case .inBay(let bayIdx) = buses[bestIdx].state {
                circlePassengers.remove(at: offset)
                if levelConfig.hasRestrictedBoardingArc {
                    LotGameplayRules.compactCircleSlots(&circlePassengers)
                }

                mutateDockedBus(at: bestIdx) { bus in
                    LotGameplayRules.applyBoardedTriad(of: passenger.color, to: &bus)
                }
                totalBoardedPassengers += LevelConfig.groupBatchSize

                let baseCoin = 2 + (passenger.isVIP ? 6 : 0)
                coins += isFeverMode ? baseCoin * 2 : baseCoin

                if passenger.isVIPRider && (passenger.vipMovesRemaining ?? 0) > 0 {
                    coins += 15
                    emitFloatingCoinReward(
                        FloatingCoinReward(
                            amount: 15,
                            bayIndex: bayIdx,
                            label: "VIP 2×",
                            isFever: true
                        )
                    )
                }

                comboStreak += 1
                feverProgress = min(1.0, feverProgress + 0.14)
                if feverProgress >= 1.0 && !isFeverMode {
                    isFeverMode = true
                    showBanner("🔥 TRAFFIC FEVER MODE! 2x Coins & Turbo Boarding!")
                }

                return BoardingAnimationEvent(
                    passengerColor: passenger.color,
                    fromQueueIndex: -1,
                    fromCircle: true,
                    toBayIndex: bayIdx,
                    busID: buses[bestIdx].id,
                    groupSize: LevelConfig.groupBatchSize
                )
            }
        }
        return nil
    }

    /// Transitions any full (or parity-complete) buses in the bays to `.departed`, frees their holding bays,
    /// updates Express Chain & Fever Mode, and emits floating coin rewards.
    @discardableResult
    private func departFullBusesInBays() -> Int {
        var departedNow = 0
        for idx in dockedBusIndices {
            let bayIdx: Int
            switch buses[idx].state {
            case .inBay(let index) where LotGameplayRules.isBusReadyToDepart(buses[idx], circlePassengers: circlePassengers, queues: queues):
                bayIdx = index
            case .departing(let index):
                bayIdx = index
            default:
                continue
            }

            buses[idx].state = .departed
            departedBusCount += 1
            departedNow += 1
            departureChainCount += 1
            let bonus = min(30, 10 * departureChainCount)
            coins += bonus
            if departureChainCount >= 2 {
                isFeverMode = true
                feverProgress = 1.0
            }
            emitFloatingCoinReward(
                FloatingCoinReward(
                    amount: bonus,
                    bayIndex: bayIdx,
                    label: departureChainCount >= 2 ? "CHAIN ×\(departureChainCount)" : nil,
                    isFever: departureChainCount >= 2 || isFeverMode
                )
            )
            if bayIdx >= 0 && bayIdx < holdingBays.count && holdingBays[bayIdx] == buses[idx].id {
                holdingBays[bayIdx] = nil
            }
            openBarriersMatching(bus: buses[idx])
        }
        return departedNow
    }

    /// Opens all closed Color-Keyed Barriers and unlocks Color-Locked buses matching `bus.color` (or `bus.secondaryColor`) when a bus departs.
    private func openBarriersMatching(bus: Bus) {
        let secColor = bus.secondaryColor
        var firstOpenedColor: PassengerColor?
        for bIdx in barriers.indices where !barriers[bIdx].isOpen {
            let barColor = barriers[bIdx].color
            if barColor == bus.color || barColor == secColor {
                barriers[bIdx].isOpen = true
                if firstOpenedColor == nil {
                    firstOpenedColor = barColor
                }
            }
        }
        var departedColors: Set<PassengerColor> = [bus.color]
        if let secColor {
            departedColors.insert(secColor)
        }
        let unlockedLockColors = LotGameplayRules.unlockColorLockedBuses(
            departedColors: departedColors,
            buses: &buses
        )
        if let firstColor = firstOpenedColor, let unlockedColor = unlockedLockColors.first {
            showBanner("🔑 \(firstColor.displayName) Gate & \(unlockedColor.displayName)-Locked Coach Opened!")
            revealEligibleMysteryBuses(vacatedCells: [])
        } else if let firstColor = firstOpenedColor {
            showBanner("🔑 \(firstColor.displayName) Gate Opened!")
            revealEligibleMysteryBuses(vacatedCells: [])
        } else if let unlockedColor = unlockedLockColors.first {
            showBanner("🔓 \(unlockedColor.displayName)-Locked Coach Unlocked!")
            revealEligibleMysteryBuses(vacatedCells: [])
        }
    }

    /// Evaluates whether the player has won the level or jammed all holding bays.
    func evaluateWinOrLossState() {
        guard status == .playing else { return }

        let allQueuesEmpty = circlePassengers.isEmpty && queues.allSatisfy { $0.isEmpty }
        let allBusesDeparted = buses.allSatisfy { $0.state == .departed } && tunnels.allSatisfy { $0.queuedBuses.isEmpty }

        if allQueuesEmpty && allBusesDeparted {
            claimLevelWinRewardsIfNeeded()
            let earnedStars = boostersUsedInCurrentLevel == 0 ? 3 : (boostersUsedInCurrentLevel == 1 ? 2 : 1)
            lastEarnedStars = earnedStars
            let prevBest = levelStars[levelConfig.levelNumber, default: 0]
            levelStars[levelConfig.levelNumber] = max(prevBest, earnedStars)
            completedLevels.insert(levelConfig.levelNumber)
            highestUnlockedLevel = max(highestUnlockedLevel, levelConfig.levelNumber + 1)
            if animationsEnabled {
                TactileFeedbackEngine.shared.playLevelWin()
            }
            status = .won
            saveProgress(immediate: true)
            return
        }

        // Never declare a bay-full loss while a bus is still driving into a bay or departing from one.
        let hasInFlightBus = !activeBusTransits.isEmpty || dockedBusIndices.contains { idx in
            switch buses[idx].state {
            case .drivingToBay, .departing: return true
            default: return false
            }
        }
        guard !hasInFlightBus else { return }

        let regularBays = holdingBays.dropFirst()
        let allRegularBaysFull = !regularBays.isEmpty && regularBays.allSatisfy { $0 != nil }
        if allRegularBaysFull {
            let activeBayBusColors = activeBayAcceptedColors
            let reachableColors = LotGameplayRules.reachablePassengerColors(
                circlePassengers: circlePassengers,
                queues: queues,
                config: levelConfig,
                activeLineIndex: activeLineIndex
            )

            if activeBayBusColors.isDisjoint(with: reachableColors) {
                if animationsEnabled {
                    TactileFeedbackEngine.shared.playLevelLose()
                }
                let reasonMsg: String
                if !circlePassengers.isEmpty {
                    if levelConfig.hasStrictBoardingGate {
                        reasonMsg = "All regular holding bays are full and none match the glowing Boarding Gate!"
                    } else if levelConfig.hasRestrictedBoardingArc {
                        reasonMsg = "All regular holding bays are full and none match the \(levelConfig.boardingGateWindow)-row Boarding Arc!"
                    } else {
                        reasonMsg = "All regular holding bays are full and none match the passengers in the circle!"
                    }
                } else {
                    reasonMsg = "All regular holding bays are full and none match the active queue!"
                }
                status = .lost(reason: .holdingBaysFull, message: reasonMsg)
                return
            }
        }

        evaluateLotDeadlockIfNeeded(allRegularBaysFull: allRegularBaysFull)
    }

    /// Detects when zero surface buses in the lot have a valid exit path (for instance after clearing
    /// a Pressure-Plate Bridge's holder too early or reaching the final bus behind a RED Phase Gate)
    /// while no parked bus can board, surfacing `.lotDeadlocked` for 1-tap VIP Airlift / Undo rescue.
    private func evaluateLotDeadlockIfNeeded(allRegularBaysFull: Bool) {
        guard status == .playing, !allRegularBaysFull, !hasAnyParkedBusMatchingReachablePassengers() else { return }
        let surfaceLotBuses = buses.filter { $0.state == .inLot && $0.layer == 0 }
        guard !surfaceLotBuses.isEmpty else { return }

        let occupancy = makeOccupancyIndex()

        for bus in surfaceLotBuses {
            guard !bus.isLocked, !bus.isColorLocked else { continue }
            if let groupID = bus.linkedGroupID,
               let partner = surfaceLotBuses.first(where: { $0.id != bus.id && $0.linkedGroupID == groupID }) {
                guard !partner.isLocked, !partner.isColorLocked else { continue }
                let pairIDs: Set<UUID> = [bus.id, partner.id]
                if inspectExitRay(for: bus, using: occupancy, ignoringBusIDs: pairIDs).canExit &&
                    inspectExitRay(for: partner, using: occupancy, ignoringBusIDs: pairIDs).canExit {
                    return
                }
            } else if inspectExitRay(for: bus, using: occupancy).canExit {
                return
            }
        }

        var bridgeHit: PressureBridge?
        var gateHit: PhaseGate?
        var barrierHit: ColorBarrier?
        var unlockColorHit: PassengerColor?

        for bus in surfaceLotBuses {
            let inspection = inspectExitRay(for: bus, using: occupancy)
            if bridgeHit == nil, let bridge = inspection.blockingPressureBridge {
                bridgeHit = bridge
            }
            if gateHit == nil, let gate = inspection.blockingPhaseGate {
                gateHit = gate
            }
            if barrierHit == nil, let barrier = inspection.blockingBarrier {
                barrierHit = barrier
            }
            if unlockColorHit == nil, let req = bus.requiredUnlockColor {
                unlockColorHit = req
            }
        }

        let reasonMsg: String
        if let bridge = bridgeHit {
            blockedPressureBridgeID = bridge.id
            reasonMsg = "No bus can exit — \(bridge.color.displayName) Bridge retracted after its pressure plate was cleared. Use VIP Airlift to fly over it, Undo, or Restart."
        } else if let gate = gateHit {
            blockedPhaseGateID = gate.id
            reasonMsg = "No bus can exit — the Phase Gate is RED with no other bus left to flip it GREEN. Use VIP Airlift to fly over it, Undo, or Restart."
        } else if let barrier = barrierHit {
            blockedBarrierID = barrier.id
            reasonMsg = "No bus can exit — the \(barrier.color.displayName) Gate is still closed. Use VIP Airlift, Undo, or Restart."
        } else if let req = unlockColorHit {
            reasonMsg = "No bus can exit — the remaining coach needs a \(req.displayName) bus to depart first. Use VIP Airlift, Undo, or Restart."
        } else {
            reasonMsg = "No remaining bus has an open exit path. Use VIP Airlift to clear a trapped bus, Undo, or Restart."
        }

        if animationsEnabled {
            TactileFeedbackEngine.shared.playLevelLose()
        }
        status = .lost(reason: .lotDeadlocked, message: reasonMsg)
    }

    // MARK: - Turbo Bay & Wildcard Helpers

    /// Collects the colors of all remaining dispatchable buses (`.inLot` buses on any layer and tunnel-queued buses).
    func remainingDispatchableBusColors() -> (visibleTopLayer: Set<PassengerColor>, all: Set<PassengerColor>, hasWildcard: Bool) {
        var visibleTopLayer: Set<PassengerColor> = []
        var all: Set<PassengerColor> = []
        var hasWildcard = false

        for bus in buses where bus.state == .inLot {
            if bus.isUnassignedWildcard {
                hasWildcard = true
                continue
            }
            all.insert(bus.color)
            if let sec = bus.secondaryColor { all.insert(sec) }
            if bus.layer == 0 && !bus.isMystery {
                visibleTopLayer.insert(bus.color)
                if let sec = bus.secondaryColor { visibleTopLayer.insert(sec) }
            }
        }
        for tunnel in tunnels {
            for bus in tunnel.queuedBuses {
                if bus.isUnassignedWildcard {
                    hasWildcard = true
                    continue
                }
                all.insert(bus.color)
                if let sec = bus.secondaryColor { all.insert(sec) }
            }
        }
        return (visibleTopLayer, all, hasWildcard)
    }

    /// Ensures `turboBayColor` always matches at least one remaining dispatchable bus (`.inLot` or queued in a tunnel),
    /// unless a matching bus is already in-flight driving into `turboBayIndex`.
    func refreshTurboBayColorIfStale() {
        guard let targetBay = turboBayIndex else { return }
        if let current = turboBayColor {
            let hasMatchingInFlightToTurboBay = buses.contains { bus in
                if case .drivingToBay(let bayIdx) = bus.state, bayIdx == targetBay {
                    return bus.acceptsColor(current)
                }
                return false
            }
            if hasMatchingInFlightToTurboBay {
                return
            }
        }

        let remaining = remainingDispatchableBusColors()
        if remaining.all.isEmpty && !remaining.hasWildcard {
            turboBayColor = nil
            return
        }
        if let current = turboBayColor {
            if remaining.all.contains(current) {
                return
            }
            if remaining.all.isEmpty && remaining.hasWildcard {
                return
            }
        }
        turboBayColor = nextTurboBayColor(excluding: turboBayColor)
    }

    /// Selects the next Turbo Dock Bay color strictly from colors present on remaining dispatchable buses
    /// (`.inLot` or queued in tunnels), prioritizing colors that also match reachable/upcoming passengers
    /// and preferring a color distinct from `previous`.
    func nextTurboBayColor(excluding previous: PassengerColor?) -> PassengerColor? {
        let remaining = remainingDispatchableBusColors()
        guard !remaining.all.isEmpty || remaining.hasWildcard else { return nil }

        var passengerPriority: [PassengerColor] = []
        func appendUniquePassenger(_ color: PassengerColor) {
            if !passengerPriority.contains(color) {
                passengerPriority.append(color)
            }
        }

        if !circlePassengers.isEmpty {
            let sortedCircle = circlePassengers.sorted { ($0.circleSlot ?? Int.max) < ($1.circleSlot ?? Int.max) }
            let reachable = levelConfig.hasRestrictedBoardingArc
                ? Array(sortedCircle.prefix(levelConfig.boardingGateWindow))
                : sortedCircle
            for p in reachable { appendUniquePassenger(p.color) }
            for p in sortedCircle { appendUniquePassenger(p.color) }
        }
        for line in queues {
            for p in line { appendUniquePassenger(p.color) }
        }

        var orderedCandidates: [PassengerColor] = []
        func appendUniqueCandidate(_ color: PassengerColor) {
            if !orderedCandidates.contains(color) {
                orderedCandidates.append(color)
            }
        }

        // 1. Passenger-matched colors that exist on currently visible, non-mystery top-layer lot buses
        for color in passengerPriority where remaining.visibleTopLayer.contains(color) {
            appendUniqueCandidate(color)
        }
        // 2. Passenger-matched colors that exist on any remaining bus (including mystery, lower layer, or tunnel)
        for color in passengerPriority where remaining.all.contains(color) {
            appendUniqueCandidate(color)
        }
        // 3. Remaining visible top-layer lot bus colors in deterministic bus order
        for bus in buses where bus.state == .inLot && !bus.isUnassignedWildcard && bus.layer == 0 && !bus.isMystery {
            appendUniqueCandidate(bus.color)
            if let sec = bus.secondaryColor { appendUniqueCandidate(sec) }
        }
        // 4. Any other remaining `.inLot` or tunnel bus colors
        for bus in buses where bus.state == .inLot && !bus.isUnassignedWildcard {
            appendUniqueCandidate(bus.color)
            if let sec = bus.secondaryColor { appendUniqueCandidate(sec) }
        }
        for tunnel in tunnels {
            for bus in tunnel.queuedBuses where !bus.isUnassignedWildcard {
                appendUniqueCandidate(bus.color)
                if let sec = bus.secondaryColor { appendUniqueCandidate(sec) }
            }
        }
        // 5. Fallback only if the sole remaining dispatchable bus(es) are unassigned wildcards
        if orderedCandidates.isEmpty && remaining.hasWildcard {
            for color in passengerPriority { appendUniqueCandidate(color) }
            for bus in buses where bus.state == .inLot { appendUniqueCandidate(bus.color) }
            for tunnel in tunnels {
                for bus in tunnel.queuedBuses { appendUniqueCandidate(bus.color) }
            }
        }

        if let previous, let distinct = orderedCandidates.first(where: { $0 != previous }) {
            return distinct
        }
        return orderedCandidates.first
    }

    /// Awards the Color-Bonus Turbo Dock Bay reward when a matching bus parks in `turboBayIndex`.
    func applyTurboBayBonusIfEligible(for bus: Bus, inBay bayIndex: Int) {
        guard let targetBay = turboBayIndex, bayIndex == targetBay,
              let tColor = turboBayColor,
              bus.acceptsColor(tColor) else {
            return
        }
        coins += 25
        feverProgress = min(1.0, feverProgress + 0.35)
        if feverProgress >= 1.0 && !isFeverMode {
            isFeverMode = true
        }
        emitFloatingCoinReward(
            FloatingCoinReward(
                amount: 25,
                bayIndex: bayIndex,
                label: "⚡ TURBO",
                isFever: true
            )
        )
        showBanner("⚡ TURBO BAY MATCH! +25 Coins & +35% Fever!")
        turboBayColor = nextTurboBayColor(excluding: tColor)
    }

    private func adoptWildcardColorsForDockedBuses() {
        let bayIndices = dockedBusIndices
        guard bayIndices.contains(where: { buses[$0].isUnassignedWildcard }) else { return }
        let orderIndexByID = Dictionary(uniqueKeysWithValues: solutionOrder.enumerated().map { ($1, $0) })
        let adopted = LotGameplayRules.adoptWildcardColors(
            buses: &buses,
            dockedBusIndices: bayIndices,
            circlePassengers: &circlePassengers,
            queues: &queues,
            config: levelConfig,
            orderIndexByID: orderIndexByID
        )
        if let firstAdopted = adopted.first {
            showBanner("★ VIP Charter locked onto \(firstAdopted.displayName)!")
        }
    }

    // MARK: - Turn Tick Modifiers

    func decrementLocksInLot() {
        for idx in buses.indices where buses[idx].state == .inLot && buses[idx].lockRemaining > 0 {
            buses[idx].lockRemaining = max(0, buses[idx].lockRemaining - 1)
        }
    }

    func decrementMoveDeadlinesInLot() -> UUID? {
        var firstExpiredID: UUID?
        for idx in buses.indices where buses[idx].state == .inLot {
            if let deadline = buses[idx].moveDeadline {
                let next = max(0, deadline - 1)
                buses[idx].moveDeadline = next
                if next == 0 && firstExpiredID == nil {
                    firstExpiredID = buses[idx].id
                }
            }
        }
        return firstExpiredID
    }

    private func decrementVIPRidersInCircle() {
        for idx in circlePassengers.indices where circlePassengers[idx].isVIPRider {
            if let remaining = circlePassengers[idx].vipMovesRemaining {
                circlePassengers[idx].vipMovesRemaining = max(0, remaining - 1)
            }
        }
    }

    func emitFloatingCoinReward(_ reward: FloatingCoinReward) {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) {
            floatingCoinRewards.append(reward)
        }
        let rewardID = reward.id
        scheduleAfter(seconds: 1.10) { vm in
            withAnimation(.easeOut(duration: 0.25)) {
                vm.floatingCoinRewards.removeAll { $0.id == rewardID }
            }
        }
    }
}
