import SwiftUI

/// Renders the 4-Direction Interlocking Parking Lot Grid:
/// - **Perimeter Ring Road & Architectural Silhouette Pad**: Surrounds the active lot with a soft drive lane leading
///   up to the loading dock, while active lot cells form a recessed architectural pad matching the level's shape.
/// - **True 1:1 Vehicle Footprint**: Every bus of capacity `3, 9, 18, 27` occupies `2, 3, 4, 5` contiguous cells and its
///   drawn body covers 100% of those exact cells (zero invisible blocking cells).
/// - **Blocker Highlight**: Tapping a blocked bus highlights the blocking vehicle directly in the lot.
public struct ParkingLotGridView: View {
    public var viewModel: GameViewModel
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
                // 1. Perimeter Ring Road + Architectural Silhouette Pad (memoized per level; immune to bus/boarding ticks)
                LotArchitecturalPadView(
                    stallBounds: viewModel.lotStallBounds,
                    extraCoords: viewModel.lotStaticFeatureCoords,
                    rows: rows,
                    cols: cols,
                    cellSize: cellSize,
                    archetype: viewModel.levelConfig.layoutArchetype,
                    worldTheme: viewModel.worldTheme
                )
                .equatable()
                .frame(width: gridWidth, height: gridHeight)

                // 2. Layered Parking Lot: Underground Deck -> Curbs/Barriers/Gates/Bridges/Tunnels -> Surface Buses -> Linked Tandem Bridges
                lotContentsLayer(cellSize: cellSize, gridWidth: gridWidth, gridHeight: gridHeight)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func lotContentsLayer(cellSize: CGFloat, gridWidth: CGFloat, gridHeight: CGFloat) -> some View {
        let _ = PerformanceTelemetryManager.shared.recordRender(.lotGrid)
        let activeStyle = viewModel.busVisualStyle
        let inLotBuses = viewModel.lotBuses
        let hasBlockedFocus = viewModel.blockedBusID != nil
        let linkedPairs = computeLinkedPairs(inLotBuses: inLotBuses)

        ZStack(alignment: .topLeading) {
            // Layer 0.5: Moving Runway shuttle conveyor tracks (Levels 20+)
            ForEach(viewModel.runways) { runway in
                MovingRunwayTrackView(
                    runway: runway,
                    cellSize: cellSize,
                    onTap: {
                        viewModel.tapRunway(runway.id)
                    }
                )
                .equatable()
                .zIndex(0.10)

                MovingRunwayLeadingCapView(
                    runway: runway,
                    cellSize: cellSize
                )
                .equatable()
                .allowsHitTesting(false)
                .zIndex(2.45)
            }

            // Layer 0.6: Pressure-Plate Bridges (plates sit flush beneath holding buses; retracted bridges share surface 2.5D z-order)
            ForEach(viewModel.pressureBridges) { bridge in
                let isOpen = viewModel.isPressureBridgeOpen(bridge)
                let px = (CGFloat(bridge.plateCoord.col) + 0.5) * cellSize
                let py = (CGFloat(bridge.plateCoord.row) + 0.5) * cellSize
                let bx = (CGFloat(bridge.bridgeCoord.col) + 0.5) * cellSize
                let by = (CGFloat(bridge.bridgeCoord.row) + 0.5) * cellSize

                PressurePlateTileView(
                    bridge: bridge,
                    tileSize: max(14, cellSize - 1.0),
                    isPressed: isOpen
                )
                .equatable()
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.tapPressureBridge(bridge.id)
                }
                .position(x: px, y: py)
                .zIndex(0.15)

                PressureBridgeTileView(
                    bridge: bridge,
                    tileSize: max(13, cellSize - 1.6),
                    isOpen: isOpen,
                    isBlocked: viewModel.blockedPressureBridgeID == bridge.id
                )
                .equatable()
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.tapPressureBridge(bridge.id)
                }
                .position(x: bx, y: by)
                .zIndex(isOpen ? 0.16 : (1.0 + Double(bridge.bridgeCoord.row) * 0.01))

                if isOpen {
                    PressurePlateAnchorBadgeView(color: bridge.color, tileSize: cellSize)
                        .equatable()
                        .position(x: px, y: py)
                        .allowsHitTesting(false)
                        .zIndex(2.60)
                }
            }

