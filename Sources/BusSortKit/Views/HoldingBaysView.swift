import SwiftUI

/// Renders the fixed `-35°` Sawtooth Echelon Curbside Loading Dock:
/// - **Fixed `-35°` Echelon Bays**: Constant angle across every level with a single uniform `bayScale <= 1.0`
///   applied identically to bus thickness and length (zero distortion, big crisp parked buses, zero overflow up to 8 bays).
/// - **Open-Rear Painted Stall Markings**: Soft fading lane rails + top boarding-curb bumper bar so shorter 2–3 cell
///   buses sit naturally at the curb without an empty box tail.
/// - **Live Boarding Flight (`BoardingPassengerFlightView`)**: `Animatable` parabolic hop directly into the rotated bay nose.
/// - **Progress Footer Pills**: Color dot(s), boarded/capacity ratio, and a subtle horizontal fill bar below each bay.
public struct HoldingBaysView: View {
    public let holdingBays: [UUID?]
    public let buses: [Bus]
    public let activeEvents: [BoardingAnimationEvent]
    public let cellSize: CGFloat
    public let canUnlockExtraBay: Bool
    public let extraBayFreeCount: Int
    public let isVIPBoostSelected: Bool
    public let isDangerLowBays: Bool
    public let busVisualStyle: BusVisualStyle
    public let turboBayIndex: Int?
    public let turboBayColor: PassengerColor?
    public let onSelectVIPBay: () -> Void
    public let onUnlockExtraBay: () -> Void

    /// Fixed diagonal sawtooth echelon angle (degrees) shared across the dock and driving-transit handoff.
    public static let echelonAngleDegrees: Double = -35.0

    /// Exact cross-sectional width of every bus on the grid.
    public static func gridBusWidth(for cellSize: CGFloat) -> CGFloat {
        max(13, cellSize - 3.4)
    }

    /// Exact length of the 18-capacity (4-cell) bus on the grid.
    public static func largestGridBusLength(for cellSize: CGFloat) -> CGFloat {
        max(36, 4.0 * cellSize - 2.6)
    }

    /// Exact 1:1 length of each bus on the grid (`2, 3, 4, or 5` cells).
    public static func gridBusLength(for bus: Bus, cellSize: CGFloat) -> CGFloat {
        let cells = CGFloat(Bus.gridLength(forCapacity: bus.capacity))
        return max(24, cells * cellSize - 2.6)
    }

    public init(
        holdingBays: [UUID?],
        buses: [Bus],
        activeEvents: [BoardingAnimationEvent],
        cellSize: CGFloat = 24.0,
        canUnlockExtraBay: Bool = false,
        extraBayFreeCount: Int = 0,
        isVIPBoostSelected: Bool = false,
        isDangerLowBays: Bool = false,
        busVisualStyle: BusVisualStyle = .clayExtruded,
        turboBayIndex: Int? = nil,
        turboBayColor: PassengerColor? = nil,
        onSelectVIPBay: @escaping () -> Void = {},
        onUnlockExtraBay: @escaping () -> Void = {}
    ) {
        self.holdingBays = holdingBays
        self.buses = buses
        self.activeEvents = activeEvents
        self.cellSize = cellSize
        self.canUnlockExtraBay = canUnlockExtraBay
        self.extraBayFreeCount = extraBayFreeCount
        self.isVIPBoostSelected = isVIPBoostSelected
        self.isDangerLowBays = isDangerLowBays
        self.busVisualStyle = busVisualStyle
        self.turboBayIndex = turboBayIndex
        self.turboBayColor = turboBayColor
        self.onSelectVIPBay = onSelectVIPBay
        self.onUnlockExtraBay = onUnlockExtraBay
    }

