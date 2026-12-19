import SwiftUI

/// Renders one in-lot vehicle (surface or underground) with style-aware depth, focus/hint/timer states, and tap handling.
struct ParkingLotBusView: View, Equatable {
    let bus: Bus
    let cellSize: CGFloat
    let activeStyle: BusVisualStyle
    let isBlockedTap: Bool
    let isBlocker: Bool
    let isHinted: Bool
    let isExpired: Bool
    let hasBlockedFocus: Bool
    let isVIPModeActive: Bool
    let isRecentlySurfaced: Bool
    let onTap: () -> Void

    static func == (lhs: ParkingLotBusView, rhs: ParkingLotBusView) -> Bool {
        lhs.bus == rhs.bus &&
        lhs.cellSize == rhs.cellSize &&
        lhs.activeStyle == rhs.activeStyle &&
        lhs.isBlockedTap == rhs.isBlockedTap &&
        lhs.isBlocker == rhs.isBlocker &&
        lhs.isHinted == rhs.isHinted &&
        lhs.isExpired == rhs.isExpired &&
        lhs.hasBlockedFocus == rhs.hasBlockedFocus &&
        lhs.isVIPModeActive == rhs.isVIPModeActive &&
        lhs.isRecentlySurfaced == rhs.isRecentlySurfaced
    }

    var body: some View {
        let bounds = bus.gridBounds
        let spanCols = CGFloat(bounds.maxCol - bounds.minCol + 1)
        let spanRows = CGFloat(bounds.maxRow - bounds.minRow + 1)
        let isHorizontal = bus.direction.isHorizontal
        let isUnderground = bus.layer > 0

        let gap: CGFloat = 2.6
        let busThickness = HoldingBaysView.gridBusWidth(for: cellSize)
        let cellSpan = isHorizontal ? spanCols : spanRows
        let busLength = max(busThickness * 1.4, cellSpan * cellSize - gap)

        let centerX = (CGFloat(bounds.minCol) + spanCols * 0.5) * cellSize
        let centerY = (CGFloat(bounds.minRow) + spanRows * 0.5) * cellSize + ((activeStyle == .clayExtruded && !isUnderground) ? -1.2 : 0)

        let isUrgentTimer = (bus.moveDeadline ?? 99) <= 3
        let isDimmedByFocus = hasBlockedFocus && !isBlockedTap && !isBlocker
        let frameW = isHorizontal ? busLength : busThickness
        let frameH = isHorizontal ? busThickness : busLength
        let skirtDepth = max(2.4, min(3.6, busThickness * 0.16))
        let noseCorner = min(busThickness * 0.44, busLength * 0.28)
        let tailCorner = min(busThickness * 0.24, busLength * 0.16)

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

        ZStack {
            if activeStyle == .clayExtruded && !isUnderground {
                // Zero-blur 2-layer concentric flat ground-contact shadow avoids ~45 per-bus offscreen Gaussian blurs
                let contactShape = UnevenRoundedRectangle(
                    topLeadingRadius: noseCorner,
                    bottomLeadingRadius: tailCorner,
                    bottomTrailingRadius: tailCorner,
                    topTrailingRadius: noseCorner,
                    style: .continuous
                )
                contactShape
                    .fill(Color(red: 0.14, green: 0.18, blue: 0.26).opacity(0.06))
                    .frame(width: busThickness + 1.0, height: busLength + 0.6)
                    .rotationEffect(bus.direction.rotationAngle)
                    .frame(width: frameW, height: frameH)
                    .offset(y: skirtDepth + 1.5)
                    .allowsHitTesting(false)

                contactShape
                    .fill(Color(red: 0.14, green: 0.18, blue: 0.26).opacity(0.16))
                    .frame(width: busThickness, height: busLength)
                    .rotationEffect(bus.direction.rotationAngle)
                    .frame(width: frameW, height: frameH)
                    .offset(y: skirtDepth + 0.9)
                    .allowsHitTesting(false)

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
            }

            let needsBlurShadow = activeStyle != .clayExtruded || isBlocker || isExpired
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
                isRearCabinLocked: bus.isRearCabinLocked,
                chameleonAlternateColor: bus.chameleonAlternateColor,
                requiredUnlockColor: bus.requiredUnlockColor,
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
                    .fill(Color(red: 0.34, green: 0.40, blue: 0.52).opacity(0.24))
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
            // World-space grounded shadow applied AFTER rotation (skipped for default .clayExtruded where skirt + flat drop replace blur)
            .shadow(
                color: needsBlurShadow ? groundShadowColor : Color.clear,
                radius: needsBlurShadow ? groundShadowRadius : 0,
                x: groundShadowX,
                y: groundShadowY
            )
            .shadow(
                color: (!isUnderground && activeStyle == .mattePillow) ? secondaryShadowColor : Color.clear,
                radius: 1.4,
                x: 0,
                y: 1.4
            )
        }
        .frame(width: frameW, height: frameH)
        .contentShape(Rectangle())
        .saturation(isUnderground ? 0.72 : 1.0)
        .opacity(isUnderground ? (isDimmedByFocus ? 0.52 : 0.78) : (isDimmedByFocus ? 0.62 : 1.0))
        .scaleEffect(
            isUnderground
                ? (isBlockedTap ? 0.82 : 0.86)
                : (isExpired
                    ? 1.08
                    : (isHinted || isVIPModeActive
                        ? 1.07
                        : (isBlocker ? 1.06 : (isRecentlySurfaced ? 1.04 : (isBlockedTap ? 0.94 : 1.0)))))
        )
        .offset(y: isUnderground ? 1.5 : 0)
        .position(
            x: centerX + (isBlockedTap ? CGFloat(bus.direction.colDelta) * 4.5 : 0),
            y: centerY + (isBlockedTap ? CGFloat(bus.direction.rowDelta) * 4.5 : 0)
        )
        .animation(.spring(response: 0.34, dampingFraction: 0.76), value: bus.layer)
        .animation(.spring(response: 0.28, dampingFraction: 0.74), value: isRecentlySurfaced)
        .animation(.spring(response: 0.22, dampingFraction: 0.84), value: bus.cells)
        .animation(.easeInOut(duration: 0.22), value: bus.color)
        .onTapGesture(perform: onTap)
    }
}

