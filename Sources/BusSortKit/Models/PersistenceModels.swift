import Foundation

/// Snapshot of an in-progress level so closing/reopening the app resumes right where the player left off.
public struct SavedActiveLevelState: Equatable, Codable, Sendable {
    public let config: LevelConfig
    public let seed: UInt64
    public let buses: [Bus]
    public let obstacles: [GridCoord]?
    public let tunnels: [GarageTunnel]?
    public let barriers: [ColorBarrier]?
    public let runways: [MovingRunway]?
    public let phaseGates: [PhaseGate]?
    public let pressureBridges: [PressureBridge]?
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
        runways: [MovingRunway]? = nil,
        phaseGates: [PhaseGate]? = nil,
        pressureBridges: [PressureBridge]? = nil,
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
        self.runways = runways
        self.phaseGates = phaseGates
        self.pressureBridges = pressureBridges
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
    public var isHapticsEnabled: Bool?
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
        isHapticsEnabled: Bool? = true,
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
        self.isHapticsEnabled = isHapticsEnabled
        self.isZenMode = isZenMode
        self.coins = max(0, coins)
        self.boosterCounts = boosterCounts
        self.customCapacityFilter = customCapacityFilter
        self.activeLevel = activeLevel
        self.busVisualStyle = busVisualStyle
    }

    private enum CodingKeys: String, CodingKey {
        case currentLevel, highestUnlockedLevel, completedLevels, levelStars, isSoundEnabled, isHapticsEnabled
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
        self.isHapticsEnabled = try c.decodeIfPresent(Bool.self, forKey: .isHapticsEnabled) ?? true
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

    public static func initialLevelKey(for storageKey: String) -> String {
        "\(storageKey).initialLevel"
    }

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

    public static func saveEncoded(
        _ data: Data,
        key: String = defaultKey,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(data, forKey: key)
    }

    public static func saveInitialLevel(
        _ level: GeneratedLevel?,
        key: String = defaultKey,
        defaults: UserDefaults = .standard
    ) {
        let levelKey = initialLevelKey(for: key)
        guard let level, let data = try? JSONEncoder().encode(level) else {
            defaults.removeObject(forKey: levelKey)
            return
        }
        defaults.set(data, forKey: levelKey)
    }

    public static func loadInitialLevel(
        key: String = defaultKey,
        defaults: UserDefaults = .standard
    ) -> GeneratedLevel? {
        guard let data = defaults.data(forKey: initialLevelKey(for: key)) else { return nil }
        return try? JSONDecoder().decode(GeneratedLevel.self, from: data)
    }

    public static func clear(
        key: String = defaultKey,
        defaults: UserDefaults = .standard
    ) {
        defaults.removeObject(forKey: key)
        defaults.removeObject(forKey: initialLevelKey(for: key))
    }
}
