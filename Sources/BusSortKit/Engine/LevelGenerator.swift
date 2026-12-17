import Foundation

/// Deterministic seeded random number generator for reproducible procedural levels.
public struct SeededRandomGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// Procedural generator producing 100% solvable levels for Anya's Bus Sorting:
/// - 16x16+ parking lot grids
/// - Bus capacities strictly in [3, 9, 18, 27] where physical grid length (2, 3, 4, or 5 cells)
///   directly represents capacity (no numbers needed on buses)
/// - 2 sequential passenger lines (Left Line drains first; once empty, Right Line drains)
/// - Passengers strictly organized in contiguous rows of 3 of the same color
public enum LevelGenerator {

    public static let horizontalLaneRows: [(row: Int, direction: GridDirection)] = []
    public static let verticalBands: [(startRow: Int, height: Int)] = []

    /// 28 flush 3-abreast rows in the carousel (= 84 people marching in a dense beaded chain!).
    public static let circleTargetPassengers: Int = 28

    public static func generate(
        levelNumber: Int,
        customSeed: UInt64? = nil,
        allowedCapacitiesOverride: [Int]? = nil
    ) -> GeneratedLevel {
        var baseConfig = LevelConfig.forLevel(levelNumber)
        if let overrideCaps = allowedCapacitiesOverride, !overrideCaps.isEmpty {
            let validCaps = overrideCaps.map(Bus.normalizeCapacity)
            baseConfig = LevelConfig(
                levelNumber: baseConfig.levelNumber,
                layoutArchetype: baseConfig.layoutArchetype,
                gridRows: baseConfig.gridRows,
                gridCols: baseConfig.gridCols,
                holdingBayCount: baseConfig.holdingBayCount,
                allowedCapacities: validCaps,
                colorCount: baseConfig.colorCount,
                queueShuffleWindow: baseConfig.queueShuffleWindow,
                maxColorRunLength: baseConfig.maxColorRunLength,
                targetFillDensity: baseConfig.targetFillDensity,
                mysteryBusRatio: baseConfig.mysteryBusRatio,
                lockedBusCount: baseConfig.lockedBusCount
            )
        }

        let seed = customSeed ?? UInt64.random(in: 1...UInt64.max)
        var rng = SeededRandomGenerator(seed: seed)

        // 1. Build a 100% peelable, 4-direction interlocking traffic jam backwards from the solution
        let built = placeInterlockingJamOnGrid(config: baseConfig, rng: &rng)
        var placedBuses = built.buses
        var obstacleSet = Set(built.obstacles)
        var solutionOrder = built.solutionOrder

        // 1b. Place Garage Tunnels (L28+) using static obstacle/safe corridor cells so no surface bus points into a tunnel wall
        var tunnels = placeGarageTunnels(
            config: baseConfig,
            surfaceBuses: placedBuses,
            obstacleSet: &obstacleSet,
            solutionOrder: solutionOrder,
            rng: &rng
        )

        // 1c. Place Multi-Layer Underground Buses (L35+, layer == 1) underneath covering surface buses
        placeUndergroundBuses(
            config: baseConfig,
            placedBuses: &placedBuses,
            obstacleSet: obstacleSet,
            tunnels: tunnels,
            solutionOrder: &solutionOrder,
            rng: &rng
        )

        // Append each tunnel's queued buses strictly after all surface & underground buses in solutionOrder
        for tunnel in tunnels {
            for queuedBus in tunnel.queuedBuses {
                solutionOrder.append(queuedBus.id)
            }
        }

        // 2. Assign strategic colors (Core + Rare), Mystery (L11+), Ice-Locks (L21+), Split Coaches (L31+), and Rush-Hour Timers (L41+)
        assignColorsAndModifiers(
            buses: &placedBuses,
            tunnels: &tunnels,
            solutionOrder: solutionOrder,
            config: baseConfig,
            rng: &rng
        )

        // 2b. Assign Linked Tandem Pairs (L45+) on orthogonally adjacent simultaneously-unblocked surface buses
        assignLinkedTandemPairs(
            config: baseConfig,
            buses: &placedBuses,
            obstacleSet: obstacleSet,
            tunnels: tunnels,
            solutionOrder: &solutionOrder,
            rng: &rng
        )

        // 2b+. Assign Chameleon Flip Buses (L45+ & chameleonFleet) initialized to exact moveIndex % 2 parity
        assignChameleonBuses(
            config: baseConfig,
            buses: &placedBuses,
            solutionOrder: solutionOrder,
            rng: &rng
        )

        // 2c. Place Color-Keyed Barriers (L22+) on empty cells blocking mid/late buses, keyed to earlier surface buses
        let barriers = placeColorBarriers(
            config: baseConfig,
            buses: placedBuses,
            obstacleSet: obstacleSet,
            tunnels: tunnels,
            solutionOrder: solutionOrder,
            rng: &rng
        )

        // 2c+. Place Alternating Phase Gates (L32+ & phaseCrossroads) on parity-safe exit rays
        let phaseGates = placePhaseGates(
            config: baseConfig,
            buses: placedBuses,
            obstacleSet: obstacleSet,
            tunnels: tunnels,
            barriers: barriers,
            solutionOrder: solutionOrder,
            rng: &rng
        )

        // 2c++. Place Pressure-Plate Bridges (L38+ & bridgeLockdown) held open by strictly later surface buses
        let pressureBridges = placePressureBridges(
            config: baseConfig,
            buses: placedBuses,
            obstacleSet: obstacleSet,
            tunnels: tunnels,
            barriers: barriers,
            phaseGates: phaseGates,
            solutionOrder: solutionOrder,
            rng: &rng
        )

        // 2d. Place Moving Runways (L20+) on active 1-cell strips, avoiding gates/bridges and verified peelable
        let runways = placeMovingRunways(
            config: baseConfig,
            buses: placedBuses,
            obstacleSet: obstacleSet,
            tunnels: tunnels,
            barriers: barriers,
            phaseGates: phaseGates,
            pressureBridges: pressureBridges,
            solutionOrder: solutionOrder,
            rng: &rng
        )

        let obstacles = obstacleSet.sorted { ($0.row, $0.col) < ($1.row, $1.col) }
        let allBusesIncludingTunnels = placedBuses + tunnels.flatMap(\.queuedBuses)

        // 3. Build the 28-row Circle first, followed by Left Queue (queues[0]) and Right Queue (queues[1])
        //    with deterministic no-booster solvability verification (tries richest tactical deferral first,
        //    then progressively tightens deferral/shuffle until guaranteed 100% solvable without boosters).
        let regularBays = max(1, baseConfig.holdingBayCount - 1)
        let desiredDefer: Int
        let desiredWave: Int
        if levelNumber < 2 || baseConfig.hasStrictBoardingGate || regularBays <= 2 {
            desiredDefer = 0
            desiredWave = 6
        } else if baseConfig.hasRestrictedBoardingArc {
            desiredDefer = min(1, max(0, regularBays - 2))
            desiredWave = 8
        } else if levelNumber >= 12 {
            desiredDefer = min(2, max(0, regularBays - 2))
            desiredWave = 10
        } else if levelNumber >= 6 {
            desiredDefer = min(2, max(0, regularBays - 2))
            desiredWave = 9
        } else {
            desiredDefer = min(1, max(0, regularBays - 2))
            desiredWave = 8
        }

        let desiredWindow = levelNumber == 1
            ? 1
            : (baseConfig.hasStrictBoardingGate
                ? max(1, min(2, regularBays - 1))
                : min(regularBays, max(2, baseConfig.queueShuffleWindow + 1)))

        let streamProfiles: [(deferCount: Int, waveSize: Int, windowSize: Int, shuffleChunks: Bool, deferSplitSecondary: Bool)] = [
            (desiredDefer, desiredWave, desiredWindow, levelNumber > 1, true),
            (baseConfig.hasStrictBoardingGate ? 0 : min(1, max(0, regularBays - 2)), 6, max(1, min(2, regularBays - 1)), true, true),
            (0, 6, max(1, min(2, regularBays - 1)), true, false),
            (0, 4, 1, false, false)
        ]

        func findVerifiedLevel(
            runways trialRunways: [MovingRunway],
            phaseGates trialGates: [PhaseGate],
            pressureBridges trialBridges: [PressureBridge]
        ) -> GeneratedLevel? {
            for (attemptIdx, profile) in streamProfiles.enumerated() {
                var streamRng = SeededRandomGenerator(seed: seed &+ UInt64(attemptIdx &* 7919))
                let generatedStreams = buildCircleAndSideQueues(
                    buses: allBusesIncludingTunnels,
                    solutionOrder: solutionOrder,
                    levelNumber: levelNumber,
                    deferCount: profile.deferCount,
                    waveSize: profile.waveSize,
                    windowSize: profile.windowSize,
                    shuffleChunks: profile.shuffleChunks,
                    deferSplitSecondary: profile.deferSplitSecondary,
                    rng: &streamRng
                )
                let candidate = GeneratedLevel(
                    config: baseConfig,
                    buses: placedBuses,
                    obstacles: obstacles,
                    tunnels: tunnels,
                    barriers: barriers,
                    runways: trialRunways,
                    phaseGates: trialGates,
                    pressureBridges: trialBridges,
                    circlePassengers: generatedStreams.circlePassengers,
                    queues: generatedStreams.queues,
                    solutionOrder: solutionOrder
                )
                if verifySolvableWithoutBoosters(candidate) {
                    return candidate
                }
            }
            return nil
        }

        if let verified = findVerifiedLevel(runways: runways, phaseGates: phaseGates, pressureBridges: pressureBridges) {
            return verified
        }
        if !runways.isEmpty,
           let verified = findVerifiedLevel(runways: [], phaseGates: phaseGates, pressureBridges: pressureBridges) {
            return verified
        }
        if !phaseGates.isEmpty || !pressureBridges.isEmpty,
           let verified = findVerifiedLevel(runways: [], phaseGates: [], pressureBridges: []) {
            return verified
        }

        // Guaranteed deterministic fallback (pure solutionOrder stream)
        var fallbackRng = SeededRandomGenerator(seed: seed ^ 0xA5A5_5A5A)
        let fallbackStreams = buildCircleAndSideQueues(
            buses: allBusesIncludingTunnels,
            solutionOrder: solutionOrder,
            levelNumber: levelNumber,
            deferCount: 0,
            waveSize: 4,
            windowSize: 1,
            shuffleChunks: false,
            deferSplitSecondary: false,
            rng: &fallbackRng
        )
        return GeneratedLevel(
            config: baseConfig,
            buses: placedBuses,
            obstacles: obstacles,
            tunnels: tunnels,
            barriers: barriers,
            runways: [],
            phaseGates: [],
            pressureBridges: [],
            circlePassengers: fallbackStreams.circlePassengers,
            queues: fallbackStreams.queues,
            solutionOrder: solutionOrder
        )
    }