/// Static curb/planter obstacle tile (Levels 10+).
struct PlanterObstacleTileView: View, Equatable {
    let tileSize: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: tileSize * 0.28, style: .continuous)
                .fill(Color(red: 0.62, green: 0.66, blue: 0.72).opacity(0.65))
                .offset(y: 1.3)
            RoundedRectangle(cornerRadius: tileSize * 0.28, style: .continuous)
                .fill(Color(red: 0.78, green: 0.81, blue: 0.85))
                .overlay(
                    RoundedRectangle(cornerRadius: tileSize * 0.28, style: .continuous)
                        .strokeBorder(Theme.ink.opacity(0.35), lineWidth: 1.0)
                )
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(red: 0.34, green: 0.72, blue: 0.40), Color(red: 0.16, green: 0.52, blue: 0.26)],
                        center: UnitPoint(x: 0.32, y: 0.30),
                        startRadius: 1,
                        endRadius: tileSize * 0.42
                    )
                )
                .overlay(
                    Circle().strokeBorder(Theme.ink.opacity(0.35), lineWidth: 0.75)
                )
                .frame(width: tileSize * 0.64, height: tileSize * 0.64)
        }
        .frame(width: tileSize, height: tileSize)
    }
}

/// Renders the perimeter drive lane hugging the lot's occupied bounds, the archetype floor mask with 2.5D slab lip,
/// and the recessed asphalt stall tiles under each vehicle's footprint.
struct LotArchitecturalPadView: View, Equatable {
    let stallBounds: [GridCellBounds]
    let extraCoords: [GridCoord]
    let rows: Int
    let cols: Int
    let cellSize: CGFloat
    let archetype: LevelLayoutArchetype
    let worldTheme: WorldTheme

