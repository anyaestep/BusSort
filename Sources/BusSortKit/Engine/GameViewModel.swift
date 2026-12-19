import Foundation
import SwiftUI
import Observation

/// Main observable controller managing the Anya's Bus Sorting game loop:
/// - 16x16+ parking lot grid
/// - Strict Boarding Order:
///   1) Central Revolving Circle loads FIRST (open slots continuously refill from Left Queue, then Right Queue)
///   2) Left Queue (`queues[0]`) loads SECOND until empty
///   3) Right Queue (`queues[1]`) loads THIRD until empty
@MainActor
@Observable
public final class GameViewModel {

    /// Number of 3-abreast rows that fit in the central revolving circle (`28` rows = `84` people).
    public static let revolvingCircleGroupCapacity: Int = 28
    /// Maximum undo snapshots retained in memory per level to bound peak memory footprint.
    public static let maxUndoHistoryCount: Int = 20

    // MARK: - Observable State (Fine-Grained Observation Tracking)

    public internal(set) var levelConfig: LevelConfig
    public internal(set) var buses: [Bus] = [] {
        didSet {
            syncDerivedBusCachesIfNeeded()
        }
    }
    /// Pre-filtered, pre-sorted `.inLot` buses so boarding-only count updates on docked buses
    /// never mutate `lotBuses` or trigger full ParkingLotGridView redraws.
    public internal(set) var lotBuses: [Bus] = []
    /// Pre-filtered active bay buses (`.inBay`, `.drivingToBay`, `.departing`) so `HoldingBaysView`
    /// never diffs ~60 parked lot buses during passenger boarding waves.
    public internal(set) var dockedBuses: [Bus] = []
    /// Cached set of passenger colors accepted by non-full docked buses so views don't subscribe to full `buses`.
    public internal(set) var activeBayAcceptedColors: Set<PassengerColor> = []
    /// Cached maximum vehicle length (in grid cells) across the level so `HoldingBaysView` bay sizing stays constant.
    public internal(set) var maxBusCellLengthInLevel: Int = 4
    public internal(set) var holdingBays: [UUID?] = [] {
        didSet {
            syncActiveBayAcceptedColorsIfNeeded()
        }
    }
    /// Passengers inside the central revolving circle (loaded FIRST before either side queue!).
    public internal(set) var circlePassengers: [Passenger] = []
    /// 2 Passenger Side Queues: `queues[0]` = Left Queue (loads after circle is empty), `queues[1]` = Right Queue (loads after Left Queue is empty).
    public internal(set) var queues: [[Passenger]] = [[], []]
    public internal(set) var status: GameStatus = .playing

    // MARK: - Bus Traffic Fever Economy & Combo State (100% Ad-Free)

    public internal(set) var coins: Int = 250
    public internal(set) var boosterCounts: [BoosterType: Int] = [
        .undoTow: 2,
        .vipAirlift: 2,
        .sortQueues: 2,
        .extraBay: 3
    ]
    public internal(set) var isVIPAirliftModeActive: Bool = false
    public internal(set) var comboStreak: Int = 0
    public internal(set) var departureChainCount: Int = 0
    public internal(set) var feverProgress: Double = 0.0
    public internal(set) var isFeverMode: Bool = false
    public internal(set) var statusBannerMessage: String?

    /// Visual feedback states
    public internal(set) var blockedBusID: UUID?
    public internal(set) var blockerBusID: UUID?
    public internal(set) var hintedBusID: UUID?
    public internal(set) var expiredBusID: UUID?
    public internal(set) var activeBoardingEvents: [BoardingAnimationEvent] = []
    public internal(set) var activeBusTransits: [ActiveBusTransit] = []
    public internal(set) var floatingCoinRewards: [FloatingCoinReward] = []
    public var isZenMode: Bool = false
    public internal(set) var totalPassengersInLevel: Int = 0
    public internal(set) var totalBoardedPassengers: Int = 0
    public internal(set) var departedBusCount: Int = 0
    public internal(set) var highestUnlockedLevel: Int = 1
    public internal(set) var completedLevels: Set<Int> = []
    public internal(set) var levelStars: [Int: Int] = [:]
    public internal(set) var boostersUsedInCurrentLevel: Int = 0
    public internal(set) var lastEarnedStars: Int = 3
    public var isSoundEnabled: Bool = true {
        didSet {
            TactileFeedbackEngine.shared.isEnabled = isSoundEnabled
            if isInitialized {
                saveProgress(immediate: true)
            }
        }
    }
    public var isHapticsEnabled: Bool = true {
        didSet {
            TactileFeedbackEngine.shared.isHapticsEnabled = isHapticsEnabled
            if isInitialized {
                saveProgress(immediate: true)
            }
        }
    }
    public var busVisualStyle: BusVisualStyle = .clayExtruded {
        didSet {
            if isInitialized {
                saveProgress(immediate: true)
            }
        }
    }

    public var worldTheme: WorldTheme {
        WorldTheme.forLevel(levelConfig.levelNumber)
    }

    /// True when 3+ of the regular holding bays are full and only 1 regular bay remains open.
    public var isDangerLowBays: Bool {
        let regular = holdingBays.dropFirst()
        guard regular.count >= 2 else { return false }
        return regular.filter { $0 == nil }.count == 1
    }

    public internal(set) var obstacles: [GridCoord] = []
    public internal(set) var tunnels: [GarageTunnel] = []
    public internal(set) var barriers: [ColorBarrier] = []
    public internal(set) var runways: [MovingRunway] = []
    public internal(set) var phaseGates: [PhaseGate] = []
    public internal(set) var pressureBridges: [PressureBridge] = []
    /// Static per-level footprints for `LotArchitecturalPadView` so dynamic bus/boarding updates never redraw the background pad.
    public internal(set) var lotStallBounds: [GridCellBounds] = []
    public internal(set) var lotStaticFeatureCoords: [GridCoord] = []
    public internal(set) var turboBayIndex: Int? = nil
    public internal(set) var turboBayColor: PassengerColor? = nil
    public internal(set) var blockedBarrierID: UUID? = nil
    public internal(set) var blockedPhaseGateID: UUID? = nil
    public internal(set) var blockedPressureBridgeID: UUID? = nil
    public internal(set) var blockedLinkedGroupID: UUID? = nil
    public internal(set) var recentlySurfacedBusIDs: Set<UUID> = []
    public internal(set) var recentlySpawnedTunnelIDs: Set<UUID> = []

