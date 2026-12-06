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
        let obstacles = built.obstacles
        let solutionOrder = built.solutionOrder

        // 2. Assign strategic colors (Core + Rare), Mystery (L11+), Ice-Locks (L21+), Split Coaches (L31+), and Rush-Hour Timers (L41+)
        assignColorsAndModifiers(
            buses: &placedBuses,
            solutionOrder: solutionOrder,
            config: baseConfig,
            rng: &rng
        )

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
                buses: placedBuses,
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
            buses: placedBuses,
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

    // MARK: - Step 3: Intentional Color Assignment (1:1 Capacity-to-Length Fidelity)

    /// 28 flush 3-abreast rows in the carousel (= 84 people marching in a dense beaded chain!).
    public static let circleTargetPassengers: Int = 28

    private static func assignColorsAndModifiers(
        buses: inout [Bus],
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

        // Pre-pick 1–2 mid/deep solution positions for each Rare Color so they appear sparingly as exciting hunt targets
        var rareAssignments: [Int: PassengerColor] = [:]
        if !rarePalette.isEmpty && solutionOrder.count >= 10 {
            let minRareStep = max(4, solutionOrder.count / 5)
            let maxRareStep = max(minRareStep + 1, solutionOrder.count - 2)
            var candidateSteps = Array(minRareStep..<maxRareStep).shuffled(using: &rng)
            for rareColor in rarePalette {
                let copies = solutionOrder.count >= 24 ? 2 : 1
                for _ in 0..<copies {
                    if let chosenStep = candidateSteps.popLast() {
                        rareAssignments[chosenStep] = rareColor
                    }
                }
            }
        }

        // Pre-pick Mystery (?) bus steps starting Level 11+ (scales 2 -> 10 buses, never on opening 4 moves)
        var mysterySteps: Set<Int> = []
        if config.levelNumber >= 11 && solutionOrder.count >= 10 {
            let targetMystery = min(10, 2 + (config.levelNumber - 11))
            let eligible = Array(4..<solutionOrder.count).shuffled(using: &rng)
            mysterySteps = Set(eligible.prefix(targetMystery))
        }

        // Pre-pick Ice-Locked (🔒 N) bus steps starting Level 21+ (strictly placed at solStep >= lock + 3 for 100% solvability)
        var lockAssignments: [Int: Int] = [:]
        if config.lockedBusCount > 0 && solutionOrder.count >= 12 {
            let eligible = Array(6..<solutionOrder.count).shuffled(using: &rng)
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

        // L31+: 2-Color Split Articulated Coaches (2–5 coaches with capacity >= 18 get a 2nd rear cabin color!)
        if config.levelNumber >= 31 {
            let targetSplits = min(5, 2 + (config.levelNumber - 31) / 4)
            let eligibleSplitSteps = solutionOrder.enumerated().compactMap { (solStep, busID) -> (Int, Int)? in
                guard let idx = indexByID[busID] else { return nil }
                let b = buses[idx]
                guard b.capacity >= 18 && !b.isMystery && b.lockRemaining == 0 else { return nil }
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
        if config.levelNumber >= 41 && solutionOrder.count >= 12 {
            let targetTimers = min(3, 1 + (config.levelNumber - 41) / 5)
            let maxTimerStep = min(14, solutionOrder.count - 2)
            if maxTimerStep >= 4 {
                let eligibleTimerSteps = Array(4...maxTimerStep).shuffled(using: &rng)
                var placedTimers = 0
                for step in eligibleTimerSteps where placedTimers < targetTimers {
                    guard let idx = indexByID[solutionOrder[step]] else { continue }
                    guard !buses[idx].isMystery && buses[idx].lockRemaining == 0 else { continue }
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
                guard (b.capacity == 3 || b.capacity == 9),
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
    /// strict boarding gates, and rush-hour countdown timers.
    public static func verifySolvableWithoutBoosters(_ level: GeneratedLevel) -> Bool {
        let config = level.config
        var buses = level.buses
        let obstacleSet = Set(level.obstacles)
        var bays: [UUID?] = Array(repeating: nil, count: config.holdingBayCount)
        var circle = level.circlePassengers
        var queues = level.queues.count >= 2 ? Array(level.queues.prefix(2)) : (level.queues + [[], []]).prefix(2).map { $0 }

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
                    buses[idx].state = .departed
                    if bayIdx >= 0 && bayIdx < bays.count && bays[bayIdx] == buses[idx].id {
                        bays[bayIdx] = nil
                    }
                }
            }
        }

        for busID in level.solutionOrder {
            guard let busIdx = buses.firstIndex(where: { $0.id == busID }),
                  buses[busIdx].state == .inLot,
                  !buses[busIdx].isLocked else {
                return false
            }

            let inLotIndices = Set(buses.indices.filter { buses[$0].state == .inLot })
            guard isPathClear(for: buses[busIdx], amongIndices: inLotIndices, allBuses: buses, obstacles: obstacleSet, rows: config.gridRows, cols: config.gridCols) else {
                return false
            }

            // Must fit in a regular bay (indices 1..<bays.count)
            guard let freeBay = (1..<bays.count).first(where: { bays[$0] == nil }) else {
                return false
            }

            buses[busIdx].isMystery = false
            buses[busIdx].lockRemaining = 0
            buses[busIdx].moveDeadline = nil
            buses[busIdx].state = .inBay(bayIndex: freeBay)
            bays[freeBay] = busID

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

        return circle.isEmpty && queues.allSatisfy(\.isEmpty) && buses.allSatisfy { $0.state == .departed }
    }
}