    var body: some View {
        let gridW = CGFloat(cols) * cellSize
        let gridH = CGFloat(rows) * cellSize
        let lotBounds = computeLotBounds()

        let boxX = CGFloat(lotBounds.minCol) * cellSize
        let boxY = CGFloat(lotBounds.minRow) * cellSize
        let boxW = CGFloat(max(1, lotBounds.maxCol - lotBounds.minCol + 1)) * cellSize
        let boxH = CGFloat(max(1, lotBounds.maxRow - lotBounds.minRow + 1)) * cellSize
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

            // Single-pass Canvas: architectural floor mask (inactive cutouts + raised active deck + 2.5D slab lip)
            // followed by recessed matte asphalt stall footprints for departing vehicles.
            Canvas { context, _ in
                let inactiveInset: CGFloat = 1.0
                let inactiveCorner = max(3.5, cellSize * 0.22)
                let dotRadius = max(1.2, cellSize * 0.075)

                // Pass 1: Inactive cutout cells (!isCellActive)
                for row in lotBounds.minRow...lotBounds.maxRow {
                    for col in lotBounds.minCol...lotBounds.maxCol {
                        guard !archetype.isCellActive(row: row, col: col, rows: rows, cols: cols) else { continue }
                        let rect = CGRect(
                            x: CGFloat(col) * cellSize + inactiveInset,
                            y: CGFloat(row) * cellSize + inactiveInset,
                            width: cellSize - inactiveInset * 2,
                            height: cellSize - inactiveInset * 2
                        )
                        let path = Path(roundedRect: rect, cornerRadius: inactiveCorner)
                        context.fill(path, with: .color(worldTheme.trackEdge.opacity(0.32)))
                        context.fill(path, with: .color(Theme.road.opacity(0.14)))
                        context.stroke(path, with: .color(Theme.ink.opacity(0.10)), lineWidth: 0.8)

                        let dotRect = CGRect(
                            x: (CGFloat(col) + 0.5) * cellSize - dotRadius,
                            y: (CGFloat(row) + 0.5) * cellSize - dotRadius,
                            width: dotRadius * 2,
                            height: dotRadius * 2
                        )
                        context.fill(Path(ellipseIn: dotRect), with: .color(Theme.inkSoft.opacity(0.11)))
                    }
                }

                // Pass 2: Seamless raised limestone parking deck (isCellActive)
                for row in lotBounds.minRow...lotBounds.maxRow {
                    for col in lotBounds.minCol...lotBounds.maxCol {
                        guard archetype.isCellActive(row: row, col: col, rows: rows, cols: cols) else { continue }
                        let x = CGFloat(col) * cellSize
                        let y = CGFloat(row) * cellSize
                        let activeRect = CGRect(
                            x: x - 0.35,
                            y: y - 0.35,
                            width: cellSize + 0.70,
                            height: cellSize + 0.70
                        )
                        context.fill(Path(activeRect), with: .color(Theme.track.opacity(0.56)))
                    }
                }

                // Pass 3: Interior hairline seams + exposed silhouette rims & 2.5D bottom slab lip
                for row in lotBounds.minRow...lotBounds.maxRow {
                    for col in lotBounds.minCol...lotBounds.maxCol {
                        guard archetype.isCellActive(row: row, col: col, rows: rows, cols: cols) else { continue }
                        let x = CGFloat(col) * cellSize
                        let y = CGFloat(row) * cellSize

                        let topActive = archetype.isCellActive(row: row - 1, col: col, rows: rows, cols: cols)
                        let leftActive = archetype.isCellActive(row: row, col: col - 1, rows: rows, cols: cols)
                        let rightActive = archetype.isCellActive(row: row, col: col + 1, rows: rows, cols: cols)
                        let bottomActive = archetype.isCellActive(row: row + 1, col: col, rows: rows, cols: cols)

                        // Shared interior tile seams
                        if rightActive && col < lotBounds.maxCol {
                            var seam = Path()
                            seam.move(to: CGPoint(x: x + cellSize, y: y))
                            seam.addLine(to: CGPoint(x: x + cellSize, y: y + cellSize))
                            context.stroke(seam, with: .color(Theme.inkFaint.opacity(0.14)), lineWidth: 0.5)
                        }
                        if bottomActive && row < lotBounds.maxRow {
                            var seam = Path()
                            seam.move(to: CGPoint(x: x, y: y + cellSize))
                            seam.addLine(to: CGPoint(x: x + cellSize, y: y + cellSize))
                            context.stroke(seam, with: .color(Theme.inkFaint.opacity(0.14)), lineWidth: 0.5)
                        }

                        // Exposed top or left bevel highlight
                        if !topActive {
                            var edge = Path()
                            edge.move(to: CGPoint(x: x, y: y))
                            edge.addLine(to: CGPoint(x: x + cellSize, y: y))
                            context.stroke(edge, with: .color(Color.white.opacity(0.74)), lineWidth: 1.25)
                        }
                        if !leftActive {
                            var edge = Path()
                            edge.move(to: CGPoint(x: x, y: y))
                            edge.addLine(to: CGPoint(x: x, y: y + cellSize))
                            context.stroke(edge, with: .color(Color.white.opacity(0.74)), lineWidth: 1.25)
                        }

                        // Exposed right shadow edge
                        if !rightActive {
                            var edge = Path()
                            edge.move(to: CGPoint(x: x + cellSize, y: y))
                            edge.addLine(to: CGPoint(x: x + cellSize, y: y + cellSize))
                            context.stroke(edge, with: .color(Theme.ink.opacity(0.20)), lineWidth: 1.0)
                        }

                        // Exposed bottom 2.5D slab skirt + lower edge stroke
                        if !bottomActive {
                            let skirtRect = CGRect(x: x, y: y + cellSize, width: cellSize, height: 2.4)
                            context.fill(Path(skirtRect), with: .color(Theme.road.opacity(0.30)))
                            var edge = Path()
                            edge.move(to: CGPoint(x: x, y: y + cellSize))
                            edge.addLine(to: CGPoint(x: x + cellSize, y: y + cellSize))
                            context.stroke(edge, with: .color(Theme.ink.opacity(0.22)), lineWidth: 1.0)
                        }
                    }
                }

                // Pass 4: Recessed matte asphalt stall footprint for each vehicle (visible underneath as vehicles depart)
                let inset: CGFloat = 1.4
                let corner = max(4.0, cellSize * 0.26)
                for b in stallBounds {
                    let rect = CGRect(
                        x: CGFloat(b.minCol) * cellSize + inset,
                        y: CGFloat(b.minRow) * cellSize + inset,
                        width: CGFloat(b.maxCol - b.minCol + 1) * cellSize - inset * 2,
                        height: CGFloat(b.maxRow - b.minRow + 1) * cellSize - inset * 2
                    )
                    let path = Path(roundedRect: rect, cornerRadius: corner)
                    context.fill(path, with: .color(Theme.slot.opacity(0.22)))
                    context.stroke(path, with: .color(Theme.slotEdge.opacity(0.42)), lineWidth: 0.75)
                }
            }
            .frame(width: gridW, height: gridH)
        }
        .frame(width: gridW, height: gridH)
        .allowsHitTesting(false)
    }

    private func computeLotBounds() -> (minRow: Int, maxRow: Int, minCol: Int, maxCol: Int) {
        var minR = Int.max
        var maxR = Int.min
        var minC = Int.max
        var maxC = Int.min

        for b in stallBounds {
            if b.minRow < minR { minR = b.minRow }
            if b.maxRow > maxR { maxR = b.maxRow }
            if b.minCol < minC { minC = b.minCol }
            if b.maxCol > maxC { maxC = b.maxCol }
        }
        for cell in extraCoords {
            if cell.row < minR { minR = cell.row }
            if cell.row > maxR { maxR = cell.row }
            if cell.col < minC { minC = cell.col }
            if cell.col > maxC { maxC = cell.col }
        }

        guard minR != Int.max else {
            return (0, rows - 1, 0, cols - 1)
        }
        return (minR, maxR, minC, maxC)
    }
}

