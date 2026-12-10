import SwiftUI

/// Renders the 4-Direction Interlocking Parking Lot Grid:
/// - **Perimeter Ring Road & Architectural Silhouette Pad**: Surrounds the active lot with a soft drive lane leading
///   up to the loading dock, while active lot cells form a recessed architectural pad matching the level's shape.
/// - **True 1:1 Vehicle Footprint**: Every bus of capacity `1, 3, 6, 10` occupies `2, 3, 4, 5` contiguous cells and its
///   drawn body covers 100% of those exact cells (zero invisible blocking cells).
/// - **Blocker Highlight**: Tapping a blocked bus highlights the blocking vehicle directly in the lot.
public struct ParkingLotGridView: View {
    @ObservedObject public var viewModel: GameViewModel
    public let explicitCellSize: CGFloat?

    public init(viewModel: GameViewModel, explicitCellSize: CGFloat? = nil) {
        self.viewModel = viewModel
        self.explicitCellSize = explicitCellSize
    }

    public var body: some View {
        GeometryReader { geo in
            let rows = max(10, viewModel.levelConfig.gridRows)
            let cols = max(10, viewModel.levelConfig.gridCols)
            let margin: CGFloat = 28
            let availableWidth = max(160, geo.size.width - margin)
            let availableHeight = max(140, geo.size.height - margin)
            let rawCellSize = explicitCellSize ?? min(availableWidth / CGFloat(cols), availableHeight / CGFloat(rows))
            let cellSize = floor(rawCellSize * 2.0) / 2.0
            let gridWidth = cellSize * CGFloat(cols)
            let gridHeight = cellSize * CGFloat(rows)

            ZStack {
                // 1. Perimeter Ring Road + Architectural Silhouette Pad (strictly hugging this level's buses)
                LotArchitecturalPadView(
                    allBuses: viewModel.buses,
                    extraCoords: viewModel.obstacles + viewModel.tunnels.map(\.coord) + viewModel.barriers.map(\.coord),
                    rows: rows,
                    cols: cols,
                    cellSize: cellSize
                )
                .frame(width: gridWidth, height: gridHeight)

                // 2. Layered Parking Lot: Underground Deck -> Curbs/Barriers/Tunnels -> Surface Buses -> Linked Tandem Bridges
                ZStack(alignment: .topLeading) {
                    let activeStyle = viewModel.busVisualStyle
                    let inLotBuses = viewModel.buses
                        .filter { $0.state == .inLot }
                        .sorted { lhs, rhs in
                            if lhs.layer != rhs.layer {
                                return lhs.layer > rhs.layer
                            }
                            if lhs.gridBounds.maxRow != rhs.gridBounds.maxRow {
                                return lhs.gridBounds.maxRow < rhs.gridBounds.maxRow
                            }
                            return lhs.gridBounds.minCol < rhs.gridBounds.minCol
                        }

                    // Layer 1a: Recessed lavender-limestone bay wells under Underground buses (`bus.layer > 0`)
                    ForEach(inLotBuses.filter { $0.layer > 0 }) { bus in
                        let bounds = bus.gridBounds
                        let spanCols = CGFloat(bounds.maxCol - bounds.minCol + 1)
                        let spanRows = CGFloat(bounds.maxRow - bounds.minRow + 1)
                        let isHorizontal = bus.direction.isHorizontal
                        let gap: CGFloat = 2.6
                        let busThickness = HoldingBaysView.gridBusWidth(for: cellSize)
                        let cellSpan = isHorizontal ? spanCols : spanRows
                        let busLength = max(busThickness * 1.4, cellSpan * cellSize - gap)
                        let frameW = (isHorizontal ? busLength : busThickness) + 3.0
                        let frameH = (isHorizontal ? busThickness : busLength) + 3.0
                        let centerX = (CGFloat(bounds.minCol) + spanCols * 0.5) * cellSize
                        let centerY = (CGFloat(bounds.minRow) + spanRows * 0.5) * cellSize

                        RoundedRectangle(cornerRadius: max(5.0, busThickness * 0.36), style: .continuous)
                            .fill(Color(red: 0.72, green: 0.76, blue: 0.84).opacity(0.58))
                            .overlay(
                                RoundedRectangle(cornerRadius: max(5.0, busThickness * 0.36), style: .continuous)
                                    .strokeBorder(Color(red: 0.48, green: 0.54, blue: 0.66).opacity(0.42), lineWidth: 1.0)
                            )
                            .frame(width: frameW, height: frameH)
                            .position(x: centerX, y: centerY)
                            .allowsHitTesting(false)
                            .zIndex(0.20 + Double(bounds.maxRow) * 0.005)
                            .transition(.opacity)
                    }

                    // Layer 2a: Static Curb/Planter Obstacles (Levels 10+: narrow exit gates & corridors)
                    ForEach(viewModel.obstacles, id: \.self) { obs in
                        let ox = (CGFloat(obs.col) + 0.5) * cellSize
                        let oy = (CGFloat(obs.row) + 0.5) * cellSize
                        let tile = max(12, cellSize - 3.0)
                        ZStack {
                            RoundedRectangle(cornerRadius: tile * 0.28, style: .continuous)
                                .fill(Color(red: 0.78, green: 0.81, blue: 0.85))
                                .overlay(
                                    RoundedRectangle(cornerRadius: tile * 0.28, style: .continuous)
                                        .strokeBorder(Theme.ink.opacity(0.35), lineWidth: 1.0)
                                )
                                .shadow(color: Theme.ambientShadow, radius: 2, y: 1)
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: [Color(red: 0.34, green: 0.72, blue: 0.40), Color(red: 0.16, green: 0.52, blue: 0.26)],
                                        center: UnitPoint(x: 0.32, y: 0.30),
                                        startRadius: 1,
                                        endRadius: tile * 0.42
                                    )
                                )
                                .overlay(
                                    Circle().strokeBorder(Theme.ink.opacity(0.35), lineWidth: 0.75)
                                )
                                .frame(width: tile * 0.64, height: tile * 0.64)
                        }
                        .frame(width: tile, height: tile)
                        .position(x: ox, y: oy)
                        .zIndex(0.85 + Double(obs.row) * 0.01)
                    }

                    // Layer 2b: Color-Keyed Barriers (Levels 22+)
                    ForEach(viewModel.barriers.filter { !$0.isOpen }) { barrier in
                        let bx = (CGFloat(barrier.coord.col) + 0.5) * cellSize
                        let by = (CGFloat(barrier.coord.row) + 0.5) * cellSize
                        let tile = max(13, cellSize - 2.0)
                        let isBlocked = viewModel.blockedBarrierID == barrier.id

                        ColorBarrierTileView(
                            color: barrier.color,
                            tileSize: tile,
                            isBlocked: isBlocked
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            viewModel.tapBarrier(barrier.id)
                        }
                        .position(x: bx, y: by)
                        .zIndex(0.85 + Double(barrier.coord.row) * 0.01)
                        .transition(.scale(scale: 0.2).combined(with: .opacity))
                    }

                    // Layer 2c: Garage Tunnels (Levels 28+)
                    ForEach(viewModel.tunnels) { tunnel in
                        let tx = (CGFloat(tunnel.coord.col) + 0.5) * cellSize
                        let ty = (CGFloat(tunnel.coord.row) + 0.5) * cellSize
                        let tile = max(14, cellSize - 1.5)
                        let isRecentlySpawned = viewModel.recentlySpawnedTunnelIDs.contains(tunnel.id)

                        GarageTunnelTileView(
                            tunnel: tunnel,
                            tileSize: tile,
                            isRecentlySpawned: isRecentlySpawned
                        )
                        .position(x: tx, y: ty)
                        .zIndex(0.85 + Double(tunnel.coord.row) * 0.01)
                    }

                    // Layer 1b (Underground) & Layer 3 (Surface): 4-Direction Vehicles
                    ForEach(inLotBuses) { bus in
                        let bounds = bus.gridBounds
                        let spanCols = CGFloat(bounds.maxCol - bounds.minCol + 1)
                        let spanRows = CGFloat(bounds.maxRow - bounds.minRow + 1)
                        let isHorizontal = bus.direction.isHorizontal
                        let isUnderground = bus.layer > 0
                        let isRecentlySurfaced = !isUnderground && viewModel.recentlySurfacedBusIDs.contains(bus.id)

                        let gap: CGFloat = 2.6
                        let busThickness = HoldingBaysView.gridBusWidth(for: cellSize)
                        let cellSpan = isHorizontal ? spanCols : spanRows
                        let busLength = max(busThickness * 1.4, cellSpan * cellSize - gap)

                        let centerX = (CGFloat(bounds.minCol) + spanCols * 0.5) * cellSize
                        let centerY = (CGFloat(bounds.minRow) + spanRows * 0.5) * cellSize + ((activeStyle == .clayExtruded && !isUnderground) ? -1.2 : 0)

                        let isBlockedTap = viewModel.blockedBusID == bus.id
                        let isBlocker = viewModel.blockerBusID == bus.id
                        let isHinted = viewModel.hintedBusID == bus.id
                        let isExpired = viewModel.expiredBusID == bus.id
                        let isUrgentTimer = (bus.moveDeadline ?? 99) <= 3
                        let hasBlockedFocus = viewModel.blockedBusID != nil
                        let isDimmedByFocus = hasBlockedFocus && !isBlockedTap && !isBlocker
                        let frameW = isHorizontal ? busLength : busThickness
                        let frameH = isHorizontal ? busThickness : busLength
                        let skirtDepth = max(3.0, busThickness * 0.19)
                        let noseCorner = min(busThickness * 0.44, busLength * 0.28)
                        let tailCorner = min(busThickness * 0.24, busLength * 0.16)

                        ZStack {
                            if activeStyle == .clayExtruded && !isUnderground {
                                // Screen-space 2.5D extruded lower skirt applied AFTER rotation so it always projects straight down (+Y)
                                BusExtrudedSkirtView(
                                    color: bus.color,
                                    secondaryColor: bus.secondaryColor,
                                    thickness: busThickness,
                                    length: busLength,
                                    isMystery: bus.isMystery,
                                    isWildcard: bus.isWildcard,
                                    hasAdoptedWildcardColor: bus.hasAdoptedWildcardColor
                                )
                                .rotationEffect(bus.direction.rotationAngle)
                                .frame(width: frameW, height: frameH)
                                .offset(y: skirtDepth)
                                .shadow(
                                    color: Color(red: 0.22, green: 0.28, blue: 0.38).opacity(0.14),
                                    radius: 2.2,
                                    x: 0,
                                    y: 2.0
                                )
                            }

                            let borderStrokeColor: Color = {
                                if isExpired { return Color(red: 0.96, green: 0.20, blue: 0.22) }
                                if isBlocker { return Color.white }
                                if isHinted { return Theme.gold }
                                if isUrgentTimer { return Color(red: 0.96, green: 0.24, blue: 0.24).opacity(0.85) }
                                return Color.clear
                            }()
                            let borderStrokeWidth: CGFloat = (isExpired || isBlocker || isHinted) ? 2.6 : (isUrgentTimer ? 1.8 : 0)
                            let groundShadowColor: Color = {
                                if isUnderground { return Color.clear }
                                if isExpired { return Color(red: 0.95, green: 0.20, blue: 0.22).opacity(0.75) }
                                if isBlocker { return Color(red: 0.93, green: 0.33, blue: 0.35).opacity(0.65) }
                                if activeStyle == .clayExtruded { return Color.clear }
                                if activeStyle == .classicSatin { return Theme.ambientShadow }
                                if bus.isMystery { return Color(red: 0.26, green: 0.30, blue: 0.38).opacity(0.24) }
                                return bus.color.deepShadowColor.opacity(0.28)
                            }()
                            let groundShadowRadius: CGFloat = (isBlocker || isExpired) ? 6 : (activeStyle == .classicSatin ? 2.5 : 2.6)
                            let groundShadowX: CGFloat = activeStyle == .mattePillow ? 0.4 : 0
                            let groundShadowY: CGFloat = (isBlocker || isExpired) ? 0 : (activeStyle == .classicSatin ? 2.0 : 2.5)
                            let secondaryShadowColor: Color = (!isUnderground && activeStyle == .mattePillow)
                                ? Color(red: 0.18, green: 0.22, blue: 0.30).opacity(0.10)
                                : Color.clear

                            UniformBusSpriteView(
                                color: bus.color,
                                secondaryColor: bus.secondaryColor,
                                capacity: bus.capacity,
                                thickness: busThickness,
                                length: busLength,
                                isMystery: bus.isMystery,
                                lockRemaining: bus.lockRemaining,
                                moveDeadline: bus.moveDeadline,
                                isWildcard: bus.isWildcard,
                                hasAdoptedWildcardColor: bus.hasAdoptedWildcardColor,
                                uprightCounterRotation: -bus.direction.rotationAngle,
                                style: activeStyle
                            )
                            .overlay {
                                if isUnderground {
                                    UnevenRoundedRectangle(
                                        topLeadingRadius: noseCorner,
                                        bottomLeadingRadius: tailCorner,
                                        bottomTrailingRadius: tailCorner,
                                        topTrailingRadius: noseCorner,
                                        style: .continuous
                                    )
                                    .fill(Color(red: 0.86, green: 0.90, blue: 0.97).opacity(0.24))
                                    .allowsHitTesting(false)
                                }
                            }
                            .rotationEffect(bus.direction.rotationAngle)
                            .frame(width: frameW, height: frameH)
                            .overlay(
                                RoundedRectangle(cornerRadius: busThickness * 0.34, style: .continuous)
                                    .strokeBorder(borderStrokeColor, lineWidth: borderStrokeWidth)
                            )
                            .overlay {
                                if isRecentlySurfaced {
                                    RoundedRectangle(cornerRadius: busThickness * 0.34, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.85), lineWidth: 2.0)
                                        .allowsHitTesting(false)
                                        .transition(.opacity)
                                }
                            }
                            // World-space grounded shadow applied AFTER rotation so shadow always casts straight down (+Y)
                            .shadow(
                                color: groundShadowColor,
                                radius: groundShadowRadius,
                                x: groundShadowX,
                                y: groundShadowY
                            )
                            .shadow(
                                color: secondaryShadowColor,
                                radius: 1.4,
                                x: 0,
                                y: 1.4
                            )
                        }
                        .frame(width: frameW, height: frameH)
                        .contentShape(Rectangle())
                        .saturation(isUnderground ? 0.72 : 1.0)
                        .opacity(isUnderground ? (isDimmedByFocus ? 0.46 : 0.68) : (isDimmedByFocus ? 0.62 : 1.0))
                        .scaleEffect(
                            isUnderground
                                ? (isBlockedTap ? 0.84 : 0.88)
                                : (isExpired
                                    ? 1.08
                                    : (isHinted || viewModel.isVIPAirliftModeActive
                                        ? 1.07
                                        : (isBlocker ? 1.06 : (isRecentlySurfaced ? 1.04 : (isBlockedTap ? 0.94 : 1.0)))))
                        )
                        .offset(y: isUnderground ? 1.5 : 0)
                        .position(
                            x: centerX + (isBlockedTap ? CGFloat(bus.direction.colDelta) * 4.5 : 0),
                            y: centerY + (isBlockedTap ? CGFloat(bus.direction.rowDelta) * 4.5 : 0)
                        )
                        .zIndex(
                            isUnderground
                                ? (0.25 + Double(bounds.maxRow) * 0.005)
                                : (isExpired ? 30 : (isBlocker || isHinted ? 20 : 1.0 + Double(bounds.maxRow) * 0.01))
                        )
                        .animation(.spring(response: 0.34, dampingFraction: 0.76), value: bus.layer)
                        .animation(.spring(response: 0.28, dampingFraction: 0.74), value: isRecentlySurfaced)
                        .onTapGesture {
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                _ = viewModel.tapBus(bus.id)
                            }
                        }
                        .transition(.identity)
                    }

