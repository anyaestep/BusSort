import SwiftUI

/// Renders the compact Top Station Zone with the 24-passenger Central Carousel (loads 1st) and Left/Right Queues (load 2nd & 3rd):
/// - Strictly separates `circlePassengers` (the 24 passengers in the circle) from `queues[0]` (Left Queue) and `queues[1]` (Right Queue).
/// - While `circlePassengers` is non-empty, ONLY the circle is active and drains visibly from 24 down to 0 while the queues wait.
/// - Once the circle is empty, the Left Queue becomes active and drains, followed by the Right Queue.
public struct StationQueuesView: View {
    public let circlePassengers: [Passenger]
    public let queues: [[Passenger]]
    public let activeBayColors: Set<PassengerColor>
    public let activeEvents: [BoardingAnimationEvent]
    public let isFeverMode: Bool
    public let isZenMode: Bool
    public let hasStrictBoardingGate: Bool
    public let boardingGateWindow: Int
    public let levelNumber: Int
    public let layoutArchetype: LevelLayoutArchetype
    public let worldTheme: WorldTheme
    public let coins: Int
    public let isSoundEnabled: Bool
    public let onToggleSound: () -> Void
    public let onRestart: () -> Void
    public let onOpenGuide: () -> Void
    public let onOpenLevels: () -> Void
    public let onOpenLevelPicker: () -> Void

    /// 28 flush 3-abreast rows (each = 3 passengers = 84 people) march in a dense beaded chain around the carousel!
    public static let revolvingCircleCapacity = 28
    /// Number of flush 3-abreast rows visible in each subordinate side feeder chute.
    public static let sideChuteVisibleGroups = 28

    public init(
        circlePassengers: [Passenger] = [],
        queues: [[Passenger]],
        activeBayColors: Set<PassengerColor>,
        activeEvents: [BoardingAnimationEvent],
        isFeverMode: Bool = false,
        isZenMode: Bool = false,
        hasStrictBoardingGate: Bool = false,
        boardingGateWindow: Int = 28,
        levelNumber: Int = 1,
        layoutArchetype: LevelLayoutArchetype = .compactPlaza,
        worldTheme: WorldTheme = .morningMeadow,
        coins: Int = 250,
        isSoundEnabled: Bool = true,
        onToggleSound: @escaping () -> Void = {},
        onRestart: @escaping () -> Void = {},
        onOpenGuide: @escaping () -> Void = {},
        onOpenLevels: @escaping () -> Void = {},
        onOpenLevelPicker: @escaping () -> Void = {}
    ) {
        self.circlePassengers = circlePassengers
        self.queues = queues
        self.activeBayColors = activeBayColors
        self.activeEvents = activeEvents
        self.isFeverMode = isFeverMode
        self.isZenMode = isZenMode
        self.hasStrictBoardingGate = hasStrictBoardingGate
        self.boardingGateWindow = boardingGateWindow
        self.levelNumber = levelNumber
        self.layoutArchetype = layoutArchetype
        self.worldTheme = worldTheme
        self.coins = coins
        self.isSoundEnabled = isSoundEnabled
        self.onToggleSound = onToggleSound
        self.onRestart = onRestart
        self.onOpenGuide = onOpenGuide
        self.onOpenLevels = onOpenLevels
        self.onOpenLevelPicker = onOpenLevelPicker
    }

    private var leftPassengers: [Passenger] {
        queues.indices.contains(0) ? queues[0] : []
    }

    private var rightPassengers: [Passenger] {
        queues.indices.contains(1) ? queues[1] : []
    }

    /// Left stream passengers waiting in the Left chute (untouched until the Circle is completely empty!).
    private var leftFeederPassengers: [Passenger] {
        Array(leftPassengers.prefix(Self.sideChuteVisibleGroups))
    }