/// Soft Clay 2.5D Garage Tunnel tile (Levels 28+): shows exit arch facing `tunnel.direction`,
/// next queued bus color peek, or closed matte shutter slats when empty. Remaining count badge is
/// mounted separately as a floating overlay (`GarageTunnelCountBadgeView`) in `ParkingLotGridView`.
struct GarageTunnelTileView: View, Equatable {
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
        .scaleEffect(isRecentlySpawned ? 1.08 : 1.0)
        .animation(.spring(response: 0.24, dampingFraction: 0.65), value: isRecentlySpawned)
        .allowsHitTesting(false)
    }
}

/// Lightweight floating remaining-count badge for Garage Tunnels, mounted at `.zIndex(2.55)`
/// in `ParkingLotGridView` so neighboring surface buses never clip it.
struct GarageTunnelCountBadgeView: View, Equatable {
    let count: Int
    let tileSize: CGFloat

    var body: some View {
        Text("\(count)")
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
            .offset(x: tileSize * 0.30, y: -tileSize * 0.30)
            .allowsHitTesting(false)
    }
}

/// Color-Keyed Barrier gate tile (Levels 22+): bright pastel clay pedestal with color-matched border,
/// inner gradient core, diagonal white sheen bars, and upright `key.fill` icon.
struct ColorBarrierTileView: View, Equatable {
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
                        .strokeBorder(color.primaryColor, lineWidth: isBlocked ? 2.2 : 1.5)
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
struct LinkedTandemBridgeView: View, Equatable {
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
                .rotationEffect(angle)