                    // Layer 4: Linked Tandem Coupler Bridges (Levels 45+)
                    let linkedPairs: [(groupID: UUID, busA: Bus, busB: Bus)] = {
                        var grouped: [UUID: [Bus]] = [:]
                        for bus in inLotBuses where bus.layer == 0 {
                            if let gid = bus.linkedGroupID {
                                grouped[gid, default: []].append(bus)
                            }
                        }
                        return grouped.compactMap { gid, members in
                            guard members.count == 2 else { return nil }
                            return (groupID: gid, busA: members[0], busB: members[1])
                        }
                        .sorted { $0.groupID.uuidString < $1.groupID.uuidString }
                    }()

                    ForEach(linkedPairs, id: \.groupID) { pair in
                        let yShift: CGFloat = (activeStyle == .clayExtruded ? -1.2 : 0)
                        let bA = pair.busA.gridBounds
                        let centerA = CGPoint(
                            x: (CGFloat(bA.minCol) + CGFloat(bA.maxCol - bA.minCol + 1) * 0.5) * cellSize,
                            y: (CGFloat(bA.minRow) + CGFloat(bA.maxRow - bA.minRow + 1) * 0.5) * cellSize + yShift
                        )
                        let bB = pair.busB.gridBounds
                        let centerB = CGPoint(
                            x: (CGFloat(bB.minCol) + CGFloat(bB.maxCol - bB.minCol + 1) * 0.5) * cellSize,
                            y: (CGFloat(bB.minRow) + CGFloat(bB.maxRow - bB.minRow + 1) * 0.5) * cellSize + yShift
                        )
                        let maxRow = max(bA.maxRow, bB.maxRow)
                        let isBlocked = viewModel.blockedLinkedGroupID == pair.groupID

                        LinkedTandemBridgeView(
                            centerA: centerA,
                            centerB: centerB,
                            cellSize: cellSize,
                            isBlocked: isBlocked
                        )
                        .zIndex(2.50 + Double(maxRow) * 0.01)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                    }
                }
                .frame(width: gridWidth, height: gridHeight)
                .background(
                    GeometryReader { gridGeo in
                        Color.clear.preference(
                            key: BoardAnchorsPreferenceKey.self,
                            value: BoardAnchors(lotGridFrame: gridGeo.frame(in: .named("BusSortBoard")))
                        )
                    }
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Renders the perimeter drive lane hugging the lot's occupied bounds and the recessed asphalt stall tiles under each vehicle's footprint.
private struct LotArchitecturalPadView: View {
    let allBuses: [Bus]
    let extraCoords: [GridCoord]
    let rows: Int
    let cols: Int
    let cellSize: CGFloat

    var body: some View {
        let gridW = CGFloat(cols) * cellSize
        let gridH = CGFloat(rows) * cellSize
        let allCells = allBuses.flatMap(\.cells) + extraCoords
        let minR = allCells.map(\.row).min() ?? 0
        let maxR = allCells.map(\.row).max() ?? (rows - 1)
        let minC = allCells.map(\.col).min() ?? 0
        let maxC = allCells.map(\.col).max() ?? (cols - 1)

        let boxX = CGFloat(minC) * cellSize
        let boxY = CGFloat(minR) * cellSize
        let boxW = CGFloat(max(1, maxC - minC + 1)) * cellSize
        let boxH = CGFloat(max(1, maxR - minR + 1)) * cellSize
        let roadPad: CGFloat = 11

        ZStack(alignment: .topLeading) {
            // Outer matte slate asphalt perimeter drive lane hugging the active vehicle lot
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Theme.road.opacity(0.92), lineWidth: 8.5)
                .frame(width: boxW + roadPad * 2, height: boxH + roadPad * 2)
                .position(x: boxX + boxW * 0.5, y: boxY + boxH * 0.5)

            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    Theme.slotEdge.opacity(0.82),
                    style: StrokeStyle(lineWidth: 1.15, lineCap: .round, dash: [4.5, 6])
                )
                .frame(width: boxW + roadPad * 2 - 7, height: boxH + roadPad * 2 - 7)
                .position(x: boxX + boxW * 0.5, y: boxY + boxH * 0.5)

            // Recessed matte asphalt stall footprint for each vehicle (visible underneath as vehicles depart)
            Canvas { context, _ in
                let inset: CGFloat = 1.4
                let corner = max(4.0, cellSize * 0.26)
                for bus in allBuses {
                    let b = bus.gridBounds
                    let rect = CGRect(
                        x: CGFloat(b.minCol) * cellSize + inset,
                        y: CGFloat(b.minRow) * cellSize + inset,
                        width: CGFloat(b.maxCol - b.minCol + 1) * cellSize - inset * 2,
                        height: CGFloat(b.maxRow - b.minRow + 1) * cellSize - inset * 2
                    )
                    let path = Path(roundedRect: rect, cornerRadius: corner)
                    context.fill(path, with: .color(Theme.slot.opacity(0.76)))
                    context.stroke(path, with: .color(Theme.slotEdge.opacity(0.65)), lineWidth: 0.9)
                }
            }
            .frame(width: gridW, height: gridH)
        }
        .frame(width: gridW, height: gridH)
    }
}

