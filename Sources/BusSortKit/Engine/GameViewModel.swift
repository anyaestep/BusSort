import Foundation
import SwiftUI
import Combine
import AVFoundation
#if os(iOS)
import UIKit
#endif

/// Procedural pentatonic marimba sound + iPhone Taptic Engine feedback engine (zero external assets).
/// Respects iOS silent switch via `.ambient` audio session and mixes cleanly with user music.
@MainActor
public final class TactileFeedbackEngine {
    public static let shared = TactileFeedbackEngine()

    public var isEnabled: Bool = true

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let sampleRate: Double = 44_100
    private var isPlayerAttached = false
    private var isEngineStarted = false
    private var format: AVAudioFormat?

    // Warm C-major pentatonic marimba scale across 2 octaves
    private let pentatonicHz: [Double] = [
        523.25, 587.33, 659.25, 783.99, 880.00,
        1046.50, 1174.66, 1318.51, 1567.98, 1760.00
    ]

    #if os(iOS)
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let notificationHaptic = UINotificationFeedbackGenerator()
    #endif

    private init() {}

    private func ensureAudioReady() {
        guard !isEngineStarted else { return }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }
        self.format = fmt
        if !isPlayerAttached {
            engine.attach(playerNode)
            engine.connect(playerNode, to: engine.mainMixerNode, format: fmt)
            engine.mainMixerNode.outputVolume = 0.35
            isPlayerAttached = true
        }
        do {
            try engine.start()
            playerNode.play()
            isEngineStarted = true
        } catch {
            isEngineStarted = false
        }
    }

    private func playTone(frequencies: [Double], duration: Double, amplitude: Float = 0.22, harmonicMix: Double = 0.18) {
        guard isEnabled else { return }
        ensureAudioReady()
        guard isEngineStarted, let fmt = format else { return }

        let frameCount = AVAudioFrameCount(max(64, Int(sampleRate * duration)))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: frameCount) else { return }
        buffer.frameLength = frameCount
        guard let channel = buffer.floatChannelData?[0] else { return }

        let norm = 1.0 / Double(max(1, frequencies.count))
        for i in 0..<Int(frameCount) {
            let t = Double(i) / sampleRate
            // Fast 4ms wooden attack + warm exponential marimba decay
            let attack = min(1.0, t / 0.004)
            let decay = exp(-t * (6.5 / max(0.06, duration)))
            let env = attack * decay

            var sample = 0.0
            for hz in frequencies {
                let fund = sin(2.0 * .pi * hz * t)
                let overtone = sin(2.0 * .pi * (hz * 2.0) * t) * harmonicMix * exp(-t * 18.0)
                sample += (fund + overtone) * norm
            }
            channel[i] = Float(sample * env) * amplitude
        }

        playerNode.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
    }

    public func playBusTap() {
        #if os(iOS)
        lightImpact.impactOccurred(intensity: 0.75)
        #endif
        playTone(frequencies: [392.0, 523.25], duration: 0.075, amplitude: 0.16, harmonicMix: 0.12)
    }

    public func playPassengerBoard(stepIndex: Int) {
        #if os(iOS)
        lightImpact.impactOccurred(intensity: 0.45)
        #endif
        let idx = min(pentatonicHz.count - 1, max(0, stepIndex))
        playTone(frequencies: [pentatonicHz[idx]], duration: 0.13, amplitude: 0.20, harmonicMix: 0.22)
    }

    public func playBusDepart() {
        #if os(iOS)
        notificationHaptic.notificationOccurred(.success)
        #endif
        playTone(frequencies: [523.25, 659.25, 783.99], duration: 0.28, amplitude: 0.24, harmonicMix: 0.15)
    }

    public func playBlocked() {
        #if os(iOS)
        notificationHaptic.notificationOccurred(.warning)
        #endif
        playTone(frequencies: [145.0, 118.0], duration: 0.11, amplitude: 0.22, harmonicMix: 0.08)
    }

    public func playBooster() {
        #if os(iOS)
        mediumImpact.impactOccurred(intensity: 0.85)
        #endif
        playTone(frequencies: [659.25, 987.77], duration: 0.20, amplitude: 0.20, harmonicMix: 0.20)
    }

    public func playLevelWin() {
        #if os(iOS)
        notificationHaptic.notificationOccurred(.success)
        #endif
        let notes: [Double] = [523.25, 659.25, 783.99, 1046.50]
        for (i, hz) in notes.enumerated() {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(i) * 95_000_000)
                self.playTone(frequencies: [hz, hz * 1.5], duration: 0.34, amplitude: 0.22, harmonicMix: 0.18)
            }
        }
    }

    public func playLevelLose() {
        #if os(iOS)
        notificationHaptic.notificationOccurred(.error)
        #endif
        playTone(frequencies: [293.66, 261.63], duration: 0.32, amplitude: 0.18, harmonicMix: 0.08)
    }
}

/// Structured reason why a level ended in a loss so the UI and rescue logic handle each case accurately.
public enum LossReason: Equatable, Sendable {
    case holdingBaysFull
    case countdownExpired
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
        self.turboBayIndex = turboBayIndex
        self.turboBayColor = turboBayColor
    }
}

/// Main observable controller managing the Anya's Bus Sorting game loop:
/// - 15x12 parking lot grid
/// - Strict Boarding Order:
///   1) Central 24-passenger Circle loads FIRST until empty
///   2) Left Queue (`queues[0]`) loads SECOND until empty
///   3) Right Queue (`queues[1]`) loads THIRD until empty
@MainActor
public final class GameViewModel: ObservableObject {

    // MARK: - Published State

    @Published public private(set) var levelConfig: LevelConfig
    @Published public private(set) var buses: [Bus] = []
    @Published public private(set) var holdingBays: [UUID?] = []
    /// 24 passengers inside the central revolving circle (loaded FIRST before either side queue!).
    @Published public private(set) var circlePassengers: [Passenger] = []
    /// 2 Passenger Side Queues: `queues[0]` = Left Queue (loads after circle is empty), `queues[1]` = Right Queue (loads after Left Queue is empty).
    @Published public private(set) var queues: [[Passenger]] = [[], []]
    @Published public private(set) var status: GameStatus = .playing

    // MARK: - Bus Traffic Fever Economy & Combo State (100% Ad-Free)

    @Published public private(set) var coins: Int = 250
    @Published public private(set) var boosterCounts: [BoosterType: Int] = [
        .undoTow: 2,
        .vipAirlift: 2,
        .sortQueues: 2,
        .extraBay: 3
    ]
    @Published public private(set) var isVIPAirliftModeActive: Bool = false
    @Published public private(set) var comboStreak: Int = 0
    @Published public private(set) var departureChainCount: Int = 0
    @Published public private(set) var feverProgress: Double = 0.0
    @Published public private(set) var isFeverMode: Bool = false
    @Published public private(set) var statusBannerMessage: String?

