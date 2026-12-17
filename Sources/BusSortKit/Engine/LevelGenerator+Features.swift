import Foundation

extension LevelGenerator {

    // MARK: - Step 1b: Garage Tunnels (Levels 28+)

    /// Places 1–3 Garage Tunnels on static obstacle or safe empty cells, treating every tunnel `coord`
    /// as a solid wall so no surface bus ever points permanently into a tunnel, and ensuring the
    /// 2-cell spawn lane and its exit ray are deadlock-free.
    static func placeGarageTunnels(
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
    static func placeUndergroundBuses(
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

        var surfaceBusIdxAtCell = Array(repeating: -1, count: rows * cols)
        var busByID: [UUID: Bus] = [:]
        var rayByID: [UUID: Set<GridCoord>] = [:]
        for (idx, bus) in placedBuses.enumerated() {
            if bus.layer == 0 {
                for cell in bus.cells where cell.row >= 0 && cell.row < rows && cell.col >= 0 && cell.col < cols {
                    surfaceBusIdxAtCell[cell.row * cols + cell.col] = idx
                }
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
                        var overlapCount = 0
                        var seenOwnerA = -1
                        var seenOwnerB = -1

                        for k in 0..<len {
                            let cell = isHoriz ? GridCoord(row: r0, col: c0 + k) : GridCoord(row: r0 + k, col: c0)
                            if staticBlocked.contains(cell) {
                                valid = false
                                break
                            }
                            let owner = surfaceBusIdxAtCell[cell.row * cols + cell.col]
                            if owner >= 0 && owner != seenOwnerA && owner != seenOwnerB {
                                if seenOwnerA == -1 { seenOwnerA = owner }
                                else if seenOwnerB == -1 { seenOwnerB = owner }
                                overlapCount += 1
                            }
                            seg.append(cell)
                        }
                        guard valid && overlapCount >= 1 else { continue }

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
        var coverByUndergroundID: [UUID: Int] = [:]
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
                    coverByUndergroundID[undergroundMeta[mIdx].id] = undergroundMeta[mIdx].coverIdx
                }
                if undergroundMeta[mIdx].solIdx >= insertIdx {
                    undergroundMeta[mIdx].solIdx += 1
                }
            }
            undergroundMeta.append((id: uBus.id, coverIdx: coverIdx, solIdx: insertIdx))
            coverByUndergroundID[uBus.id] = coverIdx
            placedCount += 1
        }
    }

    // MARK: - Step 2b: Linked Tandem Pairs (Levels 45+)