/// Soft Clay 2.5D Garage Tunnel tile (Levels 28+): shows exit arch facing `tunnel.direction`,
/// next queued bus color peek, upright blue count pill, or closed matte shutter slats when empty.
private struct GarageTunnelTileView: View {
    let tunnel: GarageTunnel
    let tileSize: CGFloat
    let isRecentlySpawned: Bool

    var body: some View {
        let corner = tileSize * 0.28
        let isEmpty = tunnel.queuedBuses.isEmpty
        let nextColor = tunnel.queuedBuses.first?.color.primaryColor
        let archW = tileSize * 0.68
        let archH = tileSize * 0.66
        let archCorner = archW * 0.44
        let archShape = UnevenRoundedRectangle(
            topLeadingRadius: archCorner,
            bottomLeadingRadius: 2.0,
            bottomTrailingRadius: 2.0,
            topTrailingRadius: archCorner,
            style: .continuous
        )

        ZStack {
            // Soft Clay 2.5D lower clay lip
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(Color(red: 0.64, green: 0.68, blue: 0.76))
                .offset(y: 2.2)
                .shadow(color: Theme.ambientShadow, radius: 2.2, y: 1.5)

            // Pastel top housing with white rim
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.93, green: 0.95, blue: 0.99),
                            Color(red: 0.80, green: 0.84, blue: 0.91)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.88), lineWidth: 1.1)
                )

            // Rotated arch mouth facing `tunnel.direction`
            ZStack(alignment: .top) {
                archShape
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.34, green: 0.40, blue: 0.52),
                                Color(red: 0.50, green: 0.56, blue: 0.68)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        archShape
                            .strokeBorder(Color.black.opacity(0.18), lineWidth: 0.7)
                    )

                if isEmpty {
                    // Closed matte shutter slats when empty
                    VStack(spacing: max(1.6, archH * 0.11)) {
                        ForEach(0..<3, id: \.self) { _ in
                            Capsule()
                                .fill(Color(red: 0.76, green: 0.80, blue: 0.88))
                                .frame(width: archW * 0.72, height: max(1.6, archH * 0.12))
                        }
                    }
                    .frame(width: archW, height: archH)
                    .opacity(0.72)
                } else {
                    VStack(spacing: max(1.0, archH * 0.06)) {
                        Image(systemName: "chevron.up")
                            .font(.system(size: max(6.0, tileSize * 0.28), weight: .black))
                            .foregroundStyle(.white)
                            .shadow(color: Color.black.opacity(0.35), radius: 1, y: 0.5)

                        if let peekColor = nextColor {
                            Capsule()
                                .fill(peekColor)
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color.white.opacity(0.72), lineWidth: 0.7)
                                )
                                .frame(width: archW * 0.68, height: max(3.6, archH * 0.28))
                        }
                    }
                    .frame(width: archW, height: archH)
                }
            }
            .frame(width: archW, height: archH)
            .offset(y: -tileSize * 0.06)
            .rotationEffect(tunnel.direction.rotationAngle)
        }
        .frame(width: tileSize, height: tileSize)
        .overlay(alignment: .topTrailing) {
            if !isEmpty {
                Text("\(tunnel.queuedBuses.count)")
                    .font(.system(size: max(7.0, tileSize * 0.34), weight: .black, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, max(3.0, tileSize * 0.15))
                    .padding(.vertical, 1.0)
                    .background(
                        Capsule()
                            .fill(Theme.accent)
                            .overlay(
                                Capsule().strokeBorder(Color.white, lineWidth: 1.0)
                            )
                    )
                    .shadow(color: Theme.ambientShadow, radius: 1.5, y: 0.8)
                    .offset(x: 3.0, y: -3.0)
            }
        }
        .scaleEffect(isRecentlySpawned ? 1.08 : 1.0)
        .animation(.spring(response: 0.24, dampingFraction: 0.65), value: isRecentlySpawned)
        .allowsHitTesting(false)
    }
}

