import Foundation

extension GameViewModel {

    // MARK: - Progress Persistence

    func saveInitialLevelIfEnabled() {
        guard persistenceEnabled else { return }
        if !animationsEnabled {
            GameProgressStore.saveInitialLevel(initialGeneratedLevel, key: storageKey, defaults: storageDefaults)
            return
        }
        let levelCopy = initialGeneratedLevel
        let targetKey = storageKey
        Task { @MainActor [weak self] in
            let encoded = await Task.detached(priority: .utility) {
                levelCopy.flatMap { try? JSONEncoder().encode($0) }
            }.value
            guard let self, !Task.isCancelled, self.persistenceEnabled else { return }
            let fullKey = GameProgressStore.initialLevelKey(for: targetKey)
            if let encoded {
                self.storageDefaults.set(encoded, forKey: fullKey)
            } else {
                self.storageDefaults.removeObject(forKey: fullKey)
            }
        }
    }

    private func buildSavedGameProgressSnapshot() -> SavedGameProgress {
        var rawBoosters: [String: Int] = [:]
        for (type, count) in boosterCounts {
            rawBoosters[type.rawValue] = count
        }

        let savedCurrentLevel: Int
        let activeSnapshot: SavedActiveLevelState?

        switch status {
        case .won:
            savedCurrentLevel = levelConfig.levelNumber + 1
            activeSnapshot = nil
        case .lost:
            savedCurrentLevel = levelConfig.levelNumber
            activeSnapshot = nil
        case .playing:
            // Normalize any mid-flight `.departing` -> `.departed` and `.drivingToBay` -> `.inBay` so resume never stalls
            var normalizedBuses = buses
            var normalizedBays = holdingBays
            let extraDeparted = LotGameplayRules.normalizeInFlightStates(
                buses: &normalizedBuses,
                holdingBays: &normalizedBays
            )
            let allQueuesEmpty = circlePassengers.isEmpty && queues.allSatisfy { $0.isEmpty }
            let allTunnelsEmpty = tunnels.allSatisfy { $0.queuedBuses.isEmpty }
            let allBusesDeparted = !normalizedBuses.isEmpty && normalizedBuses.allSatisfy { $0.state == .departed } && allTunnelsEmpty
            if allQueuesEmpty && allBusesDeparted {
                savedCurrentLevel = levelConfig.levelNumber + 1
                activeSnapshot = nil
            } else {
                savedCurrentLevel = levelConfig.levelNumber
                activeSnapshot = SavedActiveLevelState(
                    config: levelConfig,
                    seed: currentLevelSeed,
                    buses: normalizedBuses,
                    obstacles: obstacles,
                    tunnels: tunnels,
                    barriers: barriers,
                    runways: runways,
                    phaseGates: phaseGates,
                    pressureBridges: pressureBridges,
                    turboBayIndex: turboBayIndex,
                    turboBayColor: turboBayColor,
                    holdingBays: normalizedBays,
                    circlePassengers: circlePassengers,
                    queues: queues,
                    solutionOrder: solutionOrder,
                    totalPassengersInLevel: totalPassengersInLevel,
                    totalBoardedPassengers: totalBoardedPassengers,
                    departedBusCount: departedBusCount + extraDeparted,
                    boostersUsedInCurrentLevel: boostersUsedInCurrentLevel,
                    initialLevel: nil
                )
            }
        }

        return SavedGameProgress(
            currentLevel: savedCurrentLevel,
            highestUnlockedLevel: max(highestUnlockedLevel, savedCurrentLevel),
            completedLevels: completedLevels,
            levelStars: levelStars,
            isSoundEnabled: isSoundEnabled,
            isHapticsEnabled: isHapticsEnabled,
            isZenMode: isZenMode,
            coins: coins,
            boosterCounts: rawBoosters,
            customCapacityFilter: Array(customCapacityFilter).sorted(),
            activeLevel: activeSnapshot,
            busVisualStyle: busVisualStyle
        )
    }