    /// Visual feedback states
    @Published public private(set) var blockedBusID: UUID?
    @Published public private(set) var blockerBusID: UUID?
    @Published public private(set) var hintedBusID: UUID?
    @Published public private(set) var expiredBusID: UUID?
    @Published public private(set) var activeBoardingEvents: [BoardingAnimationEvent] = []
    @Published public private(set) var activeBusTransits: [ActiveBusTransit] = []
    @Published public private(set) var floatingCoinRewards: [FloatingCoinReward] = []
    @Published public var isZenMode: Bool = false
    @Published public private(set) var totalPassengersInLevel: Int = 0
    @Published public private(set) var totalBoardedPassengers: Int = 0
    @Published public private(set) var departedBusCount: Int = 0
    @Published public private(set) var highestUnlockedLevel: Int = 1
    @Published public private(set) var completedLevels: Set<Int> = []
    @Published public private(set) var levelStars: [Int: Int] = [:]
    @Published public private(set) var boostersUsedInCurrentLevel: Int = 0
    @Published public private(set) var lastEarnedStars: Int = 3
    @Published public var isSoundEnabled: Bool = true {
        didSet {
            TactileFeedbackEngine.shared.isEnabled = isSoundEnabled
            if isInitialized {
                saveProgress()
            }
        }
    }
    @Published public var busVisualStyle: BusVisualStyle = .clayExtruded {
        didSet {
            if isInitialized {
                saveProgress()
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
        let emptyCount = regular.filter { $0 == nil }.count
        return emptyCount == 1
    }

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
            for idx in buses.indices {
                buses[idx].moveDeadline = nil
            }
            for tIdx in tunnels.indices {
                for bIdx in tunnels[tIdx].queuedBuses.indices {
                    tunnels[tIdx].queuedBuses[bIdx].moveDeadline = nil
                }
            }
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
        saveProgress()
    }

    @Published public private(set) var obstacles: [GridCoord] = []
    @Published public private(set) var tunnels: [GarageTunnel] = []
    @Published public private(set) var barriers: [ColorBarrier] = []
    @Published public private(set) var turboBayIndex: Int? = nil
    @Published public private(set) var turboBayColor: PassengerColor? = nil
    @Published public private(set) var blockedBarrierID: UUID? = nil
    @Published public private(set) var blockedLinkedGroupID: UUID? = nil
    @Published public private(set) var recentlySurfacedBusIDs: Set<UUID> = []
    @Published public private(set) var recentlySpawnedTunnelIDs: Set<UUID> = []

    /// Optional custom capacity filter
    @Published public var customCapacityFilter: Set<Int> = Set(Bus.allValidCapacities) {
        didSet {
            if isInitialized {
                saveProgress()
            }
        }
    }

    private var solutionOrder: [UUID] = []
    private var currentLevelSeed: UInt64 = 1
    private var initialGeneratedLevel: GeneratedLevel?
    private var undoStack: [GameSnapshot] = []
    @Published public private(set) var isProcessingWave: Bool = false
    private var needsAdditionalBoardingPass: Bool = false
    private var pendingVIPRiderTicks: Int = 0
    private var boardingTask: Task<Void, Never>?
    private var transitTasks: [UUID: Task<Void, Never>] = [:]
    private var sessionGenerationID: UUID = UUID()
    private var isInitialized: Bool = false
    private var levelWinRewardClaimed: Bool = false
    public var animationsEnabled: Bool = true
    public let persistenceEnabled: Bool
    private let storageKey: String
    private let storageDefaults: UserDefaults

    private func cancelAllInFlightTasks() {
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
            self.isZenMode = saved.isZenMode
            self.busVisualStyle = saved.busVisualStyle ?? .clayExtruded
            TactileFeedbackEngine.shared.isEnabled = self.isSoundEnabled
            var validFilter = Set(saved.customCapacityFilter.map(Bus.normalizeCapacity))
            // Migrate pre-XL saves (`[3, 9, 18]`) so the new 27-seat XL bus is enabled automatically!
            if validFilter == Set([3, 9, 18]) {
                validFilter.insert(27)
            }
            if !validFilter.isEmpty {
                self.customCapacityFilter = validFilter
            }

            if let requestedLevel = levelNumber {
                loadLevel(requestedLevel)
            } else if let active = saved.activeLevel {
                restoreActiveLevel(active)
            } else {
                loadLevel(saved.currentLevel)
            }
        } else {
            loadLevel(levelNumber ?? 1)
        }

        self.isInitialized = true
        saveProgress()
    }

    // MARK: - Progress Persistence