            // Upright 9.5pt white circle medallion with gold/amber rim and link symbol
            ZStack {
                Circle()
                    .fill(Color.white)
                    .overlay(
                        Circle()
                            .strokeBorder(accentTone, lineWidth: 1.2)
                    )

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

/// Recessed motorized Moving Runway shuttle conveyor track (Levels 20+):
/// Renders metallic rails, perpendicular slate bed, per-cell directional chevrons, and gold/slate end bumpers.
struct MovingRunwayTrackView: View, Equatable {
    let runway: MovingRunway
    let cellSize: CGFloat
    let onTap: () -> Void

    static func == (lhs: MovingRunwayTrackView, rhs: MovingRunwayTrackView) -> Bool {
        lhs.runway == rhs.runway && lhs.cellSize == rhs.cellSize
    }

    var body: some View {
        if let bounds = trackBounds {
            let spanCols = bounds.maxCol - bounds.minCol + 1
            let spanRows = bounds.maxRow - bounds.minRow + 1
            let isHorizontal = runway.direction.isHorizontal
            let inset: CGFloat = 0.2
            let trackW = max(8, CGFloat(spanCols) * cellSize - inset * 2)
            let trackH = max(8, CGFloat(spanRows) * cellSize - inset * 2)
            let centerX = (CGFloat(bounds.minCol) + CGFloat(spanCols) * 0.5) * cellSize
            let centerY = (CGFloat(bounds.minRow) + CGFloat(spanRows) * 0.5) * cellSize
            let cornerRadius = max(4.5, cellSize * 0.24)
            let bumperThickness: CGFloat = 3.2
            let bumperSpan = cellSize * 0.66
            let leadingIsEndBumper = (runway.direction == .right || runway.direction == .down)

            ZStack {
                // Recessed trough base
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Theme.ink.opacity(0.14))

                // Deeper neutral slate conveyor track bed perpendicular to the runway axis
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Theme.road.opacity(0.68), Theme.slot.opacity(0.78)],
                            startPoint: isHorizontal ? .top : .leading,
                            endPoint: isHorizontal ? .bottom : .trailing
                        )
                    )

                // Bold outer warm metallic rails
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color(red: 0.86, green: 0.78, blue: 0.62),
                                Color(red: 0.60, green: 0.56, blue: 0.48)
                            ],
                            startPoint: isHorizontal ? .top : .leading,
                            endPoint: isHorizontal ? .bottom : .trailing
                        ),
                        lineWidth: 1.8
                    )

                // Inner channel groove
                RoundedRectangle(cornerRadius: max(3.0, cornerRadius - 1.6), style: .continuous)
                    .strokeBorder(Theme.ink.opacity(0.28), lineWidth: 0.75)
                    .padding(1.6)

                // Per-cell directional chevrons
                ForEach(runway.cells, id: \.self) { cell in
                    let localX = (CGFloat(cell.col - bounds.minCol) + 0.5) * cellSize - inset
                    let localY = (CGFloat(cell.row - bounds.minRow) + 0.5) * cellSize - inset
                    Image(systemName: "chevron.up")
                        .font(.system(size: max(6.5, cellSize * 0.30), weight: .heavy))
                        .foregroundStyle(Color.white.opacity(0.95))
                        .rotationEffect(runway.direction.rotationAngle)
                        .position(x: localX, y: localY)
                }

                // End-bumper caps (leading bumper gold, trailing bumper slate)
                if isHorizontal {
                    HStack {
                        bumperCap(
                            isLeading: !leadingIsEndBumper,
                            width: bumperThickness,
                            height: bumperSpan
                        )
                        Spacer(minLength: 0)
                        bumperCap(
                            isLeading: leadingIsEndBumper,
                            width: bumperThickness,
                            height: bumperSpan
                        )
                    }
                    .padding(.horizontal, 2.2)
                } else {
                    VStack {
                        bumperCap(
                            isLeading: !leadingIsEndBumper,
                            width: bumperSpan,
                            height: bumperThickness
                        )
                        Spacer(minLength: 0)
                        bumperCap(
                            isLeading: leadingIsEndBumper,
                            width: bumperSpan,
                            height: bumperThickness
                        )
                    }
                    .padding(.vertical, 2.2)
                }
            }
            .frame(width: trackW, height: trackH)
            .contentShape(Rectangle())
            .animation(.spring(response: 0.22, dampingFraction: 0.78), value: runway.direction)
            .position(x: centerX, y: centerY)
            .onTapGesture(perform: onTap)
        }
    }

    private func bumperCap(isLeading: Bool, width: CGFloat, height: CGFloat) -> some View {
        Capsule()
            .fill(isLeading ? Theme.gold.opacity(0.90) : Theme.slotEdge.opacity(0.78))
            .overlay(
                Capsule()
                    .strokeBorder(Theme.ink.opacity(0.32), lineWidth: 0.75)
            )
            .frame(width: width, height: height)
    }

    private var trackBounds: (minRow: Int, maxRow: Int, minCol: Int, maxCol: Int)? {
        guard let first = runway.cells.first else { return nil }
        var minR = first.row
        var maxR = first.row
        var minC = first.col
        var maxC = first.col
        for cell in runway.cells {
            if cell.row < minR { minR = cell.row }
            if cell.row > maxR { maxR = cell.row }
            if cell.col < minC { minC = cell.col }
            if cell.col > maxC { maxC = cell.col }
        }
        return (minR, maxR, minC, maxC)
    }
}