    public func saveProgress(immediate: Bool = false) {
        guard persistenceEnabled else { return }

        if immediate || !animationsEnabled {
            persistenceTask?.cancel()
            persistenceTask = nil
            GameProgressStore.save(buildSavedGameProgressSnapshot(), key: storageKey, defaults: storageDefaults)
            return
        }

        persistenceTask?.cancel()
        persistenceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard let self, !Task.isCancelled else { return }
            let latest = self.buildSavedGameProgressSnapshot()
            let encodedData = await Task.detached(priority: .utility) {
                try? JSONEncoder().encode(latest)
            }.value
            guard !Task.isCancelled, let encodedData else { return }
            GameProgressStore.saveEncoded(encodedData, key: self.storageKey, defaults: self.storageDefaults)
            PerformanceTelemetryManager.shared.recordRender(.autosave)
        }
    }

    @discardableResult
    func restoreActiveLevel(_ active: SavedActiveLevelState) -> Bool {
        cancelAllInFlightTasks()
        self.levelConfig = active.config
        self.currentLevelSeed = active.seed
        self.initialGeneratedLevel = active.initialLevel ?? GameProgressStore.loadInitialLevel(key: storageKey, defaults: storageDefaults)

        var restoredBuses = active.buses
        var restoredBays = active.holdingBays
        let extraDeparted = LotGameplayRules.normalizeInFlightStates(
            buses: &restoredBuses,
            holdingBays: &restoredBays
        )
        var didNormalizeState = extraDeparted > 0
        var restoredTunnels = active.tunnels ?? []
        if isZenMode {
            clearMoveDeadlines(buses: &restoredBuses, tunnels: &restoredTunnels)
            let targetBayCount = min(LevelConfig.maxExpandableBays, active.config.holdingBayCount + 1)
            while restoredBays.count < targetBayCount {
                restoredBays.append(nil)
            }
        }

        self.buses = restoredBuses
        self.rebuildBusIndex()
        self.obstacles = active.obstacles ?? []
        self.barriers = active.barriers ?? []
        self.runways = active.runways ?? []
        self.phaseGates = active.phaseGates ?? []
        self.pressureBridges = active.pressureBridges ?? []
        self.refreshStaticLotPadGeometry()
        self.holdingBays = restoredBays
        self.tunnels = restoredTunnels
        self.refreshMaxBusCellLengthInLevel()

        if let savedTurboIdx = active.turboBayIndex, savedTurboIdx > 0, savedTurboIdx < self.holdingBays.count {
            self.turboBayIndex = savedTurboIdx
            self.turboBayColor = active.turboBayColor
        } else {
            self.turboBayIndex = nil
            self.turboBayColor = nil
        }

        self.circlePassengers = active.circlePassengers
        self.queues = normalizedTwoQueues(active.queues)
        self.refreshTurboBayColorIfStale()
        self.solutionOrder = active.solutionOrder
        self.totalPassengersInLevel = active.totalPassengersInLevel
        self.totalBoardedPassengers = active.totalBoardedPassengers
        self.departedBusCount = active.departedBusCount + extraDeparted
        self.boostersUsedInCurrentLevel = active.boostersUsedInCurrentLevel ?? 0
        self.status = .playing
        clearTransientFeedback()
        self.recentlySurfacedBusIDs = []
        self.recentlySpawnedTunnelIDs = []
        self.activeBoardingEvents = []
        self.activeBusTransits = []
        self.floatingCoinRewards = []
        self.undoStack.removeAll()
        self.isVIPAirliftModeActive = false
        self.comboStreak = 0
        self.departureChainCount = 0
        self.feverProgress = 0.0
        self.isFeverMode = false
        self.statusBannerMessage = nil
        self.isProcessingWave = false
        self.levelWinRewardClaimed = false
        self.highestUnlockedLevel = max(highestUnlockedLevel, active.config.levelNumber)

        // Normalize circle passengers if carousel capacity changed since save (never lose passengers or overlap slots)
        let cap = Self.revolvingCircleGroupCapacity
        let hasOutOfRangeSlot = circlePassengers.contains { ($0.circleSlot ?? 0) >= cap }
        if circlePassengers.count > cap || hasOutOfRangeSlot {
            didNormalizeState = true
            let sorted = circlePassengers.sorted { ($0.circleSlot ?? Int.max) < ($1.circleSlot ?? Int.max) }
            var kept = Array(sorted.prefix(cap))
            for idx in kept.indices {
                kept[idx].circleSlot = idx
            }
            var overflow = Array(sorted.dropFirst(cap))
            for idx in overflow.indices {
                overflow[idx].circleSlot = nil
                overflow[idx].queueIndex = StationLineSide.left.rawValue
            }
            self.circlePassengers = kept
            if !overflow.isEmpty {
                self.queues[0].insert(contentsOf: overflow, at: 0)
            }
        }

        // Top up any open carousel slots and evaluate/board so restored boards never softlock!
        let refilledCircle = refillOpenCircleSlotsFromActiveQueue()
        if refilledCircle {
            didNormalizeState = true
        }
        if animationsEnabled {
            evaluateWinOrLossState()
            let hasReadyDockedBus = dockedBuses.contains { bus in
                guard case .inBay = bus.state else { return false }
                return LotGameplayRules.isBusReadyToDepart(bus, circlePassengers: circlePassengers, queues: queues)
            }
            if status == .playing && (hasAnyParkedBusMatchingReachablePassengers() || hasReadyDockedBus) {
                scheduleBoardingWaves()
            }
        } else {
            resolveAllBoardingWavesSynchronously()
        }
        scheduleNextLevelPregenerationIfNeeded()
        return didNormalizeState
    }

    public func resetAllProgress() {
        persistenceTask?.cancel()
        persistenceTask = nil
        pregenerationTask?.cancel()
        pregenerationTask = nil
        pregeneratedNextLevel = nil
        if persistenceEnabled {
            GameProgressStore.clear(key: storageKey, defaults: storageDefaults)
        }
        self.coins = 250
        self.boosterCounts = [
            .undoTow: 2,
            .vipAirlift: 2,
            .sortQueues: 2,
            .extraBay: 3
        ]
        self.highestUnlockedLevel = 1
        self.completedLevels = []
        self.levelStars = [:]
        self.boostersUsedInCurrentLevel = 0
        self.customCapacityFilter = Set(Bus.allValidCapacities)
        self.busVisualStyle = .clayExtruded
        loadLevel(1)
    }
}