    /// Optional custom capacity filter
    public var customCapacityFilter: Set<Int> = Set(Bus.allValidCapacities) {
        didSet {
            if isInitialized {
                pregenerationTask?.cancel()
                pregenerationTask = nil
                pregeneratedNextLevel = nil
                saveProgress(immediate: true)
                scheduleNextLevelPregenerationIfNeeded()
            }
        }
    }

    // MARK: - Internal Engine State

    @ObservationIgnored var solutionOrder: [UUID] = []
    @ObservationIgnored var currentLevelSeed: UInt64 = 1
    @ObservationIgnored var initialGeneratedLevel: GeneratedLevel?
    public internal(set) var undoStack: [GameSnapshot] = []
    public internal(set) var isProcessingWave: Bool = false
    @ObservationIgnored var needsAdditionalBoardingPass: Bool = false
    @ObservationIgnored var pendingVIPRiderTicks: Int = 0
    @ObservationIgnored var boardingTask: Task<Void, Never>?
    @ObservationIgnored var transitTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored var persistenceTask: Task<Void, Never>?
    @ObservationIgnored var pregeneratedNextLevel: (levelNumber: Int, allowedCapacities: [Int]?, seed: UInt64, level: GeneratedLevel)?
    @ObservationIgnored var pregenerationTask: Task<Void, Never>?
    @ObservationIgnored var sessionGenerationID: UUID = UUID()
    @ObservationIgnored var isInitialized: Bool = false
    @ObservationIgnored var levelWinRewardClaimed: Bool = false
    @ObservationIgnored public var animationsEnabled: Bool = true
    @ObservationIgnored public let persistenceEnabled: Bool
    @ObservationIgnored let storageKey: String
    @ObservationIgnored let storageDefaults: UserDefaults
    @ObservationIgnored var busIndexByID: [UUID: Int] = [:]
    @ObservationIgnored var suppressLotCacheResync: Bool = false

    func mutateDockedBus(at busIdx: Int, _ body: (inout Bus) -> Void) {
        suppressLotCacheResync = true
        defer { suppressLotCacheResync = false }
        body(&buses[busIdx])
    }

    private func syncDerivedBusCachesIfNeeded() {
        if suppressLotCacheResync {
            var nextDocked: [Bus] = []
            nextDocked.reserveCapacity(holdingBays.count)
            for idx in dockedBusIndices where idx < buses.count {
                switch buses[idx].state {
                case .inBay, .drivingToBay, .departing:
                    nextDocked.append(buses[idx])
                default:
                    break
                }
            }
            if dockedBuses != nextDocked {
                dockedBuses = nextDocked
            }
            syncActiveBayAcceptedColorsIfNeeded()
            return
        }

        var nextLot: [Bus] = []
        var nextDocked: [Bus] = []
        nextLot.reserveCapacity(buses.count)
        nextDocked.reserveCapacity(min(buses.count, max(holdingBays.count, 8)))

        for bus in buses {
            switch bus.state {
            case .inLot:
                nextLot.append(bus)
            case .inBay, .drivingToBay, .departing:
                nextDocked.append(bus)
            case .departed:
                break
            }
        }

        nextLot.sort { lhs, rhs in
            if lhs.layer != rhs.layer {
                return lhs.layer > rhs.layer
            }
            let lBounds = lhs.gridBounds
            let rBounds = rhs.gridBounds
            if lBounds.maxRow != rBounds.maxRow {
                return lBounds.maxRow < rBounds.maxRow
            }
            return lBounds.minCol < rBounds.minCol
        }

        if lotBuses != nextLot {
            lotBuses = nextLot
        }
        if dockedBuses != nextDocked {
            dockedBuses = nextDocked
        }
        syncActiveBayAcceptedColorsIfNeeded()
    }

    private func syncActiveBayAcceptedColorsIfNeeded() {
        var nextColors = Set<PassengerColor>()
        for bus in dockedBuses {
            if case .inBay = bus.state, !bus.isFull {
                nextColors.formUnion(bus.activeAcceptedColors)
            }
        }
        if activeBayAcceptedColors != nextColors {
            activeBayAcceptedColors = nextColors
        }
    }

    func refreshMaxBusCellLengthInLevel() {
        var longest = 2
        for bus in buses {
            let len = Bus.gridLength(forCapacity: bus.capacity)
            if len > longest { longest = len }
        }
        for tunnel in tunnels {
            for bus in tunnel.queuedBuses {
                let len = Bus.gridLength(forCapacity: bus.capacity)
                if len > longest { longest = len }
            }
        }
        if maxBusCellLengthInLevel != longest {
            maxBusCellLengthInLevel = longest
        }
    }

    var currentAllowedCapacitiesOverride: [Int]? {
        let hasCustomFilter = !customCapacityFilter.isEmpty && customCapacityFilter.count < Bus.allValidCapacities.count
        return hasCustomFilter ? Array(customCapacityFilter).sorted() : nil
    }

    // MARK: - Initialization