/// Compact non-hit-testing leading gold end-cap chevron badge rendered at `.zIndex(2.45)` in
/// `ParkingLotGridView` so Moving Runway heading and span remain clear under dense traffic.
struct MovingRunwayLeadingCapView: View, Equatable {
    let runway: MovingRunway
    let cellSize: CGFloat

    var body: some View {
        if let bounds = trackBounds {
            let midX = (CGFloat(bounds.minCol) + CGFloat(bounds.maxCol - bounds.minCol + 1) * 0.5) * cellSize
            let midY = (CGFloat(bounds.minRow) + CGFloat(bounds.maxRow - bounds.minRow + 1) * 0.5) * cellSize
            let capSize = max(11.0, min(14.5, cellSize * 0.42))
            let pos: CGPoint = {
                switch runway.direction {
                case .right:
                    return CGPoint(x: CGFloat(bounds.maxCol + 1) * cellSize, y: midY)
                case .left:
                    return CGPoint(x: CGFloat(bounds.minCol) * cellSize, y: midY)
                case .down:
                    return CGPoint(x: midX, y: CGFloat(bounds.maxRow + 1) * cellSize)
                case .up:
                    return CGPoint(x: midX, y: CGFloat(bounds.minRow) * cellSize)
                }
            }()

            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 1.0, green: 0.90, blue: 0.48), Theme.gold],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        Circle().strokeBorder(Color.white.opacity(0.95), lineWidth: 1.2)
                    )

                Image(systemName: "chevron.up")
                    .font(.system(size: max(5.5, capSize * 0.52), weight: .black))
                    .foregroundStyle(Color(red: 0.30, green: 0.16, blue: 0.02))
                    .rotationEffect(runway.direction.rotationAngle)
            }
            .frame(width: capSize, height: capSize)
            .position(pos)
            .animation(.spring(response: 0.22, dampingFraction: 0.78), value: runway.direction)
            .allowsHitTesting(false)
        }
    }

    private var trackBounds: (minRow: Int, maxRow: Int, minCol: Int, maxCol: Int)? {
        guard let first = runway.cells.first else { return nil }
        var minR = first.row
        var maxR = first.row
        var minC = first.col
        var maxC = first.col
        for cell in runway.cells {
            if cell.row < minR { minR = cell.row }
            if cell.row > maxR { maxR = cell.row }
            if cell.col < minC { minC = cell.col }
            if cell.col > maxC { maxC = cell.col }
        }
        return (minR, maxR, minC, maxC)
    }
}