    /// Right stream passengers waiting in the Right chute (untouched until Circle and Left Queue are empty!).
    private var rightFeederPassengers: [Passenger] {
        Array(rightPassengers.prefix(Self.sideChuteVisibleGroups))
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let timeSeconds = timeline.date.timeIntervalSinceReferenceDate
            let speedRadiansPerSec = isFeverMode ? 0.44 : 0.24
            let revolvingAngle = timeSeconds * speedRadiansPerSec

            GeometryReader { geo in
                let w = max(280, geo.size.width)
                let h = max(130, geo.size.height)

                // Plush, right-sized roundabout promenade: clear gap below HUD pill, compact inner island,
                // visible boarding chevron above the dock, and lush flush-packed beaded-chain density.
                let hudY: CGFloat = 16.0
                let topClearance: CGFloat = 39.0
                let bottomClearance: CGFloat = 9.0
                let availableCircleHeight = max(84.0, h - topClearance - bottomClearance)
                let outerRadius = min(w * 0.198, availableCircleHeight * 0.50)
                let trackThickness = max(26.5, outerRadius * 0.46)
                let innerRadius = outerRadius - trackThickness
                let circleRadius = (outerRadius + innerRadius) * 0.5
                // Carousel 3-abreast row fills ~96% of the recessed trough cleanly (plump, zero overflow)
                let figureSize = trackThickness * 0.96
                // Side feeder lanes are ~84% of the hero circle's track width for clear visual hierarchy
                let chuteThickness = trackThickness * 0.84
                let chuteFigureSize = chuteThickness * 0.96

                let circleCenter = CGPoint(
                    x: w * 0.50,
                    y: topClearance + availableCircleHeight * 0.50
                )

                let leftSamples = Self.buildInvertedSideChuteSamples(
                    width: w,
                    height: h,
                    circleCenter: circleCenter,
                    outerRadius: outerRadius,
                    figureSize: chuteFigureSize,
                    isLeft: true,
                    count: Self.sideChuteVisibleGroups
                )
                let rightSamples = Self.buildInvertedSideChuteSamples(
                    width: w,
                    height: h,
                    circleCenter: circleCenter,
                    outerRadius: outerRadius,
                    figureSize: chuteFigureSize,
                    isLeft: false,
                    count: Self.sideChuteVisibleGroups
                )

                let isLeftActive = !leftPassengers.isEmpty
                let isRightActive = leftPassengers.isEmpty && !rightPassengers.isEmpty
                let pulsePhase = 0.5 + 0.5 * sin(timeSeconds * 5.5)

                ZStack {
                    // 1. Recessed white-rimmed promenade trough (circle + feeder chutes) for crisp figure-ground pop
                    ZStack {
                        let troughFloor = Color(red: 0.34, green: 0.39, blue: 0.48).opacity(0.28)
                        // A. Crisp white raised rim lip underneath
                        InvertedSideChuteShape(circleCenter: circleCenter, outerRadius: outerRadius, isLeft: true)
                            .stroke(Color.white.opacity(0.95), style: StrokeStyle(lineWidth: chuteThickness + 4.0, lineCap: .round, lineJoin: .round))
                        InvertedSideChuteShape(circleCenter: circleCenter, outerRadius: outerRadius, isLeft: false)
                            .stroke(Color.white.opacity(0.95), style: StrokeStyle(lineWidth: chuteThickness + 4.0, lineCap: .round, lineJoin: .round))
                        Circle()
                            .stroke(Color.white.opacity(0.95), lineWidth: trackThickness + 4.0)
                            .frame(width: circleRadius * 2, height: circleRadius * 2)
                            .position(circleCenter)
                            .shadow(color: Theme.ambientShadow.opacity(1.2), radius: 5, y: 2)

                        // B. Recessed cool-slate trough floor so vibrant 3D clay blocks pop cleanly
                        InvertedSideChuteShape(circleCenter: circleCenter, outerRadius: outerRadius, isLeft: true)
                            .stroke(troughFloor, style: StrokeStyle(lineWidth: chuteThickness, lineCap: .round, lineJoin: .round))
                        InvertedSideChuteShape(circleCenter: circleCenter, outerRadius: outerRadius, isLeft: false)
                            .stroke(troughFloor, style: StrokeStyle(lineWidth: chuteThickness, lineCap: .round, lineJoin: .round))
                        Circle()
                            .stroke(troughFloor, lineWidth: trackThickness)
                            .frame(width: circleRadius * 2, height: circleRadius * 2)
                            .position(circleCenter)

                        // C. Boarding gate arch & downward chevron at 6 o'clock pointing straight into the dock
                        if hasStrictBoardingGate {
                            // Unmistakable glowing gold Boarding Zone arc framing the exact 6-row bottom gate!
                            let gateFrac = CGFloat(boardingGateWindow) / CGFloat(Self.revolvingCircleCapacity)
                            let startTrim = max(0.0, 0.25 - gateFrac * 0.52)
                            let endTrim = min(1.0, 0.25 + gateFrac * 0.52)
                            Circle()
                                .trim(from: startTrim, to: endTrim)
                                .stroke(Theme.gold, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                                .frame(width: outerRadius * 2 + 2.5, height: outerRadius * 2 + 2.5)
                                .shadow(color: Theme.gold.opacity(0.65), radius: 5)
                                .position(circleCenter)
                            Circle()
                                .trim(from: startTrim, to: endTrim)
                                .stroke(Theme.gold.opacity(0.90), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .frame(width: innerRadius * 2 - 1.0, height: innerRadius * 2 - 1.0)
                                .position(circleCenter)

                            HStack(spacing: 2.5) {
                                Text("GATE")
                                    .font(.system(size: 6.5, weight: .black, design: .rounded))
                                    .tracking(0.6)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 6.5, weight: .black))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.gold))
                            .shadow(color: Theme.gold.opacity(0.45), radius: 4, y: 1)
                            .position(x: circleCenter.x, y: circleCenter.y + outerRadius + 4.5)
                        } else {
                            ZStack {
                                Capsule()
                                    .fill(Theme.card)
                                    .frame(width: trackThickness * 0.85, height: 11)
                                    .shadow(color: Theme.ambientShadow, radius: 3, y: 1)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 7, weight: .black))
                                    .foregroundStyle(Theme.accent)
                            }
                            .position(x: circleCenter.x, y: circleCenter.y + outerRadius + 4.0)
                        }

                        // D. Inner island: matches active district palette with a soft inner ring
                        Circle()
                            .fill(worldTheme.topGradientStart)
                            .frame(width: max(22, innerRadius * 2 - 2), height: max(22, innerRadius * 2 - 2))
                            .overlay(
                                Circle().strokeBorder(Color.white.opacity(0.75), lineWidth: 1)
                            )
                            .position(circleCenter)

                        // E. Remaining passengers count in the island centre (triads * 3)
                        VStack(spacing: 0) {
                            Text("\((circlePassengers.count + leftPassengers.count + rightPassengers.count) * LevelConfig.groupBatchSize)")
                                .font(.system(size: max(14, innerRadius * 0.42), weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(Theme.ink.opacity(0.75))
                            Text("WAITING")
                                .font(.system(size: max(7, innerRadius * 0.13), weight: .semibold, design: .rounded))
                                .tracking(1.2)
                                .foregroundStyle(Theme.inkSoft.opacity(0.8))
                            HStack(spacing: 3) {
                                Circle()
                                    .fill(hasStrictBoardingGate ? Theme.gold : Self.badgeColor(for: layoutArchetype.difficultyBadge))
                                    .frame(width: 5, height: 5)
                                Text(hasStrictBoardingGate ? "GATE ONLY" : layoutArchetype.difficultyBadge.capitalized)
                                    .font(.system(size: max(7.5, innerRadius * 0.14), weight: .bold, design: .rounded))
                                    .foregroundStyle(hasStrictBoardingGate ? Color(red: 0.72, green: 0.44, blue: 0.02) : Self.badgeColor(for: layoutArchetype.difficultyBadge))
                            }
                            .padding(.top, 4)
                        }
                        .position(circleCenter)
                    }

                    // 2. Left Feeder Chute 3-Abreast Rows (aligned perpendicular across the chute, upright figures!)
                    ForEach(Array(leftFeederPassengers.enumerated().reversed()), id: \.element.id) { idx, passenger in
                        if idx < leftSamples.count {
                            let sample = leftSamples[idx]
                            CutePassengerPawnView(
                                color: passenger.color,
                                size: chuteFigureSize,
                                isMatchingBay: false,
                                counterRotation: -sample.normalAngle,
                                isVIPRider: passenger.isVIPRider,
                                vipMovesRemaining: passenger.vipMovesRemaining
                            )
                            .rotationEffect(sample.normalAngle)
                            .position(sample.point)
                            .zIndex(Double(100 - idx))
                        }
                    }

                    // 3. Right Feeder Chute 3-Abreast Rows (aligned perpendicular across the chute, upright figures!)
                    ForEach(Array(rightFeederPassengers.enumerated().reversed()), id: \.element.id) { idx, passenger in
                        if idx < rightSamples.count {
                            let sample = rightSamples[idx]
                            CutePassengerPawnView(
                                color: passenger.color,
                                size: chuteFigureSize,
                                isMatchingBay: false,
                                counterRotation: -sample.normalAngle,
                                isVIPRider: passenger.isVIPRider,
                                vipMovesRemaining: passenger.vipMovesRemaining
                            )
                            .rotationEffect(sample.normalAngle)
                            .position(sample.point)
                            .zIndex(Double(100 - idx))
                        }
                    }

                    // 3b. Subtle Active Queue Indicator Badges tucked cleanly above the horizontal wing chutes
                    let indicatorY = max(hudY + 26, h * 0.34)
                    QueueStatusIndicatorBadge(
                        isActive: isLeftActive,
                        isEmpty: leftPassengers.isEmpty,
                        pulsePhase: pulsePhase
                    )
                    .position(x: w * 0.16, y: indicatorY)
                    .zIndex(920)

                    QueueStatusIndicatorBadge(
                        isActive: isRightActive,
                        isEmpty: rightPassengers.isEmpty,
                        pulsePhase: pulsePhase
                    )
                    .position(x: w * 0.84, y: indicatorY)
                    .zIndex(920)

                    // 4. Central Revolving Carousel Plump 3D Clay Passengers (Stable Slot Angles!)
                    let slotCount = Self.revolvingCircleCapacity
                    ForEach(Array(circlePassengers.enumerated()), id: \.element.id) { fallbackIdx, passenger in
                        let slotIdx = passenger.circleSlot ?? fallbackIdx
                        let isInBoardingGate = !hasStrictBoardingGate || (slotIdx < boardingGateWindow)
                        let stepRad = (2.0 * .pi) / Double(slotCount)
                        // On Strict Gate Boss levels, anchor slots `0..<boardingGateWindow` symmetrically at 6 o'clock (no spinning away!)
                        // On normal levels (Option A), the whole circle spins happily and 100% of rows always board!
                        let theta: Double = hasStrictBoardingGate
                            ? (.pi / 2.0) + (Double(slotIdx) - Double(boardingGateWindow - 1) * 0.5) * stepRad
                            : (.pi / 2.0) + Double(slotIdx) * stepRad + revolvingAngle
                        let px = circleCenter.x + circleRadius * CGFloat(cos(theta))
                        let py = circleCenter.y + circleRadius * CGFloat(sin(theta))
                        let matchesBay = isInBoardingGate && activeBayColors.contains(passenger.color)

                        let rowAngle = Angle(radians: theta)
                        CutePassengerPawnView(
                            color: passenger.color,
                            size: figureSize,
                            isMatchingBay: matchesBay,
                            counterRotation: -rowAngle,
                            isVIPRider: passenger.isVIPRider,
                            vipMovesRemaining: passenger.vipMovesRemaining
                        )
                        .saturation(isInBoardingGate ? 1.0 : 0.88)
                        .opacity(isInBoardingGate ? 1.0 : 0.55)
                        .rotationEffect(rowAngle)
                        .position(x: px, y: py)
                        .zIndex(isInBoardingGate ? (400.0 + Double(py)) : (250.0 + Double(py)))
                    }

                    // 5. Responsive Top HUD Row (Restart + Sound + Guide `?` | Level Pill | Coins + Menu)
                    HStack(spacing: 6) {
                        HStack(spacing: 5) {
                            Button(action: onRestart) {
                                GlossyTopCircleIconButton(systemName: "arrow.counterclockwise", diameter: 28)
                            }
                            .buttonStyle(.plain)

                            Button(action: onToggleSound) {
                                GlossyTopCircleIconButton(systemName: isSoundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill", diameter: 28)
                            }
                            .buttonStyle(.plain)

                            Button(action: onOpenGuide) {
                                GlossyTopCircleIconButton(systemName: "questionmark", diameter: 28)
                            }
                            .buttonStyle(.plain)
                        }
                        .fixedSize()

                        Spacer(minLength: 4)

                        Button(action: onOpenLevelPicker) {
                            HStack(alignment: .center, spacing: 5) {
                                Text("Level \(levelNumber)")
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.78)
                                if isZenMode {
                                    HStack(spacing: 2) {
                                        Image(systemName: "leaf.fill")
                                            .font(.system(size: 7.5, weight: .bold))
                                        Text("ZEN")
                                            .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                                            .tracking(0.4)
                                    }
                                    .foregroundStyle(Theme.positive)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Theme.positive.opacity(0.15)))
                                    .fixedSize()
                                } else {
                                    Text(layoutArchetype.title)
                                        .font(.system(size: 10, weight: .medium, design: .rounded))
                                        .foregroundStyle(Theme.inkSoft)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.72)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Theme.card.opacity(0.92)))
                            .overlay(Capsule().strokeBorder(Theme.slotEdge.opacity(0.8), lineWidth: 0.8))
                            .shadow(color: Theme.ambientShadow, radius: 4, y: 1.5)
                        }
                        .buttonStyle(.plain)
                        .layoutPriority(1)