    /// Pairs 1–3 orthogonally adjacent eligible surface buses that are simultaneously unblocked
    /// along `solutionOrder` and assigns them a shared `linkedGroupID`.
    static func assignLinkedTandemPairs(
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
            bus.linkedGroupID == nil &&
            bus.requiredUnlockColor == nil &&
            !bus.isChameleon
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

        // Pass 2: Simulate `solutionOrder` incrementally with `FlatLotGrid` to find simultaneously unblocked pairs
        if pairedCount < targetPairs {
            var grid = FlatLotGrid(rows: rows, cols: cols)
            for obs in obstacleSet { grid.markSolid(obs) }
            for tunnel in tunnels { grid.markSolid(tunnel.coord) }

            let undergroundCells = Set(buses.filter { $0.layer == 1 }.flatMap(\.cells))
            let tunnelSpawnCells = Set(tunnels.flatMap { $0.queuedBuses.first?.cells ?? [] })
            let sensitiveCells = undergroundCells.union(tunnelSpawnCells)

            var departed = Set<UUID>()
            for idx in buses.indices where buses[idx].layer == 0 {
                grid.markBus(index: idx, busCells: buses[idx].cells)
            }
            var undergroundIndices = buses.indices.filter { buses[$0].layer == 1 }
            // Track any underground buses already uncovered at start
            var remainingUnderground: [Int] = []
            for uIdx in undergroundIndices {
                if buses[uIdx].cells.allSatisfy({ grid.value(row: $0.row, col: $0.col) < 0 }) {
                    grid.markBus(index: uIdx, busCells: buses[uIdx].cells)
                } else {
                    remainingUnderground.append(uIdx)
                }
            }
            undergroundIndices = remainingUnderground

            var simStep = 0
            while simStep < solutionOrder.count && pairedCount < targetPairs {
                let busID = solutionOrder[simStep]
                guard let idxA = indexByID[busID] else {
                    departed.insert(busID)
                    simStep += 1
                    continue
                }

                // Promote any underground buses whose covering surface cells are now clear
                var nextRemainingUnderground: [Int] = []
                for uIdx in undergroundIndices {
                    if !departed.contains(buses[uIdx].id) {
                        if buses[uIdx].cells.allSatisfy({ grid.value(row: $0.row, col: $0.col) == FlatLotGrid.emptyCell }) {
                            grid.markBus(index: uIdx, busCells: buses[uIdx].cells)
                        } else {
                            nextRemainingUnderground.append(uIdx)
                        }
                    }
                }
                undergroundIndices = nextRemainingUnderground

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
                        return grid.isPathClear(for: busB, ignoringIndexA: idxB)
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
                        grid.clearBus(busCells: buses[idxA].cells)
                        grid.clearBus(busCells: buses[idxB].cells)
                        simStep += 2
                        continue
                    }
                }

                departed.insert(busID)
                grid.clearBus(busCells: buses[idxA].cells)
                simStep += 1
            }
        }
    }

    // MARK: - Step 2c: Color-Keyed Barriers (Levels 22+)

    /// Places 1–3 Color-Keyed Barriers on empty cells that lie strictly on the exit ray of at least
    /// one mid/late surface bus (`solStep >= 4`) and never block any early bus (`solStep < 4`),
    /// keyed to an earlier non-wildcard, non-mystery surface bus's color.
    static func placeColorBarriers(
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

    // MARK: - Move-Index Map Helper (Accounts for Linked Tandem Pairs)

    /// Maps each bus ID in `solutionOrder` to its exact dispatch move index (0-based),
    /// counting a Linked Tandem Pair dispatched together as 1 move.
    static func moveIndexMap(buses: [Bus], solutionOrder: [UUID]) -> [UUID: Int] {
        var busByID: [UUID: Bus] = [:]
        busByID.reserveCapacity(buses.count)
        for b in buses { busByID[b.id] = b }

        var result: [UUID: Int] = [:]
        result.reserveCapacity(solutionOrder.count)
        var consumed = Set<UUID>()
        var moveIdx = 0

        for busID in solutionOrder {
            if consumed.contains(busID) { continue }
            result[busID] = moveIdx
            consumed.insert(busID)
            if let bus = busByID[busID], let groupID = bus.linkedGroupID {
                if let partner = buses.first(where: { $0.id != busID && $0.linkedGroupID == groupID }) {
                    result[partner.id] = moveIdx
                    consumed.insert(partner.id)
                }
            }
            moveIdx += 1
        }
        return result
    }

    // MARK: - Step 2b+: Chameleon Flip Buses (Levels 45+ & `chameleonFleet`)

    /// Assigns Chameleon Flip Buses that swap between two colors on every move while `.inLot`.
    /// Initialized using exact `moveIndex % 2` so along `solutionOrder` each bus lands on its parity color.
    static func assignChameleonBuses(
        config: LevelConfig,
        buses: inout [Bus],
        solutionOrder: [UUID],
        rng: inout SeededRandomGenerator
    ) {
        guard config.levelNumber >= 45 || config.levelMutator == .chameleonFleet else { return }
        let targetCount: Int = config.levelMutator == .chameleonFleet
            ? min(6, max(4, config.levelNumber / 40 + 3))
            : min(3, 2 + (config.levelNumber - 45) / 35)

        let coreCount = max(3, min(PassengerColor.cheerfulCoreOrder.count, config.colorCount))
        let corePalette = Array(PassengerColor.cheerfulCoreOrder.prefix(coreCount))
        let moveByID = moveIndexMap(buses: buses, solutionOrder: solutionOrder)

        var eligibleIndices: [Int] = []
        for idx in buses.indices {
            let b = buses[idx]
            guard b.layer == 0,
                  !b.isMystery,
                  b.lockRemaining == 0,
                  !b.isWildcard,
                  b.secondaryColor == nil,
                  b.moveDeadline == nil,
                  b.linkedGroupID == nil,
                  b.requiredUnlockColor == nil,
                  !b.color.isRare,
                  (moveByID[b.id] ?? 0) >= 2 else { continue }
            eligibleIndices.append(idx)
        }
        eligibleIndices.shuffle(using: &rng)

        var placed = 0
        for idx in eligibleIndices where placed < targetCount {
            let parityColor = buses[idx].color
            guard let altColor = corePalette.filter({ $0 != parityColor }).randomElement(using: &rng) else { continue }
            let moveIdx = moveByID[buses[idx].id] ?? 0
            buses[idx].chameleonParityColor = parityColor
            if moveIdx % 2 == 0 {
                buses[idx].color = parityColor
                buses[idx].chameleonAlternateColor = altColor
            } else {
                // Odd solution move -> start on altColor so `moveIdx` flips land cleanly on `parityColor`
                buses[idx].color = altColor
                buses[idx].chameleonAlternateColor = parityColor
            }
            placed += 1
        }
    }

    // MARK: - Step 2c+: Alternating Phase Gates (Levels 32+ & `phaseCrossroads`)

    /// Places 1–2 Alternating Phase Gates (2–3 on `phaseCrossroads`) on empty exit-ray cells where
    /// all crossing buses share the same `moveIndex % 2` parity, guaranteeing 100% booster-free solvability.
    static func placePhaseGates(
        config: LevelConfig,
        buses: [Bus],
        obstacleSet: Set<GridCoord>,
        tunnels: [GarageTunnel],
        barriers: [ColorBarrier],
        solutionOrder: [UUID],
        rng: inout SeededRandomGenerator
    ) -> [PhaseGate] {
        guard config.levelNumber >= 32 || config.levelMutator == .phaseCrossroads else { return [] }
        let targetGates: Int = config.levelMutator == .phaseCrossroads
            ? 3
            : (config.levelNumber >= 55 ? 2 : 1)
        let rows = config.gridRows
        let cols = config.gridCols

        var forbidden = obstacleSet
        forbidden.formUnion(tunnels.map(\.coord))
        forbidden.formUnion(tunnels.flatMap { $0.queuedBuses.first?.cells ?? [] })
        forbidden.formUnion(barriers.map(\.coord))
        for bus in buses {
            forbidden.formUnion(bus.cells)
        }

        let moveByID = moveIndexMap(buses: buses, solutionOrder: solutionOrder)
        let allBuses = buses + tunnels.flatMap(\.queuedBuses)

        var crossingMovesByCell: [GridCoord: [Int]] = [:]
        for bus in allBuses {
            guard let moveIdx = moveByID[bus.id] else { continue }
            let ray = exitRayCells(from: bus.headCell, direction: bus.direction, rows: rows, cols: cols)
            for cell in ray where !forbidden.contains(cell) {
                crossingMovesByCell[cell, default: []].append(moveIdx)
            }
        }

        var candidateCells: [(coord: GridCoord, parity: Int)] = []
        for (coord, moves) in crossingMovesByCell {
            guard let maxMove = moves.max(), maxMove >= 2 else { continue }
            let parity = moves[0] % 2
            if moves.allSatisfy({ $0 % 2 == parity }) {
                candidateCells.append((coord, parity))
            }
        }
        candidateCells.sort { ($0.coord.row, $0.coord.col) < ($1.coord.row, $1.coord.col) }
        candidateCells.shuffle(using: &rng)

        var gates: [PhaseGate] = []
        var usedCoords = Set<GridCoord>()
        for cand in candidateCells where gates.count < targetGates {
            guard !usedCoords.contains(cand.coord) else { continue }
            // Keep gates spaced apart for clean board readability
            if usedCoords.contains(where: { abs($0.row - cand.coord.row) + abs($0.col - cand.coord.col) <= 2 }) {
                continue
            }
            usedCoords.insert(cand.coord)
            gates.append(PhaseGate(coord: cand.coord, phaseGroup: cand.parity, isOpen: cand.parity == 0))
        }
        return gates
    }

    // MARK: - Step 2c++: Pressure-Plate Bridges (Levels 38+ & `bridgeLockdown`)

    /// Places 1 Pressure-Plate Bridge (2 on `bridgeLockdown`) pairing a bridge tile on a bus's exit ray
    /// with a pressure plate underneath a surface bus that departs STRICTLY LATER in `solutionOrder`.
    static func placePressureBridges(
        config: LevelConfig,
        buses: [Bus],
        obstacleSet: Set<GridCoord>,
        tunnels: [GarageTunnel],
        barriers: [ColorBarrier],
        phaseGates: [PhaseGate],
        solutionOrder: [UUID],
        rng: inout SeededRandomGenerator
    ) -> [PressureBridge] {
        guard config.levelNumber >= 38 || config.levelMutator == .bridgeLockdown else { return [] }
        let targetBridges: Int = config.levelMutator == .bridgeLockdown ? 2 : 1
        let rows = config.gridRows
        let cols = config.gridCols

        var occupiedOrFeature = obstacleSet
        occupiedOrFeature.formUnion(tunnels.map(\.coord))
        occupiedOrFeature.formUnion(tunnels.flatMap { $0.queuedBuses.first?.cells ?? [] })
        occupiedOrFeature.formUnion(barriers.map(\.coord))
        occupiedOrFeature.formUnion(phaseGates.map(\.coord))

        var allBusCells = Set<GridCoord>()
        for bus in buses { allBusCells.formUnion(bus.cells) }
        let bridgeForbidden = occupiedOrFeature.union(allBusCells)

        let stepByID = Dictionary(uniqueKeysWithValues: solutionOrder.enumerated().map { ($1, $0) })
        let allBuses = buses + tunnels.flatMap(\.queuedBuses)

        var maxCrossingStepByCell: [GridCoord: Int] = [:]
        var crossingCountByCell: [GridCoord: Int] = [:]
        for bus in allBuses {
            guard let step = stepByID[bus.id] else { continue }
            let ray = exitRayCells(from: bus.headCell, direction: bus.direction, rows: rows, cols: cols)
            for cell in ray where !bridgeForbidden.contains(cell) {
                crossingCountByCell[cell, default: 0] += 1
                maxCrossingStepByCell[cell] = max(maxCrossingStepByCell[cell] ?? -1, step)
            }
        }

        // Eligible holding buses sitting on a plate (surface, non-mystery, non-tandem, departing late enough)
        let holdingCandidates = buses.filter { bus in
            bus.layer == 0 &&
            !bus.isMystery &&
            bus.linkedGroupID == nil &&
            !bus.cells.isEmpty &&
            !occupiedOrFeature.contains(bus.cells[0])
        }.shuffled(using: &rng)

        var bridgeCandidates = maxCrossingStepByCell
            .filter { (crossingCountByCell[$0.key] ?? 0) >= 1 && $0.value >= 1 }
            .map { ($0.key, $0.value) }
            .sorted { ($0.0.row, $0.0.col) < ($1.0.row, $1.0.col) }
        bridgeCandidates.shuffle(using: &rng)

        var bridges: [PressureBridge] = []
        var usedBridgeCoords = Set<GridCoord>()
        var usedPlateBusIDs = Set<UUID>()
        var usedColors = Set<PassengerColor>()

        for (bridgeCoord, maxCrossStep) in bridgeCandidates where bridges.count < targetBridges {
            guard !usedBridgeCoords.contains(bridgeCoord) else { continue }
            // Find a holding bus P whose solution step is strictly AFTER every bus crossing `bridgeCoord`
            guard let holder = holdingCandidates.first(where: { bus in
                guard !usedPlateBusIDs.contains(bus.id),
                      let holderStep = stepByID[bus.id],
                      holderStep > maxCrossStep else { return false }
                let plateCoord = bus.cells[0]
                return plateCoord != bridgeCoord && !usedBridgeCoords.contains(plateCoord)
            }) else { continue }

            let accentColor = !usedColors.contains(holder.color)
                ? holder.color
                : (PassengerColor.cheerfulCoreOrder.first { !usedColors.contains($0) } ?? holder.color)
            usedColors.insert(accentColor)
            usedPlateBusIDs.insert(holder.id)
            usedBridgeCoords.insert(bridgeCoord)
            usedBridgeCoords.insert(holder.cells[0])
            bridges.append(
                PressureBridge(
                    plateCoord: holder.cells[0],
                    bridgeCoord: bridgeCoord,
                    color: accentColor
                )
            )
        }
        return bridges
    }

    // MARK: - Step 2d: Moving Runways (Levels 20+)

    /// Places 1 Moving Runway on Levels 20–39 and up to 2 Moving Runways on Levels 40+.
    /// Each runway is a contiguous 1-cell-wide strip (length 5–9) of active lot cells containing
    /// at least one surface bus oriented along the strip's axis, with zero obstacles, tunnels,
    /// tunnel spawn cells, barriers, phase gates, or pressure bridges, verified to keep the lot 100% peelable along `solutionOrder`.
    static func placeMovingRunways(
        config: LevelConfig,
        buses: [Bus],
        obstacleSet: Set<GridCoord>,
        tunnels: [GarageTunnel],
        barriers: [ColorBarrier],
        phaseGates: [PhaseGate] = [],
        pressureBridges: [PressureBridge] = [],
        solutionOrder: [UUID],
        rng: inout SeededRandomGenerator
    ) -> [MovingRunway] {
        guard config.levelNumber >= 20 else { return [] }
        let targetRunways = config.levelNumber >= 40 ? 2 : 1
        let rows = config.gridRows
        let cols = config.gridCols
        let archetype = config.layoutArchetype

        var forbidden = obstacleSet
        forbidden.formUnion(tunnels.map(\.coord))
        forbidden.formUnion(tunnels.flatMap { $0.queuedBuses.first?.cells ?? [] })
        forbidden.formUnion(barriers.map(\.coord))
        forbidden.formUnion(phaseGates.map(\.coord))
        for bridge in pressureBridges {
            forbidden.insert(bridge.plateCoord)
            forbidden.insert(bridge.bridgeCoord)
        }

        let surfaceBuses = buses.filter { $0.state == .inLot && $0.layer == 0 }
        var surfaceOccupied = Set<GridCoord>()
        for bus in surfaceBuses {
            surfaceOccupied.formUnion(bus.cells)
        }

        struct RunwayCandidate {
            let cells: [GridCoord]
            let isHorizontal: Bool
            let ridingCount: Int
        }

        var candidates: [RunwayCandidate] = []

        func scanLine(_ coords: [GridCoord], isHorizontal: Bool) {
            var runStart = 0
            while runStart < coords.count {
                while runStart < coords.count {
                    let c = coords[runStart]
                    if archetype.isCellActive(row: c.row, col: c.col, rows: rows, cols: cols) && !forbidden.contains(c) {
                        break
                    }
                    runStart += 1
                }
                var runEnd = runStart
                while runEnd < coords.count {
                    let c = coords[runEnd]
                    if !archetype.isCellActive(row: c.row, col: c.col, rows: rows, cols: cols) || forbidden.contains(c) {
                        break
                    }
                    runEnd += 1
                }

                let runLen = runEnd - runStart
                if runLen >= 5 {
                    let maxLen = min(9, runLen)
                    for len in 5...maxLen {
                        for start in runStart...(runEnd - len) {
                            let strip = Array(coords[start..<(start + len)])
                            let stripSet = Set(strip)
                            // Must have at least 1 empty cell on the strip so a riding bus can actually slide
                            guard strip.contains(where: { !surfaceOccupied.contains($0) }) else { continue }
                            var alignedRidingCount = 0
                            var hasLinkedRiding = false
                            for bus in surfaceBuses {
                                guard bus.cells.allSatisfy({ stripSet.contains($0) }) else { continue }
                                if bus.linkedGroupID != nil {
                                    hasLinkedRiding = true
                                    break
                                }
                                if bus.direction.isHorizontal == isHorizontal {
                                    alignedRidingCount += 1
                                }
                            }
                            if !hasLinkedRiding && alignedRidingCount >= 1 {
                                candidates.append(RunwayCandidate(
                                    cells: strip,
                                    isHorizontal: isHorizontal,
                                    ridingCount: alignedRidingCount
                                ))
                            }
                        }
                    }
                }
                runStart = runEnd
            }
        }

        for r in 0..<rows {
            scanLine((0..<cols).map { GridCoord(row: r, col: $0) }, isHorizontal: true)
        }
        for c in 0..<cols {
            scanLine((0..<rows).map { GridCoord(row: $0, col: c) }, isHorizontal: false)
        }

        guard !candidates.isEmpty else { return [] }
        candidates.shuffle(using: &rng)

        let sortedObstacles = obstacleSet.sorted { ($0.row, $0.col) < ($1.row, $1.col) }
        var chosenRunways: [MovingRunway] = []
        var usedRunwayCells = Set<GridCoord>()

        for cand in candidates where chosenRunways.count < targetRunways {
            guard cand.cells.allSatisfy({ !usedRunwayCells.contains($0) }) else { continue }
            let dirs: [GridDirection] = (cand.isHorizontal ? [GridDirection.right, .left] : [.down, .up]).shuffled(using: &rng)
            for dir in dirs {
                let trial = MovingRunway(cells: cand.cells, direction: dir)
                if isLotPeelableWithRunways(
                    config: config,
                    buses: buses,
                    obstacles: sortedObstacles,
                    tunnels: tunnels,
                    barriers: barriers,
                    runways: chosenRunways + [trial],
                    solutionOrder: solutionOrder
                ) {
                    chosenRunways.append(trial)
                    usedRunwayCells.formUnion(cand.cells)
                    break
                }
            }
        }

        return chosenRunways
    }

    /// Lightweight lot-only peel check verifying that `solutionOrder` remains 100% clearable
    /// with `advanceMovingRunways` running after every dispatch.
    private static func isLotPeelableWithRunways(
        config: LevelConfig,
        buses initialBuses: [Bus],
        obstacles: [GridCoord],
        tunnels initialTunnels: [GarageTunnel],
        barriers initialBarriers: [ColorBarrier],
        runways initialRunways: [MovingRunway],
        solutionOrder: [UUID]
    ) -> Bool {
        var buses = initialBuses
        var tunnels = initialTunnels
        var barriers = initialBarriers
        var runways = initialRunways
        let staticObstacles = Set(obstacles).union(tunnels.map(\.coord))

        var busIndexByID: [UUID: Int] = [:]
        busIndexByID.reserveCapacity(buses.count + tunnels.count * 2)
        for (idx, bus) in buses.enumerated() {
            busIndexByID[bus.id] = idx
        }

        var grid = FlatLotGrid(rows: config.gridRows, cols: config.gridCols)
        for obs in staticObstacles { grid.markSolid(obs) }
        for barrier in barriers where !barrier.isOpen { grid.markSolid(barrier.coord) }
        for (idx, bus) in buses.enumerated() where bus.state == .inLot && bus.layer == 0 {
            grid.markBus(index: idx, busCells: bus.cells)
        }

        func syncPromotionsAndSpawns() {
            let surfaced = LotGameplayRules.promoteUncoveredUndergroundBuses(buses: &buses)
            for id in surfaced {
                if let idx = busIndexByID[id] {
                    grid.markBus(index: idx, busCells: buses[idx].cells)
                }
            }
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

        syncPromotionsAndSpawns()

        var dispatchedViaLink = Set<UUID>()
        for busID in solutionOrder {
            if dispatchedViaLink.contains(busID) { continue }
            guard let busIdx = busIndexByID[busID],
                  buses[busIdx].state == .inLot,
                  buses[busIdx].layer == 0,
                  !buses[busIdx].isLocked,
                  grid.isPathClear(for: buses[busIdx], ignoringIndexA: busIdx) else {
                return false
            }

            var dispatchIndices = [busIdx]
            if let groupID = buses[busIdx].linkedGroupID,
               let partnerIdx = buses.indices.first(where: { $0 != busIdx && buses[$0].linkedGroupID == groupID && buses[$0].state == .inLot }) {
                guard buses[partnerIdx].layer == 0,
                      !buses[partnerIdx].isLocked,
                      grid.isPathClear(for: buses[partnerIdx], ignoringIndexA: partnerIdx) else {
                    return false
                }
                dispatchIndices.append(partnerIdx)
                dispatchedViaLink.insert(buses[partnerIdx].id)
            }

            for dIdx in dispatchIndices {
                grid.clearBus(busCells: buses[dIdx].cells)
                let col = buses[dIdx].color
                let sec = buses[dIdx].secondaryColor
                buses[dIdx].state = .departed
                for bIdx in barriers.indices where !barriers[bIdx].isOpen {
                    if barriers[bIdx].color == col || barriers[bIdx].color == sec {
                        barriers[bIdx].isOpen = true
                        if !staticObstacles.contains(barriers[bIdx].coord) {
                            grid.clear(barriers[bIdx].coord)
                        }
                    }
                }
            }

            syncPromotionsAndSpawns()

            var prevCells: [(Int, [GridCoord])] = []
            for (idx, bus) in buses.enumerated() where bus.state == .inLot && bus.layer == 0 {
                prevCells.append((idx, bus.cells))
            }
            let shifted = LotGameplayRules.advanceMovingRunways(
                runways: &runways,
                buses: &buses,
                obstacles: obstacles,
                tunnels: tunnels,
                barriers: barriers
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
            }

            for idx in buses.indices where buses[idx].state == .inLot && buses[idx].lockRemaining > 0 {
                buses[idx].lockRemaining -= 1
            }
        }

        return true
    }

    // MARK: - Step 3: Intentional Color Assignment (1:1 Capacity-to-Length Fidelity)

    static func assignColorsAndModifiers(
        buses: inout [Bus],
        tunnels: inout [GarageTunnel],
        solutionOrder: [UUID],
        config: LevelConfig,
        rng: inout SeededRandomGenerator
    ) {
        // Split palette into vibrant Core Colors (up to 8) + 1-of-1 Rare Specialty Colors (1 on L5–9, 2 on L10–29, 3 on L30+)
        let desiredRareSlots: Int = config.levelNumber >= 30 ? 3 : (config.levelNumber >= 10 ? 2 : (config.levelNumber >= 5 ? 1 : 0))
        let rareSlotCount = min(PassengerColor.rareSpecialtyOrder.count, max(0, min(desiredRareSlots, config.colorCount - 2)))
        let coreCount = max(2, min(PassengerColor.cheerfulCoreOrder.count, config.colorCount - rareSlotCount))
        let corePalette = Array(PassengerColor.cheerfulCoreOrder.prefix(coreCount))
        let shuffledRares = PassengerColor.rareSpecialtyOrder.shuffled(using: &rng)
        let rarePalette = Array(shuffledRares.prefix(rareSlotCount))

        var indexByID: [UUID: Int] = [:]
        indexByID.reserveCapacity(buses.count)
        for (idx, bus) in buses.enumerated() {
            indexByID[bus.id] = idx
        }

        let surfaceSteps: [Int] = solutionOrder.enumerated().compactMap { (step, busID) in
            guard let idx = indexByID[busID], buses[idx].layer == 0 else { return nil }
            return step
        }

        // Pre-pick strictly 1 mid/deep solution position per Rare Color so each rare color is a true 1-of-1 hunt target
        var rareAssignments: [Int: PassengerColor] = [:]
        if !rarePalette.isEmpty && surfaceSteps.count >= 10 {
            let minRareStep = max(4, solutionOrder.count / 5)
            let maxRareStep = max(minRareStep + 1, solutionOrder.count - 2)
            var candidateSteps = surfaceSteps.filter { $0 >= minRareStep && $0 < maxRareStep }.shuffled(using: &rng)
            for rareColor in rarePalette {
                if let chosenStep = candidateSteps.popLast() {
                    rareAssignments[chosenStep] = rareColor
                }
            }
        }

        // Pre-pick Mystery (?) bus steps starting Level 11+ (scales 2 -> 10 buses, up to 12 on Blackout Hunt, never on opening 4 moves or 1-of-1 rare buses)
        var mysterySteps: Set<Int> = []
        if config.levelNumber >= 11 && surfaceSteps.count >= 10 {
            let maxMystery = config.levelMutator == .blackoutHunt ? 12 : 10
            let baseMystery = config.levelMutator == .blackoutHunt ? 8 : 2
            let targetMystery = min(maxMystery, baseMystery + (config.levelNumber - 11))
            let eligible = surfaceSteps.filter { $0 >= 4 && rareAssignments[$0] == nil }.shuffled(using: &rng)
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

            // Strictly preserve 1:1 physical cell length -> capacity (`2->3, 3->9, 4->18, 5->27`)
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

        // L31+: Sequential 2-Color Split Articulated Coaches (2–5 coaches, or 5–7 on Split Coach Rush!)
        if config.levelNumber >= 31 || config.levelMutator == .splitRush {
            let targetSplits: Int = config.levelMutator == .splitRush
                ? min(7, 5 + (config.levelNumber / 50))
                : min(5, 2 + max(0, config.levelNumber - 31) / 4)
            let eligibleSplitSteps = solutionOrder.enumerated().compactMap { (solStep, busID) -> (Int, Int)? in
                guard let idx = indexByID[busID] else { return nil }
                let b = buses[idx]
                guard b.layer == 0 && b.capacity >= 18 && !b.isMystery && b.lockRemaining == 0 && !b.color.isRare else { return nil }
                return (solStep, idx)
            }.shuffled(using: &rng)

            for (_, idx) in eligibleSplitSteps.prefix(targetSplits) {
                let primary = buses[idx].color
                if let sec = corePalette.filter({ $0 != primary }).randomElement(using: &rng) {
                    buses[idx].secondaryColor = sec
                }
            }
        }

        // L36+: Color-Locked Dependency Buses (stay padlocked until a full bus of `requiredUnlockColor` departs)
        if (config.levelNumber >= 36 || config.levelMutator == .bridgeLockdown) && surfaceSteps.count >= 12 {
            let targetColorLocks: Int = config.levelMutator == .bridgeLockdown ? 3 : (config.levelNumber >= 80 ? 2 : 1)
            let eligibleSteps = surfaceSteps.filter { $0 >= 6 }.shuffled(using: &rng)
            var placedColorLocks = 0
            for step in eligibleSteps where placedColorLocks < targetColorLocks {
                guard let idx = indexByID[solutionOrder[step]] else { continue }
                let b = buses[idx]
                guard b.layer == 0,
                      !b.isMystery,
                      b.lockRemaining == 0,
                      b.secondaryColor == nil,
                      !b.color.isRare,
                      b.moveDeadline == nil else { continue }
                // Pick an unlock color from a strictly earlier non-wildcard surface bus (guaranteeing it departs first!)
                let earlierColors: [PassengerColor] = (0..<max(0, step - 1)).compactMap { prevStep in
                    guard let prevIdx = indexByID[solutionOrder[prevStep]] else { return nil }
                    let prevBus = buses[prevIdx]
                    guard prevBus.layer == 0, !prevBus.isWildcard, !prevBus.color.isRare, prevBus.color != b.color else { return nil }
                    return prevBus.color
                }
                if let reqColor = earlierColors.randomElement(using: &rng) {
                    buses[idx].requiredUnlockColor = reqColor
                    placedColorLocks += 1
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
                    guard buses[idx].layer == 0 && !buses[idx].isMystery && buses[idx].lockRemaining == 0 && buses[idx].requiredUnlockColor == nil else { continue }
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
                      !b.color.isRare,
                      !b.isMystery,
                      b.moveDeadline == nil,
                      b.lockRemaining == 0,
                      b.requiredUnlockColor == nil else { return nil }
                return (solStep, idx)
            }
            if let chosen = eligibleWildcard.first {
                buses[chosen.1].isWildcard = true
                buses[chosen.1].hasAdoptedWildcardColor = false
            }
        }
    }
}