            // Layer 0.7 / 2d: Alternating Phase Gates (Levels 32+)
            ForEach(viewModel.phaseGates) { gate in
                let gx = (CGFloat(gate.coord.col) + 0.5) * cellSize
                let gy = (CGFloat(gate.coord.row) + 0.5) * cellSize
                PhaseGateTileView(
                    gate: gate,
                    tileSize: max(13, cellSize - 1.8),
                    isBlocked: viewModel.blockedPhaseGateID == gate.id
                )
                .equatable()
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.tapPhaseGate(gate.id)
                }
                .position(x: gx, y: gy)
                .zIndex(gate.isOpen ? 0.17 : (1.0 + Double(gate.coord.row) * 0.01))
            }

            // Layer 1a: Recessed slate pit wells under Underground buses (`bus.layer > 0`)
            ForEach(inLotBuses.filter { $0.layer > 0 }) { bus in
                let bounds = bus.gridBounds
                let spanCols = CGFloat(bounds.maxCol - bounds.minCol + 1)
                let spanRows = CGFloat(bounds.maxRow - bounds.minRow + 1)
                let isHorizontal = bus.direction.isHorizontal
                let busThickness = HoldingBaysView.gridBusWidth(for: cellSize)
                let cellSpan = isHorizontal ? spanCols : spanRows
                let frameW = isHorizontal ? (cellSpan * cellSize - 1.4) : (cellSize - 1.8)
                let frameH = isHorizontal ? (cellSize - 1.8) : (cellSpan * cellSize - 1.4)
                let cornerRadius = max(5.0, busThickness * 0.36)
                let centerX = (CGFloat(bounds.minCol) + spanCols * 0.5) * cellSize
                let centerY = (CGFloat(bounds.minRow) + spanRows * 0.5) * cellSize

                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color(red: 0.56, green: 0.61, blue: 0.70).opacity(0.46))
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(Color(red: 0.24, green: 0.28, blue: 0.38).opacity(0.32))
                            .frame(height: 2.0)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(
                                Color(red: 0.36, green: 0.42, blue: 0.54).opacity(0.54),
                                style: StrokeStyle(lineWidth: 1.0, dash: [3, 2])
                            )
                    )
                    .frame(width: frameW, height: frameH)
                    .position(x: centerX, y: centerY)
                    .allowsHitTesting(false)
                    .zIndex(0.20 + Double(bounds.maxRow) * 0.001)
                    .transition(.opacity)
            }

            // Layer 2a: Static Curb/Planter Obstacles (Levels 10+: narrow exit gates & corridors)
            ForEach(viewModel.obstacles, id: \.self) { obs in
                let ox = (CGFloat(obs.col) + 0.5) * cellSize
                let oy = (CGFloat(obs.row) + 0.5) * cellSize
                PlanterObstacleTileView(tileSize: max(12, cellSize - 3.0))
                    .equatable()
                    .position(x: ox, y: oy)
                    .zIndex(1.0 + Double(obs.row) * 0.01)
            }

            // Layer 2b: Color-Keyed Barriers (Levels 22+)
            ForEach(viewModel.barriers.filter { !$0.isOpen }) { barrier in
                let bx = (CGFloat(barrier.coord.col) + 0.5) * cellSize
                let by = (CGFloat(barrier.coord.row) + 0.5) * cellSize
                ColorBarrierTileView(
                    color: barrier.color,
                    tileSize: max(13, cellSize - 2.0),
                    isBlocked: viewModel.blockedBarrierID == barrier.id
                )
                .equatable()
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.tapBarrier(barrier.id)
                }
                .position(x: bx, y: by)
                .zIndex(1.0 + Double(barrier.coord.row) * 0.01)
                .transition(.scale(scale: 0.2).combined(with: .opacity))
            }

            // Layer 2c: Garage Tunnels (Levels 28+) + Floating remaining count badges
            ForEach(viewModel.tunnels) { tunnel in
                let tx = (CGFloat(tunnel.coord.col) + 0.5) * cellSize
                let ty = (CGFloat(tunnel.coord.row) + 0.5) * cellSize
                let tunnelTileSize = max(14, cellSize - 1.5)
                GarageTunnelTileView(
                    tunnel: tunnel,
                    tileSize: tunnelTileSize,
                    isRecentlySpawned: viewModel.recentlySpawnedTunnelIDs.contains(tunnel.id)
                )
                .equatable()
                .position(x: tx, y: ty)
                .zIndex(1.0 + Double(tunnel.coord.row) * 0.01)

                if !tunnel.queuedBuses.isEmpty {
                    GarageTunnelCountBadgeView(
                        count: tunnel.queuedBuses.count,
                        tileSize: tunnelTileSize
                    )
                    .equatable()
                    .position(x: tx, y: ty)
                    .allowsHitTesting(false)
                    .zIndex(2.55)
                }
            }

            // Layer 1b (Underground) & Layer 3 (Surface): 4-Direction Vehicles
            ForEach(inLotBuses) { bus in
                let isUnderground = bus.layer > 0
                let isBlocker = viewModel.blockerBusID == bus.id
                let isHinted = viewModel.hintedBusID == bus.id
                let isExpired = viewModel.expiredBusID == bus.id
                let busZIndex: Double = isUnderground
                    ? (0.25 + Double(bus.gridBounds.maxRow) * 0.005)
                    : (isExpired ? 30 : (isBlocker || isHinted ? 20 : 1.0 + Double(bus.gridBounds.maxRow) * 0.01))

                ParkingLotBusView(
                    bus: bus,
                    cellSize: cellSize,
                    activeStyle: activeStyle,
                    isBlockedTap: viewModel.blockedBusID == bus.id,
                    isBlocker: isBlocker,
                    isHinted: isHinted,
                    isExpired: isExpired,
                    hasBlockedFocus: hasBlockedFocus,
                    isVIPModeActive: viewModel.isVIPAirliftModeActive,
                    isRecentlySurfaced: bus.layer == 0 && viewModel.recentlySurfacedBusIDs.contains(bus.id)
                ) {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        _ = viewModel.tapBus(bus.id)
                    }
                }
                .equatable()
                .zIndex(busZIndex)
                .transition(.identity)
            }

            // Layer 4: Linked Tandem Coupler Bridges (Levels 45+)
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

                LinkedTandemBridgeView(
                    centerA: centerA,
                    centerB: centerB,
                    cellSize: cellSize,
                    isBlocked: viewModel.blockedLinkedGroupID == pair.groupID
                )
                .equatable()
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

    private func computeLinkedPairs(inLotBuses: [Bus]) -> [(groupID: UUID, busA: Bus, busB: Bus)] {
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
    }
}