                        Spacer(minLength: 4)

                        HStack(spacing: 5) {
                            HStack(spacing: 3) {
                                Image(systemName: "circle.fill")
                                    .font(.system(size: 7))
                                    .foregroundStyle(Theme.gold)
                                Text("\(coins)")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4.5)
                            .background(Capsule().fill(Theme.card.opacity(0.94)))
                            .overlay(Capsule().strokeBorder(Theme.slotEdge.opacity(0.8), lineWidth: 0.8))
                            .shadow(color: Theme.ambientShadow, radius: 4, y: 1.5)

                            Button(action: onOpenLevels) {
                                GlossyTopCircleIconButton(systemName: "line.3.horizontal", diameter: 28)
                            }
                            .buttonStyle(.plain)
                        }
                        .fixedSize()
                    }
                    .padding(.horizontal, 12)
                    .frame(width: w, height: 32)
                    .position(x: w * 0.50, y: hudY)
                    .zIndex(950)

                    // Invisible 6-o'clock gate anchor reporter in Board coordinates
                    Color.clear
                        .frame(width: 2, height: 2)
                        .background(
                            GeometryReader { gateGeo in
                                Color.clear.preference(
                                    key: BoardAnchorsPreferenceKey.self,
                                    value: BoardAnchors(
                                        gatePoint: CGPoint(
                                            x: gateGeo.frame(in: .named("BusSortBoard")).midX,
                                            y: gateGeo.frame(in: .named("BusSortBoard")).midY
                                        )
                                    )
                                )
                            }
                        )
                        .position(x: circleCenter.x, y: circleCenter.y + outerRadius + 4.0)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    // MARK: - Non-Overlapping Side Chute Path & Sampling

    fileprivate static func badgeColor(for badge: String) -> Color {
        switch badge {
        case "WARMUP": return Color(red: 0.36, green: 0.74, blue: 0.52)
        case "NORMAL": return Color(red: 0.40, green: 0.62, blue: 0.92)
        case "MEDIUM": return Color(red: 0.96, green: 0.66, blue: 0.30)
        case "CHALLENGING": return Color(red: 0.86, green: 0.46, blue: 0.70)
        case "HARD SPIKE": return Color(red: 0.92, green: 0.38, blue: 0.40)
        default: return Color(red: 0.56, green: 0.36, blue: 0.86)
        }
    }

    fileprivate struct ChuteSample {
        let point: CGPoint
        let normalAngle: Angle
    }

    fileprivate static func invertedChutePoint(
        t: CGFloat,
        width w: CGFloat,
        height h: CGFloat,
        circleCenter: CGPoint,
        outerRadius: CGFloat,
        isLeft: Bool
    ) -> CGPoint {
        // Horizontal wing promenade: enters gracefully from the left/right edges well below the top HUD bar
        // so feeder passengers NEVER collide with Restart, Sound, Coins, or Menu buttons!
        let attachAngle: CGFloat = isLeft ? (.pi * 0.88) : (.pi * 0.12)
        let startR = outerRadius - 3.0
        let p0 = CGPoint(
            x: circleCenter.x + startR * cos(attachAngle),
            y: circleCenter.y + startR * sin(attachAngle)
        )
        let entryY = max(66.0, circleCenter.y - outerRadius * 0.12)
        let p1 = CGPoint(
            x: isLeft ? max(w * 0.20, p0.x - outerRadius * 0.58) : min(w * 0.80, p0.x + outerRadius * 0.58),
            y: min(h - 14.0, p0.y + 10.0)
        )
        let p2 = CGPoint(
            x: isLeft ? w * 0.14 : w * 0.86,
            y: entryY + 14.0
        )
        let p3 = CGPoint(
            x: isLeft ? -10.0 : (w + 10.0),
            y: entryY
        )

        let u = 1.0 - t
        let x = u * u * u * p0.x
            + 3 * u * u * t * p1.x
            + 3 * u * t * t * p2.x
            + t * t * t * p3.x
        let y = u * u * u * p0.y
            + 3 * u * u * t * p1.y
            + 3 * u * t * t * p2.y
            + t * t * t * p3.y
        return CGPoint(x: x, y: y)
    }

    private static func buildInvertedSideChuteSamples(
        width w: CGFloat,
        height h: CGFloat,
        circleCenter: CGPoint,
        outerRadius: CGFloat,
        figureSize: CGFloat,
        isLeft: Bool,
        count: Int
    ) -> [ChuteSample] {
        let fineSteps = 220
        var pts: [CGPoint] = []
        var cumLen: [CGFloat] = [0]

        for i in 0...fineSteps {
            let t = CGFloat(i) / CGFloat(fineSteps)
            let p = invertedChutePoint(
                t: t,
                width: w,
                height: h,
                circleCenter: circleCenter,
                outerRadius: outerRadius,
                isLeft: isLeft
            )
            pts.append(p)
            if i > 0 {
                let prev = pts[i - 1]
                cumLen.append(cumLen.last! + hypot(p.x - prev.x, p.y - prev.y))
            }
        }

        let totalLen = max(1, cumLen.last ?? 1)
        let requiredClearance = outerRadius + figureSize * 0.28

        var safeStartS: CGFloat = 0
        for i in 0...fineSteps {
            let p = pts[i]
            let centerDist = hypot(p.x - circleCenter.x, p.y - circleCenter.y)
            if centerDist >= requiredClearance {
                safeStartS = cumLen[i]
                break
            }
        }

        let usableLen = max(1, totalLen - safeStartS)
        let stepPitch = min(figureSize * 0.34, usableLen / CGFloat(max(1, min(count, 28))))

        var samples: [ChuteSample] = []
        for k in 0..<count {
            let targetS = safeStartS + CGFloat(k) * stepPitch
            if targetS > totalLen {
                break
            }
            var segIdx = 0
            while segIdx + 1 < cumLen.count && cumLen[segIdx + 1] < targetS {
                segIdx += 1
            }
            let s0 = cumLen[segIdx]
            let s1 = cumLen[min(segIdx + 1, cumLen.count - 1)]
            let frac = (s1 > s0) ? (targetS - s0) / (s1 - s0) : 0
            let p0 = pts[segIdx]
            let p1 = pts[min(segIdx + 1, pts.count - 1)]
            let px = p0.x + (p1.x - p0.x) * frac
            let py = p0.y + (p1.y - p0.y) * frac

            let t0 = pts[max(0, segIdx - 1)]
            let t1 = pts[min(pts.count - 1, segIdx + 2)]
            let tangent = atan2(t1.y - t0.y, t1.x - t0.x)
            let normalAngle = Angle(radians: Double(tangent) + .pi / 2.0)

            samples.append(ChuteSample(point: CGPoint(x: px, y: py), normalAngle: normalAngle))
        }
        return samples
    }
}