    public var body: some View {
        GeometryReader { geo in
            let w = max(280, geo.size.width)
            let h = max(84, geo.size.height)

            let cardInset: CGFloat = 12
            let cardW = w - cardInset * 2
            let remainingAddBays = max(0, LevelConfig.maxExpandableBays - holdingBays.count)
            let showAddButton = remainingAddBays > 0
            let visibleSlots = max(1, holdingBays.count + (showAddButton ? 1 : 0))

            let thetaRad = Self.echelonAngleDegrees * .pi / 180.0
            let sinT = CGFloat(sin(abs(thetaRad)))
            let cosT = CGFloat(cos(abs(thetaRad)))

            // Longest bus in THIS level determines stall height; single uniform `bayScale` scales thickness & length identically
            let longestCellsInLevel = CGFloat(
                buses.isEmpty ? 4 : buses.reduce(2) { max($0, Bus.gridLength(forCapacity: $1.capacity)) }
            )
            let rawBusThickness = Self.gridBusWidth(for: cellSize)
            let rawMaxBusLen = max(24, longestCellsInLevel * cellSize - 2.6)
            let rawBayW = rawBusThickness + 5.5
            let rawBayH = rawMaxBusLen + 6.0

            let footerHeight: CGFloat = 19.0
            let cardTopPad: CGFloat = 7.0
            let cardBottomPad: CGFloat = 5.0
            let cardSidePad: CGFloat = 10.0

            let maxCardH = h * 0.96
            let usableBayH = max(46, maxCardH - cardTopPad - cardBottomPad - footerHeight - 2.0)
            let projH1 = rawBayH * cosT + rawBayW * sinT
            let vScale = min(1.12, usableBayH / max(1, projH1))

            let usableRowW = max(120, cardW - cardSidePad * 2)
            let slopeA = CGFloat(max(0, visibleSlots - 1)) * (rawBayW / cosT) + rawBayH * sinT + rawBayW * cosT
            let constB = CGFloat(max(0, visibleSlots - 1)) * (5.5 / cosT)
            let hScale = min(1.12, max(0.55, (usableRowW - constB) / max(1, slopeA)))

            let bayScale = max(0.68, min(1.12, min(vScale, hScale)))
            let bayWidth = floor(rawBayW * bayScale * 2.0) / 2.0
            let bayHeight = floor(rawBayH * bayScale * 2.0) / 2.0

            let projBayW = bayHeight * sinT + bayWidth * cosT
            let projBayH = bayHeight * cosT + bayWidth * sinT
            let minPitch = (bayWidth + 5.5) / cosT
            let maxSpan = max(0, usableRowW - projBayW)
            let availPitch = visibleSlots > 1 ? maxSpan / CGFloat(visibleSlots - 1) : 0
            let slotPitch = visibleSlots > 1 ? min(minPitch * 1.55, max(0, availPitch)) : 0
            let totalCentersSpan = slotPitch * CGFloat(max(0, visibleSlots - 1))
            let firstBayX = (w - totalCentersSpan) * 0.5

            let cardH = min(maxCardH, projBayH + footerHeight + cardTopPad + cardBottomPad + 2.0)
            let cardTopY = (h - cardH) * 0.5
            let bayCenterY = cardTopY + cardTopPad + projBayH * 0.5
            let footerCenterY = min(h - 9.5, bayCenterY + projBayH * 0.5 + 8.5)
            let cardLeft = cardInset + 18.0
            let cardRight = w - cardInset - 18.0

            // Build single-pass lookup for docked buses instead of O(N) scanning per bay
            let bayBusByID = buildBayBusLookup()

            ZStack {
                // 1. Clean matte architectural terminal dock card
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Theme.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Theme.slotEdge, lineWidth: 1.25)
                    )
                    .shadow(color: Theme.ambientShadow, radius: 8, y: 3)
                    .frame(width: cardW, height: cardH)
                    .position(x: w * 0.5, y: h * 0.5)

                // 2. Fixed `-35°` Open-Rear Echelon Bays (VIP + Regular Bays)
                ForEach(holdingBays.indices, id: \.self) { bayIdx in
                    let cx = firstBayX + CGFloat(bayIdx) * slotPitch
                    let busInBay: Bus? = holdingBays[bayIdx].flatMap { bayBusByID[$0] }
                    let isReceivingPassenger = activeEvents.contains { $0.toBayIndex == bayIdx }
                    let isLastEmptyRegularBay = isDangerLowBays && bayIdx > 0 && busInBay == nil
                    let bayTurboColor: PassengerColor? = (bayIdx == turboBayIndex && bayIdx > 0) ? turboBayColor : nil
                    let isIncomingBus: Bool = {
                        if let busInBay, case .drivingToBay = busInBay.state { return true }
                        return false
                    }()
                    let rawPillX = cx + (bayHeight * 0.34) * sinT
                    let pillX = min(cardRight, max(cardLeft, rawPillX))

                    CurbsideLoadingBayView(
                        bus: busInBay,
                        cellSize: cellSize,
                        bayScale: bayScale,
                        bayWidth: bayWidth,
                        bayHeight: bayHeight,
                        angleDegrees: Self.echelonAngleDegrees,
                        isVIPSlot: bayIdx == 0,
                        isVIPSelected: bayIdx == 0 && isVIPBoostSelected,
                        isReceivingPassenger: isReceivingPassenger,
                        isIncomingBus: isIncomingBus,
                        isDangerWarning: isLastEmptyRegularBay,
                        turboColor: bayTurboColor,
                        busVisualStyle: busVisualStyle
                    )
                    .background(
                        GeometryReader { bayGeo in
                            Color.clear.preference(
                                key: BoardAnchorsPreferenceKey.self,
                                value: BoardAnchors(
                                    bayFrames: [bayIdx: bayGeo.frame(in: .named("BusSortBoard"))],
                                    bayScale: bayScale
                                )
                            )
                        }
                    )
                    .position(x: cx, y: bayCenterY)
                    .onTapGesture {
                        if bayIdx == 0 && busInBay == nil {
                            onSelectVIPBay()
                        }
                    }

                    // Dedicated footer progress pill tucked cleanly below the projected bay
                    Group {
                        if let busInBay, !isIncomingBus {
                            BayProgressFooterPill(
                                bus: busInBay,
                                showFractionText: slotPitch >= 40
                            )
                        } else if isIncomingBus {
                            Text("IN")
                                .font(.system(size: 8, weight: .black, design: .rounded))
                                .foregroundStyle(Theme.accent)
                        } else if isLastEmptyRegularBay {
                            Text("LAST")
                                .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                                .foregroundStyle(Theme.dangerAmber)
                        } else if bayIdx == 0 {
                            Text("VIP")
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.gold)
                        } else if bayIdx == turboBayIndex, let tColor = turboBayColor {
                            HStack(spacing: 1.5) {
                                Image(systemName: "bolt.fill")
                                    .font(.system(size: 6.5, weight: .black))
                                Text("+25")
                                    .font(.system(size: 8.0, weight: .black, design: .rounded))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(tColor.deepShadowColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(tColor.primaryColor.opacity(0.16))
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(tColor.primaryColor.opacity(0.50), lineWidth: 0.9)
                                    )
                            )
                        }
                    }
                    .position(x: pillX, y: footerCenterY)
                }