    public init(
        levelNumber: Int? = nil,
        animationsEnabled: Bool = true,
        persistenceEnabled: Bool? = nil,
        storageKey: String = GameProgressStore.defaultKey,
        storageDefaults: UserDefaults = .standard
    ) {
        let shouldPersist = persistenceEnabled ?? (levelNumber == nil)
        self.animationsEnabled = animationsEnabled
        self.persistenceEnabled = shouldPersist
        self.storageKey = storageKey
        self.storageDefaults = storageDefaults
        self.levelConfig = LevelConfig.forLevel(levelNumber ?? 1)

        var needsImmediateSave = false
        if shouldPersist, let saved = GameProgressStore.load(key: storageKey, defaults: storageDefaults) {
            self.coins = saved.coins
            var restoredBoosters: [BoosterType: Int] = [
                .undoTow: 2,
                .vipAirlift: 2,
                .sortQueues: 2,
                .extraBay: 3
            ]
            for (rawKey, count) in saved.boosterCounts {
                if let type = BoosterType(rawValue: rawKey) {
                    restoredBoosters[type] = max(0, count)
                }
            }
            self.boosterCounts = restoredBoosters
            self.highestUnlockedLevel = max(1, saved.highestUnlockedLevel)
            self.completedLevels = saved.completedLevels
            self.levelStars = saved.levelStars ?? [:]
            self.isSoundEnabled = saved.isSoundEnabled ?? true
            self.isHapticsEnabled = saved.isHapticsEnabled ?? true
            self.isZenMode = saved.isZenMode
            self.busVisualStyle = saved.busVisualStyle ?? .clayExtruded
            TactileFeedbackEngine.shared.isEnabled = self.isSoundEnabled
            TactileFeedbackEngine.shared.isHapticsEnabled = self.isHapticsEnabled
            var validFilter = Set(saved.customCapacityFilter.map(Bus.normalizeCapacity))
            // Migrate pre-XL saves (`[3, 9, 18]`) so the new 27-seat XL bus is enabled automatically!
            if validFilter == Set([3, 9, 18]) {
                validFilter.insert(27)
                needsImmediateSave = true
            }
            if !validFilter.isEmpty {
                self.customCapacityFilter = validFilter
            }

            if let requestedLevel = levelNumber {
                loadLevel(requestedLevel)
                needsImmediateSave = true
            } else if let active = saved.activeLevel {
                if restoreActiveLevel(active) {
                    needsImmediateSave = true
                }
            } else {
                loadLevel(saved.currentLevel)
                needsImmediateSave = true
            }
        } else {
            loadLevel(levelNumber ?? 1)
            needsImmediateSave = true
        }

        self.isInitialized = true
        if needsImmediateSave {
            saveProgress(immediate: true)
        }
    }

    // MARK: - Task & Index Management

    func cancelAllInFlightTasks() {
        sessionGenerationID = UUID()
        boardingTask?.cancel()
        boardingTask = nil
        for (_, task) in transitTasks {
            task.cancel()
        }
        transitTasks.removeAll()
        isProcessingWave = false
        needsAdditionalBoardingPass = false
        pendingVIPRiderTicks = 0
        activeBoardingEvents = []
        activeBusTransits = []
        floatingCoinRewards = []
        recentlySurfacedBusIDs = []
        recentlySpawnedTunnelIDs = []
    }