/// Color-Keyed Barrier gate tile (Levels 22+): bright pastel clay pedestal with color-matched border,
/// inner gradient core, diagonal white sheen bars, and upright `key.fill` icon.
private struct ColorBarrierTileView: View {
    let color: PassengerColor
    let tileSize: CGFloat
    let isBlocked: Bool

    var body: some View {
        let corner = tileSize * 0.28
        let coreInset = max(2.2, tileSize * 0.14)
        let coreCorner = max(2.4, corner - coreInset * 0.5)

        ZStack {
            // Subtle Soft Clay 2.5D pedestal lip
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(color.accentColor.opacity(0.68))
                .offset(y: 1.8)

            // Bright pastel clay pedestal with color border & soft colored glow
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.95), color.highlightColor.opacity(0.55)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(color.primaryColor, lineWidth: 1.5)
                )
                .shadow(
                    color: color.primaryColor.opacity(isBlocked ? 0.58 : 0.32),
                    radius: isBlocked ? 5.5 : 3.0,
                    y: 1.2
                )

            // Inner gradient core with 2 diagonal 45° white sheen bars
            RoundedRectangle(cornerRadius: coreCorner, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [color.highlightColor, color.primaryColor],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    HStack(spacing: max(2.5, tileSize * 0.16)) {
                        Rectangle()
                            .fill(Color.white.opacity(0.30))
                            .frame(width: max(2.0, tileSize * 0.12), height: tileSize * 1.4)
                        Rectangle()
                            .fill(Color.white.opacity(0.22))
                            .frame(width: max(1.4, tileSize * 0.08), height: tileSize * 1.4)
                    }
                    .rotationEffect(.degrees(45))
                    .clipShape(RoundedRectangle(cornerRadius: coreCorner, style: .continuous))
                }
                .padding(coreInset)

            // Upright white key icon
            Image(systemName: "key.fill")
                .font(.system(size: max(7.0, tileSize * 0.42), weight: .black))
                .foregroundStyle(.white)
                .shadow(color: color.deepShadowColor.opacity(0.55), radius: 1.2, y: 0.6)

            // Blocked pulse white ring
            if isBlocked {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Color.white, lineWidth: 2.0)
            }
        }
        .frame(width: tileSize, height: tileSize)
        .scaleEffect(isBlocked ? 1.14 : 1.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.62), value: isBlocked)
    }
}

/// Champagne-gold coupler bridge joining two Linked Tandem surface buses (Levels 45+).
private struct LinkedTandemBridgeView: View {
    let centerA: CGPoint
    let centerB: CGPoint
    let cellSize: CGFloat
    let isBlocked: Bool

