import Foundation
import SwiftUI

extension GameViewModel {

    // MARK: - Settings & Mode Toggles

    public func toggleSound() {
        isSoundEnabled.toggle()
        if isSoundEnabled {
            TactileFeedbackEngine.shared.playBusTap()
        }
    }

    /// Toggles Zen Mode (no countdown timers + 1 extra holding bay up to max 8) and persists the preference.
    public func setZenMode(_ enabled: Bool) {
        isZenMode = enabled
        if enabled {
            clearMoveDeadlines(buses: &buses, tunnels: &tunnels)
            let targetBayCount = min(LevelConfig.maxExpandableBays, levelConfig.holdingBayCount + 1)
            let didAddBay = holdingBays.count < targetBayCount
            while holdingBays.count < targetBayCount {
                holdingBays.append(nil)
            }
            if status.lossReason == .countdownExpired {
                expiredBusID = nil
                status = .playing
            } else if didAddBay && status.lossReason == .holdingBaysFull {
                status = .playing
            }
            showBanner("🌿 Zen Mode ON — No timers & +1 extra bay!")
        } else {
            showBanner("Zen Mode OFF — Standard rules apply on next level.")
        }
        saveProgress(immediate: true)
    }

    // MARK: - Ad-Free Bus Traffic Fever Boosters

    func consumeBoosterChargeOrCoins(_ booster: BoosterType) -> Bool {
        let currentCount = boosterCounts[booster, default: 0]
        if currentCount > 0 {
            boosterCounts[booster] = currentCount - 1
            boostersUsedInCurrentLevel += 1
            if animationsEnabled {
                TactileFeedbackEngine.shared.playBooster()
            }
            return true
        }
        if coins >= booster.coinCost {
            coins -= booster.coinCost
            boostersUsedInCurrentLevel += 1
            if animationsEnabled {
                TactileFeedbackEngine.shared.playBooster()
            }
            return true
        }
        showBanner("Need \(booster.coinCost) coins for \(booster.rawValue)!")
        return false
    }