                // 2b. Clean `-35°` Dashed `+` Extra Bay Unlock Slot
                if showAddButton {
                    let addIdx = holdingBays.count
                    let cx = firstBayX + CGFloat(addIdx) * slotPitch
                    let rawPillX = cx + (bayHeight * 0.34) * sinT
                    let pillX = min(cardRight, max(cardLeft, rawPillX))
                    let bayCorner = min(bayWidth * 0.34, 8.0)

                    Button(action: onUnlockExtraBay) {
                        ZStack {
                            RoundedRectangle(cornerRadius: bayCorner, style: .continuous)
                                .fill(Theme.slot.opacity(0.12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: bayCorner, style: .continuous)
                                        .strokeBorder(Theme.inkFaint.opacity(0.68), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                                )
                                .rotationEffect(.degrees(Self.echelonAngleDegrees))

                            VStack(spacing: 1.5) {
                                Image(systemName: "plus")
                                    .font(.system(size: max(11, bayWidth * 0.36), weight: .bold))
                                    .foregroundStyle(Theme.inkSoft)
                                Text("\(remainingAddBays)")
                                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(Theme.inkFaint)
                            }
                        }
                        .frame(width: bayWidth, height: bayHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .position(x: cx, y: bayCenterY)

                    Text("ADD")
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.inkSoft)
                        .position(x: pillX, y: footerCenterY)
                }

                // 3. Animatable boarding passenger hop from top gate directly into the rotated bay's front nose
                ForEach(activeEvents) { event in
                    let targetCx = firstBayX + CGFloat(event.toBayIndex) * slotPitch
                    let noseLocalY = -bayHeight * 0.5 + 6.0
                    let noseX = targetCx - noseLocalY * CGFloat(sin(thetaRad))
                    let noseY = bayCenterY + noseLocalY * CGFloat(cos(thetaRad))
                    BoardingPassengerFlightHostView(
                        color: event.passengerColor,
                        startPoint: CGPoint(x: w * 0.50, y: -6.0),
                        endPoint: CGPoint(x: noseX, y: noseY)
                    )
                    .zIndex(980)
                }
            }
        }
    }

    private func buildBayBusLookup() -> [UUID: Bus] {
        let bayIDs = Set(holdingBays.compactMap { $0 })
        guard !bayIDs.isEmpty else { return [:] }
        var result: [UUID: Bus] = [:]
        result.reserveCapacity(bayIDs.count)
        for bus in buses where bayIDs.contains(bus.id) {
            result[bus.id] = bus
        }
        return result
    }
}