/// Alternating Phase Gate tile (Levels 32+ & Phase Crossroads):
/// Toggles between GREEN (recessed pass-through deck rails) and RED (solid clay stop barricade) after every valid bus dispatch.
struct PhaseGateTileView: View, Equatable {
    let gate: PhaseGate
    let tileSize: CGFloat
    let isBlocked: Bool

    var body: some View {
        let corner = tileSize * 0.28
        let openGreen = Color(red: 0.16, green: 0.76, blue: 0.44)
        let closedRed = Color(red: 0.90, green: 0.24, blue: 0.28)
        let tone = gate.isOpen ? openGreen : closedRed

        ZStack {
            if gate.isOpen {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(openGreen.opacity(0.16))
                    .overlay(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .strokeBorder(openGreen.opacity(0.85), style: StrokeStyle(lineWidth: 1.4, dash: [3.2, 2.2]))
                    )

                Circle()
                    .fill(openGreen)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.92), lineWidth: 1.0))
                    .frame(width: max(6.5, tileSize * 0.38), height: max(6.5, tileSize * 0.38))
            } else {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(Color(red: 0.62, green: 0.14, blue: 0.18).opacity(0.76))
                    .offset(y: 1.8)

                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 1.0, green: 0.44, blue: 0.44), closedRed],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.92), lineWidth: isBlocked ? 2.0 : 1.35)
                    )

                Image(systemName: "xmark")
                    .font(.system(size: max(7.0, tileSize * 0.42), weight: .black))
                    .foregroundStyle(.white)
            }

            if isBlocked {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Color.white, lineWidth: 2.0)
            }
        }
        .frame(width: tileSize, height: tileSize)
        .scaleEffect(isBlocked ? 1.14 : 1.0)
        .animation(.spring(response: 0.24, dampingFraction: 0.66), value: gate.isOpen)
        .animation(.spring(response: 0.22, dampingFraction: 0.62), value: isBlocked)
        .accessibilityLabel(gate.isOpen ? "Open Phase Gate" : "Closed Phase Gate")
        .foregroundStyle(tone)
    }
}

/// Floor-mounted pressure switch plate seated beneath a holding bus (Levels 38+ & Bridge Lockdown).
/// Uses a bright color-coded perimeter frame protruding slightly past bus edges so links stay unmistakable.
struct PressurePlateTileView: View, Equatable {
    let bridge: PressureBridge
    let tileSize: CGFloat
    let isPressed: Bool