    var body: some View {
        let midX = (centerA.x + centerB.x) * 0.5
        let midY = (centerA.y + centerB.y) * 0.5
        let dx = centerB.x - centerA.x
        let dy = centerB.y - centerA.y
        let dist = hypot(dx, dy)
        let angle = Angle(radians: Double(atan2(dy, dx)))
        let bridgeLength = max(14, min(dist, max(cellSize * 0.85, dist - cellSize * 0.45)))
        let bridgeHeight = max(5.5, min(7.5, cellSize * 0.26))
        let accentTone = isBlocked ? Theme.dangerAmber : Theme.gold

        ZStack {
            // Rotated champagne-gold coupler capsule spanning the pair
            Capsule()
                .fill(
                    LinearGradient(
                        colors: isBlocked
                            ? [Color(red: 1.0, green: 0.76, blue: 0.48), Theme.dangerAmber]
                            : [Color(red: 1.0, green: 0.94, blue: 0.72), Theme.gold],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.92), lineWidth: 1.0)
                )
                .frame(width: bridgeLength, height: bridgeHeight)
                .shadow(color: Theme.ambientShadow, radius: 2.0, y: 1.2)
                .rotationEffect(angle)

            // Upright 9.5pt white circle medallion with gold/amber rim and link symbol
            ZStack {
                Circle()
                    .fill(Color.white)
                    .overlay(
                        Circle()
                            .strokeBorder(accentTone, lineWidth: 1.2)
                    )
                    .shadow(color: Theme.ambientShadow, radius: 1.5, y: 0.8)

                Image(systemName: "link")
                    .font(.system(size: 5.8, weight: .black))
                    .foregroundStyle(accentTone)
            }
            .frame(width: 9.5, height: 9.5)
        }
        .scaleEffect(isBlocked ? 1.16 : 1.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.62), value: isBlocked)
        .position(x: midX, y: midY)
        .allowsHitTesting(false)
    }
}

/// Industrial-design "Soft Minimal" vehicle sprite shared across both grid and holding bays:
/// - **3 proportional vehicle classes** (`3` seats = 2-cell Car, `9` seats = 3-cell Minibus, `18` seats = 4-cell Coach).
/// - **Asymmetric silhouette for instant <100ms direction reads**: bold dark panoramic front windshield + warm LED
///   headlights on the front nose, 100% solid clean tail bumper at the rear (no confusing dark rear bar!), and a
///   large, high-contrast centered white directional arrow (`↑`) medallion on the roof.
/// - When `seatsFilled` is provided (in the Loading Dock), the roof displays the live Triad seat map (`1, 3, or 6` groups).
public struct UniformBusSpriteView: View {
    public let color: PassengerColor
    public let secondaryColor: PassengerColor?
    public let capacity: Int
    public let thickness: CGFloat
    public let length: CGFloat
    public let seatsFilled: Int?
    public let primaryBoarded: Int?
    public let secondaryBoarded: Int?
    public let primaryCapacity: Int?
    public let secondaryCapacity: Int?
    public let isMystery: Bool
    public let lockRemaining: Int
    public let moveDeadline: Int?
    public let isWildcard: Bool
    public let hasAdoptedWildcardColor: Bool
    public let uprightCounterRotation: Angle
    public let style: BusVisualStyle

    public init(
        color: PassengerColor,
        secondaryColor: PassengerColor? = nil,
        capacity: Int = 9,
        thickness: CGFloat,
        length: CGFloat,
        seatsFilled: Int? = nil,
        primaryBoarded: Int? = nil,
        secondaryBoarded: Int? = nil,
        primaryCapacity: Int? = nil,
        secondaryCapacity: Int? = nil,
        isMystery: Bool = false,
        lockRemaining: Int = 0,
        moveDeadline: Int? = nil,
        isWildcard: Bool = false,
        hasAdoptedWildcardColor: Bool = false,
        uprightCounterRotation: Angle = .zero,
        style: BusVisualStyle = .clayExtruded
    ) {
        self.color = color
        self.secondaryColor = secondaryColor
        self.capacity = capacity
        self.thickness = thickness
        self.length = length
        self.seatsFilled = seatsFilled
        self.primaryBoarded = primaryBoarded
        self.secondaryBoarded = secondaryBoarded
        self.primaryCapacity = primaryCapacity
        self.secondaryCapacity = secondaryCapacity
        self.isMystery = isMystery
        self.lockRemaining = lockRemaining
        self.moveDeadline = moveDeadline
        self.isWildcard = isWildcard
        self.hasAdoptedWildcardColor = hasAdoptedWildcardColor
        self.uprightCounterRotation = uprightCounterRotation
        self.style = style
    }