    public func saveProgress() {
        guard persistenceEnabled else { return }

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
            var extraDeparted = 0
            for idx in normalizedBuses.indices {
                switch normalizedBuses[idx].state {
                case .departing(let bayIdx):
                    normalizedBuses[idx].state = .departed
                    extraDeparted += 1
                    if bayIdx >= 0 && bayIdx < normalizedBays.count && normalizedBays[bayIdx] == normalizedBuses[idx].id {
                        normalizedBays[bayIdx] = nil
                    }
                case .drivingToBay(let bayIdx):
                    normalizedBuses[idx].state = .inBay(bayIndex: bayIdx)
                    if bayIdx >= 0 && bayIdx < normalizedBays.count {
                        normalizedBays[bayIdx] = normalizedBuses[idx].id
                    }
                default:
                    break
                }
            }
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
                    initialLevel: initialGeneratedLevel
                )
            }
        }

        let progress = SavedGameProgress(
            currentLevel: savedCurrentLevel,
            highestUnlockedLevel: max(highestUnlockedLevel, savedCurrentLevel),
            completedLevels: completedLevels,
            levelStars: levelStars,
            isSoundEnabled: isSoundEnabled,
            isZenMode: isZenMode,
            coins: coins,
            boosterCounts: rawBoosters,
            customCapacityFilter: Array(customCapacityFilter).sorted(),
            activeLevel: activeSnapshot,
            busVisualStyle: busVisualStyle
        )
        GameProgressStore.save(progress, key: storageKey, defaults: storageDefaults)
    }

    private func restoreActiveLevel(_ active: SavedActiveLevelState) {
        cancelAllInFlightTasks()
        self.levelConfig = active.config
        self.currentLevelSeed = active.seed
        self.initialGeneratedLevel = active.initialLevel
        var restoredBuses = active.buses
        var restoredBays = active.holdingBays
        var extraDeparted = 0
        for idx in restoredBuses.indices {
            switch restoredBuses[idx].state {
            case .departing(let bayIdx):
                restoredBuses[idx].state = .departed
                extraDeparted += 1
                if bayIdx >= 0 && bayIdx < restoredBays.count && restoredBays[bayIdx] == restoredBuses[idx].id {
                    restoredBays[bayIdx] = nil
                }
            case .drivingToBay(let bayIdx):
                restoredBuses[idx].state = .inBay(bayIndex: bayIdx)
                if bayIdx >= 0 && bayIdx < restoredBays.count {
                    restoredBays[bayIdx] = restoredBuses[idx].id
                }
            default:
                break
            }
        }
        self.buses = restoredBuses
        self.obstacles = active.obstacles ?? []
        var restoredTunnels = active.tunnels ?? []
        self.barriers = active.barriers ?? []
        self.holdingBays = restoredBays
        if isZenMode {
            for idx in self.buses.indices {
                self.buses[idx].moveDeadline = nil
            }
            for tIdx in restoredTunnels.indices {
                for bIdx in restoredTunnels[tIdx].queuedBuses.indices {
                    restoredTunnels[tIdx].queuedBuses[bIdx].moveDeadline = nil
                }
            }
            let targetBayCount = min(LevelConfig.maxExpandableBays, active.config.holdingBayCount + 1)
            while self.holdingBays.count < targetBayCount {
                self.holdingBays.append(nil)
            }
        }
        self.tunnels = restoredTunnels
        if let savedTurboIdx = active.turboBayIndex, savedTurboIdx > 0, savedTurboIdx < self.holdingBays.count {
            self.turboBayIndex = savedTurboIdx
            self.turboBayColor = active.turboBayColor
        } else {
            self.turboBayIndex = nil
            self.turboBayColor = nil
        }
        self.circlePassengers = active.circlePassengers
        self.queues = active.queues.count >= 2
            ? Array(active.queues.prefix(2))
            : (active.queues + [[], []]).prefix(2).map { $0 }
        self.solutionOrder = active.solutionOrder
        self.totalPassengersInLevel = active.totalPassengersInLevel
        self.totalBoardedPassengers = active.totalBoardedPassengers
        self.departedBusCount = active.departedBusCount + extraDeparted
        self.boostersUsedInCurrentLevel = active.boostersUsedInCurrentLevel ?? 0
        self.status = .playing
        self.blockedBusID = nil
        self.blockerBusID = nil
        self.blockedBarrierID = nil
        self.blockedLinkedGroupID = nil
        self.recentlySurfacedBusIDs = []
        self.recentlySpawnedTunnelIDs = []
        self.hintedBusID = nil
        self.expiredBusID = nil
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
                if self.queues.isEmpty {
                    self.queues = [overflow, []]
                } else {
                    self.queues[0].insert(contentsOf: overflow, at: 0)
                }
            }
        }
        // Top up any open carousel slots and evaluate/board so restored boards never softlock!
        _ = refillOpenCircleSlotsFromActiveQueue()
        if animationsEnabled {
            evaluateWinOrLossState()
            if status == .playing {
                scheduleBoardingWaves()
            }
        } else {
            resolveAllBoardingWavesSynchronously()
        }
    }

    public func resetAllProgress() {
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

    // MARK: - Level Loading

    public func loadLevel(_ levelNumber: Int, customSeed: UInt64? = nil) {
        let seedToUse = customSeed ?? UInt64.random(in: 1...UInt64.max)
        self.currentLevelSeed = seedToUse
        let hasCustomFilter = !customCapacityFilter.isEmpty && customCapacityFilter.count < Bus.allValidCapacities.count
        let allowedOverride = hasCustomFilter ? Array(customCapacityFilter).sorted() : nil
        let generated = LevelGenerator.generate(
            levelNumber: max(1, levelNumber),
            customSeed: seedToUse,
            allowedCapacitiesOverride: allowedOverride
        )
        applyGeneratedLevel(generated)
    }

    public func applyGeneratedLevel(_ generated: GeneratedLevel) {
        cancelAllInFlightTasks()
        self.initialGeneratedLevel = generated
        self.levelConfig = generated.config
        var initialBuses = generated.buses
        var initialTunnels = generated.tunnels
        let bayCount: Int
        if isZenMode {
            for idx in initialBuses.indices {
                initialBuses[idx].moveDeadline = nil
            }
            for tIdx in initialTunnels.indices {
                for bIdx in initialTunnels[tIdx].queuedBuses.indices {
                    initialTunnels[tIdx].queuedBuses[bIdx].moveDeadline = nil
                }
            }
            bayCount = min(LevelConfig.maxExpandableBays, generated.config.holdingBayCount + 1)
        } else {
            bayCount = generated.config.holdingBayCount
        }
        self.buses = initialBuses
        self.obstacles = generated.obstacles
        self.tunnels = initialTunnels
        self.barriers = generated.barriers
        self.holdingBays = Array(repeating: nil, count: bayCount)

        var rawQueues = generated.queues.count >= 2
            ? Array(generated.queues.prefix(2))
            : (generated.queues + [[], []]).prefix(2).map { $0 }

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
        self.blockedBusID = nil
        self.blockerBusID = nil
        self.blockedBarrierID = nil
        self.blockedLinkedGroupID = nil
        self.recentlySurfacedBusIDs = []
        self.recentlySpawnedTunnelIDs = []
        self.hintedBusID = nil
        self.expiredBusID = nil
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
        saveProgress()
    }

    public func restartLevel() {
        if let initial = initialGeneratedLevel {
            applyGeneratedLevel(initial)
        } else {
            loadLevel(levelConfig.levelNumber, customSeed: currentLevelSeed)
        }
    }

    public func nextLevel() {
        if !levelWinRewardClaimed {
            coins += 80
            if levelConfig.levelNumber % 2 == 0 {
                boosterCounts[.sortQueues, default: 0] += 1
                boosterCounts[.vipAirlift, default: 0] += 1
            }
            levelWinRewardClaimed = true
        }
        loadLevel(levelConfig.levelNumber + 1)
    }

    public func previousLevel() {
        guard levelConfig.levelNumber > 1 else { return }
        loadLevel(levelConfig.levelNumber - 1)
    }

    // MARK: - Queries (Circle Drains First -> Left Queue -> Right Queue)

    /// True once all 24 passengers in the central revolving circle have been loaded onto buses.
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
        buses.filter { $0.state == .inLot }.count + tunnels.reduce(0) { $0 + $1.queuedBuses.count }
    }

    public func bus(for id: UUID) -> Bus? {
        buses.first(where: { $0.id == id })
    }

    public func canAffordOrUseBooster(_ booster: BoosterType) -> Bool {
        let count = boosterCounts[booster, default: 0]
        return count > 0 || coins >= booster.coinCost
    }

    /// Returns the first closed Color-Keyed Barrier along `bus`'s straight-line exit path before hitting
    /// any surface bus, obstacle, tunnel, or grid edge.
    public func blockingBarrier(for bus: Bus) -> ColorBarrier? {
        blockingBarrier(for: bus, ignoringBusIDs: [])
    }

    private func blockingBarrier(for bus: Bus, ignoringBusIDs: Set<UUID>) -> ColorBarrier? {
        guard bus.state == .inLot, bus.layer == 0 else { return nil }

        var cellOwner: [GridCoord: Bus] = [:]
        for other in buses where other.state == .inLot && other.layer == 0 && other.id != bus.id && !ignoringBusIDs.contains(other.id) {
            for cell in other.cells {
                cellOwner[cell] = other
            }
        }
        let obstacleSet = Set(obstacles)
        let tunnelSet = Set(tunnels.map(\.coord))
        var closedBarrierByCoord: [GridCoord: ColorBarrier] = [:]
        for barrier in barriers where !barrier.isOpen {
            closedBarrierByCoord[barrier.coord] = barrier
        }

        var cursor = bus.headCell.step(bus.direction)
        while cursor.row >= 0 && cursor.row < levelConfig.gridRows &&
              cursor.col >= 0 && cursor.col < levelConfig.gridCols {
            if let barrier = closedBarrierByCoord[cursor] {
                return barrier
            }
            if obstacleSet.contains(cursor) || tunnelSet.contains(cursor) || cellOwner[cursor] != nil {
                return nil
            }
            cursor = cursor.step(bus.direction)
        }

        return nil
    }

    /// Checks whether a bus in the parking lot has a clear straight-line path to exit.
    public func checkExitPath(for bus: Bus) -> (canExit: Bool, blocker: Bus?) {
        checkExitPath(for: bus, ignoringBusIDs: [])
    }

    private func checkExitPath(for bus: Bus, ignoringBusIDs: Set<UUID>) -> (canExit: Bool, blocker: Bus?) {
        guard bus.state == .inLot else { return (false, nil) }
        if bus.layer > 0 {
            let targetCells = Set(bus.cells)
            let coveringBus = buses.first { other in
                other.state == .inLot && other.layer == 0 && other.id != bus.id &&
                other.cells.contains { targetCells.contains($0) }
            }
            return (false, coveringBus)
        }

        var cellOwner: [GridCoord: Bus] = [:]
        for other in buses where other.state == .inLot && other.layer == 0 && other.id != bus.id && !ignoringBusIDs.contains(other.id) {
            for cell in other.cells {
                cellOwner[cell] = other
            }
        }
        let obstacleSet = Set(obstacles)
        let tunnelSet = Set(tunnels.map(\.coord))
        let closedBarrierSet = Set(barriers.filter { !$0.isOpen }.map(\.coord))

        var cursor = bus.headCell.step(bus.direction)
        while cursor.row >= 0 && cursor.row < levelConfig.gridRows &&
              cursor.col >= 0 && cursor.col < levelConfig.gridCols {
            if obstacleSet.contains(cursor) || tunnelSet.contains(cursor) || closedBarrierSet.contains(cursor) {
                return (false, nil)
            }
            if let blockingBus = cellOwner[cursor] {
                return (false, blockingBus)
            }
            cursor = cursor.step(bus.direction)
        }

        return (true, nil)
    }

    // MARK: - Player Actions

    /// Handles tapping a bus in the parking lot.
    @discardableResult
    public func tapBus(_ busID: UUID) -> Bool {
        guard status == .playing else { return false }
        guard let busIdx = buses.firstIndex(where: { $0.id == busID }),
              buses[busIdx].state == .inLot else {
            return false
        }

        let targetBus = buses[busIdx]
        let wasVIPMode = isVIPAirliftModeActive

        // Underground deck check: underground buses cannot be dispatched (even in VIP mode) until uncovered!
        if targetBus.layer > 0 {
            let targetCells = Set(targetBus.cells)
            let coveringBus = buses.first { other in
                other.state == .inLot && other.layer == 0 && other.id != targetBus.id &&
                other.cells.contains { targetCells.contains($0) }
            }
            showBanner("Underground bus — clear surface buses above first!")
            triggerBlockedFeedback(busID: targetBus.id, blockerID: coveringBus?.id)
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

            let pairIDs: Set<UUID> = [targetBus.id, partnerBus.id]
            let targetPath = checkExitPath(for: targetBus, ignoringBusIDs: pairIDs)
            let partnerPath = checkExitPath(for: partnerBus, ignoringBusIDs: pairIDs)
            if !targetPath.canExit || !partnerPath.canExit {
                if let barrier = blockingBarrier(for: targetBus, ignoringBusIDs: pairIDs)
                    ?? blockingBarrier(for: partnerBus, ignoringBusIDs: pairIDs) {
                    flashBlockedBarrier(barrier.id)
                }
                flashBlockedLinkedGroup(groupID)
                showBanner("Clear BOTH exit paths for Tandem Pair!")
                triggerBlockedFeedback(
                    busID: targetBus.id,
                    blockerID: targetPath.blocker?.id ?? partnerPath.blocker?.id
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

            let bay0 = emptyRegularBays[0]
            let bay1 = emptyRegularBays[1]

            saveUndoSnapshot()
            hintedBusID = nil
            blockedBusID = nil
            blockerBusID = nil
            blockedBarrierID = nil
            blockedLinkedGroupID = nil
            expiredBusID = nil

            let vacatedCells = targetBus.cells + partnerBus.cells
            let dispatches: [(idx: Int, bus: Bus, bay: Int, tickVIP: Bool)] = [
                (busIdx, targetBus, bay0, true),
                (partnerIdx, partnerBus, bay1, false)
            ]
            for item in dispatches {
                buses[item.idx].linkedGroupID = nil
                buses[item.idx].isMystery = false
                buses[item.idx].lockRemaining = 0
                buses[item.idx].moveDeadline = nil
                holdingBays[item.bay] = item.bus.id
                buses[item.idx].state = animationsEnabled ? .drivingToBay(bayIndex: item.bay) : .inBay(bayIndex: item.bay)
            }

            decrementLocksInLot()
            let expiredID = isZenMode ? nil : decrementMoveDeadlinesInLot()
            promoteUncoveredUndergroundBuses()
            spawnReadyTunnelBuses()
            revealEligibleMysteryBuses(vacatedCells: vacatedCells)
            if animationsEnabled {
                TactileFeedbackEngine.shared.playBusTap()
            }
            if let expiredID {
                cancelAllInFlightTasks()
                for idx in buses.indices {
                    if case .drivingToBay(let bayIdx) = buses[idx].state {
                        buses[idx].state = .inBay(bayIndex: bayIdx)
                    }
                }
                buses[busIdx].state = .inBay(bayIndex: bay0)
                buses[partnerIdx].state = .inBay(bayIndex: bay1)
                expiredBusID = expiredID
                if animationsEnabled {
                    TactileFeedbackEngine.shared.playLevelLose()
                }
                status = .lost(
                    reason: .countdownExpired,
                    message: "⏱ A rush-hour countdown bus hit 0! Dispatch countdown buses before their timer expires."
                )
                saveProgress()
                return true
            }

            if let minDeadline = buses.filter({ $0.state == .inLot }).compactMap(\.moveDeadline).min(),
               minDeadline > 0 && minDeadline <= 3 {
                showBanner("⏱ Hurry! Countdown bus has \(minDeadline) move\(minDeadline == 1 ? "" : "s") left!")
            }

            if !animationsEnabled {
                applyTurboBayBonusIfEligible(for: buses[busIdx], inBay: bay0)
                applyTurboBayBonusIfEligible(for: buses[partnerIdx], inBay: bay1)
            }

            saveProgress()

            if animationsEnabled {
                for item in dispatches {
                    scheduleBusTransit(for: item.bus, toBay: item.bay, isVIP: false, tickVIPRider: item.tickVIP)
                }
            } else {
                resolveAllBoardingWavesSynchronously(decrementVIPRidersAfterTurn: true)
            }

            return true
        }

        if !wasVIPMode {
            if targetBus.isLocked {
                showBanner("🔒 Locked! Dispatch \(targetBus.lockRemaining) more bus\(targetBus.lockRemaining == 1 ? "" : "es") first.")
                triggerBlockedFeedback(busID: targetBus.id, blockerID: nil)
                return false
            }

            let pathCheck = checkExitPath(for: targetBus)
            if !pathCheck.canExit {
                if let barrier = blockingBarrier(for: targetBus) {
                    flashBlockedBarrier(barrier.id)
                    showBanner("Depart a full \(barrier.color.rawValue) bus to open gate!")
                    triggerBlockedFeedback(busID: targetBus.id, blockerID: nil)
                    return false
                }
                if pathCheck.blocker == nil {
                    showBanner("🌿 Path blocked by planter!")
                } else {
                    showBanner("🚧 Path blocked! Clear the blocking bus first.")
                }
                triggerBlockedFeedback(busID: targetBus.id, blockerID: pathCheck.blocker?.id)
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

        saveUndoSnapshot()
        hintedBusID = nil
        blockedBusID = nil
        blockerBusID = nil
        blockedBarrierID = nil
        blockedLinkedGroupID = nil
        expiredBusID = nil

        let vacatedCells = targetBus.cells

        // If airlifting (or dispatching an orphaned) linked bus, break the link across the pair
        if let groupID = targetBus.linkedGroupID {
            for idx in buses.indices where buses[idx].linkedGroupID == groupID {
                buses[idx].linkedGroupID = nil
            }
        }

        buses[busIdx].isMystery = false
        buses[busIdx].lockRemaining = 0
        buses[busIdx].moveDeadline = nil
        holdingBays[freeBayIndex] = targetBus.id

        if animationsEnabled {
            buses[busIdx].state = .drivingToBay(bayIndex: freeBayIndex)
        } else {
            buses[busIdx].state = .inBay(bayIndex: freeBayIndex)
        }

        decrementLocksInLot()
        let expiredID = isZenMode ? nil : decrementMoveDeadlinesInLot()
        promoteUncoveredUndergroundBuses()
        spawnReadyTunnelBuses()
        revealEligibleMysteryBuses(vacatedCells: vacatedCells)
        if animationsEnabled {
            TactileFeedbackEngine.shared.playBusTap()
        }
        if let expiredID {
            cancelAllInFlightTasks()
            // Settle all in-flight `.drivingToBay` buses to `.inBay` so no ghost transit remains behind the modal
            for idx in buses.indices {
                if case .drivingToBay(let bayIdx) = buses[idx].state {
                    buses[idx].state = .inBay(bayIndex: bayIdx)
                }
            }
            buses[busIdx].state = .inBay(bayIndex: freeBayIndex)
            expiredBusID = expiredID
            if animationsEnabled {
                TactileFeedbackEngine.shared.playLevelLose()
            }
            status = .lost(
                reason: .countdownExpired,
                message: "⏱ A rush-hour countdown bus hit 0! Dispatch countdown buses before their timer expires."
            )
            saveProgress()
            return true
        }

        if !wasVIPMode,
           let minDeadline = buses.filter({ $0.state == .inLot }).compactMap(\.moveDeadline).min(),
           minDeadline > 0 && minDeadline <= 3 {
            showBanner("⏱ Hurry! Countdown bus has \(minDeadline) move\(minDeadline == 1 ? "" : "s") left!")
        }

        if !animationsEnabled {
            applyTurboBayBonusIfEligible(for: buses[busIdx], inBay: freeBayIndex)
        }

        saveProgress()

        if animationsEnabled {
            scheduleBusTransit(for: targetBus, toBay: freeBayIndex, isVIP: wasVIPMode, tickVIPRider: true)
        } else {
            resolveAllBoardingWavesSynchronously(decrementVIPRidersAfterTurn: true)
        }

        return true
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
            if let idx = self.buses.firstIndex(where: { $0.id == transitBusID }),
               case .drivingToBay(let bayIdx) = self.buses[idx].state {
                self.buses[idx].state = .inBay(bayIndex: bayIdx)
                self.applyTurboBayBonusIfEligible(for: self.buses[idx], inBay: bayIdx)
            }
            guard self.status == .playing else { return }
            if tickVIPRider {
                self.pendingVIPRiderTicks += 1
            }
            self.saveProgress()
            self.scheduleBoardingWaves()
        }
    }

    /// Promotes any underground `.inLot` bus (`layer > 0`) to the surface (`layer = 0`) once no surface `.inLot`
    /// bus overlaps any of its cells.
    private func promoteUncoveredUndergroundBuses() {
        let surfaceOccupiedCells = Set(
            buses.filter { $0.state == .inLot && $0.layer == 0 }.flatMap(\.cells)
        )
        var surfacedIDs: Set<UUID> = []
        for idx in buses.indices where buses[idx].state == .inLot && buses[idx].layer > 0 {
            if !buses[idx].cells.contains(where: { surfaceOccupiedCells.contains($0) }) {
                buses[idx].layer = 0
                surfacedIDs.insert(buses[idx].id)
            }
        }
        guard !surfacedIDs.isEmpty else { return }
        recentlySurfacedBusIDs.formUnion(surfacedIDs)
        if animationsEnabled {
            TactileFeedbackEngine.shared.playBusTap()
            let gen = sessionGenerationID
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 450_000_000)
                guard let self, !Task.isCancelled, self.sessionGenerationID == gen else { return }
                self.recentlySurfacedBusIDs.subtract(surfacedIDs)
            }
        }
    }

    /// Spawns the next queued bus from any Garage Tunnel whose target spawn cells are clear of surface buses.
    private func spawnReadyTunnelBuses() {
        var surfaceOccupiedCells = Set(
            buses.filter { $0.state == .inLot && $0.layer == 0 }.flatMap(\.cells)
        )
        var spawnedTunnelIDs: Set<UUID> = []
        for tIdx in tunnels.indices where !tunnels[tIdx].queuedBuses.isEmpty {
            var nextBus = tunnels[tIdx].queuedBuses[0]
            if !nextBus.cells.contains(where: { surfaceOccupiedCells.contains($0) }) {
                tunnels[tIdx].queuedBuses.removeFirst()
                nextBus.state = .inLot
                nextBus.layer = 0
                buses.append(nextBus)
                surfaceOccupiedCells.formUnion(nextBus.cells)
                spawnedTunnelIDs.insert(tunnels[tIdx].id)
            }
        }
        guard !spawnedTunnelIDs.isEmpty else { return }
        recentlySpawnedTunnelIDs.formUnion(spawnedTunnelIDs)
        revealEligibleMysteryBuses(vacatedCells: [])
        if animationsEnabled {
            let gen = sessionGenerationID
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 450_000_000)
                guard let self, !Task.isCancelled, self.sessionGenerationID == gen else { return }
                self.recentlySpawnedTunnelIDs.subtract(spawnedTunnelIDs)
            }
        }
    }

    /// Selects the next Turbo Dock Bay color from reachable circle passengers or remaining `.inLot` buses,
    /// preferring a color distinct from `previous`.
    private func nextTurboBayColor(excluding previous: PassengerColor?) -> PassengerColor? {
        var orderedCandidates: [PassengerColor] = []
        func appendUnique(_ color: PassengerColor) {
            if !orderedCandidates.contains(color) {
                orderedCandidates.append(color)
            }
        }

        if !circlePassengers.isEmpty {
            let sortedCircle = circlePassengers.sorted { ($0.circleSlot ?? Int.max) < ($1.circleSlot ?? Int.max) }
            let reachable = levelConfig.hasStrictBoardingGate
                ? Array(sortedCircle.prefix(levelConfig.boardingGateWindow))
                : sortedCircle
            for p in reachable { appendUnique(p.color) }
            for p in sortedCircle { appendUnique(p.color) }
        }
        for line in queues {
            for p in line { appendUnique(p.color) }
        }
        for bus in buses where bus.state == .inLot {
            appendUnique(bus.color)
            if let sec = bus.secondaryColor { appendUnique(sec) }
        }
        for tunnel in tunnels {
            for bus in tunnel.queuedBuses {
                appendUnique(bus.color)
                if let sec = bus.secondaryColor { appendUnique(sec) }
            }
        }

        if let previous, let distinct = orderedCandidates.first(where: { $0 != previous }) {
            return distinct
        }
        return orderedCandidates.first
    }

    /// Awards the Color-Bonus Turbo Dock Bay reward when a matching bus parks in `turboBayIndex`.
    private func applyTurboBayBonusIfEligible(for bus: Bus, inBay bayIndex: Int) {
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

    /// Flashes a closed Color-Keyed Barrier and explains how to unlock it when the player taps the gate tile directly.
    public func tapBarrier(_ barrierID: UUID) {
        guard status == .playing,
              let barrier = barriers.first(where: { $0.id == barrierID && !$0.isOpen }) else {
            return
        }
        flashBlockedBarrier(barrier.id)
        showBanner("Depart a full \(barrier.color.displayName) bus to open this gate!")
    }

    private func flashBlockedBarrier(_ barrierID: UUID) {
        withAnimation(.spring(response: 0.2, dampingFraction: 0.45)) {
            blockedBarrierID = barrierID
        }
        guard animationsEnabled else { return }
        let gen = sessionGenerationID
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard let self, !Task.isCancelled, self.sessionGenerationID == gen else { return }
            if self.blockedBarrierID == barrierID {
                withAnimation(.easeOut(duration: 0.2)) {
                    self.blockedBarrierID = nil
                }
            }
        }
    }

    private func flashBlockedLinkedGroup(_ groupID: UUID) {
        withAnimation(.spring(response: 0.2, dampingFraction: 0.45)) {
            blockedLinkedGroupID = groupID
        }
        guard animationsEnabled else { return }
        let gen = sessionGenerationID
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard let self, !Task.isCancelled, self.sessionGenerationID == gen else { return }
            if self.blockedLinkedGroupID == groupID {
                withAnimation(.easeOut(duration: 0.2)) {
                    self.blockedLinkedGroupID = nil
                }
            }
        }
    }

    // MARK: - Bus Traffic Fever Modifiers

    private func decrementLocksInLot() {
        for idx in buses.indices where buses[idx].state == .inLot && buses[idx].lockRemaining > 0 {
            buses[idx].lockRemaining = max(0, buses[idx].lockRemaining - 1)
        }
    }

    private func decrementMoveDeadlinesInLot() -> UUID? {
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

    private func emitFloatingCoinReward(_ reward: FloatingCoinReward) {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) {
            floatingCoinRewards.append(reward)
        }
        guard animationsEnabled else { return }
        let gen = sessionGenerationID
        let rewardID = reward.id
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            guard let self, !Task.isCancelled, self.sessionGenerationID == gen else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self.floatingCoinRewards.removeAll { $0.id == rewardID }
            }
        }
    }

    /// Locks any docked unassigned VIP Charter Wildcard Shuttle onto the first reachable passenger color,
    /// swapping an equal-capacity single-color `.inLot` bus when available to preserve global seat parity.
    private func adoptWildcardColorsForDockedBuses() {
        for idx in buses.indices {
            guard case .inBay = buses[idx].state, buses[idx].isUnassignedWildcard else { continue }

            let targetColor: PassengerColor?
            if !circlePassengers.isEmpty {
                let ordered = circlePassengers.sorted { ($0.circleSlot ?? Int.max) < ($1.circleSlot ?? Int.max) }
                let reachable = levelConfig.hasStrictBoardingGate
                    ? Array(ordered.prefix(levelConfig.boardingGateWindow))
                    : ordered
                targetColor = reachable.first?.color ?? ordered.first?.color
            } else {
                targetColor = queues.first?.first?.color ?? queues.dropFirst().first?.first?.color
            }

            guard let adoptedColor = targetColor else { continue }
            let oldColor = buses[idx].color
            if adoptedColor != oldColor {
                let orderIndexByID = Dictionary(uniqueKeysWithValues: solutionOrder.enumerated().map { ($1, $0) })
                let swapCandidates = buses.indices.filter { otherIdx in
                    otherIdx != idx &&
                    buses[otherIdx].state == .inLot &&
                    buses[otherIdx].color == adoptedColor &&
                    !buses[otherIdx].isWildcard &&
                    buses[otherIdx].secondaryColor == nil &&
                    buses[otherIdx].capacity == buses[idx].capacity &&
                    buses[otherIdx].totalBoardedCount == 0
                }
                if let swapIdx = swapCandidates.max(by: {
                    (orderIndexByID[buses[$0].id] ?? -1) < (orderIndexByID[buses[$1].id] ?? -1)
                }) {
                    buses[swapIdx].color = oldColor
                } else {
                    // Preserve exact global seat-to-passenger parity by recoloring `capacity / 3` waiting
                    // `oldColor` passengers to `adoptedColor` starting from the off-screen back of the queues.
                    var triadsRemaining = max(1, buses[idx].capacity / LevelConfig.groupBatchSize)
                    for qIdx in stride(from: queues.count - 1, through: 0, by: -1) where triadsRemaining > 0 {
                        for pIdx in stride(from: queues[qIdx].count - 1, through: 0, by: -1) where triadsRemaining > 0 {
                            if queues[qIdx][pIdx].color == oldColor {
                                queues[qIdx][pIdx].color = adoptedColor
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
                                circlePassengers[cIdx].color = adoptedColor
                                triadsRemaining -= 1
                            }
                        }
                    }
                }
            }

            buses[idx].color = adoptedColor
            buses[idx].hasAdoptedWildcardColor = true
            showBanner("★ VIP Charter locked onto \(adoptedColor.displayName)!")
        }
    }

    /// Returns true if a docked bus is full OR has boarded at least 1 group and zero passengers of its
    /// accepted color(s) remain anywhere in the circle or side queues (parity safety net for wildcards).
    private func isBusReadyToDepart(_ bus: Bus) -> Bool {
        if bus.isFull { return true }
        guard bus.totalBoardedCount > 0 && !bus.isUnassignedWildcard else { return false }
        let accepted = Set(bus.activeAcceptedColors)
        guard !accepted.isEmpty else { return true }
        let hasMatchInCircle = circlePassengers.contains { accepted.contains($0.color) }
        if hasMatchInCircle { return false }
        let hasMatchInQueues = queues.contains { line in
            line.contains { accepted.contains($0.color) }
        }
        return !hasMatchInQueues
    }

    private func revealEligibleMysteryBuses(vacatedCells: [GridCoord]) {
        for idx in buses.indices where buses[idx].state == .inLot && buses[idx].isMystery {
            let isAdjacentToVacated = buses[idx].cells.contains { busCell in
                vacatedCells.contains { busCell.isOrthogonallyAdjacent(to: $0) }
            }
            let hasOpenExit = checkExitPath(for: buses[idx]).canExit
            if isAdjacentToVacated || hasOpenExit {
                buses[idx].isMystery = false
            }
        }
    }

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
        evaluateWinOrLossState()
        saveProgress()
    }

    /// Reloads ANY open slots in the 24-passenger circle (`circlePassengers.count < 24`) from the active queue
    /// (`queues[0]` Left Queue first, then `queues[1]` Right Queue) so the circle never stays partially drained!
    @discardableResult
    public func refillOpenCircleSlotsFromActiveQueue() -> Bool {
        guard circlePassengers.count < Self.revolvingCircleGroupCapacity else { return false }

        let usedSlots = Set(circlePassengers.compactMap(\.circleSlot))
        let availableSlots = (0..<Self.revolvingCircleGroupCapacity).filter { !usedSlots.contains($0) }
        guard !availableSlots.isEmpty else { return false }

        var addedCount = 0
        for slot in availableSlots {
            let qIdx = activeLineIndex
            guard qIdx < queues.count, !queues[qIdx].isEmpty else {
                // Check if the other queue has passengers if activeLineIndex was empty
                if let fallbackIdx = queues.indices.first(where: { !queues[$0].isEmpty }) {
                    var nextPassenger = queues[fallbackIdx].removeFirst()
                    nextPassenger.circleSlot = slot
                    circlePassengers.append(nextPassenger)
                    addedCount += 1
                    continue
                }
                break
            }
            var nextPassenger = queues[qIdx].removeFirst()
            nextPassenger.circleSlot = slot
            circlePassengers.append(nextPassenger)
            addedCount += 1
        }

        return addedCount > 0
    }

    /// Schedules an animated boarding wave (or queues a follow-up pass if one is already running or queued).
    private func scheduleBoardingWaves() {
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
        let baseDelay: UInt64 = isFeverMode ? 35_000_000 : 55_000_000
        try? await Task.sleep(nanoseconds: baseDelay)
        guard !Task.isCancelled, gen == sessionGenerationID, status == .playing else { return }

        var anyBoardedDuringTurn = false
        var anyDepartedDuringTurn = false
        var boardingNoteIndex = 0

        repeat {
            needsAdditionalBoardingPass = false

            if circlePassengers.isEmpty {
                withAnimation(.spring(response: 0.20, dampingFraction: 0.82)) {
                    _ = refillOpenCircleSlotsFromActiveQueue()
                }
            }

            while !Task.isCancelled && gen == sessionGenerationID && status == .playing {
                // 1. First, board a matching passenger currently in the Circle!
                var waveResult = performSingleBoardingWave(allowQueueReloadIfNoCircleMatch: false)

                // 2. Once all current matches in the Circle have boarded, reload any open Circle slots from the active Queue!
                if !waveResult.boardedAny {
                    let wasLeftBefore = !isLeftLineDrained
                    let didReloadCircle = withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                        refillOpenCircleSlotsFromActiveQueue()
                    }
                    if didReloadCircle {
                        if wasLeftBefore && isLeftLineDrained && !(queues.last?.isEmpty ?? true) {
                            showBanner("🔄 Left Queue Loaded into Circle! Right Queue Next!")
                        }
                        try? await Task.sleep(nanoseconds: 65_000_000)
                        guard !Task.isCancelled, gen == sessionGenerationID, status == .playing else { return }
                        // Try boarding again now that fresh passengers from the queue have loaded into the Circle
                        waveResult = performSingleBoardingWave(allowQueueReloadIfNoCircleMatch: false)
                    }
                }

                if !waveResult.boardedAny {
                    break
                }
                anyBoardedDuringTurn = true
                TactileFeedbackEngine.shared.playPassengerBoard(stepIndex: boardingNoteIndex)
                boardingNoteIndex += 1

                withAnimation(.easeInOut(duration: 0.14)) {
                    activeBoardingEvents = waveResult.events
                }

                try? await Task.sleep(nanoseconds: isFeverMode ? 105_000_000 : 140_000_000)
                guard !Task.isCancelled, gen == sessionGenerationID, status == .playing else { return }

                withAnimation(.easeOut(duration: 0.06)) {
                    activeBoardingEvents = []
                }

                try? await Task.sleep(nanoseconds: 25_000_000)
                guard !Task.isCancelled, gen == sessionGenerationID, status == .playing else { return }

                let fullBusIndices = buses.indices.filter { idx in
                    if case .inBay = buses[idx].state, isBusReadyToDepart(buses[idx]) {
                        return true
                    }
                    return false
                }

                if !fullBusIndices.isEmpty {
                    anyDepartedDuringTurn = true
                    TactileFeedbackEngine.shared.playBusDepart()
                    boardingNoteIndex = 0
                    try? await Task.sleep(nanoseconds: 75_000_000)
                    guard !Task.isCancelled, gen == sessionGenerationID, status == .playing else { return }

                    withAnimation(.easeIn(duration: 0.24)) {
                        for idx in fullBusIndices {
                            if case .inBay(let bayIdx) = buses[idx].state {
                                buses[idx].state = .departing(bayIndex: bayIdx)
                            }
                        }
                    }

                    try? await Task.sleep(nanoseconds: 230_000_000)
                    guard !Task.isCancelled, gen == sessionGenerationID, status == .playing else { return }

                    withAnimation(.easeInOut(duration: 0.14)) {
                        _ = departFullBusesInBays()
                    }

                    // Immediately reload open circle slots from the active queue after a full bus departs!
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                        _ = refillOpenCircleSlotsFromActiveQueue()
                    }
                }
            }
        } while needsAdditionalBoardingPass && !Task.isCancelled && gen == sessionGenerationID && status == .playing

        guard !Task.isCancelled, gen == sessionGenerationID, status == .playing else { return }

        // Always reload any open slots in the circle from the active queue at the end of the wave!
        withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
            _ = refillOpenCircleSlotsFromActiveQueue()
        }

        if departFullBusesInBays() > 0 {
            anyDepartedDuringTurn = true
        }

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

        evaluateWinOrLossState()
        saveProgress()
    }

    /// Number of 3-abreast rows that fit in the central revolving circle (`30` rows = `90` people).
    public static let revolvingCircleGroupCapacity: Int = 28

    /// Boards 1 passenger at a time strictly from `circlePassengers`:
    /// - Drains all matching passengers currently in `circlePassengers` first.
    /// - Once current circle matches are exhausted, reloads open circle slots (`< 24`) from the active queue.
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

        // Default (Option A): 100% of the revolving circle always boards!
        // Special Boss Levels (L25, 30, 35, 40, 45...): only the visually highlighted 6-row bottom Gate boards!
        let candidateOffsets: [Int]
        if levelConfig.hasStrictBoardingGate {
            let orderedOffsets = circlePassengers.indices.sorted { a, b in
                (circlePassengers[a].circleSlot ?? Int.max) < (circlePassengers[b].circleSlot ?? Int.max)
            }
            candidateOffsets = Array(orderedOffsets.prefix(levelConfig.boardingGateWindow))
        } else {
            candidateOffsets = Array(circlePassengers.indices)
        }

        for offset in candidateOffsets {
            let passenger = circlePassengers[offset]
            let matchingBusIndices = buses.indices.filter { idx in
                guard case .inBay = buses[idx].state else { return false }
                return buses[idx].acceptsColor(passenger.color)
            }

            if let bestBusIdx = matchingBusIndices.max(by: { a, b in
                buses[a].totalBoardedCount < buses[b].totalBoardedCount
            }), case .inBay(let bayIdx) = buses[bestBusIdx].state {
                circlePassengers.remove(at: offset)
                if levelConfig.hasStrictBoardingGate {
                    // Compact remaining circle passengers forward toward slot 0 so the line marches smoothly into the bottom Gate
                    let sortedRemaining = circlePassengers.sorted { ($0.circleSlot ?? Int.max) < ($1.circleSlot ?? Int.max) }
                    circlePassengers = sortedRemaining.enumerated().map { idx, p in
                        var updated = p
                        updated.circleSlot = idx
                        return updated
                    }
                }

                if passenger.color == buses[bestBusIdx].color && buses[bestBusIdx].boardedCount < buses[bestBusIdx].primaryCapacity {
                    buses[bestBusIdx].boardedCount += LevelConfig.groupBatchSize
                } else if let sec = buses[bestBusIdx].secondaryColor,
                          passenger.color == sec && buses[bestBusIdx].secondaryBoardedCount < buses[bestBusIdx].secondaryCapacity {
                    buses[bestBusIdx].secondaryBoardedCount += LevelConfig.groupBatchSize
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
                    busID: buses[bestBusIdx].id,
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
        for idx in buses.indices {
            switch buses[idx].state {
            case .inBay(let bayIdx) where isBusReadyToDepart(buses[idx]):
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
            case .departing(let bayIdx):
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
            default:
                break
            }
        }
        return departedNow
    }

    /// Opens all closed Color-Keyed Barriers matching `bus.color` (or `bus.secondaryColor`) when a bus departs.
    private func openBarriersMatching(bus: Bus) {
        var matchedColors: Set<PassengerColor> = [bus.color]
        if let sec = bus.secondaryColor {
            matchedColors.insert(sec)
        }
        var openedColors: [PassengerColor] = []
        for bIdx in barriers.indices where !barriers[bIdx].isOpen && matchedColors.contains(barriers[bIdx].color) {
            barriers[bIdx].isOpen = true
            if !openedColors.contains(barriers[bIdx].color) {
                openedColors.append(barriers[bIdx].color)
            }
        }
        if let firstColor = openedColors.first {
            showBanner("🔑 \(firstColor.rawValue) Gate Opened!")
            revealEligibleMysteryBuses(vacatedCells: [])
        }
    }

    /// Evaluates whether the player has won the level or jammed all holding bays.
    private func evaluateWinOrLossState() {
        guard status == .playing else { return }

        let allQueuesEmpty = circlePassengers.isEmpty && queues.allSatisfy { $0.isEmpty }
        let allBusesDeparted = buses.allSatisfy { $0.state == .departed } && tunnels.allSatisfy { $0.queuedBuses.isEmpty }

        if allQueuesEmpty && allBusesDeparted {
            if !levelWinRewardClaimed {
                coins += 80
                if levelConfig.levelNumber % 2 == 0 {
                    boosterCounts[.sortQueues, default: 0] += 1
                    boosterCounts[.vipAirlift, default: 0] += 1
                }
                levelWinRewardClaimed = true
            }
            let earnedStars = boostersUsedInCurrentLevel == 0 ? 3 : (boostersUsedInCurrentLevel == 1 ? 2 : 1)
            lastEarnedStars = earnedStars
            let prevBest = levelStars[levelConfig.levelNumber, default: 0]
            levelStars[levelConfig.levelNumber] = max(prevBest, earnedStars)
            completedLevels.insert(levelConfig.levelNumber)
            highestUnlockedLevel = max(highestUnlockedLevel, levelConfig.levelNumber + 1)
            if status != .won && animationsEnabled {
                TactileFeedbackEngine.shared.playLevelWin()
            }
            status = .won
            saveProgress()
            return
        }

        // Never declare a bay-full loss while a bus is still driving into a bay or departing from one.
        let hasInFlightBus = !activeBusTransits.isEmpty || buses.contains { bus in
            switch bus.state {
            case .drivingToBay, .departing: return true
            default: return false
            }
        }
        guard !hasInFlightBus else { return }

        let regularBays = holdingBays.dropFirst()
        let allRegularBaysFull = !regularBays.isEmpty && regularBays.allSatisfy { $0 != nil }
        if allRegularBaysFull {
            let activeBayBusColors = Set(
                buses.filter {
                    if case .inBay = $0.state, !$0.isFull { return true }
                    return false
                }.flatMap(\.activeAcceptedColors)
            )

            let reachableColors: Set<PassengerColor>
            if !circlePassengers.isEmpty {
                if levelConfig.hasStrictBoardingGate {
                    let gatePassengers = circlePassengers
                        .sorted { ($0.circleSlot ?? Int.max) < ($1.circleSlot ?? Int.max) }
                        .prefix(levelConfig.boardingGateWindow)
                    reachableColors = Set(gatePassengers.map(\.color))
                } else {
                    reachableColors = Set(circlePassengers.map(\.color))
                }
            } else {
                let qIdx = activeLineIndex
                let maxSearch = qIdx < queues.count ? min(queues[qIdx].count, levelConfig.boardingGateWindow) : 0
                reachableColors = Set((0..<maxSearch).map { queues[qIdx][$0].color })
            }

            if activeBayBusColors.isDisjoint(with: reachableColors) {
                if animationsEnabled {
                    TactileFeedbackEngine.shared.playLevelLose()
                }
                let reasonMsg = !circlePassengers.isEmpty
                    ? (levelConfig.hasStrictBoardingGate
                       ? "All regular holding bays are full and none match the glowing Boarding Gate!"
                       : "All regular holding bays are full and none match the passengers in the circle!")
                    : "All regular holding bays are full and none match the active queue!"
                status = .lost(reason: .holdingBaysFull, message: reasonMsg)
            }
        }
    }

    // MARK: - Ad-Free Bus Traffic Fever Boosters

    private func consumeBoosterChargeOrCoins(_ booster: BoosterType) -> Bool {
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
            if isVIPAirliftModeActive {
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
            isVIPAirliftModeActive = true
            showBanner("🌟 VIP Spot Selected! Tap ANY bus to park it in the VIP bay!")

        case .sortQueues:
            if case .lost(let reason, _) = status, reason != .holdingBaysFull {
                return
            }
            let activeBayColors = Set(
                buses.flatMap { bus -> [PassengerColor] in
                    if case .inBay = bus.state, !bus.isFull {
                        return bus.activeAcceptedColors
                    }
                    return []
                }
            )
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

    private func saveUndoSnapshot() {
        // Normalize mid-flight `.departing` -> `.departed` and `.drivingToBay` -> `.inBay` so undo never restores a wedged bus!
        var normalizedBuses = buses
        var normalizedBays = holdingBays
        for idx in normalizedBuses.indices {
            switch normalizedBuses[idx].state {
            case .departing(let bayIdx):
                normalizedBuses[idx].state = .departed
                if bayIdx >= 0 && bayIdx < normalizedBays.count && normalizedBays[bayIdx] == normalizedBuses[idx].id {
                    normalizedBays[bayIdx] = nil
                }
            case .drivingToBay(let bayIdx):
                normalizedBuses[idx].state = .inBay(bayIndex: bayIdx)
                if bayIdx >= 0 && bayIdx < normalizedBays.count {
                    normalizedBays[bayIdx] = normalizedBuses[idx].id
                }
            default:
                break
            }
        }
        let snapshot = GameSnapshot(
            buses: normalizedBuses,
            holdingBays: normalizedBays,
            circlePassengers: circlePassengers,
            queues: queues,
            totalBoardedCount: totalBoardedPassengers,
            departureChainCount: departureChainCount,
            tunnels: tunnels,
            barriers: barriers,
            turboBayIndex: turboBayIndex,
            turboBayColor: turboBayColor
        )
        undoStack.append(snapshot)
    }

    public func undoLastMove() {
        guard let last = undoStack.popLast() else { return }
        cancelAllInFlightTasks()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            self.buses = last.buses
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
            self.turboBayIndex = last.turboBayIndex
            self.turboBayColor = last.turboBayColor
            self.isFeverMode = last.departureChainCount >= 2
            self.status = .playing
            self.blockedBusID = nil
            self.blockerBusID = nil
            self.blockedBarrierID = nil
            self.blockedLinkedGroupID = nil
            self.recentlySurfacedBusIDs = []
            self.recentlySpawnedTunnelIDs = []
            self.hintedBusID = nil
            self.expiredBusID = nil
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

    private func hasAnyParkedBusMatchingReachablePassengers() -> Bool {
        let accepted = Set(
            buses.flatMap { bus -> [PassengerColor] in
                if case .inBay = bus.state, !bus.isFull {
                    return bus.activeAcceptedColors
                }
                return []
            }
        )
        guard !accepted.isEmpty else { return false }
        if !circlePassengers.isEmpty {
            let ordered = circlePassengers.sorted { ($0.circleSlot ?? Int.max) < ($1.circleSlot ?? Int.max) }
            let slice = levelConfig.hasStrictBoardingGate
                ? Array(ordered.prefix(levelConfig.boardingGateWindow))
                : ordered
            return slice.contains { accepted.contains($0.color) }
        }
        let qIdx = activeLineIndex
        guard qIdx < queues.count else { return false }
        let maxSearch = min(queues[qIdx].count, levelConfig.boardingGateWindow)
        return queues[qIdx].prefix(maxSearch).contains { accepted.contains($0.color) }
    }

    /// Highlights the best next unblocked bus to tap:
    /// 1) Urgent unblocked Rush-Hour Countdown buses (`moveDeadline <= 5`), lowest deadline first
    /// 2) Earliest unblocked bus in `solutionOrder` whose `activeAcceptedColors` matches a reachable passenger
    /// 3) Any unblocked bus matching a reachable passenger (including Split Coach `secondaryColor`)
    /// 4) Earliest unblocked bus in `solutionOrder`
    public func requestHint() {
        guard status == .playing else { return }

        let emptyRegularBayCount = (1..<holdingBays.count).filter { holdingBays[$0] == nil }.count
        func isHintable(_ b: Bus) -> Bool {
            guard b.state == .inLot, b.layer == 0, !b.isLocked else { return false }
            if let groupID = b.linkedGroupID,
               let partner = buses.first(where: {
                   $0.state == .inLot && $0.layer == 0 && $0.id != b.id && $0.linkedGroupID == groupID
               }) {
                guard !partner.isLocked, emptyRegularBayCount >= 2 else { return false }
                let pairIDs: Set<UUID> = [b.id, partner.id]
                return checkExitPath(for: b, ignoringBusIDs: pairIDs).canExit &&
                       checkExitPath(for: partner, ignoringBusIDs: pairIDs).canExit
            }
            return checkExitPath(for: b).canExit
        }

        let unblockedBuses = buses.filter(isHintable)
        guard !unblockedBuses.isEmpty else { return }

        // 1. Prioritize urgent unblocked countdown buses so players don't time out
        if let urgentBus = unblockedBuses
            .filter({ ($0.moveDeadline ?? Int.max) <= 5 })
            .min(by: { ($0.moveDeadline ?? Int.max) < ($1.moveDeadline ?? Int.max) }) {
            highlightHintedBus(urgentBus.id)
            return
        }

        // Compute all currently reachable passenger colors (respecting Strict Boarding Gate)
        let reachableColors: Set<PassengerColor>
        if !circlePassengers.isEmpty {
            let orderedCircle = circlePassengers.sorted { ($0.circleSlot ?? Int.max) < ($1.circleSlot ?? Int.max) }
            let gateSlice = levelConfig.hasStrictBoardingGate
                ? Array(orderedCircle.prefix(levelConfig.boardingGateWindow))
                : orderedCircle
            reachableColors = Set(gateSlice.map(\.color))
        } else {
            let qIdx = activeLineIndex
            let maxSearch = qIdx < queues.count ? min(queues[qIdx].count, levelConfig.boardingGateWindow) : 0
            reachableColors = Set((0..<maxSearch).map { queues[qIdx][$0].color })
        }

        let targetID: UUID? = solutionOrder.first(where: { id in
            guard let b = bus(for: id), isHintable(b) else { return false }
            return reachableColors.isEmpty || !Set(b.activeAcceptedColors).isDisjoint(with: reachableColors)
        }) ?? unblockedBuses.first(where: { b in
            reachableColors.isEmpty || !Set(b.activeAcceptedColors).isDisjoint(with: reachableColors)
        })?.id
           ?? solutionOrder.first(where: { id in
            guard let b = bus(for: id), isHintable(b) else { return false }
            return true
        })
           ?? unblockedBuses.first?.id

        if let id = targetID {
            highlightHintedBus(id)
        }
    }

    private func highlightHintedBus(_ id: UUID) {
        if let idx = buses.firstIndex(where: { $0.id == id }) {
            buses[idx].isMystery = false
        }
        withAnimation(.easeInOut(duration: 0.25)) {
            hintedBusID = id
        }
    }

    private func showBanner(_ text: String) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
            statusBannerMessage = text
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if statusBannerMessage == text {
                withAnimation(.easeOut(duration: 0.2)) {
                    statusBannerMessage = nil
                }
            }
        }
    }

    private func triggerBlockedFeedback(busID: UUID, blockerID: UUID?) {
        if animationsEnabled {
            TactileFeedbackEngine.shared.playBlocked()
        }
        withAnimation(.spring(response: 0.2, dampingFraction: 0.45)) {
            blockedBusID = busID
            blockerBusID = blockerID
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            if blockedBusID == busID {
                withAnimation(.easeOut(duration: 0.2)) {
                    blockedBusID = nil
                    blockerBusID = nil
                }
            }
        }
    }
}