    // MARK: - Step 1: Reverse-Built 4-Direction Interlocking Traffic Jam

    private struct CandidatePlacement {
        let r0: Int
        let c0: Int
        let direction: GridDirection
        let capacity: Int
        let score: Int

        func makeCells() -> [GridCoord] {
            let len = Bus.gridLength(forCapacity: capacity)
            let isHoriz = direction.isHorizontal
            var cells: [GridCoord] = []
            cells.reserveCapacity(len)
            switch direction {
            case .up, .left:
                for k in 0..<len {
                    cells.append(isHoriz ? GridCoord(row: r0, col: c0 + k) : GridCoord(row: r0 + k, col: c0))
                }
            case .down, .right:
                for k in stride(from: len - 1, through: 0, by: -1) {
                    cells.append(isHoriz ? GridCoord(row: r0, col: c0 + k) : GridCoord(row: r0 + k, col: c0))
                }
            }
            return cells
        }
    }

    /// Places vehicles backwards from the last bus to exit down to the first bus to exit:
    /// - Every bus has an exact 1:1 cell footprint (`2, 3, 4, or 5` cells for `3, 9, 18, or 27` seats).
    /// - Each newly placed bus has a clear exit ray to the lot perimeter among buses placed before it (which exit after it),
    ///   guaranteeing 100% solvability without ever flipping or breaking layout geometry.
    /// - Prioritizes perpendicular T-junctions and L-locks across existing exit rays so one bus holds up 2–3 others,
    ///   producing deep blocking layers (`5..12+` layers) and a tight opening choice (`3..6` free buses at start).
    private static func placeInterlockingJamOnGrid(
        config: LevelConfig,
        rng: inout SeededRandomGenerator
    ) -> (buses: [Bus], obstacles: [GridCoord], solutionOrder: [UUID]) {
        let rows = config.gridRows
        let cols = config.gridCols
        let gridSize = rows * cols
        let archetype = config.layoutArchetype
        let allowedCaps = config.allowedCapacities.isEmpty ? [3, 9, 18] : config.allowedCapacities
        let targetBuses = archetype.targetBusCount
        let targetFree = config.levelNumber >= 20
            ? min(archetype.targetInitialFreeBuses, 4)
            : (config.levelNumber >= 10 ? min(archetype.targetInitialFreeBuses, 5) : archetype.targetInitialFreeBuses)

        var activeGrid = Array(repeating: false, count: gridSize)
        var activeMask = Set<GridCoord>()
        for r in 0..<rows {
            for c in 0..<cols where archetype.isCellActive(row: r, col: c, rows: rows, cols: cols) {
                activeGrid[r * cols + c] = true
                activeMask.insert(GridCoord(row: r, col: c))
            }
        }

        // Seed static curb/planter obstacles on Levels 10+ (4–10 spaced cells that narrow exit corridors)
        var obstacleSet = Set<GridCoord>()
        var occupiedGrid = Array(repeating: false, count: gridSize)
        if config.levelNumber >= 10 {
            let targetObstacles = min(10, 4 + (config.levelNumber - 10) / 4)
            let candidateObs = activeMask.filter { coord in
                let isNearEdge = coord.row == 0 || coord.row == rows - 1 || coord.col == 0 || coord.col == cols - 1
                let isMidCorridor = (coord.row >= 3 && coord.row <= rows - 4 && coord.col >= 3 && coord.col <= cols - 4)
                return isNearEdge || isMidCorridor
            }.sorted { ($0.row, $0.col) < ($1.row, $1.col) }.shuffled(using: &rng)

            for coord in candidateObs where obstacleSet.count < targetObstacles {
                let tooClose = obstacleSet.contains { abs($0.row - coord.row) <= 2 && abs($0.col - coord.col) <= 2 }
                if !tooClose {
                    obstacleSet.insert(coord)
                    activeMask.remove(coord)
                    activeGrid[coord.row * cols + coord.col] = false
                    occupiedGrid[coord.row * cols + coord.col] = true
                }
            }
        }

        var placedInReverse: [Bus] = []
        var dirCounts: [GridDirection: Int] = [.up: 0, .down: 0, .left: 0, .right: 0]

        let centerR = Double(rows - 1) * 0.5
        let centerC = Double(cols - 1) * 0.5

        // Reusable scratch buffers for O(1) ray checks and bitmask blocker counting
        var rayMaskGrid = Array(repeating: UInt64(0), count: gridSize)
        var clearLeft = Array(repeating: false, count: gridSize)
        var clearRight = Array(repeating: false, count: gridSize)
        var clearUp = Array(repeating: false, count: gridSize)
        var clearDown = Array(repeating: false, count: gridSize)
        var activeLeft = Array(repeating: 0, count: gridSize)
        var activeRight = Array(repeating: 0, count: gridSize)
        var activeUp = Array(repeating: 0, count: gridSize)
        var activeDown = Array(repeating: 0, count: gridSize)

        for step in 0..<targetBuses {
            // 1. Precompute 4-direction ray-clear and active-ray-length DP tables across the 16x16 grid
            for r in 0..<rows {
                let rowBase = r * cols
                clearLeft[rowBase] = true
                activeLeft[rowBase] = 0
                if cols > 1 {
                    for c in 1..<cols {
                        let prev = rowBase + c - 1
                        clearLeft[rowBase + c] = !occupiedGrid[prev] && clearLeft[prev]
                        activeLeft[rowBase + c] = activeLeft[prev] + (activeGrid[prev] ? 1 : 0)
                    }
                }
                clearRight[rowBase + cols - 1] = true
                activeRight[rowBase + cols - 1] = 0
                if cols > 1 {
                    for c in stride(from: cols - 2, through: 0, by: -1) {
                        let next = rowBase + c + 1
                        clearRight[rowBase + c] = !occupiedGrid[next] && clearRight[next]
                        activeRight[rowBase + c] = activeRight[next] + (activeGrid[next] ? 1 : 0)
                    }
                }
            }
            for c in 0..<cols {
                clearUp[c] = true
                activeUp[c] = 0
                if rows > 1 {
                    for r in 1..<rows {
                        let idx = r * cols + c
                        let prev = idx - cols
                        clearUp[idx] = !occupiedGrid[prev] && clearUp[prev]
                        activeUp[idx] = activeUp[prev] + (activeGrid[prev] ? 1 : 0)
                    }
                }
                let bottomIdx = (rows - 1) * cols + c
                clearDown[bottomIdx] = true
                activeDown[bottomIdx] = 0
                if rows > 1 {
                    for r in stride(from: rows - 2, through: 0, by: -1) {
                        let idx = r * cols + c
                        let next = idx + cols
                        clearDown[idx] = !occupiedGrid[next] && clearDown[next]
                        activeDown[idx] = activeDown[next] + (activeGrid[next] ? 1 : 0)
                    }
                }
            }

            // 2. Identify currently free buses and stamp their exit rays into bitmask grid
            for i in 0..<gridSize { rayMaskGrid[i] = 0 }
            var freeCount = 0
            var horizFreeMask: UInt64 = 0
            var vertFreeMask: UInt64 = 0
            var overflowFreeRays: [(ray: Set<GridCoord>, isHoriz: Bool)] = []

            for b in placedInReverse {
                let head = b.headCell
                let headIdx = head.row * cols + head.col
                let isClear: Bool
                switch b.direction {
                case .left:  isClear = clearLeft[headIdx]
                case .right: isClear = clearRight[headIdx]
                case .up:    isClear = clearUp[headIdx]
                case .down:  isClear = clearDown[headIdx]
                }
                guard isClear else { continue }

                let isHoriz = b.direction.isHorizontal
                if freeCount < 64 {
                    let bit = UInt64(1) << freeCount
                    if isHoriz { horizFreeMask |= bit } else { vertFreeMask |= bit }
                    let dRow = b.direction.rowDelta
                    let dCol = b.direction.colDelta
                    var rr = head.row + dRow
                    var cc = head.col + dCol
                    while rr >= 0 && rr < rows && cc >= 0 && cc < cols {
                        rayMaskGrid[rr * cols + cc] |= bit
                        rr += dRow
                        cc += dCol
                    }
                } else {
                    var ray = Set<GridCoord>()
                    var cur = head.step(b.direction)
                    while cur.row >= 0 && cur.row < rows && cur.col >= 0 && cur.col < cols {
                        ray.insert(cur)
                        cur = cur.step(b.direction)
                    }
                    overflowFreeRays.append((ray, isHoriz))
                }
                freeCount += 1
            }

            let progress = Double(step) / Double(max(1, targetBuses - 1))
            let needToReduceFreeBuses = freeCount >= targetFree
            let minDirCount = dirCounts.values.min() ?? 0
            let blockWeight = needToReduceFreeBuses ? 82 : 36
            let dirPenaltyOrBonus: (Int, Int, Int, Int) = (
                dirCounts[.up, default: 0] == minDirCount ? 20 : -(dirCounts[.up, default: 0] - minDirCount) * 7,
                dirCounts[.down, default: 0] == minDirCount ? 20 : -(dirCounts[.down, default: 0] - minDirCount) * 7,
                dirCounts[.left, default: 0] == minDirCount ? 20 : -(dirCounts[.left, default: 0] - minDirCount) * 7,
                dirCounts[.right, default: 0] == minDirCount ? 20 : -(dirCounts[.right, default: 0] - minDirCount) * 7
            )

            var bestCandidates: [CandidatePlacement] = []
            var bestScore = -1_000_000

            // 3. Enumerate valid placements using O(1) flat grid lookups & zero inner-loop heap allocations
            for cap in allowedCaps {
                let len = Bus.gridLength(forCapacity: cap)
                let lenBonus: Int = (len == 5 && step % 4 == 0) ? 22 : ((step % 3 == 0 && len >= 4) ? 10 : ((step % 3 == 1 && len == 3) ? 8 : 0))

                for isHoriz in [true, false] {
                    let maxStartR = isHoriz ? (rows - 1) : (rows - len)
                    let maxStartC = isHoriz ? (cols - len) : (cols - 1)
                    guard maxStartR >= 0 && maxStartC >= 0 else { continue }
                    let dirs: (GridDirection, GridDirection) = isHoriz ? (.left, .right) : (.up, .down)

                    for r0 in 0...maxStartR {
                        for c0 in 0...maxStartC {
                            var validSeg = true
                            var adjBuses = 0
                            var segRayHitMask: UInt64 = 0

                            if isHoriz {
                                let base = r0 * cols + c0
                                for k in 0..<len {
                                    let idx = base + k
                                    if !activeGrid[idx] || occupiedGrid[idx] {
                                        validSeg = false
                                        break
                                    }
                                    segRayHitMask |= rayMaskGrid[idx]
                                    let col = c0 + k
                                    if r0 > 0 && occupiedGrid[idx - cols] { adjBuses += 1 }
                                    if r0 + 1 < rows && occupiedGrid[idx + cols] { adjBuses += 1 }
                                    if col > 0 && occupiedGrid[idx - 1] { adjBuses += 1 }
                                    if col + 1 < cols && occupiedGrid[idx + 1] { adjBuses += 1 }
                                }
                            } else {
                                for k in 0..<len {
                                    let row = r0 + k
                                    let idx = row * cols + c0
                                    if !activeGrid[idx] || occupiedGrid[idx] {
                                        validSeg = false
                                        break
                                    }
                                    segRayHitMask |= rayMaskGrid[idx]
                                    if row > 0 && occupiedGrid[idx - cols] { adjBuses += 1 }
                                    if row + 1 < rows && occupiedGrid[idx + cols] { adjBuses += 1 }
                                    if c0 > 0 && occupiedGrid[idx - 1] { adjBuses += 1 }
                                    if c0 + 1 < cols && occupiedGrid[idx + 1] { adjBuses += 1 }
                                }
                            }

                            guard validSeg else { continue }
                            if step > 0 && adjBuses == 0 && progress < 0.85 {
                                continue
                            }

                            var blockedCount = segRayHitMask.nonzeroBitCount
                            var perpBlockedCount = (segRayHitMask & (isHoriz ? vertFreeMask : horizFreeMask)).nonzeroBitCount
                            if !overflowFreeRays.isEmpty {
                                for entry in overflowFreeRays {
                                    var hits = false
                                    for k in 0..<len {
                                        let coord = isHoriz ? GridCoord(row: r0, col: c0 + k) : GridCoord(row: r0 + k, col: c0)
                                        if entry.ray.contains(coord) {
                                            hits = true
                                            break
                                        }
                                    }
                                    if hits {
                                        blockedCount += 1
                                        if entry.isHoriz != isHoriz {
                                            perpBlockedCount += 1
                                        }
                                    }
                                }
                            }

                            if step >= targetBuses - 5 && freeCount > targetFree && blockedCount == 0 {
                                continue
                            }

                            let adjScore = min(8, adjBuses) * 18
                            let blockScore = blockedCount * blockWeight + perpBlockedCount * 34

                            for dir in [dirs.0, dirs.1] {
                                let rayClear: Bool
                                let activeRayLen: Int
                                let midR: Int
                                let midC: Int
                                let dirScore: Int

                                switch dir {
                                case .left:
                                    let headIdx = r0 * cols + c0
                                    rayClear = clearLeft[headIdx]
                                    activeRayLen = activeLeft[headIdx]
                                    midR = r0
                                    midC = c0 + len / 2
                                    dirScore = dirPenaltyOrBonus.2
                                case .right:
                                    let headIdx = r0 * cols + (c0 + len - 1)
                                    rayClear = clearRight[headIdx]
                                    activeRayLen = activeRight[headIdx]
                                    midR = r0
                                    midC = c0 + (len - 1 - len / 2)
                                    dirScore = dirPenaltyOrBonus.3
                                case .up:
                                    let headIdx = r0 * cols + c0
                                    rayClear = clearUp[headIdx]
                                    activeRayLen = activeUp[headIdx]
                                    midR = r0 + len / 2
                                    midC = c0
                                    dirScore = dirPenaltyOrBonus.0
                                case .down:
                                    let headIdx = (r0 + len - 1) * cols + c0
                                    rayClear = clearDown[headIdx]
                                    activeRayLen = activeDown[headIdx]
                                    midR = r0 + (len - 1 - len / 2)
                                    midC = c0
                                    dirScore = dirPenaltyOrBonus.1
                                }

                                guard rayClear else { continue }

                                let distFromCenter = abs(Double(midR) - centerR) + abs(Double(midC) - centerC)
                                let rayScore = progress < 0.65 ? (activeRayLen * 8) : (max(0, 6 - activeRayLen) * 5)
                                let score = -Int(distFromCenter * 14.0) + adjScore + blockScore + rayScore + dirScore + lenBonus

                                if score > bestScore - 18 {
                                    if score > bestScore {
                                        bestScore = score
                                    }
                                    bestCandidates.append(CandidatePlacement(
                                        r0: r0,
                                        c0: c0,
                                        direction: dir,
                                        capacity: cap,
                                        score: score
                                    ))
                                }
                            }
                        }
                    }
                }
            }

            guard !bestCandidates.isEmpty else { break }
            let topCutoff = bestScore - 12
            let topPool = bestCandidates.filter { $0.score >= topCutoff }
            let chosen = topPool.randomElement(using: &rng) ?? bestCandidates[0]
            let chosenCells = chosen.makeCells()

            let bus = Bus(
                color: .crimson,
                capacity: chosen.capacity,
                direction: chosen.direction,
                cells: chosenCells
            )
            placedInReverse.append(bus)
            for c in chosenCells {
                occupiedGrid[c.row * cols + c.col] = true
            }
            dirCounts[chosen.direction, default: 0] += 1
        }

        // Gap-fill pass: pack any remaining 2- or 3-cell pockets in activeMask that have a clear exit ray
        for extraCap in [9, 3] where allowedCaps.contains(extraCap) {
            let len = Bus.gridLength(forCapacity: extraCap)
            var addedInPass = true
            while addedInPass && placedInReverse.count < targetBuses + 8 {
                addedInPass = false
                for isHoriz in [true, false] {
                    let maxR = isHoriz ? (rows - 1) : (rows - len)
                    let maxC = isHoriz ? (cols - len) : (cols - 1)
                    guard maxR >= 0 && maxC >= 0 else { continue }
                    for r0 in 0...maxR {
                        for c0 in 0...maxC {
                            var fits = true
                            for k in 0..<len {
                                let rr = isHoriz ? r0 : (r0 + k)
                                let cc = isHoriz ? (c0 + k) : c0
                                let idx = rr * cols + cc
                                if !activeGrid[idx] || occupiedGrid[idx] {
                                    fits = false
                                    break
                                }
                            }
                            guard fits else { continue }

                            let seg = (0..<len).map { isHoriz ? GridCoord(row: r0, col: c0 + $0) : GridCoord(row: r0 + $0, col: c0) }
                            for dir in (isHoriz ? [GridDirection.left, .right] : [.up, .down]) {
                                let ord = (dir == .up || dir == .left) ? seg : seg.reversed()
                                var cur = ord[0].step(dir)
                                var clear = true
                                while cur.row >= 0 && cur.row < rows && cur.col >= 0 && cur.col < cols {
                                    if occupiedGrid[cur.row * cols + cur.col] {
                                        clear = false
                                        break
                                    }
                                    cur = cur.step(dir)
                                }
                                if clear {
                                    placedInReverse.append(Bus(color: .crimson, capacity: extraCap, direction: dir, cells: ord))
                                    for c in ord {
                                        occupiedGrid[c.row * cols + c.col] = true
                                    }
                                    addedInPass = true
                                    break
                                }
                            }
                            if addedInPass { break }
                        }
                        if addedInPass { break }
                    }
                }
            }
        }

        // Forward buses on the lot
        var forwardBuses = Array(placedInReverse.reversed())

        // Tighten opening free-bus count to `targetFree` (3..5 free at start) by turning excess
        // outward-facing perimeter buses inward across the lot whenever doing so preserves 100% peelability!
        var lotGrid = makeFlatGrid(buses: forwardBuses, obstacles: obstacleSet, rows: rows, cols: cols)
        var currentFree = Set(forwardBuses.indices.filter {
            lotGrid.isPathClear(for: forwardBuses[$0], ignoringIndexA: $0)
        })
        for idx in currentFree.sorted().shuffled(using: &rng) {
            if currentFree.count <= targetFree { break }
            var flipped = forwardBuses[idx]
            flipped.direction = flipped.direction.opposite
            flipped.cells.reverse()
            // Flip must make this bus blocked at start (reducing free@start) while keeping the lot 100% peelable
            if !lotGrid.isPathClear(for: flipped, ignoringIndexA: idx) {
                var candidateBuses = forwardBuses
                candidateBuses[idx] = flipped
                if isCompletelyPeelable(buses: candidateBuses, obstacles: obstacleSet, rows: rows, cols: cols) {
                    forwardBuses[idx] = flipped
                    lotGrid.markBus(index: idx, busCells: flipped.cells)
                    currentFree.remove(idx)
                }
            }
        }

        // Compute a Depth-First Chain solution order so perimeter decoy buses
        // stay unblocked on the board while their passengers wait deeper in the queues!
        let solutionOrder = computeDepthFirstChainOrder(
            buses: forwardBuses,
            obstacles: obstacleSet,
            rows: rows,
            cols: cols,
            depthBias: config.levelNumber <= 2 ? 0.55 : (config.levelNumber <= 5 ? 0.82 : 0.94),
            rng: &rng
        )
        let sortedObstacles = obstacleSet.sorted { ($0.row, $0.col) < ($1.row, $1.col) }
        return (forwardBuses, sortedObstacles, solutionOrder)
    }