    public var body: some View {
        let noseCorner = min(thickness * 0.44, length * 0.28)
        let tailCorner = min(thickness * 0.24, length * 0.16)
        let inset = max(2.0, thickness * 0.12)
        let roofW = max(6, thickness - inset * 2)
        let windshieldH = max(4.2, min(thickness * 0.34, length * 0.19))
        let nosePad = max(2.6, thickness * 0.13)
        let roofTop = nosePad + windshieldH + max(1.8, thickness * 0.08)
        let roofH = max(8, length - roofTop - inset - 2.2)

        let isUnassignedWildcard = isWildcard && !hasAdoptedWildcardColor
        let bodyFill: Color = isMystery ? Color(red: 0.48, green: 0.52, blue: 0.60) : color.primaryColor
        let bodyHi: Color = isMystery ? Color(red: 0.62, green: 0.66, blue: 0.74) : color.highlightColor
        let bodyShade: Color = isMystery ? Color(red: 0.36, green: 0.40, blue: 0.48) : color.accentColor
        let topSheen: Color = isMystery ? Color.white.opacity(0.14) : (isUnassignedWildcard ? Color.white.opacity(0.20) : Color.white.opacity(0.12))
        let bottomShade: Color = isMystery ? Color.black.opacity(0.16) : (isUnassignedWildcard ? Color(red: 0.56, green: 0.36, blue: 0.03).opacity(0.20) : color.deepShadowColor.opacity(0.20))
        let medallionBg: Color = isMystery ? Color.black.opacity(0.38) : (isUnassignedWildcard ? Color(red: 0.54, green: 0.34, blue: 0.04).opacity(0.45) : color.deepShadowColor.opacity(0.48))
        let wheelPairs: Int = capacity >= 18 ? 3 : 2
        let wheelWidth: CGFloat = max(1.4, thickness * 0.085)
        let wheelLength: CGFloat = max(3.8, min(6.5, length * 0.115))
        let chassisShape = UnevenRoundedRectangle(
            topLeadingRadius: noseCorner,
            bottomLeadingRadius: tailCorner,
            bottomTrailingRadius: tailCorner,
            topTrailingRadius: noseCorner,
            style: .continuous
        )

        ZStack(alignment: .top) {
            // 0. Subtle tucked side tire/wheel tabs behind the chassis
            ZStack {
                ForEach(0..<wheelPairs, id: \.self) { idx in
                    let frac: CGFloat = wheelPairs == 3
                        ? [0.22, 0.54, 0.82][idx]
                        : [0.24, 0.78][idx]
                    let wy = (frac - 0.5) * length
                    HStack {
                        Capsule()
                            .fill(Color(red: 0.26, green: 0.30, blue: 0.38).opacity(0.50))
                            .frame(width: wheelWidth, height: wheelLength)
                        Spacer(minLength: 0)
                        Capsule()
                            .fill(Color(red: 0.26, green: 0.30, blue: 0.38).opacity(0.50))
                            .frame(width: wheelWidth, height: wheelLength)
                    }
                    .frame(width: thickness + wheelWidth * 0.65)
                    .offset(y: wy)
                }
            }
            .frame(width: thickness, height: length)
            .zIndex(-1)

            // 1. Style-driven vehicle chassis (.clayExtruded, .mattePillow, or .classicSatin)
            ZStack(alignment: .top) {
                if isUnassignedWildcard && !isMystery {
                    switch style {
                    case .clayExtruded:
                        chassisShape
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.985, green: 0.905, blue: 0.580),
                                        Color(red: 0.925, green: 0.695, blue: 0.125),
                                        Color(red: 0.925, green: 0.695, blue: 0.125)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    case .mattePillow:
                        chassisShape
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.961, green: 0.863, blue: 0.518), // #F5DC84
                                        Color(red: 0.902, green: 0.659, blue: 0.090), // #E6A817
                                        Color(red: 0.788, green: 0.541, blue: 0.071)  // #C98A12
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                    case .classicSatin:
                        chassisShape
                            .fill(Color(red: 0.910, green: 0.680, blue: 0.120))
                    }
                } else {
                    switch style {
                    case .clayExtruded:
                        chassisShape
                            .fill(
                                LinearGradient(
                                    colors: [bodyHi, bodyFill, bodyFill],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    case .mattePillow:
                        chassisShape
                            .fill(
                                LinearGradient(
                                    colors: [bodyHi.opacity(0.95), bodyFill, bodyFill, bodyShade],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                    case .classicSatin:
                        chassisShape
                            .fill(bodyFill)
                    }

                    if let sec = secondaryColor, !isMystery {
                        // Rear cabin colored in `secondaryColor` with a crisp white articulated joint seam
                        VStack(spacing: 0) {
                            Color.clear.frame(height: length * 0.50)
                            Rectangle()
                                .fill(Color.white.opacity(0.88))
                                .frame(height: 1.8)
                            switch style {
                            case .clayExtruded:
                                LinearGradient(
                                    colors: [sec.highlightColor, sec.primaryColor, sec.primaryColor],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            case .mattePillow:
                                LinearGradient(
                                    colors: [sec.highlightColor.opacity(0.95), sec.primaryColor, sec.primaryColor, sec.accentColor],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            case .classicSatin:
                                sec.primaryColor
                            }
                        }
                        .clipShape(chassisShape)
                    }
                }
            }
            .overlay {
                switch style {
                case .clayExtruded:
                    EmptyView()
                case .mattePillow:
                    chassisShape
                        .fill(
                            LinearGradient(
                                colors: [topSheen, Color.clear, bottomShade],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                case .classicSatin:
                    chassisShape
                        .fill(
                            LinearGradient(
                                colors: [
                                    isUnassignedWildcard && !isMystery ? Color.white.opacity(0.28) : bodyHi.opacity(0.28),
                                    Color.clear,
                                    isUnassignedWildcard && !isMystery ? Color(red: 0.72, green: 0.48, blue: 0.04).opacity(0.22) : bodyShade.opacity(0.22)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }
            }
            // Style-matched rim for clean separation on packed boards
            .overlay {
                if lockRemaining > 0 {
                    chassisShape.strokeBorder(Color.white.opacity(0.92), lineWidth: 1.45)
                } else if let deadline = moveDeadline {
                    chassisShape.strokeBorder(
                        deadline <= 4 ? Color(red: 0.92, green: 0.24, blue: 0.26) : Theme.gold,
                        lineWidth: 1.45
                    )
                } else if isUnassignedWildcard && !isMystery {
                    chassisShape.strokeBorder(Theme.gold.opacity(0.85), lineWidth: 1.35)
                } else if isWildcard && hasAdoptedWildcardColor && !isMystery {
                    chassisShape.strokeBorder(Theme.gold.opacity(0.75), lineWidth: 1.25)
                } else if color.isRare && !isMystery {
                    chassisShape.strokeBorder(Theme.gold.opacity(0.82), lineWidth: 1.15)
                } else if let sec = secondaryColor, !isMystery {
                    switch style {
                    case .clayExtruded:
                        chassisShape.strokeBorder(
                            LinearGradient(
                                colors: [color.accentColor.opacity(0.32), sec.accentColor.opacity(0.32)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.0
                        )
                    case .mattePillow:
                        chassisShape.strokeBorder(
                            LinearGradient(
                                colors: [color.accentColor.opacity(0.72), sec.accentColor.opacity(0.72)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.05
                        )
                    case .classicSatin:
                        chassisShape.strokeBorder(
                            LinearGradient(
                                colors: [color.deepShadowColor.opacity(0.48), sec.deepShadowColor.opacity(0.48)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.0
                        )
                    }
                } else {
                    switch style {
                    case .clayExtruded:
                        chassisShape.strokeBorder(bodyShade.opacity(0.32), lineWidth: 1.0)
                    case .mattePillow:
                        chassisShape.strokeBorder(
                            isMystery ? Color(red: 0.30, green: 0.34, blue: 0.42).opacity(0.55) : color.accentColor.opacity(0.72),
                            lineWidth: 1.05
                        )
                    case .classicSatin:
                        chassisShape.strokeBorder(
                            isMystery ? Color(red: 0.28, green: 0.32, blue: 0.40).opacity(0.48) : color.deepShadowColor.opacity(0.48),
                            lineWidth: 1.0
                        )
                    }
                }
            }
            // Style-matched top-left edge bevel
            .overlay {
                switch style {
                case .clayExtruded:
                    chassisShape
                        .inset(by: 0.95)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.45), Color.white.opacity(0.10), Color.clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.0
                        )
                case .mattePillow:
                    chassisShape
                        .inset(by: 0.95)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.28), Color.white.opacity(0.06), Color.clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.95
                        )
                case .classicSatin:
                    chassisShape
                        .inset(by: 0.9)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.22), Color.clear],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.8
                        )
                }
            }
            .frame(width: thickness, height: length)

            // 2. Twin warm-white front LED headlights on the nose bumper
            HStack {
                Capsule()
                    .fill(Color(red: 1.0, green: 0.96, blue: 0.78).opacity(0.95))
                    .frame(width: max(3.4, thickness * 0.22), height: 1.6)
                Spacer(minLength: 0)
                Capsule()
                    .fill(Color(red: 1.0, green: 0.96, blue: 0.78).opacity(0.95))
                    .frame(width: max(3.4, thickness * 0.22), height: 1.6)
            }
            .padding(.horizontal, max(2.8, thickness * 0.16))
            .frame(width: thickness)
            .offset(y: 1.2)

            // 2b. Twin subtle ruby tail-light ticks on the rear bumper
            HStack {
                Capsule()
                    .fill(Color(red: 1.0, green: 0.30, blue: 0.35).opacity(0.85))
                    .frame(width: max(2.8, thickness * 0.18), height: 1.4)
                Spacer(minLength: 0)
                Capsule()
                    .fill(Color(red: 1.0, green: 0.30, blue: 0.35).opacity(0.85))
                    .frame(width: max(2.8, thickness * 0.18), height: 1.4)
            }
            .padding(.horizontal, max(2.8, thickness * 0.18))
            .frame(width: thickness)
            .offset(y: length - 2.6)

            // 3. Panoramic front windshield tuned per visual style
            ZStack {
                let windshieldColors: [Color] = {
                    switch style {
                    case .clayExtruded:
                        return [Color(red: 0.28, green: 0.42, blue: 0.62), Color(red: 0.48, green: 0.70, blue: 0.90)]
                    case .mattePillow:
                        return [Color(red: 0.22, green: 0.40, blue: 0.62), Color(red: 0.42, green: 0.64, blue: 0.86)]
                    case .classicSatin:
                        return [Theme.ink.opacity(0.82), Theme.ink.opacity(0.58)]
                    }
                }()
                UnevenRoundedRectangle(
                    topLeadingRadius: noseCorner * 0.65,
                    bottomLeadingRadius: 2.0,
                    bottomTrailingRadius: 2.0,
                    topTrailingRadius: noseCorner * 0.65,
                    style: .continuous
                )
                .fill(
                    LinearGradient(
                        colors: windshieldColors,
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    UnevenRoundedRectangle(
                        topLeadingRadius: noseCorner * 0.65,
                        bottomLeadingRadius: 2.0,
                        bottomTrailingRadius: 2.0,
                        topTrailingRadius: noseCorner * 0.65,
                        style: .continuous
                    )
                    .strokeBorder(color == .coral ? Color.white.opacity(0.36) : Color.black.opacity(0.14), lineWidth: 0.65)
                )

                Capsule()
                    .fill(Color.white.opacity(style == .classicSatin ? 0.36 : 0.45))
                    .frame(width: roofW * 0.52, height: 1.2)
                    .offset(x: -roofW * 0.06, y: -windshieldH * 0.16)
            }
            .frame(width: roofW, height: windshieldH)
            .offset(y: nosePad)

            // 4. Clean Roof Deck with Large High-Contrast Centered Direction Arrow (or high-contrast recessed Seat Map in Dock)
            ZStack {
                let roofGradient: LinearGradient = {
                    if seatsFilled != nil {
                        return LinearGradient(colors: [Color.black.opacity(0.24), Color.black.opacity(0.24)], startPoint: .top, endPoint: .bottom)
                    }
                    switch style {
                    case .clayExtruded:
                        return LinearGradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    case .mattePillow:
                        return LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    case .classicSatin:
                        return LinearGradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0.04)], startPoint: .top, endPoint: .bottom)
                    }
                }()
                RoundedRectangle(cornerRadius: max(2.8, tailCorner * 0.7), style: .continuous)
                    .fill(roofGradient)
                    .overlay(
                        RoundedRectangle(cornerRadius: max(2.4, tailCorner * 0.7), style: .continuous)
                            .strokeBorder(
                                seatsFilled != nil
                                    ? Color.white.opacity(0.30)
                                    : Color.white.opacity(style == .clayExtruded ? 0.32 : 0.24),
                                lineWidth: seatsFilled != nil ? 0.7 : 0.6
                            )
                    )

                if let filled = seatsFilled {
                    if secondaryColor != nil,
                       let pCap = primaryCapacity, let sCap = secondaryCapacity,
                       let pBoarded = primaryBoarded, let sBoarded = secondaryBoarded {
                        VStack(spacing: 2.0) {
                            SeatDotGrid(
                                groupCapacity: max(1, pCap / LevelConfig.groupBatchSize),
                                filledGroups: pBoarded / LevelConfig.groupBatchSize
                            )
                            Rectangle()
                                .fill(Color.white.opacity(0.78))
                                .frame(height: 1.0)
                            SeatDotGrid(
                                groupCapacity: max(1, sCap / LevelConfig.groupBatchSize),
                                filledGroups: sBoarded / LevelConfig.groupBatchSize
                            )
                        }
                        .padding(max(1.5, roofW * 0.09))
                    } else {
                        SeatDotGrid(
                            groupCapacity: max(1, capacity / LevelConfig.groupBatchSize),
                            filledGroups: filled / LevelConfig.groupBatchSize
                        )
                        .padding(max(1.5, roofW * 0.09))
                    }
                } else {
                    // Subtle class roof accent seams for 3-cell Minibus, 4-cell City Coach, and 5-cell XL Coach
                    if capacity >= 27 {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            Rectangle().fill(Color.white.opacity(0.24)).frame(width: roofW - 4, height: 1.0)
                            Spacer(minLength: 0)
                            Rectangle().fill(Color.white.opacity(0.24)).frame(width: roofW - 4, height: 1.0)
                            Spacer(minLength: 0)
                            Rectangle().fill(Color.white.opacity(0.24)).frame(width: roofW - 4, height: 1.0)
                            Spacer(minLength: 0)
                        }
                    } else if capacity >= 18 {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            Rectangle().fill(Color.white.opacity(0.24)).frame(width: roofW - 4, height: 1.0)
                            Spacer(minLength: 0)
                            Rectangle().fill(Color.white.opacity(0.24)).frame(width: roofW - 4, height: 1.0)
                            Spacer(minLength: 0)
                        }
                    } else if capacity >= 9 {
                        Rectangle().fill(Color.white.opacity(0.20)).frame(width: roofW - 4, height: 0.9)
                            .offset(y: roofH * 0.24)
                    }

                    // Subtle color-symbol watermark near rear of roof for extra glanceability
                    if !isMystery && !isUnassignedWildcard && lockRemaining == 0 && moveDeadline == nil && roofH >= 24 {
                        Image(systemName: color.symbolName)
                            .font(.system(size: min(8.0, roofW * 0.44), weight: .bold))
                            .foregroundStyle(.white.opacity(0.24))
                            .offset(y: roofH * 0.30)
                    }

                    // Clean, number-free roof medallion (Direction Arrow, Mystery `?`, VIP Wildcard `★`, Ice-Lock `🔒 N`, or Rush-Hour `⏱ N`)
                    let badgeSize = min(roofW * 0.88, min(roofH * 0.78, 17.5))
                    if lockRemaining > 0 {
                        VStack(spacing: 1) {
                            Image(systemName: "chevron.up")
                                .font(.system(size: max(6.5, badgeSize * 0.38), weight: .black))
                                .foregroundStyle(.white.opacity(0.92))
                            HStack(spacing: 1.5) {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: max(6.0, badgeSize * 0.38), weight: .bold))
                                Text("\(lockRemaining)")
                                    .font(.system(size: max(7.5, badgeSize * 0.50), weight: .black, design: .rounded))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(Color(red: 0.10, green: 0.28, blue: 0.48))
                            .padding(.horizontal, 3.5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.white.opacity(0.92)))
                            .rotationEffect(uprightCounterRotation)
                        }
                    } else if let deadline = moveDeadline {
                        let isUrgent = deadline <= 4
                        VStack(spacing: 1.5) {
                            Image(systemName: "chevron.up")
                                .font(.system(size: max(6.5, badgeSize * 0.38), weight: .black))
                                .foregroundStyle(.white.opacity(0.92))
                            HStack(spacing: 1.5) {
                                Image(systemName: "timer")
                                    .font(.system(size: max(6.0, badgeSize * 0.36), weight: .black))
                                Text("\(deadline)")
                                    .font(.system(size: max(7.5, badgeSize * 0.48), weight: .black, design: .rounded))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                            .foregroundStyle(isUrgent ? .white : Color(red: 0.36, green: 0.18, blue: 0.02))
                            .padding(.horizontal, 3.5)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule().fill(isUrgent ? Color(red: 0.94, green: 0.22, blue: 0.24) : Color(red: 1.0, green: 0.90, blue: 0.44))
                            )
                            .rotationEffect(uprightCounterRotation)
                        }
                    } else if isMystery {
                        VStack(spacing: 1) {
                            Image(systemName: "chevron.up")
                                .font(.system(size: max(6.5, badgeSize * 0.40), weight: .black))
                                .foregroundStyle(.white.opacity(0.85))
                            ZStack {
                                Circle()
                                    .fill(medallionBg)
                                    .frame(width: badgeSize, height: badgeSize)
                                Text("?")
                                    .font(.system(size: max(9.5, badgeSize * 0.68), weight: .black, design: .rounded))
                                    .foregroundStyle(.white)
                                    .rotationEffect(uprightCounterRotation)
                            }
                        }
                    } else if isUnassignedWildcard {
                        VStack(spacing: 1) {
                            Image(systemName: "chevron.up")
                                .font(.system(size: max(6.0, badgeSize * 0.36), weight: .black))
                                .foregroundStyle(.white.opacity(0.92))
                            Image(systemName: "star.circle.fill")
                                .font(.system(size: max(10.0, badgeSize * 0.86), weight: .bold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(Color(red: 0.62, green: 0.38, blue: 0.02), Color.white.opacity(0.96))
                                .shadow(color: Theme.gold.opacity(0.45), radius: 1.5, y: 0.5)
                                .rotationEffect(uprightCounterRotation)
                        }
                    } else {
                        ZStack {
                            Circle()
                                .fill(medallionBg)
                                .frame(width: badgeSize, height: badgeSize)

                            Image(systemName: "arrow.up")
                                .font(.system(size: max(8.5, badgeSize * 0.62), weight: .black, design: .rounded))
                                .foregroundStyle(.white)
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if color.isRare {
                                Image(systemName: "sparkle")
                                    .font(.system(size: max(6.5, badgeSize * 0.42), weight: .black))
                                    .foregroundStyle(Theme.gold)
                                    .shadow(color: .black.opacity(0.35), radius: 1)
                                    .offset(x: 2.5, y: 2.5)
                            }
                        }
                    }
                }
            }
            .frame(width: roofW, height: roofH)
            .offset(y: roofTop)

            // 5. Translucent frosted-ice glaze when Ice-Locked (still shows color & windshield underneath!)
            if lockRemaining > 0 {
                UnevenRoundedRectangle(
                    topLeadingRadius: noseCorner,
                    bottomLeadingRadius: tailCorner,
                    bottomTrailingRadius: tailCorner,
                    topTrailingRadius: noseCorner,
                    style: .continuous
                )
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.78, green: 0.96, blue: 1.00).opacity(0.42),
                            Color(red: 0.54, green: 0.86, blue: 0.98).opacity(0.30)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: thickness, height: length)
                .allowsHitTesting(false)
            }
        }
        .frame(width: thickness, height: length)
    }
}

/// Screen-space 2.5D extruded lower skirt for `.clayExtruded` vehicles.
/// Rotate this view to match the vehicle's heading, then apply `.offset(y: ...)` AFTER rotation
/// so the 2.5D clay thickness always projects straight down `+Y` in screen space.
public struct BusExtrudedSkirtView: View {
    public let color: PassengerColor
    public let secondaryColor: PassengerColor?
    public let thickness: CGFloat
    public let length: CGFloat
    public let isMystery: Bool
    public let isWildcard: Bool
    public let hasAdoptedWildcardColor: Bool

    public init(
        color: PassengerColor,
        secondaryColor: PassengerColor? = nil,
        thickness: CGFloat,
        length: CGFloat,
        isMystery: Bool = false,
        isWildcard: Bool = false,
        hasAdoptedWildcardColor: Bool = false
    ) {
        self.color = color
        self.secondaryColor = secondaryColor
        self.thickness = thickness
        self.length = length
        self.isMystery = isMystery
        self.isWildcard = isWildcard
        self.hasAdoptedWildcardColor = hasAdoptedWildcardColor
    }

    public var body: some View {
        let noseCorner = min(thickness * 0.44, length * 0.28)
        let tailCorner = min(thickness * 0.24, length * 0.16)
        let isUnassignedWildcard = isWildcard && !hasAdoptedWildcardColor
        let chassisShape = UnevenRoundedRectangle(
            topLeadingRadius: noseCorner,
            bottomLeadingRadius: tailCorner,
            bottomTrailingRadius: tailCorner,
            topTrailingRadius: noseCorner,
            style: .continuous
        )

        ZStack(alignment: .top) {
            if isUnassignedWildcard && !isMystery {
                chassisShape.fill(Color(red: 0.78, green: 0.55, blue: 0.08))
            } else {
                chassisShape.fill(
                    isMystery
                        ? Color(red: 0.36, green: 0.40, blue: 0.48)
                        : color.accentColor
                )

                if let sec = secondaryColor, !isMystery {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: length * 0.50)
                        sec.accentColor
                    }
                    .clipShape(chassisShape)
                }
            }
        }
        .frame(width: thickness, height: length)
    }
}