    public func activateBooster(_ booster: BoosterType) {
        switch booster {
        case .undoTow:
            guard status != .won else { return }
            guard canUndo else {
                showBanner("No bus move to tow back yet!")
                return
            }
            guard consumeBoosterChargeOrCoins(.undoTow) else { return }
            undoLastMove()
            showBanner("🚜 Towed the last bus back to the parking lot!")

        case .vipAirlift:
            let isRescuingDeadlock = status.lossReason == .lotDeadlocked
            guard status == .playing || isRescuingDeadlock else { return }
            if !isRescuingDeadlock && isVIPAirliftModeActive {
                isVIPAirliftModeActive = false
                statusBannerMessage = nil
                return
            }
            if holdingBays.indices.contains(0), holdingBays[0] != nil {
                showBanner("⚠️ The VIP parking spot is currently occupied!")
                return
            }
            guard canAffordOrUseBooster(.vipAirlift) else {
                showBanner("Need \(BoosterType.vipAirlift.coinCost) coins for VIP Spot!")
                return
            }
            if isRescuingDeadlock {
                status = .playing
                clearTransientFeedback()
            }
            isVIPAirliftModeActive = true
            let surfaceTrapped = buses.filter { $0.state == .inLot && $0.layer == 0 }
            if isRescuingDeadlock, surfaceTrapped.count == 1, let onlyBus = surfaceTrapped.first {
                _ = tapBus(onlyBus.id)
                return
            }
            showBanner(
                isRescuingDeadlock
                    ? "🌟 VIP Spot Selected! Tap ANY trapped bus to airlift it over the gate!"
                    : "🌟 VIP Spot Selected! Tap ANY bus to park it in the VIP bay!"
            )

        case .sortQueues:
            if case .lost(let reason, _) = status, reason != .holdingBaysFull {
                return
            }
            let activeBayColors = activeBayAcceptedColors
            guard !activeBayColors.isEmpty else {
                showBanner("Park at least one bus in a holding bay first!")
                return
            }
            guard consumeBoosterChargeOrCoins(.sortQueues) else { return }

            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                var matchingInCircle = circlePassengers.filter { activeBayColors.contains($0.color) }
                let othersInCircle = circlePassengers.filter { !activeBayColors.contains($0.color) }

                // If circle has fewer matches than needed (e.g., 0 matches in a full 28-slot circle),
                // pull matching passengers from queues directly to the front of the circle and displace trailing non-matches!
                let targetFrontMatches = min(Self.revolvingCircleGroupCapacity, max(levelConfig.boardingGateWindow, 6))
                if matchingInCircle.count < targetFrontMatches {
                    for q in 0..<queues.count where matchingInCircle.count < targetFrontMatches {
                        var remainingInQueue: [Passenger] = []
                        var pulledFromQueue: [Passenger] = []
                        for p in queues[q] {
                            if matchingInCircle.count + pulledFromQueue.count < targetFrontMatches && activeBayColors.contains(p.color) {
                                pulledFromQueue.append(p)
                            } else {
                                remainingInQueue.append(p)
                            }
                        }
                        if !pulledFromQueue.isEmpty {
                            queues[q] = remainingInQueue
                            matchingInCircle.append(contentsOf: pulledFromQueue)
                        }
                    }
                }

                // Keep circle size within capacity by moving displaced trailing non-matches to front of active queue
                var combinedCircle = matchingInCircle + othersInCircle
                if combinedCircle.count > Self.revolvingCircleGroupCapacity {
                    var displaced = Array(combinedCircle.dropFirst(Self.revolvingCircleGroupCapacity))
                    combinedCircle = Array(combinedCircle.prefix(Self.revolvingCircleGroupCapacity))
                    for idx in displaced.indices {
                        displaced[idx].circleSlot = nil
                        displaced[idx].queueIndex = StationLineSide.left.rawValue
                    }
                    if queues.isEmpty {
                        queues = [displaced, []]
                    } else {
                        queues[0].insert(contentsOf: displaced, at: 0)
                    }
                }

                // Re-index circleSlot so Strict Boarding Gate (slots 0..<boardingGateWindow) immediately sees matches!
                for idx in combinedCircle.indices {
                    combinedCircle[idx].circleSlot = idx
                }
                circlePassengers = combinedCircle

                for q in 0..<queues.count {
                    let matching = queues[q].filter { activeBayColors.contains($0.color) }
                    let others = queues[q].filter { !activeBayColors.contains($0.color) }
                    queues[q] = matching + others
                }
                if case .lost(let reason, _) = status, reason == .holdingBaysFull {
                    status = .playing
                }
            }
            showBanner("✨ Aligned matching passengers to the front!")

            if animationsEnabled {
                scheduleBoardingWaves()
            } else {
                resolveAllBoardingWavesSynchronously()
            }

        case .extraBay:
            if case .lost(let reason, _) = status, reason != .holdingBaysFull {
                return
            }
            guard canAddExtraBay else {
                showBanner("Maximum of \(LevelConfig.maxExpandableBays) holding bays reached!")
                return
            }
            guard consumeBoosterChargeOrCoins(.extraBay) else { return }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                holdingBays.append(nil)
                if case .lost(let reason, _) = status, reason == .holdingBaysFull {
                    status = .playing
                }
            }
            showBanner("➕ Unlocked Holding Bay #\(holdingBays.count) (Ad-Free)!")
            saveProgress()
        }
    }

    // MARK: - Undo & Hints

    func saveUndoSnapshot() {
        // Normalize mid-flight `.departing` -> `.departed` and `.drivingToBay` -> `.inBay` so undo never restores a wedged bus!
        var normalizedBuses = buses
        var normalizedBays = holdingBays
        _ = LotGameplayRules.normalizeInFlightStates(buses: &normalizedBuses, holdingBays: &normalizedBays)

        let snapshot = GameSnapshot(
            buses: normalizedBuses,
            holdingBays: normalizedBays,
            circlePassengers: circlePassengers,
            queues: queues,
            totalBoardedCount: totalBoardedPassengers,
            departureChainCount: departureChainCount,
            tunnels: tunnels,
            barriers: barriers,
            runways: runways,
            phaseGates: phaseGates,
            pressureBridges: pressureBridges,
            turboBayIndex: turboBayIndex,
            turboBayColor: turboBayColor
        )
        undoStack.append(snapshot)
        if undoStack.count > Self.maxUndoHistoryCount {
            undoStack.removeFirst(undoStack.count - Self.maxUndoHistoryCount)
        }
    }

    public func undoLastMove() {
        guard let last = undoStack.popLast() else { return }
        cancelAllInFlightTasks()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            self.buses = last.buses
            self.rebuildBusIndex()
            if last.holdingBays.count < self.holdingBays.count {
                var restoredBays = last.holdingBays
                while restoredBays.count < self.holdingBays.count {
                    restoredBays.append(nil)
                }
                self.holdingBays = restoredBays
            } else {
                self.holdingBays = last.holdingBays
            }
            self.circlePassengers = last.circlePassengers
            self.queues = last.queues
            self.totalBoardedPassengers = last.totalBoardedCount
            self.departureChainCount = last.departureChainCount
            self.tunnels = last.tunnels
            self.barriers = last.barriers
            self.runways = last.runways
            self.phaseGates = last.phaseGates
            self.pressureBridges = last.pressureBridges
            self.turboBayIndex = last.turboBayIndex
            self.turboBayColor = last.turboBayColor
            self.refreshTurboBayColorIfStale()
            self.isFeverMode = last.departureChainCount >= 2
            self.status = .playing
            clearTransientFeedback()
            self.recentlySurfacedBusIDs = []
            self.recentlySpawnedTunnelIDs = []
        }
        saveProgress()

        // If any restored parked bus already matches reachable passengers, resume boarding cleanly
        if hasAnyParkedBusMatchingReachablePassengers() {
            if animationsEnabled {
                scheduleBoardingWaves()
            } else {
                resolveAllBoardingWavesSynchronously()
            }
        }
    }

    func hasAnyParkedBusMatchingReachablePassengers() -> Bool {
        let accepted = activeBayAcceptedColors
        guard !accepted.isEmpty else { return false }
        let reachable = LotGameplayRules.reachablePassengerColors(
            circlePassengers: circlePassengers,
            queues: queues,
            config: levelConfig,
            activeLineIndex: activeLineIndex
        )
        return !accepted.isDisjoint(with: reachable)
    }

    /// Highlights the best next unblocked bus to tap:
    /// 1) Urgent unblocked Rush-Hour Countdown buses (`moveDeadline <= 5`), lowest deadline first
    /// 2) Earliest unblocked bus in `solutionOrder` whose `activeAcceptedColors` matches a reachable passenger
    /// 3) Any unblocked bus matching a reachable passenger
    /// 4) Earliest unblocked bus in `solutionOrder`
    public func requestHint() {
        guard status == .playing else { return }

        let emptyRegularBayCount = (1..<holdingBays.count).filter { holdingBays[$0] == nil }.count
        let occupancy = makeOccupancyIndex()

        func isHintable(_ b: Bus) -> Bool {
            guard b.state == .inLot, b.layer == 0, !b.isLocked, !b.isColorLocked else { return false }
            if let groupID = b.linkedGroupID,
               let partner = buses.first(where: {
                   $0.state == .inLot && $0.layer == 0 && $0.id != b.id && $0.linkedGroupID == groupID
               }) {
                guard !partner.isLocked, !partner.isColorLocked, emptyRegularBayCount >= 2 else { return false }
                let pairIDs: Set<UUID> = [b.id, partner.id]
                return inspectExitRay(for: b, using: occupancy, ignoringBusIDs: pairIDs).canExit &&
                       inspectExitRay(for: partner, using: occupancy, ignoringBusIDs: pairIDs).canExit
            }
            return inspectExitRay(for: b, using: occupancy).canExit
        }

        let unblockedBuses = buses.filter(isHintable)
        if unblockedBuses.isEmpty {
            if let trapped = buses.first(where: { $0.state == .inLot && $0.layer == 0 }) {
                highlightHintedBus(trapped.id)
                let inspection = inspectExitRay(for: trapped, using: occupancy)
                if let bridge = inspection.blockingPressureBridge {
                    flashBlockedPressureBridge(bridge.id)
                } else if let gate = inspection.blockingPhaseGate {
                    flashBlockedPhaseGate(gate.id)
                } else if let barrier = inspection.blockingBarrier {
                    flashBlockedBarrier(barrier.id)
                }
                showBanner("Exit blocked — tap 🌟 VIP to airlift over the gate, or Undo!")
            }
            return
        }
        let unblockedIDSet = Set(unblockedBuses.map(\.id))

        // 1. Prioritize urgent unblocked countdown buses so players don't time out
        if let urgentBus = unblockedBuses
            .filter({ ($0.moveDeadline ?? Int.max) <= 5 })
            .min(by: { ($0.moveDeadline ?? Int.max) < ($1.moveDeadline ?? Int.max) }) {
            highlightHintedBus(urgentBus.id)
            return
        }

        // Compute all currently reachable passenger colors (respecting Strict Boarding Gate)
        let reachableColors = LotGameplayRules.reachablePassengerColors(
            circlePassengers: circlePassengers,
            queues: queues,
            config: levelConfig,
            activeLineIndex: activeLineIndex
        )

        let targetID: UUID? = solutionOrder.first(where: { id in
            guard unblockedIDSet.contains(id), let b = bus(for: id) else { return false }
            return reachableColors.isEmpty || b.activeAcceptedColors.contains(where: { reachableColors.contains($0) })
        }) ?? unblockedBuses.first(where: { b in
            reachableColors.isEmpty || b.activeAcceptedColors.contains(where: { reachableColors.contains($0) })
        })?.id
           ?? solutionOrder.first(where: { unblockedIDSet.contains($0) })
           ?? unblockedBuses.first?.id

        if let id = targetID {
            highlightHintedBus(id)
        }
    }

    private func highlightHintedBus(_ id: UUID) {
        if let idx = busIndex(for: id) {
            buses[idx].isMystery = false
        }
        withAnimation(.easeInOut(duration: 0.25)) {
            hintedBusID = id
        }
    }

    // MARK: - Banners & Transient Feedback

    private func flashTransientID(
        _ keyPath: ReferenceWritableKeyPath<GameViewModel, UUID?>,
        id: UUID,
        duration: Double = 0.45
    ) {
        withAnimation(.spring(response: 0.2, dampingFraction: 0.45)) {
            self[keyPath: keyPath] = id
        }
        scheduleAfter(seconds: duration) { vm in
            if vm[keyPath: keyPath] == id {
                withAnimation(.easeOut(duration: 0.2)) {
                    vm[keyPath: keyPath] = nil
                }
            }
        }
    }

    func flashBlockedBarrier(_ barrierID: UUID) {
        flashTransientID(\.blockedBarrierID, id: barrierID)
    }

    func flashBlockedPhaseGate(_ gateID: UUID) {
        flashTransientID(\.blockedPhaseGateID, id: gateID)
    }

    func flashBlockedPressureBridge(_ bridgeID: UUID) {
        flashTransientID(\.blockedPressureBridgeID, id: bridgeID)
    }

    func flashBlockedLinkedGroup(_ groupID: UUID) {
        flashTransientID(\.blockedLinkedGroupID, id: groupID, duration: 0.50)
    }

    func showBanner(_ text: String) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
            statusBannerMessage = text
        }
        scheduleAfter(seconds: 2.40, requiresAnimations: false) { vm in
            if vm.statusBannerMessage == text {
                withAnimation(.easeOut(duration: 0.2)) {
                    vm.statusBannerMessage = nil
                }
            }
        }
    }

    func triggerBlockedFeedback(busID: UUID, blockerID: UUID?) {
        if animationsEnabled {
            TactileFeedbackEngine.shared.playBlocked()
        }
        withAnimation(.spring(response: 0.2, dampingFraction: 0.45)) {
            blockedBusID = busID
            blockerBusID = blockerID
        }
        scheduleAfter(seconds: 0.45, requiresAnimations: false) { vm in
            if vm.blockedBusID == busID {
                withAnimation(.easeOut(duration: 0.2)) {
                    vm.blockedBusID = nil
                    vm.blockerBusID = nil
                }
            }
        }
    }
}