    static func makeFlatGrid(
        buses: [Bus],
        obstacles: Set<GridCoord>,
        rows: Int,
        cols: Int
    ) -> FlatLotGrid {
        var grid = FlatLotGrid(rows: rows, cols: cols)
        for obs in obstacles {
            grid.markSolid(obs)
        }
        for (idx, bus) in buses.enumerated() {
            grid.markBus(index: idx, busCells: bus.cells)
        }
        return grid
    }

    /// Verifies that every bus in `buses` can exit the lot without deadlock.
    private static func isCompletelyPeelable(buses: [Bus], obstacles: Set<GridCoord>, rows: Int, cols: Int) -> Bool {
        var grid = makeFlatGrid(buses: buses, obstacles: obstacles, rows: rows, cols: cols)
        var remaining = Array(buses.indices)
        var freeThisRound: [Int] = []
        while !remaining.isEmpty {
            freeThisRound.removeAll(keepingCapacity: true)
            var stillBlocked: [Int] = []
            stillBlocked.reserveCapacity(remaining.count)
            for idx in remaining {
                if grid.isPathClear(for: buses[idx], ignoringIndexA: idx) {
                    freeThisRound.append(idx)
                } else {
                    stillBlocked.append(idx)
                }
            }
            if freeThisRound.isEmpty { return false }
            for idx in freeThisRound {
                grid.clearBus(busCells: buses[idx].cells)
            }
            remaining = stillBlocked
        }
        return true
    }