/// Compact loading progress pill showing color dot(s), boarded/capacity ratio, and a bottom fill bar.
private struct BayProgressFooterPill: View {
    let bus: Bus
    let showFractionText: Bool

    var body: some View {
        let labelText = showFractionText
            ? "\(bus.totalBoardedCount)/\(bus.capacity)"
            : "\(bus.remainingSeats)"
        let pillWidth: CGFloat = showFractionText ? 38 : 26

        VStack(spacing: 1.5) {
            HStack(spacing: 2.0) {
                if bus.isUnassignedWildcard {
                    Image(systemName: "star.fill")
                        .font(.system(size: 6.5, weight: .bold))
                        .foregroundStyle(Theme.gold)
                } else {
                    Circle()
                        .fill(bus.color.primaryColor)
                        .overlay(Circle().strokeBorder(bus.color.deepShadowColor.opacity(0.45), lineWidth: 0.5))
                        .frame(width: 5.5, height: 5.5)
                    if let sec = bus.secondaryColor {
                        Circle()
                            .fill(sec.primaryColor)
                            .overlay(Circle().strokeBorder(sec.deepShadowColor.opacity(0.45), lineWidth: 0.5))
                            .frame(width: 5.5, height: 5.5)
                    }
                }
                Text(labelText)
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .fixedSize()
            }

            // Crisp 2.5pt horizontal loading fill bar inside the footer pill
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.slot.opacity(0.28))
                    .frame(width: pillWidth, height: 2.5)
                Capsule()
                    .fill(bus.isUnassignedWildcard ? Theme.gold : bus.color.primaryColor)
                    .frame(width: max(2.5, pillWidth * CGFloat(max(0, min(1, bus.fillFraction)))), height: 2.5)
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(
            Capsule()
                .fill(Theme.track)
                .overlay(Capsule().strokeBorder(Theme.slotEdge, lineWidth: 0.8))
        )
    }
}

/// Host wrapper that drives the `Animatable` parabolic hop from `0 -> 1` on appearance.
private struct BoardingPassengerFlightHostView: View {
    let color: PassengerColor
    let startPoint: CGPoint
    let endPoint: CGPoint

    @State private var progress: CGFloat = 0.0

    var body: some View {
        BoardingPassengerFlightView(
            color: color,
            startPoint: startPoint,
            endPoint: endPoint,
            progress: progress
        )
        .onAppear {
            withAnimation(.easeOut(duration: 0.13)) {
                progress = 1.0
            }
        }
    }
}

/// `Animatable` parabolic flight so SwiftUI interpolates every frame of the boarding arc smoothly!
private struct BoardingPassengerFlightView: View, Animatable {
    let color: PassengerColor
    let startPoint: CGPoint
    let endPoint: CGPoint
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let t = max(0.0, min(1.0, progress))
        let px = startPoint.x + (endPoint.x - startPoint.x) * t
        let py = startPoint.y + (endPoint.y - startPoint.y) * t - sin(t * .pi) * 14.0
        let scale = 0.92 + sin(t * .pi) * 0.22
        let edgeFade = t < 0.12 ? (t / 0.12) : (t > 0.88 ? ((1.0 - t) / 0.12) : 1.0)

