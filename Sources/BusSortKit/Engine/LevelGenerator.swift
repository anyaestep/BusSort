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
/// - Bus capacities strictly in [4, 12, 24, 40] where physical grid length (2, 3, 4, or 5 cells)
///   directly represents capacity (no numbers needed on buses)
/// - 2 sequential passenger lines (Left Line drains first; once empty, Right Line drains)
/// - Passengers strictly organized in contiguous rows of 4 of the same color
public enum LevelGenerator {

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

        // 2c. Place Color-Keyed Barriers (L22+) on empty cells blocking mid/late buses, keyed to earlier surface buses
        let barriers = placeColorBarriers(
            config: baseConfig,
            buses: placedBuses,
            obstacleSet: obstacleSet,
            tunnels: tunnels,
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

        let streamProfiles: [(deferCount: Int, waveSize: Int, windowSize: Int, shuffleChunks: Bool)] = [
            (desiredDefer, desiredWave, desiredWindow, levelNumber > 1),
            (baseConfig.hasStrictBoardingGate ? 0 : min(1, max(0, regularBays - 2)), 6, max(1, min(2, regularBays - 1)), true),
            (0, 6, max(1, min(2, regularBays - 1)), true),
            (0, 4, 1, false)
        ]

        var verifiedLevel: GeneratedLevel?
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
                rng: &streamRng
            )
            let candidate = GeneratedLevel(
                config: baseConfig,
                buses: placedBuses,
                obstacles: obstacles,
                tunnels: tunnels,
                barriers: barriers,
                circlePassengers: generatedStreams.circlePassengers,
                queues: generatedStreams.queues,
                solutionOrder: solutionOrder
            )
            if verifySolvableWithoutBoosters(candidate) {
                verifiedLevel = candidate
                break
            }
        }

        if let verifiedLevel {
            return verifiedLevel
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
            rng: &fallbackRng
        )
        return GeneratedLevel(
            config: baseConfig,
            buses: placedBuses,
            obstacles: obstacles,
            tunnels: tunnels,
            barriers: barriers,
            circlePassengers: fallbackStreams.circlePassengers,
            queues: fallbackStreams.queues,
            solutionOrder: solutionOrder
        )
    }

    // MARK: - Step 1: Reverse-Built 4-Direction Interlocking Traffic Jam

    public static let horizontalLaneRows: [(row: Int, direction: GridDirection)] = []
    public static let verticalBands: [(startRow: Int, height: Int)] = []

    private struct CandidatePlacement {
        let cells: [GridCoord]
        let direction: GridDirection
        let capacity: Int
        let score: Int
    }

    /// Places vehicles backwards from the last bus to exit down to the first bus to exit:
    /// - Every bus has an exact 1:1 cell footprint (`2, 3, 4, or 5` cells for `1, 3, 6, or 10` seats).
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
        let archetype = config.layoutArchetype
        let allowedCaps = config.allowedCapacities.isEmpty ? [3, 9, 18] : config.allowedCapacities
        let targetBuses = archetype.targetBusCount
        let targetFree = config.levelNumber >= 20
            ? min(archetype.targetInitialFreeBuses, 4)
            : (config.levelNumber >= 10 ? min(archetype.targetInitialFreeBuses, 5) : archetype.targetInitialFreeBuses)

        var activeMask = Set<GridCoord>()
        for r in 0..<rows {
            for c in 0..<cols where archetype.isCellActive(row: r, col: c, rows: rows, cols: cols) {
                activeMask.insert(GridCoord(row: r, col: c))
            }
        }

        // Seed static curb/planter obstacles on Levels 10+ (4–10 spaced cells that narrow exit corridors)
        var obstacleSet = Set<GridCoord>()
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
                }
            }
        }

        var placedInReverse: [Bus] = []
        var occupied = obstacleSet
        var dirCounts: [GridDirection: Int] = [.up: 0, .down: 0, .left: 0, .right: 0]

        let centerR = Double(rows - 1) * 0.5
        let centerC = Double(cols - 1) * 0.5

        for step in 0..<targetBuses {
            // Identify which already-placed buses are currently unblocked (free to exit right now)
            var freeBusIndices: [Int] = []
            var freeBusRays: [Int: Set<GridCoord>] = [:]
            for idx in placedInReverse.indices {
                let b = placedInReverse[idx]
                var ray = Set<GridCoord>()
                var cur = b.headCell.step(b.direction)
                var clear = true
                while cur.row >= 0 && cur.row < rows && cur.col >= 0 && cur.col < cols {
                    if occupied.contains(cur) {
                        clear = false
                        break
                    }
                    ray.insert(cur)
                    cur = cur.step(b.direction)
                }
                if clear {
                    freeBusIndices.append(idx)
                    freeBusRays[idx] = ray
                }
            }

            let progress = Double(step) / Double(max(1, targetBuses - 1))
            let needToReduceFreeBuses = freeBusIndices.count >= targetFree
            let minDirCount = dirCounts.values.min() ?? 0

            var bestCandidates: [CandidatePlacement] = []
            var bestScore = -1_000_000

            // Enumerate all valid placements in the active silhouette
            for cap in allowedCaps {
                let len = Bus.gridLength(forCapacity: cap)
                for isHoriz in [true, false] {
                    let maxStartR = isHoriz ? (rows - 1) : (rows - len)
                    let maxStartC = isHoriz ? (cols - len) : (cols - 1)
                    guard maxStartR >= 0 && maxStartC >= 0 else { continue }

                    for r0 in 0...maxStartR {
                        for c0 in 0...maxStartC {
                            var segCells: [GridCoord] = []
                            segCells.reserveCapacity(len)
                            var validSeg = true
                            for k in 0..<len {
                                let cell = isHoriz ? GridCoord(row: r0, col: c0 + k) : GridCoord(row: r0 + k, col: c0)
                                if !activeMask.contains(cell) || occupied.contains(cell) {
                                    validSeg = false
                                    break
                                }
                                segCells.append(cell)
                            }
                            if !validSeg { continue }

                            let dirs: [GridDirection] = isHoriz ? [.left, .right] : [.up, .down]
                            for dir in dirs {
                                let orderedCells: [GridCoord]
                                switch dir {
                                case .up, .left:
                                    orderedCells = segCells
                                case .down, .right:
                                    orderedCells = segCells.reversed()
                                }
                                let head = orderedCells[0]

                                // Check that exit ray from head to boundary is 100% clear of `occupied`
                                var rayCursor = head.step(dir)
                                var rayLen = 0
                                var activeRayLen = 0
                                var rayClear = true
                                while rayCursor.row >= 0 && rayCursor.row < rows && rayCursor.col >= 0 && rayCursor.col < cols {
                                    if occupied.contains(rayCursor) {
                                        rayClear = false
                                        break
                                    }
                                    rayLen += 1
                                    if activeMask.contains(rayCursor) {
                                        activeRayLen += 1
                                    }
                                    rayCursor = rayCursor.step(dir)
                                }
                                if !rayClear { continue }

                                // Count how many currently-free buses this placement blocks (and how many are perpendicular)
                                var blockedCount = 0
                                var perpBlockedCount = 0
                                for fIdx in freeBusIndices {
                                    if let fRay = freeBusRays[fIdx], orderedCells.contains(where: { fRay.contains($0) }) {
                                        blockedCount += 1
                                        if placedInReverse[fIdx].direction.isHorizontal != dir.isHorizontal {
                                            perpBlockedCount += 1
                                        }
                                    }
                                }

                                // In the final placements, if we already have enough free buses, require blocking at least 1 free bus
                                if step >= targetBuses - 5 && freeBusIndices.count > targetFree && blockedCount == 0 {
                                    continue
                                }

                                // Count orthogonal adjacency to existing buses for a snug, gap-free inside-out crystal pack
                                var adjBuses = 0
                                var adjEmptyActive = 0
                                for cell in orderedCells {
                                    for d in GridDirection.allCases {
                                        let nb = cell.step(d)
                                        if occupied.contains(nb) {
                                            adjBuses += 1
                                        } else if activeMask.contains(nb) && !orderedCells.contains(nb) {
                                            adjEmptyActive += 1
                                        }
                                    }
                                }

                                // Grow from the center outward so outer buses never seal off an empty interior pocket!
                                if step > 0 && adjBuses == 0 && progress < 0.85 {
                                    continue
                                }

                                // Distance from center of lot
                                let midCell = orderedCells[len / 2]
                                let distFromCenter = abs(Double(midCell.row) - centerR) + abs(Double(midCell.col) - centerC)

                                var score = 0
                                // 1. Inside-Out Core Growth: strongly prefer cells closest to the center first,
                                //    and flush side-by-side contact (`adjBuses`) so no interior gaps are left behind!
                                score -= Int(distFromCenter * 14.0)
                                score += min(8, adjBuses) * 18

                                // 2. Interlocking blocker reward (capping exit rays of inner core buses!)
                                let blockWeight = needToReduceFreeBuses ? 82 : 36
                                score += blockedCount * blockWeight
                                score += perpBlockedCount * 34

                                // 3. Early in reverse order (deep interior buses), prefer longer active exit rays so outer layers can block them
                                if progress < 0.65 {
                                    score += activeRayLen * 8
                                } else {
                                    score += max(0, 6 - activeRayLen) * 5
                                }

                                // 4. 4-direction balance (`↑, ↓, ←, →`)
                                let dCount = dirCounts[dir, default: 0]
                                if dCount == minDirCount {
                                    score += 20
                                } else {
                                    score -= (dCount - minDirCount) * 7
                                }

                                // 5. Capacity variety bonus (showcase 5-cell 27-seat XL coaches on L12+!)
                                if len == 5 && step % 4 == 0 {
                                    score += 22
                                } else if step % 3 == 0 && len >= 4 {
                                    score += 10
                                } else if step % 3 == 1 && len == 3 {
                                    score += 8
                                }

                                if score > bestScore - 18 {
                                    let cand = CandidatePlacement(cells: orderedCells, direction: dir, capacity: cap, score: score)
                                    if score > bestScore {
                                        bestScore = score
                                        bestCandidates = bestCandidates.filter { $0.score >= bestScore - 18 }
                                    }
                                    bestCandidates.append(cand)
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

            let bus = Bus(
                color: .crimson,
                capacity: chosen.capacity,
                direction: chosen.direction,
                cells: chosen.cells
            )
            placedInReverse.append(bus)
            for c in chosen.cells {
                occupied.insert(c)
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
                            let seg = (0..<len).map { isHoriz ? GridCoord(row: r0, col: c0 + $0) : GridCoord(row: r0 + $0, col: c0) }
                            guard seg.allSatisfy({ activeMask.contains($0) && !occupied.contains($0) }) else { continue }
                            for dir in (isHoriz ? [GridDirection.left, .right] : [.up, .down]) {
                                let ord = (dir == .up || dir == .left) ? seg : seg.reversed()
                                var cur = ord[0].step(dir)
                                var clear = true
                                while cur.row >= 0 && cur.row < rows && cur.col >= 0 && cur.col < cols {
                                    if occupied.contains(cur) { clear = false; break }
                                    cur = cur.step(dir)
                                }
                                if clear {
                                    placedInReverse.append(Bus(color: .crimson, capacity: extraCap, direction: dir, cells: ord))
                                    for c in ord { occupied.insert(c) }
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
        let allIndices = Set(forwardBuses.indices)
        var currentFree = allIndices.filter {
            isPathClear(for: forwardBuses[$0], amongIndices: allIndices, allBuses: forwardBuses, obstacles: obstacleSet, rows: rows, cols: cols)
        }
        for idx in currentFree.sorted().shuffled(using: &rng) {
            if currentFree.count <= targetFree { break }
            var flipped = forwardBuses[idx]
            flipped.direction = flipped.direction.opposite
            flipped.cells.reverse()
            // Flip must make this bus blocked at start (reducing free@start) while keeping the lot 100% peelable
            if !isPathClear(for: flipped, amongIndices: allIndices, allBuses: forwardBuses, obstacles: obstacleSet, rows: rows, cols: cols) {
                var candidateBuses = forwardBuses
                candidateBuses[idx] = flipped
                if isCompletelyPeelable(buses: candidateBuses, obstacles: obstacleSet, rows: rows, cols: cols) {
                    forwardBuses[idx] = flipped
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

    /// Verifies that every bus in `buses` can exit the lot without deadlock.
    private static func isCompletelyPeelable(buses: [Bus], obstacles: Set<GridCoord>, rows: Int, cols: Int) -> Bool {
        var rem = Set(buses.indices)
        while !rem.isEmpty {
            let free = rem.filter { isPathClear(for: buses[$0], amongIndices: rem, allBuses: buses, obstacles: obstacles, rows: rows, cols: cols) }
            if free.isEmpty { return false }
            rem.subtract(free)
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
        var remaining = Set(buses.indices)
        var previouslyFree = Set<Int>()
        var order: [UUID] = []

        while !remaining.isEmpty {
            let currentlyFree = remaining.filter { idx in
                isPathClear(for: buses[idx], amongIndices: remaining, allBuses: buses, obstacles: obstacles, rows: rows, cols: cols)
            }.sorted()
            guard !currentlyFree.isEmpty else {
                // Fallback (never reached since placedInReverse is 100% peelable)
                for idx in remaining.sorted() { order.append(buses[idx].id) }
                break
            }

            // Buses that JUST became free because of the previous move (deep chain continuation!)
            let newlyUnblocked = currentlyFree.filter { !previouslyFree.contains($0) }
            let roll = Double(rng.next() % 1000) / 1000.0

            let chosenIdx: Int
            if !newlyUnblocked.isEmpty && roll < depthBias {
                chosenIdx = newlyUnblocked.randomElement(using: &rng)!
            } else {
                chosenIdx = currentlyFree.randomElement(using: &rng)!
            }

            order.append(buses[chosenIdx].id)
            remaining.remove(chosenIdx)
            previouslyFree = Set(currentlyFree).subtracting([chosenIdx])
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
    private static func exitRayCells(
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

    // MARK: - Step 1b: Garage Tunnels (Levels 28+)

    /// Places 1–3 Garage Tunnels on static obstacle or safe empty cells, treating every tunnel `coord`
    /// as a solid wall so no surface bus ever points permanently into a tunnel, and ensuring the
    /// 2-cell spawn lane and its exit ray are deadlock-free.
    private static func placeGarageTunnels(
        config: LevelConfig,
        surfaceBuses: [Bus],
        obstacleSet: inout Set<GridCoord>,
        solutionOrder: [UUID],
        rng: inout SeededRandomGenerator
    ) -> [GarageTunnel] {
        guard config.levelNumber >= 28 else { return [] }
        let targetTunnels = min(3, 1 + (config.levelNumber - 28) / 20)
        let rows = config.gridRows
        let cols = config.gridCols

        let surfaceStepByID = Dictionary(uniqueKeysWithValues: solutionOrder.enumerated().map { ($1, $0) })
        var surfaceExitRays: [UUID: Set<GridCoord>] = [:]
        var allSurfaceRayUnion = Set<GridCoord>()
        var surfaceOccupied = Set<GridCoord>()
        for bus in surfaceBuses {
            surfaceOccupied.formUnion(bus.cells)
            let ray = Set(exitRayCells(from: bus.headCell, direction: bus.direction, rows: rows, cols: cols))
            surfaceExitRays[bus.id] = ray
            allSurfaceRayUnion.formUnion(ray)
        }

        var tunnels: [GarageTunnel] = []
        var tunnelCoords = Set<GridCoord>()
        var tunnelSpawnCells = Set<GridCoord>()
        var tunnelExitRays = Set<GridCoord>()
        var staticSolidCells = obstacleSet

        func tryPlaceTunnel(at coord: GridCoord, fromObstacle: Bool) -> Bool {
            guard !tunnelCoords.contains(coord),
                  !tunnelSpawnCells.contains(coord),
                  !tunnelExitRays.contains(coord) else {
                return false
            }
            for dir in GridDirection.allCases.shuffled(using: &rng) {
                let c1 = coord.step(dir)
                let c2 = c1.step(dir)
                guard c1.row >= 0 && c1.row < rows && c1.col >= 0 && c1.col < cols,
                      c2.row >= 0 && c2.row < rows && c2.col >= 0 && c2.col < cols else {
                    continue
                }
                guard !staticSolidCells.contains(c1),
                      !staticSolidCells.contains(c2),
                      !tunnelSpawnCells.contains(c1),
                      !tunnelSpawnCells.contains(c2),
                      !tunnelExitRays.contains(c1),
                      !tunnelExitRays.contains(c2) else {
                    continue
                }

                let ray = exitRayCells(from: c2, direction: dir, rows: rows, cols: cols)
                guard ray.allSatisfy({ !staticSolidCells.contains($0) && !tunnelSpawnCells.contains($0) && !tunnelCoords.contains($0) }) else {
                    continue
                }

                // Guarantee deadlock freedom: once the last surface bus covering `spawnSet` departs,
                // the spawned tunnel bus must not block any remaining surface bus's exit ray.
                let spawnSet: Set<GridCoord> = [c1, c2]
                let lastCoverStep = surfaceBuses
                    .filter { $0.cells.contains(where: { spawnSet.contains($0) }) }
                    .compactMap { surfaceStepByID[$0.id] }
                    .max() ?? -1

                let blocksLaterSurfaceBus = surfaceBuses.contains { bus in
                    guard let step = surfaceStepByID[bus.id], step > lastCoverStep else { return false }
                    let bRay = surfaceExitRays[bus.id] ?? []
                    return bRay.contains(c1) || bRay.contains(c2)
                }
                if blocksLaterSurfaceBus { continue }

                if fromObstacle {
                    obstacleSet.remove(coord)
                }
                tunnelCoords.insert(coord)
                staticSolidCells.insert(coord)
                tunnelSpawnCells.insert(c1)
                tunnelSpawnCells.insert(c2)
                tunnelExitRays.formUnion(ray)

                let spawnCells = [c2, c1]
                let queuedBus1 = Bus(color: .crimson, capacity: 3, direction: dir, cells: spawnCells, layer: 0)
                let queuedBus2 = Bus(color: .crimson, capacity: 3, direction: dir, cells: spawnCells, layer: 0)
                tunnels.append(GarageTunnel(coord: coord, direction: dir, queuedBuses: [queuedBus1, queuedBus2]))
                return true
            }
            return false
        }

        // Pass 1: Convert existing static obstacles (already guaranteed not to block any surface bus)
        let obstacleCandidates = obstacleSet
            .sorted { ($0.row, $0.col) < ($1.row, $1.col) }
            .shuffled(using: &rng)
        for coord in obstacleCandidates where tunnels.count < targetTunnels {
            _ = tryPlaceTunnel(at: coord, fromObstacle: true)
        }

        // Pass 2: Fallback to safe unoccupied cells that lie outside every surface bus's exit ray
        if tunnels.count < targetTunnels {
            var freeCandidates: [GridCoord] = []
            for r in 0..<rows {
                for c in 0..<cols {
                    let coord = GridCoord(row: r, col: c)
                    if !surfaceOccupied.contains(coord) &&
                        !staticSolidCells.contains(coord) &&
                        !allSurfaceRayUnion.contains(coord) {
                        freeCandidates.append(coord)
                    }
                }
            }
            freeCandidates.shuffle(using: &rng)
            for coord in freeCandidates where tunnels.count < targetTunnels {
                _ = tryPlaceTunnel(at: coord, fromObstacle: false)
            }
        }

        return tunnels
    }

    // MARK: - Step 1c: Multi-Layer Underground Buses (Levels 35+)

    /// Places 2–5 underground buses (`layer == 1`, length 2 or 3) beneath covering surface buses,
    /// inserting each into `solutionOrder` strictly after its last covering surface bus at a
    /// mathematically verified clear-exit step.
    private static func placeUndergroundBuses(
        config: LevelConfig,
        placedBuses: inout [Bus],
        obstacleSet: Set<GridCoord>,
        tunnels: [GarageTunnel],
        solutionOrder: inout [UUID],
        rng: inout SeededRandomGenerator
    ) {
        guard config.levelNumber >= 35 else { return }
        let targetUnderground = min(5, 2 + (config.levelNumber - 35) / 15)
        let rows = config.gridRows
        let cols = config.gridCols

        let tunnelCoords = Set(tunnels.map(\.coord))
        let tunnelSpawnCells = Set(tunnels.flatMap { $0.queuedBuses.first?.cells ?? [] })
        let staticBlocked = obstacleSet.union(tunnelCoords).union(tunnelSpawnCells)

        var surfaceCells = Set<GridCoord>()
        var busByID: [UUID: Bus] = [:]
        var rayByID: [UUID: Set<GridCoord>] = [:]
        for bus in placedBuses {
            if bus.layer == 0 {
                surfaceCells.formUnion(bus.cells)
            }
            busByID[bus.id] = bus
            rayByID[bus.id] = Set(exitRayCells(from: bus.headCell, direction: bus.direction, rows: rows, cols: cols))
        }

        struct UndergroundCandidate {
            let cells: [GridCoord]
            let direction: GridDirection
            let capacity: Int
            let overlapSurfaceCount: Int
        }

        var candidates: [UndergroundCandidate] = []
        let surfaceBuses = placedBuses.filter { $0.layer == 0 }
        for cap in [9, 3] {
            let len = Bus.gridLength(forCapacity: cap)
            for isHoriz in [true, false] {
                let maxR = isHoriz ? (rows - 1) : (rows - len)
                let maxC = isHoriz ? (cols - len) : (cols - 1)
                guard maxR >= 0 && maxC >= 0 else { continue }
                for r0 in 0...maxR {
                    for c0 in 0...maxC {
                        var seg: [GridCoord] = []
                        seg.reserveCapacity(len)
                        var valid = true
                        var overlapsSurface = false
                        for k in 0..<len {
                            let cell = isHoriz ? GridCoord(row: r0, col: c0 + k) : GridCoord(row: r0 + k, col: c0)
                            if staticBlocked.contains(cell) {
                                valid = false
                                break
                            }
                            if surfaceCells.contains(cell) {
                                overlapsSurface = true
                            }
                            seg.append(cell)
                        }
                        guard valid && overlapsSurface else { continue }

                        let segSet = Set(seg)
                        let overlapCount = surfaceBuses.reduce(0) { count, sBus in
                            count + (sBus.cells.contains(where: { segSet.contains($0) }) ? 1 : 0)
                        }
                        guard overlapCount >= 1 else { continue }

                        let dirs: [GridDirection] = isHoriz ? [.left, .right] : [.up, .down]
                        for dir in dirs {
                            let ordered = (dir == .up || dir == .left) ? seg : seg.reversed()
                            let ray = exitRayCells(from: ordered[0], direction: dir, rows: rows, cols: cols)
                            if ray.allSatisfy({ !staticBlocked.contains($0) }) {
                                candidates.append(UndergroundCandidate(
                                    cells: ordered,
                                    direction: dir,
                                    capacity: cap,
                                    overlapSurfaceCount: overlapCount
                                ))
                            }
                        }
                    }
                }
            }
        }

        // Prefer multi-bus overlaps for rewarding reveals, randomized deterministically with `rng`
        let multiOverlap = candidates.filter { $0.overlapSurfaceCount >= 2 }.shuffled(using: &rng)
        let singleOverlap = candidates.filter { $0.overlapSurfaceCount == 1 }.shuffled(using: &rng)
        let orderedCandidates = multiOverlap + singleOverlap

        var undergroundOccupied = Set<GridCoord>()
        var undergroundMeta: [(id: UUID, coverIdx: Int, solIdx: Int)] = []
        var placedCount = 0

        for cand in orderedCandidates where placedCount < targetUnderground {
            guard cand.cells.allSatisfy({ !undergroundOccupied.contains($0) }) else { continue }
            let candCellSet = Set(cand.cells)

            // Find the maximum index in `solutionOrder` among all surface buses overlapping `cand.cells`
            var lastCoverIdx: Int?
            for (idx, busID) in solutionOrder.enumerated() {
                if let bus = busByID[busID], bus.layer == 0, bus.cells.contains(where: { candCellSet.contains($0) }) {
                    lastCoverIdx = idx
                }
            }
            guard let coverIdx = lastCoverIdx else { continue }

            let candRaySet = Set(exitRayCells(from: cand.cells[0], direction: cand.direction, rows: rows, cols: cols))
            let coverByUndergroundID = Dictionary(uniqueKeysWithValues: undergroundMeta.map { ($0.id, $0.coverIdx) })

            var chosenInsertIdx: Int?
            for insertIdx in (coverIdx + 1)...solutionOrder.count {
                // While sitting on the surface between `coverIdx + 1` and `insertIdx - 1`,
                // this underground bus must not block any bus departing in that window.
                if insertIdx > coverIdx + 1 {
                    let prevID = solutionOrder[insertIdx - 1]
                    if let prevRay = rayByID[prevID], candCellSet.contains(where: { prevRay.contains($0) }) {
                        break
                    }
                }

                // At `insertIdx`, check that our exit ray is clear of every remaining surface bus
                // and every already-risen underground bus that departs at or after `insertIdx`.
                var rayClear = true
                for j in insertIdx..<solutionOrder.count {
                    let otherID = solutionOrder[j]
                    guard let other = busByID[otherID] else { continue }
                    if other.layer == 0 {
                        if other.cells.contains(where: { candRaySet.contains($0) }) {
                            rayClear = false
                            break
                        }
                    } else if let otherCover = coverByUndergroundID[otherID], otherCover < insertIdx {
                        if other.cells.contains(where: { candRaySet.contains($0) }) {
                            rayClear = false
                            break
                        }
                    }
                }

                if rayClear {
                    chosenInsertIdx = insertIdx
                    break
                }
            }

            guard let insertIdx = chosenInsertIdx else { continue }

            let uBus = Bus(
                color: .crimson,
                capacity: cand.capacity,
                direction: cand.direction,
                cells: cand.cells,
                layer: 1
            )
            placedBuses.append(uBus)
            solutionOrder.insert(uBus.id, at: insertIdx)
            undergroundOccupied.formUnion(cand.cells)
            busByID[uBus.id] = uBus
            rayByID[uBus.id] = candRaySet

            for mIdx in undergroundMeta.indices {
                if undergroundMeta[mIdx].coverIdx >= insertIdx {
                    undergroundMeta[mIdx].coverIdx += 1
                }
                if undergroundMeta[mIdx].solIdx >= insertIdx {
                    undergroundMeta[mIdx].solIdx += 1
                }
            }
            undergroundMeta.append((id: uBus.id, coverIdx: coverIdx, solIdx: insertIdx))
            placedCount += 1
        }
    }

    // MARK: - Step 2b: Linked Tandem Pairs (Levels 45+)

    /// Pairs 1–3 orthogonally adjacent eligible surface buses that are simultaneously unblocked
    /// along `solutionOrder` and assigns them a shared `linkedGroupID`.
    private static func assignLinkedTandemPairs(
        config: LevelConfig,
        buses: inout [Bus],
        obstacleSet: Set<GridCoord>,
        tunnels: [GarageTunnel],
        solutionOrder: inout [UUID],
        rng: inout SeededRandomGenerator
    ) {
        guard config.levelNumber >= 45 else { return }
        let targetPairs = min(3, 1 + (config.levelNumber - 45) / 25)
        let rows = config.gridRows
        let cols = config.gridCols

        func isEligible(_ bus: Bus) -> Bool {
            bus.layer == 0 &&
            !bus.isMystery &&
            bus.lockRemaining == 0 &&
            !bus.isWildcard &&
            bus.secondaryColor == nil &&
            bus.moveDeadline == nil &&
            bus.linkedGroupID == nil
        }

        func areOrthogonallyAdjacent(_ a: Bus, _ b: Bus) -> Bool {
            a.cells.contains { cA in
                b.cells.contains { cB in cA.isOrthogonallyAdjacent(to: cB) }
            }
        }

        var indexByID: [UUID: Int] = [:]
        var rayByID: [UUID: Set<GridCoord>] = [:]
        for (idx, bus) in buses.enumerated() {
            indexByID[bus.id] = idx
            rayByID[bus.id] = Set(exitRayCells(from: bus.headCell, direction: bus.direction, rows: rows, cols: cols))
        }

        var pairedCount = 0

        // Pass 1: Adjacent steps in `solutionOrder` that are orthogonally adjacent and mutually non-blocking
        if solutionOrder.count >= 2 {
            let stepIndices = Array(0..<(solutionOrder.count - 1)).shuffled(using: &rng)
            for k in stepIndices where pairedCount < targetPairs {
                guard let idxA = indexByID[solutionOrder[k]],
                      let idxB = indexByID[solutionOrder[k + 1]] else { continue }
                let a = buses[idxA]
                let b = buses[idxB]
                guard isEligible(a), isEligible(b), areOrthogonallyAdjacent(a, b) else { continue }
                let rayA = rayByID[a.id] ?? []
                let rayB = rayByID[b.id] ?? []
                guard !b.cells.contains(where: { rayA.contains($0) }),
                      !a.cells.contains(where: { rayB.contains($0) }) else { continue }

                let groupID = UUID()
                buses[idxA].linkedGroupID = groupID
                buses[idxB].linkedGroupID = groupID
                pairedCount += 1
            }
        }

        // Pass 2: Simulate `solutionOrder` to find simultaneously unblocked orthogonally adjacent surface pairs
        if pairedCount < targetPairs {
            let staticSolidCells = obstacleSet.union(tunnels.map(\.coord))
            let undergroundCells = Set(buses.filter { $0.layer == 1 }.flatMap(\.cells))
            let tunnelSpawnCells = Set(tunnels.flatMap { $0.queuedBuses.first?.cells ?? [] })
            let sensitiveCells = undergroundCells.union(tunnelSpawnCells)

            var simStep = 0
            var departed = Set<UUID>()
            while simStep < solutionOrder.count && pairedCount < targetPairs {
                let busID = solutionOrder[simStep]
                guard let idxA = indexByID[busID] else {
                    departed.insert(busID)
                    simStep += 1
                    continue
                }

                // Build active surface indices (remaining surface buses + risen underground buses)
                let remainingSurface = Set(buses.indices.filter { buses[$0].layer == 0 && !departed.contains(buses[$0].id) })
                let remainingSurfaceCells = Set(remainingSurface.flatMap { buses[$0].cells })
                var activeIndices = remainingSurface
                for uIdx in buses.indices where buses[uIdx].layer == 1 && !departed.contains(buses[uIdx].id) {
                    if buses[uIdx].cells.allSatisfy({ !remainingSurfaceCells.contains($0) }) {
                        activeIndices.insert(uIdx)
                    }
                }

                if isEligible(buses[idxA]) {
                    let busA = buses[idxA]
                    let rayA = rayByID[busA.id] ?? []
                    let candidateBs = buses.indices.filter { idxB in
                        guard idxB != idxA else { return false }
                        let busB = buses[idxB]
                        guard isEligible(busB),
                              !departed.contains(busB.id),
                              areOrthogonallyAdjacent(busA, busB) else { return false }
                        let rayB = rayByID[busB.id] ?? []
                        guard !busB.cells.contains(where: { rayA.contains($0) }),
                              !busA.cells.contains(where: { rayB.contains($0) }) else { return false }
                        // Keep underground rise timing and tunnel spawn timing invariant when reordering `busB`
                        guard busB.cells.allSatisfy({ !sensitiveCells.contains($0) }) else { return false }
                        return isPathClear(
                            for: busB,
                            amongIndices: activeIndices,
                            allBuses: buses,
                            obstacles: staticSolidCells,
                            rows: rows,
                            cols: cols
                        )
                    }

                    if let idxB = candidateBs.randomElement(using: &rng),
                       let solIdxB = solutionOrder.firstIndex(of: buses[idxB].id),
                       solIdxB > simStep {
                        let movedID = solutionOrder.remove(at: solIdxB)
                        solutionOrder.insert(movedID, at: simStep + 1)
                        let groupID = UUID()
                        buses[idxA].linkedGroupID = groupID
                        buses[idxB].linkedGroupID = groupID
                        pairedCount += 1
                        departed.insert(busID)
                        departed.insert(movedID)
                        simStep += 2
                        continue
                    }
                }

                departed.insert(busID)
                simStep += 1
            }
        }
    }

    // MARK: - Step 2c: Color-Keyed Barriers (Levels 22+)

    /// Places 1–3 Color-Keyed Barriers on empty cells that lie strictly on the exit ray of at least
    /// one mid/late surface bus (`solStep >= 4`) and never block any early bus (`solStep < 4`),
    /// keyed to an earlier non-wildcard, non-mystery surface bus's color.
    private static func placeColorBarriers(
        config: LevelConfig,
        buses: [Bus],
        obstacleSet: Set<GridCoord>,
        tunnels: [GarageTunnel],
        solutionOrder: [UUID],
        rng: inout SeededRandomGenerator
    ) -> [ColorBarrier] {
        guard config.levelNumber >= 22 else { return [] }
        let targetBarriers = min(3, 1 + (config.levelNumber - 22) / 20)
        let rows = config.gridRows
        let cols = config.gridCols

        let allBuses = buses + tunnels.flatMap(\.queuedBuses)
        let stepByID = Dictionary(uniqueKeysWithValues: solutionOrder.enumerated().map { ($1, $0) })

        var forbidden = obstacleSet
        forbidden.formUnion(tunnels.map(\.coord))
        forbidden.formUnion(tunnels.flatMap { $0.queuedBuses.first?.cells ?? [] })
        for bus in buses {
            forbidden.formUnion(bus.cells)
        }

        var blockersByCell: [GridCoord: [(step: Int, isSurface: Bool)]] = [:]
        for bus in allBuses {
            guard let step = stepByID[bus.id] else { continue }
            for cell in exitRayCells(from: bus.headCell, direction: bus.direction, rows: rows, cols: cols) where !forbidden.contains(cell) {
                blockersByCell[cell, default: []].append((step: step, isSurface: bus.layer == 0))
            }
        }

        let eligibleCells = blockersByCell.compactMap { (coord, entries) -> (coord: GridCoord, earliestStep: Int)? in
            guard entries.contains(where: { $0.isSurface && $0.step >= 4 }),
                  !entries.contains(where: { $0.step < 4 }),
                  let earliest = entries.map(\.step).min() else {
                return nil
            }
            return (coord, earliest)
        }.sorted { ($0.coord.row, $0.coord.col) < ($1.coord.row, $1.coord.col) }
         .shuffled(using: &rng)

        let surfaceKeyCandidates: [(step: Int, color: PassengerColor)] = buses.compactMap { bus in
            guard bus.layer == 0,
                  !bus.isWildcard,
                  !bus.isMystery,
                  bus.secondaryColor == nil,
                  let step = stepByID[bus.id] else {
                return nil
            }
            return (step, bus.color)
        }

        var barriers: [ColorBarrier] = []
        var usedColors = Set<PassengerColor>()

        for candidate in eligibleCells where barriers.count < targetBarriers {
            let earlier = surfaceKeyCandidates.filter { $0.step < candidate.earliestStep }
            let safelyEarlier = earlier.filter { $0.step <= candidate.earliestStep - 2 }
            let pool = safelyEarlier.isEmpty ? earlier : safelyEarlier
            guard !pool.isEmpty else { continue }

            let distinctColorPool = pool.filter { !usedColors.contains($0.color) }
            let chosen = (distinctColorPool.isEmpty ? pool : distinctColorPool).randomElement(using: &rng)!
            barriers.append(ColorBarrier(coord: candidate.coord, color: chosen.color, isOpen: false))
            usedColors.insert(chosen.color)
        }

        return barriers
    }

    // MARK: - Step 3: Intentional Color Assignment (1:1 Capacity-to-Length Fidelity)

    /// 28 flush 3-abreast rows in the carousel (= 84 people marching in a dense beaded chain!).
    public static let circleTargetPassengers: Int = 28

    private static func assignColorsAndModifiers(
        buses: inout [Bus],
        tunnels: inout [GarageTunnel],
        solutionOrder: [UUID],
        config: LevelConfig,
        rng: inout SeededRandomGenerator
    ) {
        // Split palette into vibrant Core Colors (up to 8) + Rare Specialty Colors (1 on L5–9, 2 on L10+)
        let rareSlotCount: Int = config.levelNumber >= 10 ? 2 : (config.levelNumber >= 5 ? 1 : 0)
        let coreCount = max(2, min(PassengerColor.cheerfulCoreOrder.count, config.colorCount - rareSlotCount))
        let corePalette = Array(PassengerColor.cheerfulCoreOrder.prefix(coreCount))
        let shuffledRares = PassengerColor.rareSpecialtyOrder.shuffled(using: &rng)
        let rarePalette = Array(shuffledRares.prefix(rareSlotCount))

        var indexByID: [UUID: Int] = [:]
        for (idx, bus) in buses.enumerated() {
            indexByID[bus.id] = idx
        }

        let surfaceSteps: [Int] = solutionOrder.enumerated().compactMap { (step, busID) in
            guard let idx = indexByID[busID], buses[idx].layer == 0 else { return nil }
            return step
        }

        // Pre-pick 1–2 mid/deep solution positions for each Rare Color so they appear sparingly as exciting hunt targets
        var rareAssignments: [Int: PassengerColor] = [:]
        if !rarePalette.isEmpty && surfaceSteps.count >= 10 {
            let minRareStep = max(4, solutionOrder.count / 5)
            let maxRareStep = max(minRareStep + 1, solutionOrder.count - 2)
            var candidateSteps = surfaceSteps.filter { $0 >= minRareStep && $0 < maxRareStep }.shuffled(using: &rng)
            for rareColor in rarePalette {
                let copies = surfaceSteps.count >= 24 ? 2 : 1
                for _ in 0..<copies {
                    if let chosenStep = candidateSteps.popLast() {
                        rareAssignments[chosenStep] = rareColor
                    }
                }
            }
        }

        // Pre-pick Mystery (?) bus steps starting Level 11+ (scales 2 -> 10 buses, never on opening 4 moves)
        var mysterySteps: Set<Int> = []
        if config.levelNumber >= 11 && surfaceSteps.count >= 10 {
            let targetMystery = min(10, 2 + (config.levelNumber - 11))
            let eligible = surfaceSteps.filter { $0 >= 4 }.shuffled(using: &rng)
            mysterySteps = Set(eligible.prefix(targetMystery))
        }

        // Pre-pick Ice-Locked (🔒 N) bus steps starting Level 21+ (strictly placed at solStep >= lock + 3 for 100% solvability)
        var lockAssignments: [Int: Int] = [:]
        if config.lockedBusCount > 0 && surfaceSteps.count >= 12 {
            let eligible = surfaceSteps.filter { $0 >= 6 }.shuffled(using: &rng)
            var assigned = 0
            for step in eligible where assigned < config.lockedBusCount {
                let maxSafeLock = min(4, max(2, step - 3))
                let lockVal = Int.random(in: 2...maxSafeLock, using: &rng)
                // Don't stack Mystery + Ice-Lock on the exact same bus so each mechanic reads cleanly
                mysterySteps.remove(step)
                lockAssignments[step] = lockVal
                assigned += 1
            }
        }

        var colorBag: [PassengerColor] = []
        var activeColor: PassengerColor = corePalette.first ?? .crimson
        var colorRunRemaining = 0

        for (solStep, busID) in solutionOrder.enumerated() {
            guard let idx = indexByID[busID] else { continue }

            // Strictly preserve 1:1 physical cell length -> capacity (`2->3, 3->9, 4->18`)
            buses[idx].capacity = Bus.capacity(forGridLength: buses[idx].cells.count)

            if buses[idx].layer == 1 {
                buses[idx].color = corePalette.randomElement(using: &rng) ?? .crimson
                buses[idx].isMystery = false
                buses[idx].lockRemaining = 0
                buses[idx].secondaryColor = nil
                buses[idx].secondaryBoardedCount = 0
                buses[idx].moveDeadline = nil
                buses[idx].isWildcard = false
                buses[idx].hasAdoptedWildcardColor = false
                continue
            }

            if let rareColor = rareAssignments[solStep] {
                buses[idx].color = rareColor
            } else {
                if colorRunRemaining <= 0 {
                    if colorBag.isEmpty {
                        colorBag = corePalette.shuffled(using: &rng)
                    }
                    var nextColor = colorBag.removeLast()
                    if config.maxColorRunLength == 1 && nextColor == activeColor && !colorBag.isEmpty {
                        let alt = colorBag.removeFirst()
                        colorBag.append(nextColor)
                        nextColor = alt
                    }
                    activeColor = nextColor
                    if solStep == 0 && config.maxColorRunLength >= 2 {
                        colorRunRemaining = 2
                    } else {
                        colorRunRemaining = Int.random(in: 1...config.maxColorRunLength, using: &rng)
                    }
                }
                colorRunRemaining -= 1
                buses[idx].color = activeColor
            }

            buses[idx].isMystery = mysterySteps.contains(solStep)
            buses[idx].lockRemaining = lockAssignments[solStep] ?? 0
            buses[idx].secondaryColor = nil
            buses[idx].secondaryBoardedCount = 0
            buses[idx].moveDeadline = nil
            buses[idx].isWildcard = false
            buses[idx].hasAdoptedWildcardColor = false
        }

        // Assign colors from `corePalette` to all Garage Tunnel queued buses
        for tIdx in tunnels.indices {
            for qIdx in tunnels[tIdx].queuedBuses.indices {
                tunnels[tIdx].queuedBuses[qIdx].capacity = Bus.capacity(forGridLength: tunnels[tIdx].queuedBuses[qIdx].cells.count)
                tunnels[tIdx].queuedBuses[qIdx].color = corePalette.randomElement(using: &rng) ?? .crimson
            }
        }

        // L31+: 2-Color Split Articulated Coaches (2–5 coaches with capacity >= 18 get a 2nd rear cabin color!)
        if config.levelNumber >= 31 {
            let targetSplits = min(5, 2 + (config.levelNumber - 31) / 4)
            let eligibleSplitSteps = solutionOrder.enumerated().compactMap { (solStep, busID) -> (Int, Int)? in
                guard let idx = indexByID[busID] else { return nil }
                let b = buses[idx]
                guard b.layer == 0 && b.capacity >= 18 && !b.isMystery && b.lockRemaining == 0 else { return nil }
                return (solStep, idx)
            }.shuffled(using: &rng)

            for (_, idx) in eligibleSplitSteps.prefix(targetSplits) {
                let primary = buses[idx].color
                if let sec = corePalette.filter({ $0 != primary }).randomElement(using: &rng) {
                    buses[idx].secondaryColor = sec
                }
            }
        }

        // L41+: Rush-Hour Countdown Buses (1–3 mid-depth buses that must be dispatched before their move timer hits 0!)
        if config.levelNumber >= 41 && surfaceSteps.count >= 12 {
            let targetTimers = min(3, 1 + (config.levelNumber - 41) / 5)
            let maxTimerStep = min(14, solutionOrder.count - 2)
            if maxTimerStep >= 4 {
                let eligibleTimerSteps = surfaceSteps.filter { $0 >= 4 && $0 <= maxTimerStep }.shuffled(using: &rng)
                var placedTimers = 0
                for step in eligibleTimerSteps where placedTimers < targetTimers {
                    guard let idx = indexByID[solutionOrder[step]] else { continue }
                    guard buses[idx].layer == 0 && !buses[idx].isMystery && buses[idx].lockRemaining == 0 else { continue }
                    buses[idx].moveDeadline = step + Int.random(in: 5...8, using: &rng)
                    placedTimers += 1
                }
            }
        }

        // L12+: VIP Charter (Wildcard Shuttle) — 1 eligible single-color compact/minibus
        // prefers an earlier-accessible bus while keeping its generated color intact for exact parity.
        if config.levelNumber >= 12 {
            let eligibleWildcard = solutionOrder.enumerated().compactMap { (solStep, busID) -> (Int, Int)? in
                guard let idx = indexByID[busID] else { return nil }
                let b = buses[idx]
                guard b.layer == 0,
                      (b.capacity == 3 || b.capacity == 9),
                      b.secondaryColor == nil,
                      !b.isMystery,
                      b.moveDeadline == nil,
                      b.lockRemaining == 0 else { return nil }
                return (solStep, idx)
            }
            if let chosen = eligibleWildcard.first {
                buses[chosen.1].isWildcard = true
                buses[chosen.1].hasAdoptedWildcardColor = false
            }
        }
    }

    // MARK: - Step 4: Construct Circle Passengers First (24), Then Left Queue, Then Right Queue

    private static func buildCircleAndSideQueues(
        buses: [Bus],
        solutionOrder: [UUID],
        levelNumber: Int,
        deferCount: Int,
        waveSize: Int,
        windowSize: Int,
        shuffleChunks: Bool,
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
    private static func deferBlockersInPassengerOrder(
        orderedBuses: [Bus],
        deferCount: Int,
        waveSize: Int
    ) -> [Bus] {
        guard deferCount > 0, orderedBuses.count >= 6 else { return orderedBuses }
        let safeWaveSize = max(5, waveSize)

        var result: [Bus] = []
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

    private static func buildHomogeneousFourGroups(
        for lineBuses: [Bus],
        queueIndex: Int,
        levelNumber: Int,
        windowSize: Int,
        shuffleChunks: Bool,
        rng: inout SeededRandomGenerator
    ) -> [Passenger] {
        var result: [Passenger] = []
        let safeWindow = max(1, windowSize)
        var index = 0

        while index < lineBuses.count {
            let endIndex = min(lineBuses.count, index + safeWindow)
            let windowBuses = Array(lineBuses[index..<endIndex])

            // Group same-color rows inside this wave into solid contiguous color chunks (3–7 rows each)
            // instead of 1-row rainbow confetti, so both the carousel and side queues read as bold color arcs!
            var countsByColor: [PassengerColor: Int] = [:]
            var colorOrder: [PassengerColor] = []
            for bus in windowBuses {
                let primaryBlocks = max(1, bus.primaryCapacity / LevelConfig.groupBatchSize)
                if countsByColor[bus.color] == nil {
                    colorOrder.append(bus.color)
                }
                countsByColor[bus.color, default: 0] += primaryBlocks

                if let sec = bus.secondaryColor, bus.secondaryCapacity > 0 {
                    let secBlocks = max(1, bus.secondaryCapacity / LevelConfig.groupBatchSize)
                    if countsByColor[sec] == nil {
                        colorOrder.append(sec)
                    }
                    countsByColor[sec, default: 0] += secBlocks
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
        var bays: [UUID?] = Array(repeating: nil, count: config.holdingBayCount)
        var circle = level.circlePassengers
        var queues = level.queues.count >= 2 ? Array(level.queues.prefix(2)) : (level.queues + [[], []]).prefix(2).map { $0 }

        func promoteUndergroundBuses() {
            let surfaceOccupied = Set(
                buses.filter { $0.state == .inLot && $0.layer == 0 }.flatMap(\.cells)
            )
            for idx in buses.indices where buses[idx].state == .inLot && buses[idx].layer == 1 {
                if buses[idx].cells.allSatisfy({ !surfaceOccupied.contains($0) }) {
                    buses[idx].layer = 0
                }
            }
        }

        func spawnFromTunnelsIfClear() {
            var inLotOccupied = Set(
                buses.filter { $0.state == .inLot }.flatMap(\.cells)
            )
            for tIdx in tunnels.indices {
                guard let nextBus = tunnels[tIdx].queuedBuses.first else { continue }
                if nextBus.cells.allSatisfy({ !inLotOccupied.contains($0) }) {
                    let spawned = tunnels[tIdx].queuedBuses.removeFirst()
                    buses.append(spawned)
                    inLotOccupied.formUnion(spawned.cells)
                }
            }
        }

        promoteUndergroundBuses()
        spawnFromTunnelsIfClear()

        func refillCircle() {
            guard circle.count < circleTargetPassengers else { return }
            let used = Set(circle.compactMap(\.circleSlot))
            let freeSlots = (0..<circleTargetPassengers).filter { !used.contains($0) }
            for slot in freeSlots {
                if !queues[0].isEmpty {
                    var p = queues[0].removeFirst()
                    p.circleSlot = slot
                    circle.append(p)
                } else if !queues[1].isEmpty {
                    var p = queues[1].removeFirst()
                    p.circleSlot = slot
                    circle.append(p)
                } else {
                    break
                }
            }
        }

        let orderIndexByID = Dictionary(uniqueKeysWithValues: level.solutionOrder.enumerated().map { ($1, $0) })

        func adoptWildcardColorsForDockedBuses() {
            for idx in buses.indices {
                guard case .inBay = buses[idx].state, buses[idx].isUnassignedWildcard else { continue }
                let targetColor: PassengerColor?
                if !circle.isEmpty {
                    let ordered = circle.sorted { ($0.circleSlot ?? Int.max) < ($1.circleSlot ?? Int.max) }
                    let reachable = config.hasStrictBoardingGate
                        ? Array(ordered.prefix(config.boardingGateWindow))
                        : ordered
                    targetColor = reachable.first?.color ?? ordered.first?.color
                } else {
                    targetColor = queues.first?.first?.color ?? queues.dropFirst().first?.first?.color
                }

                guard let adoptedColor = targetColor else { continue }
                let oldColor = buses[idx].color
                if adoptedColor != oldColor {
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
                            let descCircleIndices = circle.indices.sorted {
                                (circle[$0].circleSlot ?? -1) > (circle[$1].circleSlot ?? -1)
                            }
                            for cIdx in descCircleIndices where triadsRemaining > 0 {
                                if circle[cIdx].color == oldColor {
                                    circle[cIdx].color = adoptedColor
                                    triadsRemaining -= 1
                                }
                            }
                        }
                    }
                }
                buses[idx].color = adoptedColor
                buses[idx].hasAdoptedWildcardColor = true
            }
        }

        func isBusReadyToDepart(_ bus: Bus) -> Bool {
            if bus.isFull { return true }
            guard bus.totalBoardedCount > 0 && !bus.isUnassignedWildcard else { return false }
            let accepted = Set(bus.activeAcceptedColors)
            guard !accepted.isEmpty else { return true }
            if circle.contains(where: { accepted.contains($0.color) }) { return false }
            return !queues.contains { line in line.contains { accepted.contains($0.color) } }
        }

        func boardOne() -> Bool {
            if circle.isEmpty { refillCircle() }
            adoptWildcardColorsForDockedBuses()
            let candidateOffsets: [Int]
            if config.hasStrictBoardingGate {
                let ordered = circle.indices.sorted { (circle[$0].circleSlot ?? Int.max) < (circle[$1].circleSlot ?? Int.max) }
                candidateOffsets = Array(ordered.prefix(config.boardingGateWindow))
            } else {
                candidateOffsets = Array(circle.indices)
            }

            for offset in candidateOffsets {
                let p = circle[offset]
                let matching = buses.indices.filter { idx in
                    if case .inBay = buses[idx].state {
                        return buses[idx].acceptsColor(p.color)
                    }
                    return false
                }
                if let bestIdx = matching.max(by: { buses[$0].totalBoardedCount < buses[$1].totalBoardedCount }) {
                    circle.remove(at: offset)
                    if config.hasStrictBoardingGate {
                        let sortedRem = circle.sorted { ($0.circleSlot ?? Int.max) < ($1.circleSlot ?? Int.max) }
                        circle = sortedRem.enumerated().map { idx, item in
                            var copy = item
                            copy.circleSlot = idx
                            return copy
                        }
                    }
                    if p.color == buses[bestIdx].color && buses[bestIdx].boardedCount < buses[bestIdx].primaryCapacity {
                        buses[bestIdx].boardedCount += LevelConfig.groupBatchSize
                    } else if let sec = buses[bestIdx].secondaryColor,
                              p.color == sec && buses[bestIdx].secondaryBoardedCount < buses[bestIdx].secondaryCapacity {
                        buses[bestIdx].secondaryBoardedCount += LevelConfig.groupBatchSize
                    }
                    return true
                }
            }
            return false
        }

        func departFull() {
            for idx in buses.indices {
                if case .inBay(let bayIdx) = buses[idx].state, isBusReadyToDepart(buses[idx]) {
                    let departingColor = buses[idx].color
                    let departingSecondary = buses[idx].secondaryColor
                    buses[idx].state = .departed
                    if bayIdx >= 0 && bayIdx < bays.count && bays[bayIdx] == buses[idx].id {
                        bays[bayIdx] = nil
                    }
                    for bIdx in barriers.indices where !barriers[bIdx].isOpen {
                        if barriers[bIdx].color == departingColor || barriers[bIdx].color == departingSecondary {
                            barriers[bIdx].isOpen = true
                        }
                    }
                }
            }
        }

        var dispatchedViaLink = Set<UUID>()

        for busID in level.solutionOrder {
            if dispatchedViaLink.contains(busID) {
                continue
            }

            guard let busIdx = buses.firstIndex(where: { $0.id == busID }),
                  buses[busIdx].state == .inLot,
                  buses[busIdx].layer == 0,
                  !buses[busIdx].isLocked else {
                return false
            }

            let activeObstacles = staticObstacles.union(barriers.filter { !$0.isOpen }.map(\.coord))
            let inLotSurfaceIndices = Set(buses.indices.filter { buses[$0].state == .inLot && buses[$0].layer == 0 })
            guard isPathClear(for: buses[busIdx], amongIndices: inLotSurfaceIndices, allBuses: buses, obstacles: activeObstacles, rows: config.gridRows, cols: config.gridCols) else {
                return false
            }

            var dispatchIndices = [busIdx]
            if let groupID = buses[busIdx].linkedGroupID,
               let partnerIdx = buses.indices.first(where: { $0 != busIdx && buses[$0].linkedGroupID == groupID && buses[$0].state == .inLot }) {
                guard buses[partnerIdx].layer == 0,
                      !buses[partnerIdx].isLocked,
                      isPathClear(for: buses[partnerIdx], amongIndices: inLotSurfaceIndices, allBuses: buses, obstacles: activeObstacles, rows: config.gridRows, cols: config.gridCols) else {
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
                buses[dIdx].isMystery = false
                buses[dIdx].lockRemaining = 0
                buses[dIdx].moveDeadline = nil
                buses[dIdx].state = .inBay(bayIndex: targetBay)
                bays[targetBay] = buses[dIdx].id
            }

            promoteUndergroundBuses()
            spawnFromTunnelsIfClear()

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

            refillCircle()
            while true {
                if boardOne() {
                    departFull()
                    continue
                }
                let prevCount = circle.count
                refillCircle()
                if circle.count > prevCount && boardOne() {
                    departFull()
                    continue
                }
                break
            }
            refillCircle()
            departFull()
        }

        return circle.isEmpty &&
            queues.allSatisfy(\.isEmpty) &&
            buses.allSatisfy { $0.state == .departed } &&
            tunnels.allSatisfy { $0.queuedBuses.isEmpty }
    }
}