    /// Computes a 100% valid peel sequence that follows newly-unblocked interior buses (depth-first chains)
    /// rather than breadth-first peeling all perimeter buses first. This leaves 4–6 unblocked "decoy" buses
    /// around the perimeter whose passengers are deeper in the queues, requiring real lookahead and bay management!
    private static func computeDepthFirstChainOrder(
        buses: [Bus],
        obstacles: Set<GridCoord>,
        rows: Int,
        cols: Int,
        depthBias: Double,
        rng: inout SeededRandomGenerator
    ) -> [UUID] {
        var grid = makeFlatGrid(buses: buses, obstacles: obstacles, rows: rows, cols: cols)
        var remaining = Array(buses.indices)
        var previouslyFree = Array(repeating: false, count: buses.count)
        var order: [UUID] = []
        order.reserveCapacity(buses.count)

        var currentlyFree: [Int] = []
        var newlyUnblocked: [Int] = []

        while !remaining.isEmpty {
            currentlyFree.removeAll(keepingCapacity: true)
            newlyUnblocked.removeAll(keepingCapacity: true)

            for idx in remaining {
                if grid.isPathClear(for: buses[idx], ignoringIndexA: idx) {
                    currentlyFree.append(idx)
                    if !previouslyFree[idx] {
                        newlyUnblocked.append(idx)
                    }
                }
            }
            guard !currentlyFree.isEmpty else {
                // Fallback (never reached since placedInReverse is 100% peelable)
                for idx in remaining { order.append(buses[idx].id) }
                break
            }

            let roll = Double(rng.next() % 1000) / 1000.0
            let chosenIdx: Int
            if !newlyUnblocked.isEmpty && roll < depthBias {
                chosenIdx = newlyUnblocked.randomElement(using: &rng)!
            } else {
                chosenIdx = currentlyFree.randomElement(using: &rng)!
            }

            order.append(buses[chosenIdx].id)
            grid.clearBus(busCells: buses[chosenIdx].cells)
            remaining.removeAll { $0 == chosenIdx }

            for idx in 0..<buses.count { previouslyFree[idx] = false }
            for idx in currentlyFree where idx != chosenIdx {
                previouslyFree[idx] = true
            }
        }

        return order
    }