        CutePassengerPawnView(color: color, size: 19.0, isMatchingBay: true)
            .scaleEffect(scale)
            .opacity(max(0.0, min(1.0, edgeFade)))
            .position(x: px, y: py)
            .allowsHitTesting(false)
    }
}

/// One fixed `-35°` open-rear echelon holding bay:
/// - Outer container stays unrotated (`bayWidth × bayHeight`) so `BoardAnchorsPreferenceKey` records clean bounds.
/// - Stall markings fade smoothly open at the rear so shorter 2–3 cell buses sit cleanly at the top curb.
/// - Parked bus sprite is rotated by `-35°` with world-space shadow applied AFTER rotation and nose-anchored at the curb.
private struct CurbsideLoadingBayView: View {
    let bus: Bus?
    let cellSize: CGFloat
    let bayScale: CGFloat
    let bayWidth: CGFloat
    let bayHeight: CGFloat
    let angleDegrees: Double
    let isVIPSlot: Bool
    let isVIPSelected: Bool
    let isReceivingPassenger: Bool
    let isIncomingBus: Bool
    let isDangerWarning: Bool
    let turboColor: PassengerColor?
    let busVisualStyle: BusVisualStyle

    @State private var dangerPulse: Bool = false
    @State private var turboPulse: Bool = false