/// High-contrast recessed roof seat map for docked vehicles: displays `1, 3, 6, or 9` Triad pips.
private struct SeatDotGrid: View {
    let groupCapacity: Int
    let filledGroups: Int

    var body: some View {
        GeometryReader { geo in
            let columns = groupCapacity >= 4 ? 2 : 1
            let rows = Int(ceil(Double(groupCapacity) / Double(columns)))
            let gap: CGFloat = 2.0
            let dot = max(3.6, min(
                9.5,
                (geo.size.width - gap * CGFloat(columns - 1)) / CGFloat(columns),
                (geo.size.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
            ))
            VStack(spacing: gap) {
                ForEach(0..<rows, id: \.self) { r in
                    HStack(spacing: gap) {
                        ForEach(0..<columns, id: \.self) { c in
                            let idx = r * columns + c
                            if idx < groupCapacity {
                                let isFilled = idx < filledGroups
                                Circle()
                                    .fill(isFilled ? Color.white : Color.black.opacity(0.26))
                                    .overlay(
                                        Circle().strokeBorder(
                                            isFilled ? Theme.ink.opacity(0.35) : Color.white.opacity(0.58),
                                            lineWidth: isFilled ? 0.6 : 0.75
                                        )
                                    )
                                    .frame(width: dot, height: dot)
                            }
                        }
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}