private struct InvertedSideChuteShape: Shape {
    let circleCenter: CGPoint
    let outerRadius: CGFloat
    let isLeft: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let steps = 60
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let pt = StationQueuesView.invertedChutePoint(
                t: t,
                width: rect.width,
                height: rect.height,
                circleCenter: circleCenter,
                outerRadius: outerRadius,
                isLeft: isLeft
            )
            if i == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        return path
    }
}

/// Crisp 3-Abreast Row of 3 matching passenger pawns standing shoulder-to-shoulder in a tight line
/// across the track width (zero circular bubble clutter, ultra-dense stacking!).
public struct CutePassengerPawnView: View {
    public let color: PassengerColor
    public let size: CGFloat
    public let isMatchingBay: Bool
    public let counterRotation: Angle
    public let isVIPRider: Bool
    public let vipMovesRemaining: Int?

    public init(
        color: PassengerColor,
        size: CGFloat,
        isMatchingBay: Bool = false,
        counterRotation: Angle = .zero,
        isVIPRider: Bool = false,
        vipMovesRemaining: Int? = nil
    ) {
        self.color = color
        self.size = size
        self.isMatchingBay = isMatchingBay
        self.counterRotation = counterRotation
        self.isVIPRider = isVIPRider
        self.vipMovesRemaining = vipMovesRemaining
    }