    var body: some View {
        let bayCorner = min(bayWidth * 0.34, 8.0)
        let theta = angleDegrees * .pi / 180.0
        let stallShape = RoundedRectangle(cornerRadius: bayCorner, style: .continuous)
        let activeTurboColor: PassengerColor? = (bus == nil && !isIncomingBus && !isDangerWarning && !isVIPSlot) ? turboColor : nil
        let stallTint: Color = isVIPSlot
            ? Theme.gold.opacity(isVIPSelected ? 0.26 : 0.14)
            : (isDangerWarning
                ? Theme.dangerAmber.opacity(dangerPulse ? 0.24 : 0.10)
                : (isIncomingBus
                    ? Theme.accent.opacity(0.16)
                    : (activeTurboColor.map { $0.primaryColor.opacity(0.16) } ?? Theme.slot.opacity(0.16))))
        let railStroke: Color = isVIPSlot
            ? Theme.gold.opacity(isVIPSelected ? 0.95 : 0.75)
            : (isDangerWarning
                ? Theme.dangerAmber.opacity(dangerPulse ? 0.92 : 0.45)
                : (isIncomingBus
                    ? Theme.accent.opacity(0.75)
                    : (activeTurboColor.map { $0.primaryColor.opacity(0.84) } ?? Theme.slotEdge.opacity(0.95))))
        let railLineWidth: CGFloat = activeTurboColor != nil
            ? 1.75
            : ((isVIPSelected || isDangerWarning || isIncomingBus) ? 1.6 : 1.2)

        ZStack {
            // 1. Clean complete rounded echelon stall rotated at `-35°`
            stallShape
                .fill(stallTint)
                .overlay(
                    stallShape
                        .strokeBorder(railStroke, lineWidth: railLineWidth)
                )
                .shadow(
                    color: activeTurboColor.map { $0.primaryColor.opacity(turboPulse ? 0.32 : 0.16) } ?? .clear,
                    radius: turboPulse ? 6.5 : 3.5,
                    y: 0
                )
                .frame(width: bayWidth, height: bayHeight)
                .rotationEffect(.degrees(angleDegrees))
            .animation(
                isDangerWarning ? .easeInOut(duration: 0.75).repeatForever(autoreverses: true) : .default,
                value: dangerPulse
            )
            .animation(
                activeTurboColor != nil ? .easeInOut(duration: 1.35).repeatForever(autoreverses: true) : .default,
                value: turboPulse
            )
            .onChange(of: isDangerWarning) { _, active in
                dangerPulse = active
            }
            .onChange(of: activeTurboColor != nil) { _, active in
                turboPulse = active
            }
            .onAppear {
                if isDangerWarning { dangerPulse = true }
                if activeTurboColor != nil { turboPulse = true }
            }

            // 2. Parked bus (nose-anchored at curb, rotated `-35°`, world-space shadow AFTER rotation)
            if let bus, !isIncomingBus {
                let isDeparting: Bool = {
                    if case .departing = bus.state { return true }
                    return false
                }()
                let exactThickness = HoldingBaysView.gridBusWidth(for: cellSize) * bayScale
                let exactLength = HoldingBaysView.gridBusLength(for: bus, cellSize: cellSize) * bayScale
                let dyLocal = -bayHeight * 0.5 + 3.2 + exactLength * 0.5
                let dxWorld = -dyLocal * CGFloat(sin(theta))
                let dyWorld = dyLocal * CGFloat(cos(theta))
                let departShift = isDeparting ? -bayHeight * 1.1 : 0
                let departDX = -departShift * CGFloat(sin(theta))
                let departDY = departShift * CGFloat(cos(theta))

                ZStack {
                    if busVisualStyle == .clayExtruded {
                        BusExtrudedSkirtView(
                            color: bus.color,
                            secondaryColor: bus.secondaryColor,
                            thickness: exactThickness,
                            length: exactLength,
                            isMystery: false,
                            isWildcard: bus.isWildcard,
                            hasAdoptedWildcardColor: bus.hasAdoptedWildcardColor
                        )
                        .rotationEffect(.degrees(angleDegrees))
                        .offset(y: max(2.4, exactThickness * 0.17))
                        .shadow(
                            color: Color(red: 0.22, green: 0.28, blue: 0.38).opacity(0.14),
                            radius: 2.0,
                            x: 0,
                            y: 1.8
                        )
                    }

                    UniformBusSpriteView(
                        color: bus.color,
                        secondaryColor: bus.secondaryColor,
                        capacity: bus.capacity,
                        thickness: exactThickness,
                        length: exactLength,
                        seatsFilled: bus.totalBoardedCount,
                        primaryBoarded: bus.boardedCount,
                        secondaryBoarded: bus.secondaryBoardedCount,
                        primaryCapacity: bus.primaryCapacity,
                        secondaryCapacity: bus.secondaryCapacity,
                        isWildcard: bus.isWildcard,
                        hasAdoptedWildcardColor: bus.hasAdoptedWildcardColor,
                        style: busVisualStyle
                    )
                    .rotationEffect(.degrees(angleDegrees))
                    .shadow(
                        color: busVisualStyle == .clayExtruded
                            ? Color.clear
                            : (busVisualStyle == .mattePillow
                                ? bus.color.deepShadowColor.opacity(0.24)
                                : Theme.ambientShadow),
                        radius: 2.5,
                        x: 0,
                        y: 2.0
                    )
                }
                .scaleEffect(isDeparting ? 0.92 : (isReceivingPassenger ? 1.05 : 1.0))
                .offset(x: dxWorld + departDX, y: dyWorld + departDY + (busVisualStyle == .clayExtruded ? -1.0 : 0))
                .opacity(isDeparting ? 0.0 : 1.0)
                .animation(.spring(response: 0.14, dampingFraction: 0.72), value: bus.boardedGroupCount)
                .animation(.easeIn(duration: 0.24), value: isDeparting)
                .transition(.identity)
            } else if isVIPSlot && !isIncomingBus {
                Image(systemName: "star.fill")
                    .font(.system(size: max(11, bayWidth * 0.36), weight: .bold))
                    .foregroundStyle(Theme.gold)
                    .frame(width: bayWidth, height: bayHeight)
            } else if let tColor = activeTurboColor {
                let badgeDiameter = max(15, bayWidth * 0.62)
                ZStack {
                    Circle()
                        .fill(tColor.primaryColor)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.white, lineWidth: 1.25)
                        )
                        .shadow(color: tColor.primaryColor.opacity(0.32), radius: 3, y: 1)
                    Image(systemName: "bolt.fill")
                        .font(.system(size: max(8.5, badgeDiameter * 0.50), weight: .black))
                        .foregroundStyle(.white)
                }
                .frame(width: badgeDiameter, height: badgeDiameter)
            }
        }
        .frame(width: bayWidth, height: bayHeight)
    }
}