    var body: some View {
        let corner = tileSize * 0.26
        let tint = bridge.color.primaryColor

        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(tint.opacity(isPressed ? 0.28 : 0.14))
                .overlay(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(tint.opacity(isPressed ? 0.98 : 0.78), lineWidth: isPressed ? 2.2 : 1.5)
                )

            RoundedRectangle(cornerRadius: max(2.0, corner * 0.55), style: .continuous)
                .fill(Theme.road.opacity(isPressed ? 0.42 : 0.28))
                .overlay(
                    Image(systemName: "dot.scope")
                        .font(.system(size: max(6.5, tileSize * 0.34), weight: .black))
                        .foregroundStyle(isPressed ? Color.white : tint)
                )
                .padding(max(2.5, tileSize * 0.18))
        }
        .frame(width: tileSize, height: tileSize)
        .animation(.easeInOut(duration: 0.20), value: isPressed)
    }
}

/// Drawbridge lane tile linked to `PressurePlateTileView` (Levels 38+ & Bridge Lockdown):
/// Solid color-railed deck planks when held open; recessed dark hazard chasm when retracted.
struct PressureBridgeTileView: View, Equatable {
    let bridge: PressureBridge
    let tileSize: CGFloat
    let isOpen: Bool
    let isBlocked: Bool

    var body: some View {
        let corner = tileSize * 0.26
        let tint = bridge.color.primaryColor

        ZStack {
            if isOpen {
                // Recessed passable road deck with twin color-coded guardrails and subtle plank hairlines
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(Theme.road.opacity(0.32))
                    .overlay(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .fill(tint.opacity(0.22))
                    )
                    .overlay(
                        VStack(spacing: max(3.0, tileSize * 0.20)) {
                            ForEach(0..<3, id: \.self) { _ in
                                Rectangle()
                                    .fill(Theme.ink.opacity(0.18))
                                    .frame(width: max(6, tileSize - 6.0), height: 0.9)
                            }
                        }
                    )
                    .overlay {
                        HStack {
                            Capsule()
                                .fill(tint.opacity(0.95))
                                .frame(width: 2.4)
                            Spacer(minLength: 0)
                            Capsule()
                                .fill(tint.opacity(0.95))
                                .frame(width: 2.4)
                        }
                        .padding(.vertical, 1.2)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .strokeBorder(tint.opacity(0.55), lineWidth: 0.8)
                    )
            } else {
                // Retracted chasm gap — impassable until a bus holds the linked plate
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(Color(red: 0.18, green: 0.21, blue: 0.28).opacity(0.86))
                    .overlay(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .strokeBorder(tint, style: StrokeStyle(lineWidth: isBlocked ? 2.4 : 1.8, dash: [3.2, 2.2]))
                    )

                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: max(7.0, tileSize * 0.40), weight: .black))
                    .foregroundStyle(tint)
            }

            if isBlocked {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Color.white, lineWidth: 2.0)
            }
        }
        .frame(width: tileSize, height: tileSize)
        .scaleEffect(isBlocked ? 1.14 : 1.0)
        .animation(.spring(response: 0.24, dampingFraction: 0.68), value: isOpen)
        .animation(.spring(response: 0.22, dampingFraction: 0.62), value: isBlocked)
    }
}

/// Non-occluding perimeter frame and corner pip rendered over a surface bus holding down a Pressure Plate
/// so windshields, headlights, and heading arrows remain unobstructed.
struct PressurePlateAnchorBadgeView: View, Equatable {
    let color: PassengerColor
    let tileSize: CGFloat

    var body: some View {
        let frameSize = tileSize + 2.5
        let corner = max(4.5, frameSize * 0.26)
        let pipSize: CGFloat = 10.5

        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(color.primaryColor.opacity(0.92), lineWidth: 1.9)
                .frame(width: frameSize, height: frameSize)

            ZStack {
                Circle()
                    .fill(color.primaryColor)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.2))
                Image(systemName: "dot.scope")
                    .font(.system(size: 6.0, weight: .black))
                    .foregroundStyle(.white)
            }
            .frame(width: pipSize, height: pipSize)
            .offset(x: tileSize * 0.30, y: tileSize * 0.30)
        }
        .frame(width: frameSize, height: frameSize)
        .allowsHitTesting(false)
    }
}