    public var body: some View {
        // Plump flush-packed 3-abreast clay beads: visual body width is 0.72 * pawnSize,
        // pitch is 0.50 * pawnSize -> total visual span = 1.72 * pawnSize = 1.00 * size (zero overflow!).
        let pawnSize = size * 0.58

        HStack(spacing: -pawnSize * 0.50) {
            MiniSinglePawnView(color: color, size: pawnSize)
                .rotationEffect(counterRotation)
            MiniSinglePawnView(
                color: color,
                size: pawnSize,
                isVIPRider: isVIPRider,
                vipMovesRemaining: vipMovesRemaining
            )
            .rotationEffect(counterRotation)
            .zIndex(2)
            MiniSinglePawnView(color: color, size: pawnSize)
                .rotationEffect(counterRotation)
        }
        .frame(width: size, height: pawnSize)
        .scaleEffect(isMatchingBay ? 1.07 : 1.0)
    }
}

private struct MiniSinglePawnView: View {
    let color: PassengerColor
    let size: CGFloat
    var isVIPRider: Bool = false
    var vipMovesRemaining: Int? = nil

    var body: some View {
        let head = size * 0.62
        let bodyW = size * 0.76
        let bodyH = size * 0.44
        let hasActiveVIPTimer = isVIPRider && (vipMovesRemaining ?? 0) > 0

        ZStack {
            // Subtle warm golden halo/glow behind active VIP riders
            if hasActiveVIPTimer {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Theme.gold.opacity(0.45), Theme.gold.opacity(0.0)],
                            center: .center,
                            startRadius: size * 0.12,
                            endRadius: size * 0.78
                        )
                    )
                    .frame(width: size * 1.45, height: size * 1.45)
            }

            // Sculpted matte-enamel shoulders with crisp ink border for sharp readability
            UnevenRoundedRectangle(
                topLeadingRadius: bodyW * 0.5,
                bottomLeadingRadius: bodyW * 0.22,
                bottomTrailingRadius: bodyW * 0.22,
                topTrailingRadius: bodyW * 0.5,
                style: .continuous
            )
            .fill(
                LinearGradient(
                    colors: [color.primaryColor, color.deepShadowColor],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: bodyW * 0.5,
                    bottomLeadingRadius: bodyW * 0.22,
                    bottomTrailingRadius: bodyW * 0.22,
                    topTrailingRadius: bodyW * 0.5,
                    style: .continuous
                )
                .strokeBorder(
                    isVIPRider ? Theme.gold.opacity(0.85) : color.deepShadowColor.opacity(0.42),
                    lineWidth: isVIPRider ? 0.9 : 0.7
                )
            )
            .frame(width: bodyW, height: bodyH)
            .offset(y: size * 0.24)

            // Crisp matte-enamel head with top-left light falloff & soft color-matched rim
            Circle()
                .fill(
                    RadialGradient(
                        colors: [color.highlightColor, color.primaryColor, color.accentColor],
                        center: UnitPoint(x: 0.32, y: 0.28),
                        startRadius: head * 0.04,
                        endRadius: head * 0.68
                    )
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            isVIPRider ? Theme.gold.opacity(0.85) : color.deepShadowColor.opacity(0.42),
                            lineWidth: isVIPRider ? 0.9 : 0.7
                        )
                )
                .shadow(color: color.deepShadowColor.opacity(0.26), radius: 0.9, y: 0.8)
                .frame(width: head, height: head)
                .offset(y: -size * 0.14)

            // Crisp tiny golden crown perched above VIP rider's head
            if isVIPRider {
                Image(systemName: "crown.fill")
                    .font(.system(size: max(6.5, size * 0.44), weight: .bold))
                    .foregroundStyle(Theme.gold)
                    .shadow(color: Color(red: 0.48, green: 0.28, blue: 0.02).opacity(0.45), radius: 1.0, y: 0.5)
                    .offset(y: -size * 0.54)
            }

            // Tiny VIP move countdown pill tucked cleanly at the base when space permits
            if hasActiveVIPTimer, let moves = vipMovesRemaining, size >= 11.0 {
                Text("\(moves)")
                    .font(.system(size: max(5.5, size * 0.34), weight: .black, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color(red: 0.32, green: 0.18, blue: 0.02))
                    .padding(.horizontal, 2.5)
                    .padding(.vertical, 0.5)
                    .background(
                        Capsule()
                            .fill(Color(red: 1.0, green: 0.92, blue: 0.54))
                            .overlay(Capsule().strokeBorder(Theme.gold, lineWidth: 0.6))
                    )
                    .offset(y: size * 0.46)
            }
        }
        .frame(width: size, height: size)
    }
}

private struct GlossyTopCircleIconButton: View {
    let systemName: String
    var diameter: CGFloat = 32

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: diameter * 0.39, weight: .semibold))
            .foregroundStyle(Theme.ink)
            .frame(width: diameter, height: diameter)
            .background(Circle().fill(Theme.card))
            .shadow(color: Theme.ambientShadow, radius: 6, y: 2)
    }
}

/// Quiet queue status chip: a colored dot + label. Active = accent dot that breathes; idle = faint.
private struct QueueStatusIndicatorBadge: View {
    let isActive: Bool
    let isEmpty: Bool
    let pulsePhase: Double

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(isEmpty ? Theme.inkFaint : (isActive ? Theme.positive : Theme.inkFaint))
                .frame(width: 6, height: 6)
                .scaleEffect(isActive ? 0.85 + CGFloat(pulsePhase) * 0.3 : 1.0)
            Text(isEmpty ? "DONE" : (isActive ? "NEXT" : "WAIT"))
                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(isActive ? Theme.ink : Theme.inkSoft)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(Capsule().fill(Theme.card.opacity(isActive ? 0.95 : 0.6)))
    }
}