    func scheduleAfter(
        seconds: Double,
        requiresAnimations: Bool = true,
        action: @escaping @MainActor (GameViewModel) -> Void
    ) {
        if requiresAnimations && !animationsEnabled { return }
        let gen = sessionGenerationID
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard let self, !Task.isCancelled, self.sessionGenerationID == gen else { return }
            action(self)
        }
    }

    func rebuildBusIndex() {
        busIndexByID.removeAll(keepingCapacity: true)
        busIndexByID.reserveCapacity(buses.count)
        for (idx, bus) in buses.enumerated() {
            busIndexByID[bus.id] = idx
        }
    }

    func busIndex(for id: UUID) -> Int? {
        if let cached = busIndexByID[id], cached < buses.count, buses[cached].id == id {
            return cached
        }
        if let found = buses.firstIndex(where: { $0.id == id }) {
            busIndexByID[id] = found
            return found
        }
        return nil
    }

    var dockedBusIndices: [Int] {
        var indices: [Int] = []
        indices.reserveCapacity(holdingBays.count)
        for bayID in holdingBays {
            if let id = bayID, let idx = busIndex(for: id) {
                indices.append(idx)
            }
        }
        return indices
    }

    func clearTransientFeedback() {
        hintedBusID = nil
        blockedBusID = nil
        blockerBusID = nil
        blockedBarrierID = nil
        blockedPhaseGateID = nil
        blockedPressureBridgeID = nil
        blockedLinkedGroupID = nil
        expiredBusID = nil
    }

    // MARK: - Level Loading

    public func loadLevel(_ levelNumber: Int, customSeed: UInt64? = nil) {
        let targetLevel = max(1, levelNumber)
        let allowedOverride = currentAllowedCapacitiesOverride
        if customSeed == nil,
           let cached = pregeneratedNextLevel,
           cached.levelNumber == targetLevel,
           cached.allowedCapacities == allowedOverride {
            self.currentLevelSeed = cached.seed
            self.pregeneratedNextLevel = nil
            applyGeneratedLevel(cached.level)
            return
        }

        let seedToUse = customSeed ?? UInt64.random(in: 1...UInt64.max)
        self.currentLevelSeed = seedToUse
        let generated = LevelGenerator.generate(
            levelNumber: targetLevel,
            customSeed: seedToUse,
            allowedCapacitiesOverride: allowedOverride
        )
        applyGeneratedLevel(generated)
    }

    func refreshStaticLotPadGeometry() {
        let baselineBuses = (initialGeneratedLevel?.buses ?? buses)
        let queuedBuses = (initialGeneratedLevel?.tunnels ?? tunnels).flatMap(\.queuedBuses)
        var seen = Set<GridCellBounds>()
        var bounds: [GridCellBounds] = []
        bounds.reserveCapacity(baselineBuses.count + queuedBuses.count)
        for bus in baselineBuses + queuedBuses {
            let entry = GridCellBounds(cells: bus.cells)
            if seen.insert(entry).inserted {
                bounds.append(entry)
            }
        }
        self.lotStallBounds = bounds
        self.lotStaticFeatureCoords = obstacles
            + tunnels.map(\.coord)
            + barriers.map(\.coord)
            + runways.flatMap(\.cells)
            + phaseGates.map(\.coord)
            + pressureBridges.flatMap { [$0.plateCoord, $0.bridgeCoord] }
    }

    /// Background next-level pregeneration is intentionally disabled on iOS/macOS to avoid
    /// burning solver CPU cores on high-complexity endgame levels (L200+) during active play.
    func scheduleNextLevelPregenerationIfNeeded() {
        pregenerationTask?.cancel()
        pregenerationTask = nil
        pregeneratedNextLevel = nil
    }

    public func applyGeneratedLevel(_ generated: GeneratedLevel) {
        cancelAllInFlightTasks()
        self.initialGeneratedLevel = generated
        self.levelConfig = generated.config
        var initialBuses = generated.buses
        var initialTunnels = generated.tunnels
        let bayCount: Int
        if isZenMode {
            clearMoveDeadlines(buses: &initialBuses, tunnels: &initialTunnels)
            bayCount = min(LevelConfig.maxExpandableBays, generated.config.holdingBayCount + 1)
        } else {
            bayCount = generated.config.holdingBayCount
        }
        self.buses = initialBuses
        self.rebuildBusIndex()
        self.obstacles = generated.obstacles
        self.tunnels = initialTunnels
        self.refreshMaxBusCellLengthInLevel()
        self.barriers = generated.barriers
        self.runways = generated.runways
        self.phaseGates = generated.phaseGates
        self.pressureBridges = generated.pressureBridges
        self.refreshStaticLotPadGeometry()
        self.holdingBays = Array(repeating: nil, count: bayCount)

        var rawQueues = normalizedTwoQueues(generated.queues)

        if !generated.circlePassengers.isEmpty {
            self.circlePassengers = generated.circlePassengers
            self.queues = rawQueues
        } else {
            // Fallback if a custom GeneratedLevel did not pre-populate `circlePassengers`
            var extractedCircle: [Passenger] = []
            for qIdx in rawQueues.indices {
                while extractedCircle.count < Self.revolvingCircleGroupCapacity && !rawQueues[qIdx].isEmpty {
                    var p = rawQueues[qIdx].removeFirst()
                    p.circleSlot = extractedCircle.count
                    extractedCircle.append(p)
                }
            }
            self.circlePassengers = extractedCircle
            self.queues = rawQueues
        }

        if generated.config.levelNumber >= 18 && self.holdingBays.count >= 3 {
            self.turboBayIndex = self.holdingBays.count >= 4 ? 2 : 1
            self.turboBayColor = nextTurboBayColor(excluding: nil)
        } else {
            self.turboBayIndex = nil
            self.turboBayColor = nil
        }

        self.solutionOrder = generated.solutionOrder
        self.status = .playing
        clearTransientFeedback()
        self.recentlySurfacedBusIDs = []
        self.recentlySpawnedTunnelIDs = []
        self.activeBoardingEvents = []
        self.activeBusTransits = []
        self.floatingCoinRewards = []
        self.undoStack.removeAll()
        self.totalPassengersInLevel = (self.circlePassengers.count + self.queues.reduce(0) { $0 + $1.count }) * LevelConfig.groupBatchSize
        self.totalBoardedPassengers = 0
        self.departedBusCount = 0
        self.isVIPAirliftModeActive = false
        self.comboStreak = 0
        self.departureChainCount = 0
        self.feverProgress = 0.0
        self.isFeverMode = false
        self.statusBannerMessage = nil
        self.isProcessingWave = false
        self.levelWinRewardClaimed = false
        self.boostersUsedInCurrentLevel = 0
        self.highestUnlockedLevel = max(highestUnlockedLevel, generated.config.levelNumber)

        revealEligibleMysteryBuses(vacatedCells: [])
        saveInitialLevelIfEnabled()
        saveProgress(immediate: !animationsEnabled)
        scheduleNextLevelPregenerationIfNeeded()
    }

    public func restartLevel() {
        if let initial = initialGeneratedLevel {
            applyGeneratedLevel(initial)
        } else {
            loadLevel(levelConfig.levelNumber, customSeed: currentLevelSeed)
        }
    }

    public func nextLevel() {
        claimLevelWinRewardsIfNeeded()
        loadLevel(levelConfig.levelNumber + 1)
    }

    public func previousLevel() {
        guard levelConfig.levelNumber > 1 else { return }
        loadLevel(levelConfig.levelNumber - 1)
    }

    // MARK: - Queries (Circle Drains First -> Left Queue -> Right Queue)

    /// True once all passengers in the central revolving circle have been loaded onto buses.
    public var isCircleDrained: Bool {
        circlePassengers.isEmpty
    }

    /// Returns `0` (Left Line) while Left Line still has passengers; once Left is drained, returns `1` (Right Line).
    public var activeLineIndex: Int {
        if !queues.isEmpty && !queues[0].isEmpty {
            return StationLineSide.left.rawValue
        }
        return StationLineSide.right.rawValue
    }

    public var activeLineSide: StationLineSide {
        activeLineIndex == 0 ? .left : .right
    }

    public var isLeftLineDrained: Bool {
        queues.first?.isEmpty ?? true
    }

    /// Returns the front passenger(s) of the currently active source (Circle first, then active Queue).
    public var frontFourPassengers: [Passenger] {
        if !circlePassengers.isEmpty {
            return Array(circlePassengers.prefix(LevelConfig.groupBatchSize))
        }
        let idx = activeLineIndex
        guard idx < queues.count else { return [] }
        return Array(queues[idx].prefix(LevelConfig.groupBatchSize))
    }

    /// The color of the front passenger currently ready to board (Circle first, then active Queue).
    public var activeFrontColor: PassengerColor? {
        frontFourPassengers.first?.color
    }

    public var canUndo: Bool {
        status != .won && !undoStack.isEmpty && (!isProcessingWave || status != .playing)
    }

    public var canAddExtraBay: Bool {
        holdingBays.count < LevelConfig.maxExpandableBays
    }

    public var remainingPassengersCount: Int {
        (circlePassengers.count + queues.reduce(0) { $0 + $1.count }) * LevelConfig.groupBatchSize
    }

    public var remainingBusesInLotCount: Int {
        lotBuses.count + tunnels.reduce(0) { $0 + $1.queuedBuses.count }
    }

    public func makeTelemetryContext() -> TelemetryGameContext {
        TelemetryGameContext(
            levelNumber: levelConfig.levelNumber,
            gridRows: levelConfig.gridRows,
            gridCols: levelConfig.gridCols,
            totalBuses: buses.count,
            lotBusCount: lotBuses.count,
            dockedBusCount: dockedBuses.count,
            remainingPassengers: remainingPassengersCount,
            isSoundEnabled: isSoundEnabled,
            isHapticsEnabled: isHapticsEnabled,
            isZenMode: isZenMode,
            isFeverMode: isFeverMode,
            hasRestrictedBoardingArc: levelConfig.hasRestrictedBoardingArc,
            boardingGateWindow: levelConfig.boardingGateWindow,
            busVisualStyle: busVisualStyle.rawValue
        )
    }

    public func bus(for id: UUID) -> Bus? {
        guard let idx = busIndex(for: id) else { return nil }
        return buses[idx]
    }

    public func canAffordOrUseBooster(_ booster: BoosterType) -> Bool {
        let count = boosterCounts[booster, default: 0]
        return count > 0 || coins >= booster.coinCost
    }

    func makeOccupancyIndex() -> LotOccupancyIndex {
        LotOccupancyIndex(
            rows: levelConfig.gridRows,
            cols: levelConfig.gridCols,
            buses: buses,
            obstacles: obstacles,
            tunnels: tunnels,
            barriers: barriers,
            phaseGates: phaseGates,
            pressureBridges: pressureBridges
        )
    }

    /// Inspects `bus`'s exit ray against active lot entities without repeating board arrays at every caller.
    func inspectExitRay(
        for bus: Bus,
        using occupancy: LotOccupancyIndex? = nil,
        ignoringBusIDs: Set<UUID> = []
    ) -> ExitRayInspection {
        (occupancy ?? makeOccupancyIndex()).inspectExitRay(
            for: bus,
            buses: buses,
            barriers: barriers,
            phaseGates: phaseGates,
            pressureBridges: pressureBridges,
            ignoringBusIDs: ignoringBusIDs
        )
    }

    /// True when at least one surface `.inLot` bus currently holds `bridge.plateCoord` down.
    /// Reads `lotBuses` so boarding-only updates on docked buses never invalidate `ParkingLotGridView`.
    public func isPressureBridgeOpen(_ bridge: PressureBridge) -> Bool {
        LotGameplayRules.isPressureBridgeOpen(bridge, buses: lotBuses)
    }

    /// Returns the first closed Color-Keyed Barrier along `bus`'s straight-line exit path before hitting
    /// any surface bus, obstacle, tunnel, or grid edge.
    public func blockingBarrier(for bus: Bus) -> ColorBarrier? {
        inspectExitRay(for: bus).blockingBarrier
    }

    /// Checks whether a bus in the parking lot has a clear straight-line path to exit.
    public func checkExitPath(for bus: Bus) -> (canExit: Bool, blocker: Bus?) {
        let result = inspectExitRay(for: bus)
        return (result.canExit, result.blockerBus)
    }

    // MARK: - Player Actions

    /// Handles tapping a bus in the parking lot.
    @discardableResult
    public func tapBus(_ busID: UUID) -> Bool {
        guard status == .playing else { return false }
        guard let busIdx = busIndex(for: busID),
              buses[busIdx].state == .inLot else {
            return false
        }

        let targetBus = buses[busIdx]
        let wasVIPMode = isVIPAirliftModeActive

        // Underground deck check: underground buses cannot be dispatched (even in VIP mode) until uncovered!
        if targetBus.layer > 0 {
            let inspection = inspectExitRay(for: targetBus)
            showBanner("Underground bus — clear surface buses above first!")
            triggerBlockedFeedback(busID: targetBus.id, blockerID: inspection.blockerBus?.id)
            return false
        }

        // Linked Tandem Pair dispatch (normal mode only; VIP Airlift breaks the link and airlifts just the tapped bus)
        if !wasVIPMode,
           let groupID = targetBus.linkedGroupID,
           let partnerIdx = buses.firstIndex(where: {
               $0.state == .inLot && $0.layer == 0 && $0.id != targetBus.id && $0.linkedGroupID == groupID
           }) {
            let partnerBus = buses[partnerIdx]

            if targetBus.isLocked || partnerBus.isLocked {
                let remaining = max(targetBus.lockRemaining, partnerBus.lockRemaining)
                showBanner("🔒 Locked! Dispatch \(remaining) more bus\(remaining == 1 ? "" : "es") first.")
                flashBlockedLinkedGroup(groupID)
                triggerBlockedFeedback(busID: targetBus.id, blockerID: nil)
                return false
            }

            if let req = targetBus.requiredUnlockColor ?? partnerBus.requiredUnlockColor {
                showBanner("🔑 Depart a full \(req.displayName) bus to unlock this coach!")
                flashBlockedLinkedGroup(groupID)
                triggerBlockedFeedback(busID: targetBus.id, blockerID: nil)
                return false
            }

            let pairIDs: Set<UUID> = [targetBus.id, partnerBus.id]
            let occupancy = makeOccupancyIndex()
            let targetInspection = inspectExitRay(for: targetBus, using: occupancy, ignoringBusIDs: pairIDs)
            let partnerInspection = inspectExitRay(for: partnerBus, using: occupancy, ignoringBusIDs: pairIDs)
            if !targetInspection.canExit || !partnerInspection.canExit {
                if let barrier = targetInspection.blockingBarrier ?? partnerInspection.blockingBarrier {
                    flashBlockedBarrier(barrier.id)
                }
                if let gate = targetInspection.blockingPhaseGate ?? partnerInspection.blockingPhaseGate {
                    flashBlockedPhaseGate(gate.id)
                }
                if let bridge = targetInspection.blockingPressureBridge ?? partnerInspection.blockingPressureBridge {
                    flashBlockedPressureBridge(bridge.id)
                }
                flashBlockedLinkedGroup(groupID)
                showBanner("Clear BOTH exit paths for Tandem Pair!")
                triggerBlockedFeedback(
                    busID: targetBus.id,
                    blockerID: targetInspection.blockerBus?.id ?? partnerInspection.blockerBus?.id
                )
                return false
            }

            let emptyRegularBays = (1..<holdingBays.count).filter { holdingBays[$0] == nil }
            guard emptyRegularBays.count >= 2 else {
                flashBlockedLinkedGroup(groupID)
                showBanner("Tandem Pair needs 2 open bays!")
                triggerBlockedFeedback(busID: targetBus.id, blockerID: nil)
                return false
            }

            commitBusDispatches(
                [
                    (busIdx: busIdx, bayIndex: emptyRegularBays[0], isVIP: false, tickVIPRider: true),
                    (busIdx: partnerIdx, bayIndex: emptyRegularBays[1], isVIP: false, tickVIPRider: false)
                ],
                vacatedCells: targetBus.cells + partnerBus.cells,
                showUrgentWarning: true
            )
            return true
        }

        if !wasVIPMode {
            if targetBus.isLocked {
                showBanner("🔒 Locked! Dispatch \(targetBus.lockRemaining) more bus\(targetBus.lockRemaining == 1 ? "" : "es") first.")
                triggerBlockedFeedback(busID: targetBus.id, blockerID: nil)
                return false
            }

            if let req = targetBus.requiredUnlockColor {
                showBanner("🔑 Depart a full \(req.displayName) bus to unlock this coach!")
                triggerBlockedFeedback(busID: targetBus.id, blockerID: nil)
                return false
            }

            let inspection = inspectExitRay(for: targetBus)
            if !inspection.canExit {
                if let barrier = inspection.blockingBarrier {
                    flashBlockedBarrier(barrier.id)
                    showBanner("Depart a full \(barrier.color.displayName) bus to open gate!")
                    triggerBlockedFeedback(busID: targetBus.id, blockerID: nil)
                    return false
                }
                if let gate = inspection.blockingPhaseGate {
                    flashBlockedPhaseGate(gate.id)
                    showBanner("Phase Gate is RED — dispatch another bus first to flip it GREEN!")
                    triggerBlockedFeedback(busID: targetBus.id, blockerID: nil)
                    return false
                }
                if let bridge = inspection.blockingPressureBridge {
                    flashBlockedPressureBridge(bridge.id)
                    showBanner("Bridge retracted — keep a bus on its pressure plate first (or use VIP / Tow Back)!")
                    triggerBlockedFeedback(busID: targetBus.id, blockerID: nil)
                    return false
                }
                if inspection.blockerBus == nil {
                    showBanner("🌿 Path blocked by planter!")
                } else {
                    showBanner("🚧 Path blocked! Clear the blocking bus first.")
                }
                triggerBlockedFeedback(busID: targetBus.id, blockerID: inspection.blockerBus?.id)
                return false
            }
        }

        let freeBayIndex: Int
        if wasVIPMode {
            guard holdingBays.indices.contains(0), holdingBays[0] == nil else {
                showBanner("⚠️ The VIP parking spot is already occupied!")
                triggerBlockedFeedback(busID: targetBus.id, blockerID: nil)
                return false
            }
            freeBayIndex = 0
        } else {
            // Normal bus taps only park in regular bays (indices 1..<holdingBays.count); index 0 is reserved for the VIP boost!
            guard let regularIndex = (1..<holdingBays.count).first(where: { holdingBays[$0] == nil }) else {
                showBanner("⚠️ All regular parking bays are occupied! Select VIP or +1 Bay.")
                triggerBlockedFeedback(busID: targetBus.id, blockerID: nil)
                return false
            }
            freeBayIndex = regularIndex
        }

        if wasVIPMode {
            _ = consumeBoosterChargeOrCoins(.vipAirlift)
            isVIPAirliftModeActive = false
            if targetBus.isUnassignedWildcard {
                showBanner("🌟 VIP Airlift parked the VIP Charter shuttle in the VIP spot!")
            } else {
                showBanner("🌟 VIP Airlift parked the \(targetBus.color.displayName) bus in the VIP spot!")
            }
        }

        commitBusDispatches(
            [(busIdx: busIdx, bayIndex: freeBayIndex, isVIP: wasVIPMode, tickVIPRider: true)],
            vacatedCells: targetBus.cells,
            showUrgentWarning: !wasVIPMode
        )
        return true
    }

    private func commitBusDispatches(
        _ dispatches: [(busIdx: Int, bayIndex: Int, isVIP: Bool, tickVIPRider: Bool)],
        vacatedCells: [GridCoord],
        showUrgentWarning: Bool
    ) {
        saveUndoSnapshot()
        clearTransientFeedback()

        var dispatchedSnapshots: [(bus: Bus, bayIndex: Int, isVIP: Bool, tickVIPRider: Bool)] = []
        dispatchedSnapshots.reserveCapacity(dispatches.count)
        var brokenGroupIDs: Set<UUID> = []

        let hasChameleonDispatch = dispatches.contains { buses[$0.busIdx].isChameleon }
        let orderIndexByID = hasChameleonDispatch
            ? Dictionary(uniqueKeysWithValues: solutionOrder.enumerated().map { ($1, $0) })
            : [:]

        for item in dispatches {
            if let groupID = buses[item.busIdx].linkedGroupID {
                brokenGroupIDs.insert(groupID)
            }
            if buses[item.busIdx].isChameleon {
                LotGameplayRules.lockChameleonOnDispatch(
                    busIndex: item.busIdx,
                    buses: &buses,
                    circlePassengers: &circlePassengers,
                    queues: &queues,
                    orderIndexByID: orderIndexByID
                )
            }
            buses[item.busIdx].linkedGroupID = nil
            buses[item.busIdx].isMystery = false
            buses[item.busIdx].lockRemaining = 0
            buses[item.busIdx].requiredUnlockColor = nil
            buses[item.busIdx].moveDeadline = nil
            let dispatchedBus = buses[item.busIdx]
            holdingBays[item.bayIndex] = dispatchedBus.id
            buses[item.busIdx].state = animationsEnabled ? .drivingToBay(bayIndex: item.bayIndex) : .inBay(bayIndex: item.bayIndex)
            dispatchedSnapshots.append((dispatchedBus, item.bayIndex, item.isVIP, item.tickVIPRider))
        }

        // If airlifting (or dispatching an orphaned) linked bus, break the link across the pair after snapshotting for Undo
        if !brokenGroupIDs.isEmpty {
            for idx in buses.indices {
                if let groupID = buses[idx].linkedGroupID, brokenGroupIDs.contains(groupID) {
                    buses[idx].linkedGroupID = nil
                }
            }
        }

        decrementLocksInLot()
        let expiredID = isZenMode ? nil : decrementMoveDeadlinesInLot()
        promoteUncoveredUndergroundBuses()
        spawnReadyTunnelBuses()
        togglePhaseGates()
        advanceChameleonBuses()
        advanceMovingRunways()
        revealEligibleMysteryBuses(vacatedCells: vacatedCells)
        if animationsEnabled {
            TactileFeedbackEngine.shared.playBusTap()
        }

        if let expiredID {
            cancelAllInFlightTasks()
            _ = LotGameplayRules.normalizeInFlightStates(buses: &buses, holdingBays: &holdingBays)
            expiredBusID = expiredID
            if animationsEnabled {
                TactileFeedbackEngine.shared.playLevelLose()
            }
            status = .lost(
                reason: .countdownExpired,
                message: "⏱ A rush-hour countdown bus hit 0! Dispatch countdown buses before their timer expires."
            )
            saveProgress(immediate: true)
            return
        }

        if showUrgentWarning,
           let minDeadline = buses.filter({ $0.state == .inLot }).compactMap(\.moveDeadline).min(),
           minDeadline > 0 && minDeadline <= 3 {
            showBanner("⏱ Hurry! Countdown bus has \(minDeadline) move\(minDeadline == 1 ? "" : "s") left!")
        }

        if !animationsEnabled {
            for item in dispatches {
                applyTurboBayBonusIfEligible(for: buses[item.busIdx], inBay: item.bayIndex)
            }
        }
        refreshTurboBayColorIfStale()

        saveProgress()

        if animationsEnabled {
            for item in dispatchedSnapshots {
                scheduleBusTransit(for: item.bus, toBay: item.bayIndex, isVIP: item.isVIP, tickVIPRider: item.tickVIPRider)
            }
        } else {
            resolveAllBoardingWavesSynchronously(decrementVIPRidersAfterTurn: true)
        }
    }

    private func scheduleBusTransit(for bus: Bus, toBay bayIndex: Int, isVIP: Bool, tickVIPRider: Bool) {
        let transitDuration = isVIP ? 0.42 : 0.38
        let transit = ActiveBusTransit(
            busID: bus.id,
            color: bus.color,
            secondaryColor: bus.secondaryColor,
            capacity: bus.capacity,
            direction: bus.direction,
            cells: bus.cells,
            targetBayIndex: bayIndex,
            isVIP: isVIP,
            isWildcard: bus.isUnassignedWildcard,
            duration: transitDuration
        )
        activeBusTransits.append(transit)
        let gen = sessionGenerationID
        let transitBusID = bus.id
        transitTasks[transitBusID]?.cancel()
        transitTasks[transitBusID] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(transitDuration * 1_000_000_000))
            guard let self, !Task.isCancelled, self.sessionGenerationID == gen else { return }
            self.transitTasks.removeValue(forKey: transitBusID)
            self.activeBusTransits.removeAll { $0.id == transit.id }
            if let idx = self.busIndex(for: transitBusID),
               case .drivingToBay(let bayIdx) = self.buses[idx].state {
                self.buses[idx].state = .inBay(bayIndex: bayIdx)
                self.applyTurboBayBonusIfEligible(for: self.buses[idx], inBay: bayIdx)
                self.refreshTurboBayColorIfStale()
            }
            guard self.status == .playing else { return }
            if tickVIPRider {
                self.pendingVIPRiderTicks += 1
            }
            self.scheduleBoardingWaves()
        }
    }

    /// Flashes a closed Color-Keyed Barrier and explains how to unlock it when the player taps the gate tile directly.
    public func tapBarrier(_ barrierID: UUID) {
        guard status == .playing,
              let barrier = barriers.first(where: { $0.id == barrierID && !$0.isOpen }) else {
            return
        }
        flashBlockedBarrier(barrier.id)
        showBanner("Depart a full \(barrier.color.displayName) bus to open this gate!")
    }

    /// Explains how a Moving Runway works when the player taps a runway track tile directly.
    public func tapRunway(_ runwayID: UUID) {
        guard status == .playing,
              runways.contains(where: { $0.id == runwayID }) else {
            return
        }
        if animationsEnabled {
            TactileFeedbackEngine.shared.playBusTap()
        }
        showBanner("Moving Runway — buses on this track shift 1 tile after every move!")
    }

    /// Explains how an Alternating Phase Gate works when tapped directly.
    public func tapPhaseGate(_ gateID: UUID) {
        guard status == .playing,
              let gate = phaseGates.first(where: { $0.id == gateID }) else {
            return
        }
        if !gate.isOpen {
            flashBlockedPhaseGate(gate.id)
            showBanner("Phase Gate is RED — dispatch any other bus to flip it GREEN!")
        } else {
            if animationsEnabled {
                TactileFeedbackEngine.shared.playBusTap()
            }
            showBanner("Phase Gate is GREEN — passable now, flips RED after your next move!")
        }
    }

    /// Explains how a Pressure-Plate Bridge works when tapped directly.
    public func tapPressureBridge(_ bridgeID: UUID) {
        guard status == .playing,
              let bridge = pressureBridges.first(where: { $0.id == bridgeID }) else {
            return
        }
        if isPressureBridgeOpen(bridge) {
            if animationsEnabled {
                TactileFeedbackEngine.shared.playBusTap()
            }
            showBanner("\(bridge.color.displayName) Bridge is OPEN while a bus rests on its linked plate!")
        } else {
            flashBlockedPressureBridge(bridge.id)
            showBanner("\(bridge.color.displayName) Bridge retracted — dispatch buses crossing it BEFORE clearing its plate!")
        }
    }

    /// Explains the active Level 50+ Rotating Mutator when the player taps the mutator chip.
    public func tapMutatorBadge() {
        guard status == .playing, let mutator = levelConfig.levelMutator else { return }
        if animationsEnabled {
            TactileFeedbackEngine.shared.playBusTap()
        }
        showBanner("⚡ \(mutator.title) — \(mutator.summary)")
    }

    // MARK: - Lot State Helpers

    func togglePhaseGates() {
        guard !phaseGates.isEmpty else { return }
        if animationsEnabled {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                LotGameplayRules.togglePhaseGates(&phaseGates)
            }
        } else {
            LotGameplayRules.togglePhaseGates(&phaseGates)
        }
    }

    func advanceChameleonBuses() {
        guard buses.contains(where: { $0.state == .inLot && $0.isChameleon }) else { return }
        if animationsEnabled {
            withAnimation(.easeInOut(duration: 0.22)) {
                LotGameplayRules.advanceChameleonBuses(&buses)
            }
        } else {
            LotGameplayRules.advanceChameleonBuses(&buses)
        }
    }

    func advanceMovingRunways() {
        guard !runways.isEmpty else { return }
        if animationsEnabled {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                _ = LotGameplayRules.advanceMovingRunways(
                    runways: &runways,
                    buses: &buses,
                    obstacles: obstacles,
                    tunnels: tunnels,
                    barriers: barriers,
                    phaseGates: phaseGates,
                    pressureBridges: pressureBridges
                )
            }
        } else {
            _ = LotGameplayRules.advanceMovingRunways(
                runways: &runways,
                buses: &buses,
                obstacles: obstacles,
                tunnels: tunnels,
                barriers: barriers,
                phaseGates: phaseGates,
                pressureBridges: pressureBridges
            )
        }
    }

    func promoteUncoveredUndergroundBuses() {
        let surfacedIDs = LotGameplayRules.promoteUncoveredUndergroundBuses(buses: &buses)
        guard !surfacedIDs.isEmpty else { return }
        recentlySurfacedBusIDs.formUnion(surfacedIDs)
        if animationsEnabled {
            TactileFeedbackEngine.shared.playBusTap()
            scheduleAfter(seconds: 0.45) { vm in
                vm.recentlySurfacedBusIDs.subtract(surfacedIDs)
            }
        }
    }

    func spawnReadyTunnelBuses() {
        let spawnedTunnelIDs = LotGameplayRules.spawnReadyTunnelBuses(
            buses: &buses,
            tunnels: &tunnels,
            surfaceOnlyOverlapCheck: true
        )
        guard !spawnedTunnelIDs.isEmpty else { return }
        rebuildBusIndex()
        recentlySpawnedTunnelIDs.formUnion(spawnedTunnelIDs)
        revealEligibleMysteryBuses(vacatedCells: [])
        scheduleAfter(seconds: 0.45) { vm in
            vm.recentlySpawnedTunnelIDs.subtract(spawnedTunnelIDs)
        }
    }

    func revealEligibleMysteryBuses(vacatedCells: [GridCoord]) {
        guard buses.contains(where: { $0.state == .inLot && $0.isMystery }) else { return }
        let occupancy = makeOccupancyIndex()
        for idx in buses.indices where buses[idx].state == .inLot && buses[idx].isMystery {
            let isAdjacentToVacated = buses[idx].cells.contains { busCell in
                vacatedCells.contains { busCell.isOrthogonallyAdjacent(to: $0) }
            }
            let hasOpenExit = inspectExitRay(for: buses[idx], using: occupancy).canExit
            if isAdjacentToVacated || hasOpenExit {
                buses[idx].isMystery = false
            }
        }
    }

    func clearMoveDeadlines(buses: inout [Bus], tunnels: inout [GarageTunnel]) {
        for idx in buses.indices {
            buses[idx].moveDeadline = nil
        }
        for tIdx in tunnels.indices {
            for bIdx in tunnels[tIdx].queuedBuses.indices {
                tunnels[tIdx].queuedBuses[bIdx].moveDeadline = nil
            }
        }
    }

    func normalizedTwoQueues(_ raw: [[Passenger]]) -> [[Passenger]] {
        raw.count >= 2
            ? Array(raw.prefix(2))
            : Array((raw + [[], []]).prefix(2))
    }

    func claimLevelWinRewardsIfNeeded() {
        guard !levelWinRewardClaimed else { return }
        coins += 80
        if levelConfig.levelNumber % 2 == 0 {
            boosterCounts[.sortQueues, default: 0] += 1
            boosterCounts[.vipAirlift, default: 0] += 1
        }
        levelWinRewardClaimed = true
    }
}