    public static func isPathClear(
        for bus: Bus,
        amongIndices: Set<Int>,
        allBuses: [Bus],
        obstacles: Set<GridCoord> = [],
        rows: Int,
        cols: Int
    ) -> Bool {
        var occupiedByOthers = obstacles
        for idx in amongIndices {
            let other = allBuses[idx]
            guard other.id != bus.id else { continue }
            for cell in other.cells {
                occupiedByOthers.insert(cell)
            }
        }

        var cursor = bus.headCell.step(bus.direction)
        while cursor.row >= 0 && cursor.row < rows && cursor.col >= 0 && cursor.col < cols {
            if occupiedByOthers.contains(cursor) {
                return false
            }
            cursor = cursor.step(bus.direction)
        }
        return true
    }

    /// Returns all in-bounds grid coordinates strictly ahead of `head` along `direction` to the lot perimeter.
    static func exitRayCells(
        from head: GridCoord,
        direction: GridDirection,
        rows: Int,
        cols: Int
    ) -> [GridCoord] {
        var cells: [GridCoord] = []
        var cursor = head.step(direction)
        while cursor.row >= 0 && cursor.row < rows && cursor.col >= 0 && cursor.col < cols {
            cells.append(cursor)
            cursor = cursor.step(direction)
        }
        return cells
    }
}
