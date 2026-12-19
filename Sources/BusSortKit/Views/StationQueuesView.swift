import SwiftUI

/// Renders the compact Top Station Zone with the 28-row Central Carousel (loads 1st) and Left/Right Queues (load 2nd & 3rd):
/// - Strictly separates `circlePassengers` (passengers in the circle) from `queues[0]` (Left Queue) and `queues[1]` (Right Queue).
/// - While `circlePassengers` is non-empty, the circle drains first while open slots continuously refill from Left Queue, then Right Queue.
/// - Isolates the 30Hz `TimelineView` strictly to the revolving carousel pawns so static promenade chutes, feeder rows, and HUD stay untouched.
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

    public var body: some View {
        let _ = PerformanceTelemetryManager.shared.recordRender(.stationQueues)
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

            // Compute (or reuse cached) chute samples once per layout geometry outside Canvas/TimelineView
            let chuteSamples = Self.cachedSideChuteSamples(
                width: w,
                height: h,
                circleCenter: circleCenter,
                outerRadius: outerRadius,
                figureSize: chuteFigureSize,
                count: Self.sideChuteVisibleGroups
            )
            let leftSamples = chuteSamples.left
            let rightSamples = chuteSamples.right

            let isLeftActive = !leftPassengers.isEmpty
            let isRightActive = leftPassengers.isEmpty && !rightPassengers.isEmpty
            let indicatorY = max(hudY + 26, h * 0.34)
            let totalWaitingCount = (circlePassengers.count + leftPassengers.count + rightPassengers.count) * LevelConfig.groupBatchSize

            ZStack {
                // 1. Recessed white-rimmed promenade trough + inner island (Equatable: never re-rasterizes on count/coin ticks)
                PromenadeTroughView(
                    circleCenter: circleCenter,
                    outerRadius: outerRadius,
                    innerRadius: innerRadius,
                    circleRadius: circleRadius,
                    trackThickness: trackThickness,
                    chuteThickness: chuteThickness,
                    hasStrictBoardingGate: hasStrictBoardingGate,
                    boardingGateWindow: boardingGateWindow,
                    worldTheme: worldTheme
                )
                .equatable()

                // 1b. Lightweight dynamic waiting counter inside the island center
                PromenadeCenterCounterView(
                    circleCenter: circleCenter,
                    innerRadius: innerRadius,
                    hasStrictBoardingGate: hasStrictBoardingGate,
                    boardingGateWindow: boardingGateWindow,
                    layoutArchetype: layoutArchetype,
                    totalWaitingCount: totalWaitingCount
                )

                // 2. Left & Right Feeder Chute 3-Abreast Rows (single Canvas per chute instead of 168+ live SwiftUI Views)
                FeederChutePawnsLayer(
                    passengers: Array(leftPassengers.prefix(Self.sideChuteVisibleGroups)),
                    samples: leftSamples,
                    figureSize: chuteFigureSize
                )
                .equatable()
                .zIndex(50)

                FeederChutePawnsLayer(
                    passengers: Array(rightPassengers.prefix(Self.sideChuteVisibleGroups)),
                    samples: rightSamples,
                    figureSize: chuteFigureSize
                )
                .equatable()
                .zIndex(50)

                // 3. Central Revolving Carousel Pawns — isolated inside its own 30Hz TimelineView (paused on Strict Gate levels)
                RevolvingCarouselPawnsLayer(
                    circlePassengers: circlePassengers,
                    activeBayColors: activeBayColors,
                    circleCenter: circleCenter,
                    circleRadius: circleRadius,
                    figureSize: figureSize,
                    isFeverMode: isFeverMode,
                    hasStrictBoardingGate: hasStrictBoardingGate,
                    boardingGateWindow: boardingGateWindow
                )
                .equatable()
                .zIndex(300)

                // 3b. Active Queue Indicator Badges tucked cleanly above the horizontal wing chutes
                QueueStatusIndicatorBadge(isActive: isLeftActive, isEmpty: leftPassengers.isEmpty)
                    .position(x: w * 0.16, y: indicatorY)
                    .zIndex(920)

                QueueStatusIndicatorBadge(isActive: isRightActive, isEmpty: rightPassengers.isEmpty)
                    .position(x: w * 0.84, y: indicatorY)
                    .zIndex(920)

                // 4. Responsive Top HUD Row (Restart + Sound + Guide `?` | Level Pill | Coins + Menu)
                topHUDRow(width: w, hudY: hudY)
                    .zIndex(950)

                // 5. Invisible 6-o'clock gate anchor reporter in Board coordinates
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

    private func topHUDRow(width w: CGFloat, hudY: CGFloat) -> some View {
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
    }

    // MARK: - Non-Overlapping Side Chute Path & Sampling

    fileprivate static func badgeColor(for badge: String) -> Color {
        switch badge {
        case "WARMUP":      return Color(red: 0.36, green: 0.74, blue: 0.52)
        case "NORMAL":      return Color(red: 0.40, green: 0.62, blue: 0.92)
        case "MEDIUM":      return Color(red: 0.96, green: 0.66, blue: 0.30)
        case "CHALLENGING": return Color(red: 0.86, green: 0.46, blue: 0.70)
        case "HARD SPIKE":  return Color(red: 0.92, green: 0.38, blue: 0.40)
        default:            return Color(red: 0.56, green: 0.36, blue: 0.86)
        }
    }

    struct ChuteSample: Equatable {
        let point: CGPoint
        let normalAngle: Angle
    }

    private struct ChuteSampleCacheKey: Equatable {
        let widthHalfPt: Int
        let heightHalfPt: Int
        let outerRadiusHalfPt: Int
        let figureSizeHalfPt: Int
        let count: Int
    }

    @MainActor
    private static var cachedChutes: (key: ChuteSampleCacheKey, left: [ChuteSample], right: [ChuteSample])?

    @MainActor
    static func cachedSideChuteSamples(
        width w: CGFloat,
        height h: CGFloat,
        circleCenter: CGPoint,
        outerRadius: CGFloat,
        figureSize: CGFloat,
        count: Int
    ) -> (left: [ChuteSample], right: [ChuteSample]) {
        let key = ChuteSampleCacheKey(
            widthHalfPt: Int((w * 2.0).rounded()),
            heightHalfPt: Int((h * 2.0).rounded()),
            outerRadiusHalfPt: Int((outerRadius * 2.0).rounded()),
            figureSizeHalfPt: Int((figureSize * 2.0).rounded()),
            count: count
        )
        if let hit = cachedChutes, hit.key == key {
            return (hit.left, hit.right)
        }
        let left = buildInvertedSideChuteSamples(
            width: w,
            height: h,
            circleCenter: circleCenter,
            outerRadius: outerRadius,
            figureSize: figureSize,
            isLeft: true,
            count: count
        )
        let right = buildInvertedSideChuteSamples(
            width: w,
            height: h,
            circleCenter: circleCenter,
            outerRadius: outerRadius,
            figureSize: figureSize,
            isLeft: false,
            count: count
        )
        cachedChutes = (key: key, left: left, right: right)
        return (left, right)
    }

    fileprivate static func invertedChuteControlPoints(
        width w: CGFloat,
        height h: CGFloat,
        circleCenter: CGPoint,
        outerRadius: CGFloat,
        isLeft: Bool
    ) -> (p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint) {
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
        return (p0, p1, p2, p3)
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
        let ctrl = invertedChuteControlPoints(
            width: w,
            height: h,
            circleCenter: circleCenter,
            outerRadius: outerRadius,
            isLeft: isLeft
        )
        let fineSteps = 220
        var pts: [CGPoint] = []
        pts.reserveCapacity(fineSteps + 1)
        var cumLen: [CGFloat] = [0]
        cumLen.reserveCapacity(fineSteps + 1)

        for i in 0...fineSteps {
            let t = CGFloat(i) / CGFloat(fineSteps)
            let u = 1.0 - t
            let u2 = u * u
            let t2 = t * t
            let p = CGPoint(
                x: u2 * u * ctrl.p0.x + 3 * u2 * t * ctrl.p1.x + 3 * u * t2 * ctrl.p2.x + t2 * t * ctrl.p3.x,
                y: u2 * u * ctrl.p0.y + 3 * u2 * t * ctrl.p1.y + 3 * u * t2 * ctrl.p2.y + t2 * t * ctrl.p3.y
            )
            pts.append(p)
            if i > 0 {
                let prev = pts[i - 1]
                cumLen.append((cumLen.last ?? 0) + hypot(p.x - prev.x, p.y - prev.y))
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
        samples.reserveCapacity(count)
        var segIdx = 0
        for k in 0..<count {
            let targetS = safeStartS + CGFloat(k) * stepPitch
            if targetS > totalLen {
                break
            }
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

/// Static promenade background: white-rimmed circular trough, feeder chutes, and boarding gate arch.
/// Equatable so waiting-count or coin updates never re-rasterize drop shadows or stroked arcs.
private struct PromenadeTroughView: View, Equatable {
    let circleCenter: CGPoint
    let outerRadius: CGFloat
    let innerRadius: CGFloat
    let circleRadius: CGFloat
    let trackThickness: CGFloat
    let chuteThickness: CGFloat
    let hasStrictBoardingGate: Bool
    let boardingGateWindow: Int
    let worldTheme: WorldTheme

    var body: some View {
        let troughFloor = Color(red: 0.34, green: 0.39, blue: 0.48).opacity(0.28)

        ZStack {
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
                let rawFrac = CGFloat(boardingGateWindow) / CGFloat(StationQueuesView.revolvingCircleCapacity)
                let arcFrac = min(0.94, max(0.12, rawFrac * 1.04))
                let arcRotation = Angle(degrees: 90.0 - Double(arcFrac) * 180.0)
                let isBossStrictGate = boardingGateWindow <= 6
                let arcPillText = isBossStrictGate ? "GATE" : "ARC \(boardingGateWindow)"
                Circle()
                    .trim(from: 0.0, to: arcFrac)
                    .stroke(Theme.gold, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(arcRotation)
                    .frame(width: outerRadius * 2 + 2.5, height: outerRadius * 2 + 2.5)
                    .shadow(color: Theme.gold.opacity(0.65), radius: 5)
                    .position(circleCenter)
                Circle()
                    .trim(from: 0.0, to: arcFrac)
                    .stroke(Theme.gold.opacity(0.90), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(arcRotation)
                    .frame(width: innerRadius * 2 - 1.0, height: innerRadius * 2 - 1.0)
                    .position(circleCenter)

                HStack(spacing: 2.5) {
                    Text(arcPillText)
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
        }
    }
}

/// Lightweight center counter isolated from `PromenadeTroughView` so ticks only update text.
private struct PromenadeCenterCounterView: View {
    let circleCenter: CGPoint
    let innerRadius: CGFloat
    let hasStrictBoardingGate: Bool
    let boardingGateWindow: Int
    let layoutArchetype: LevelLayoutArchetype
    let totalWaitingCount: Int

    var body: some View {
        let badgeClr = StationQueuesView.badgeColor(for: layoutArchetype.difficultyBadge)
        VStack(spacing: 0) {
            Text("\(totalWaitingCount)")
                .font(.system(size: max(14, innerRadius * 0.42), weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.ink.opacity(0.75))
            Text("WAITING")
                .font(.system(size: max(7, innerRadius * 0.13), weight: .semibold, design: .rounded))
                .tracking(1.2)
                .foregroundStyle(Theme.inkSoft.opacity(0.8))
            HStack(spacing: 3) {
                Circle()
                    .fill(hasStrictBoardingGate ? Theme.gold : badgeClr)
                    .frame(width: 5, height: 5)
                Text(hasStrictBoardingGate ? (boardingGateWindow <= 6 ? "GATE ONLY" : "ARC \(boardingGateWindow)") : layoutArchetype.difficultyBadge.capitalized)
                    .font(.system(size: max(7.5, innerRadius * 0.14), weight: .bold, design: .rounded))
                    .foregroundStyle(hasStrictBoardingGate ? Color(red: 0.72, green: 0.44, blue: 0.02) : badgeClr)
            }
            .padding(.top, 4)
        }
        .position(circleCenter)
    }
}

/// Single-Canvas feeder chute rows positioned along precomputed chute samples (eliminates ~168 SwiftUI subviews).
private struct FeederChutePawnsLayer: View, Equatable {
    let passengers: [Passenger]
    let samples: [StationQueuesView.ChuteSample]
    let figureSize: CGFloat

    var body: some View {
        Canvas(opaque: false, colorMode: .nonLinear, rendersAsynchronously: false) { context, _ in
            let limit = min(passengers.count, samples.count)
            guard limit > 0 else { return }
            for idx in stride(from: limit - 1, through: 0, by: -1) {
                let passenger = passengers[idx]
                let sample = samples[idx]
                let rad = sample.normalAngle.radians
                PassengerPawnCanvasRenderer.drawThreeAbreastRow(
                    in: &context,
                    center: sample.point,
                    axisCos: CGFloat(cos(rad)),
                    axisSin: CGFloat(sin(rad)),
                    color: passenger.color,
                    figureSize: figureSize,
                    isMatchingBay: false,
                    isVIPRider: passenger.isVIPRider,
                    vipMovesRemaining: passenger.vipMovesRemaining,
                    opacity: 1.0
                )
            }
        }
        .allowsHitTesting(false)
    }
}

/// Single-Canvas animated carousel ring for `circlePassengers`.
/// Pauses automatically on Strict Boarding Gate levels, when empty, during Low Power Mode / Reduce Motion,
/// after 4s of inactivity, or when the app is inactive/backgrounded so iOS displays sleep at 0 Hz when idle.
private struct RevolvingCarouselPawnsLayer: View, Equatable {
    let circlePassengers: [Passenger]
    let activeBayColors: Set<PassengerColor>
    let circleCenter: CGPoint
    let circleRadius: CGFloat
    let figureSize: CGFloat
    let isFeverMode: Bool
    let hasStrictBoardingGate: Bool
    let boardingGateWindow: Int

    static func == (lhs: RevolvingCarouselPawnsLayer, rhs: RevolvingCarouselPawnsLayer) -> Bool {
        lhs.circlePassengers == rhs.circlePassengers &&
        lhs.activeBayColors == rhs.activeBayColors &&
        lhs.circleCenter == rhs.circleCenter &&
        lhs.circleRadius == rhs.circleRadius &&
        lhs.figureSize == rhs.figureSize &&
        lhs.isFeverMode == rhs.isFeverMode &&
        lhs.hasStrictBoardingGate == rhs.hasStrictBoardingGate &&
        lhs.boardingGateWindow == rhs.boardingGateWindow
    }

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isLowPowerMode: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var isThermallyConstrained: Bool = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
    @State private var isIdlePaused: Bool = false
    @State private var baseAngleRadians: Double = 0
    @State private var phaseAnchorTime: TimeInterval = Date.timeIntervalSinceReferenceDate
    @State private var activeSpeedRadiansPerSec: Double = 0.24

    private struct PositionedRow {
        let passenger: Passenger
        let isInBoardingGate: Bool
        let matchesBay: Bool
        let px: CGFloat
        let py: CGFloat
        let cosT: CGFloat
        let sinT: CGFloat
        let zOrder: Double
    }

    private struct CarouselActivityKey: Equatable {
        let circlePassengerIDs: [UUID]
        let activeBayColors: Set<PassengerColor>
        let isFeverMode: Bool
        let hasStrictBoardingGate: Bool
    }

    private var activityKey: CarouselActivityKey {
        CarouselActivityKey(
            circlePassengerIDs: circlePassengers.map(\.id),
            activeBayColors: activeBayColors,
            isFeverMode: isFeverMode,
            hasStrictBoardingGate: hasStrictBoardingGate
        )
    }

    private var isPaused: Bool {
        hasStrictBoardingGate
            || circlePassengers.isEmpty
            || scenePhase != .active
            || reduceMotion
            || isLowPowerMode
            || isThermallyConstrained
            || isIdlePaused
    }

    private func commitPhaseAndAnchor(at now: TimeInterval, wasPaused: Bool) {
        if !wasPaused {
            baseAngleRadians = (baseAngleRadians + max(0, now - phaseAnchorTime) * activeSpeedRadiansPerSec)
                .truncatingRemainder(dividingBy: 2.0 * .pi)
        }
        phaseAnchorTime = now
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: isPaused)) { timeline in
            let elapsed = isPaused ? 0 : max(0, timeline.date.timeIntervalSinceReferenceDate - phaseAnchorTime)
            let revolvingAngle = baseAngleRadians + elapsed * activeSpeedRadiansPerSec
            let slotCount = StationQueuesView.revolvingCircleCapacity
            let stepRad = (2.0 * .pi) / Double(slotCount)

            Canvas(opaque: false, colorMode: .nonLinear, rendersAsynchronously: false) { context, _ in
                PerformanceTelemetryManager.shared.recordRender(.carouselCanvas)
                var rows: [PositionedRow] = []
                rows.reserveCapacity(circlePassengers.count)

                for (fallbackIdx, passenger) in circlePassengers.enumerated() {
                    let slotIdx = passenger.circleSlot ?? fallbackIdx
                    let isInBoardingGate = !hasStrictBoardingGate || (slotIdx < boardingGateWindow)
                    let theta: Double = hasStrictBoardingGate
                        ? (.pi / 2.0) + (Double(slotIdx) - Double(boardingGateWindow - 1) * 0.5) * stepRad
                        : (.pi / 2.0) + Double(slotIdx) * stepRad + revolvingAngle
                    let cosT = CGFloat(cos(theta))
                    let sinT = CGFloat(sin(theta))
                    let px = circleCenter.x + circleRadius * cosT
                    let py = circleCenter.y + circleRadius * sinT
                    let matchesBay = isInBoardingGate && activeBayColors.contains(passenger.color)
                    let zOrder = isInBoardingGate ? (400.0 + Double(py)) : (250.0 + Double(py))
                    rows.append(PositionedRow(
                        passenger: passenger,
                        isInBoardingGate: isInBoardingGate,
                        matchesBay: matchesBay,
                        px: px,
                        py: py,
                        cosT: cosT,
                        sinT: sinT,
                        zOrder: zOrder
                    ))
                }

                rows.sort { $0.zOrder < $1.zOrder }

                for row in rows {
                    PassengerPawnCanvasRenderer.drawThreeAbreastRow(
                        in: &context,
                        center: CGPoint(x: row.px, y: row.py),
                        axisCos: row.cosT,
                        axisSin: row.sinT,
                        color: row.passenger.color,
                        figureSize: figureSize,
                        isMatchingBay: row.matchesBay,
                        isVIPRider: row.passenger.isVIPRider,
                        vipMovesRemaining: row.passenger.vipMovesRemaining,
                        opacity: row.isInBoardingGate ? 1.0 : 0.55
                    )
                }
            }
            .allowsHitTesting(false)
        }
        .onAppear {
            phaseAnchorTime = Date.timeIntervalSinceReferenceDate
            activeSpeedRadiansPerSec = isFeverMode ? 0.44 : 0.24
        }
        .onChange(of: isPaused) { wasPaused, _ in
            commitPhaseAndAnchor(at: Date.timeIntervalSinceReferenceDate, wasPaused: wasPaused)
        }
        .onChange(of: isFeverMode) { _, newFever in
            commitPhaseAndAnchor(at: Date.timeIntervalSinceReferenceDate, wasPaused: isPaused)
            activeSpeedRadiansPerSec = newFever ? 0.44 : 0.24
        }
        .task(id: activityKey) {
            if isIdlePaused {
                isIdlePaused = false
            }
            guard !hasStrictBoardingGate,
                  !circlePassengers.isEmpty,
                  !isLowPowerMode,
                  !reduceMotion,
                  scenePhase == .active else {
                return
            }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled, !hasStrictBoardingGate, !circlePassengers.isEmpty else { return }
            isIdlePaused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
            isThermallyConstrained = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        }
    }
}

/// Shared matte-enamel 3-abreast Canvas renderer used by both the Carousel Ring and the Left/Right Feeder Chutes.
private enum PassengerPawnCanvasRenderer {

    static func drawThreeAbreastRow(
        in context: inout GraphicsContext,
        center: CGPoint,
        axisCos: CGFloat,
        axisSin: CGFloat,
        color: PassengerColor,
        figureSize: CGFloat,
        isMatchingBay: Bool,
        isVIPRider: Bool,
        vipMovesRemaining: Int?,
        opacity: Double
    ) {
        let basePawnSize = figureSize * 0.58
        let pawnSize = basePawnSize * (isMatchingBay ? 1.07 : 1.0)
        let pitch = pawnSize * 0.50

        var rowContext = context
        rowContext.opacity = opacity

        // Draw outer two pawns first, then center pawn on top
        let leftCenter = CGPoint(x: center.x - pitch * axisCos, y: center.y - pitch * axisSin)
        let rightCenter = CGPoint(x: center.x + pitch * axisCos, y: center.y + pitch * axisSin)

        drawPawn(
            in: &rowContext,
            center: leftCenter,
            color: color,
            size: pawnSize,
            isVIPRider: false,
            vipMovesRemaining: nil
        )
        drawPawn(
            in: &rowContext,
            center: rightCenter,
            color: color,
            size: pawnSize,
            isVIPRider: false,
            vipMovesRemaining: nil
        )
        drawPawn(
            in: &rowContext,
            center: center,
            color: color,
            size: pawnSize,
            isVIPRider: isVIPRider,
            vipMovesRemaining: vipMovesRemaining
        )
    }

    static func drawPawn(
        in context: inout GraphicsContext,
        center: CGPoint,
        color: PassengerColor,
        size: CGFloat,
        isVIPRider: Bool,
        vipMovesRemaining: Int?
    ) {
        let head = size * 0.62
        let bodyW = size * 0.76
        let bodyH = size * 0.44
        let hasActiveVIPTimer = isVIPRider && (vipMovesRemaining ?? 0) > 0

        if hasActiveVIPTimer {
            let haloD = size * 1.38
            let haloRect = CGRect(
                x: center.x - haloD * 0.5,
                y: center.y - haloD * 0.5,
                width: haloD,
                height: haloD
            )
            context.fill(Path(ellipseIn: haloRect), with: .color(Theme.gold.opacity(0.28)))
        }

        // Flat matte-enamel shoulders (zero per-pawn gradient shader allocation)
        let bodyRect = CGRect(
            x: center.x - bodyW * 0.5,
            y: center.y + size * 0.24 - bodyH * 0.5,
            width: bodyW,
            height: bodyH
        )
        let bodyPath = Path(
            roundedRect: bodyRect,
            cornerRadii: RectangleCornerRadii(
                topLeading: bodyW * 0.5,
                bottomLeading: bodyW * 0.22,
                bottomTrailing: bodyW * 0.22,
                topTrailing: bodyW * 0.5
            ),
            style: .continuous
        )
        context.fill(bodyPath, with: .color(color.accentColor))
        context.stroke(
            bodyPath,
            with: .color(isVIPRider ? Theme.gold.opacity(0.85) : color.deepShadowColor.opacity(0.42)),
            lineWidth: isVIPRider ? 0.9 : 0.7
        )

        // Subtle direct head shadow (no offscreen Gaussian blur)
        let headCenter = CGPoint(x: center.x, y: center.y - size * 0.14)
        let shadowRect = CGRect(
            x: headCenter.x - head * 0.5,
            y: headCenter.y - head * 0.5 + 0.8,
            width: head,
            height: head
        )
        context.fill(Path(ellipseIn: shadowRect), with: .color(color.deepShadowColor.opacity(0.22)))

        // Crisp flat clay head + top-left specular highlight ellipse (avoids 168+ gradient shaders per frame)
        let headRect = CGRect(
            x: headCenter.x - head * 0.5,
            y: headCenter.y - head * 0.5,
            width: head,
            height: head
        )
        let headPath = Path(ellipseIn: headRect)
        context.fill(headPath, with: .color(color.primaryColor))
        let specW = head * 0.36
        let specH = head * 0.24
        let specRect = CGRect(
            x: headRect.minX + head * 0.18,
            y: headRect.minY + head * 0.16,
            width: specW,
            height: specH
        )
        context.fill(Path(ellipseIn: specRect), with: .color(color.highlightColor.opacity(0.65)))
        context.stroke(
            headPath,
            with: .color(isVIPRider ? Theme.gold.opacity(0.85) : color.deepShadowColor.opacity(0.42)),
            lineWidth: isVIPRider ? 0.9 : 0.7
        )

        // Tiny golden crown for VIP riders
        if isVIPRider {
            let crownW = max(5.5, size * 0.42)
            let crownH = crownW * 0.64
            let cx = center.x
            let cy = center.y - size * 0.54
            var crown = Path()
            crown.move(to: CGPoint(x: cx - crownW * 0.45, y: cy + crownH * 0.45))
            crown.addLine(to: CGPoint(x: cx - crownW * 0.50, y: cy - crownH * 0.30))
            crown.addLine(to: CGPoint(x: cx - crownW * 0.18, y: cy + crownH * 0.05))
            crown.addLine(to: CGPoint(x: cx, y: cy - crownH * 0.48))
            crown.addLine(to: CGPoint(x: cx + crownW * 0.18, y: cy + crownH * 0.05))
            crown.addLine(to: CGPoint(x: cx + crownW * 0.50, y: cy - crownH * 0.30))
            crown.addLine(to: CGPoint(x: cx + crownW * 0.45, y: cy + crownH * 0.45))
            crown.closeSubpath()
            context.fill(crown, with: .color(Theme.gold))
            context.stroke(crown, with: .color(Color(red: 0.48, green: 0.28, blue: 0.02).opacity(0.55)), lineWidth: 0.5)
        }

        // Tiny VIP move countdown pill
        if hasActiveVIPTimer, let moves = vipMovesRemaining, size >= 11.0 {
            let pillW = max(10.0, size * 0.68)
            let pillH = max(7.0, size * 0.46)
            let pillRect = CGRect(
                x: center.x - pillW * 0.5,
                y: center.y + size * 0.46 - pillH * 0.5,
                width: pillW,
                height: pillH
            )
            let pillPath = Path(roundedRect: pillRect, cornerRadius: pillH * 0.5)
            context.fill(pillPath, with: .color(Color(red: 1.0, green: 0.92, blue: 0.54)))
            context.stroke(pillPath, with: .color(Theme.gold), lineWidth: 0.6)
            let label = context.resolve(
                Text("\(moves)")
                    .font(.system(size: max(5.5, size * 0.34), weight: .black, design: .rounded))
                    .foregroundStyle(Color(red: 0.32, green: 0.18, blue: 0.02))
            )
            context.draw(label, at: CGPoint(x: pillRect.midX, y: pillRect.midY))
        }
    }
}

private struct InvertedSideChuteShape: Shape {
    let circleCenter: CGPoint
    let outerRadius: CGFloat
    let isLeft: Bool

    func path(in rect: CGRect) -> Path {
        let ctrl = StationQueuesView.invertedChuteControlPoints(
            width: rect.width,
            height: rect.height,
            circleCenter: circleCenter,
            outerRadius: outerRadius,
            isLeft: isLeft
        )
        var path = Path()
        path.move(to: ctrl.p0)
        path.addCurve(to: ctrl.p3, control1: ctrl.p1, control2: ctrl.p2)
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
            // Flat golden halo behind active VIP riders
            if hasActiveVIPTimer {
                Circle()
                    .fill(Theme.gold.opacity(0.28))
                    .frame(width: size * 1.38, height: size * 1.38)
            }

            // Flat matte-enamel shoulders (zero per-frame gradient shaders)
            UnevenRoundedRectangle(
                topLeadingRadius: bodyW * 0.5,
                bottomLeadingRadius: bodyW * 0.22,
                bottomTrailingRadius: bodyW * 0.22,
                topTrailingRadius: bodyW * 0.5,
                style: .continuous
            )
            .fill(color.accentColor)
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

            // Crisp flat clay head + specular highlight ellipse
            Circle()
                .fill(color.primaryColor)
                .overlay(
                    Ellipse()
                        .fill(color.highlightColor.opacity(0.65))
                        .frame(width: head * 0.36, height: head * 0.24)
                        .offset(x: -head * 0.14, y: -head * 0.18)
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            isVIPRider ? Theme.gold.opacity(0.85) : color.deepShadowColor.opacity(0.42),
                            lineWidth: isVIPRider ? 0.9 : 0.7
                        )
                )
                .frame(width: head, height: head)
                .offset(y: -size * 0.14)

            // Crisp tiny golden crown perched above VIP rider's head
            if isVIPRider {
                Image(systemName: "crown.fill")
                    .font(.system(size: max(6.5, size * 0.44), weight: .bold))
                    .foregroundStyle(Theme.gold)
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

/// Quiet queue status chip: a colored dot + label (static halo avoids locking ProMotion displays at 120Hz).
private struct QueueStatusIndicatorBadge: View {
    let isActive: Bool
    let isEmpty: Bool

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(isEmpty ? Theme.inkFaint : (isActive ? Theme.positive : Theme.inkFaint))
                .frame(width: 6, height: 6)
                .overlay {
                    if isActive && !isEmpty {
                        Circle()
                            .stroke(Theme.positive.opacity(0.32), lineWidth: 2)
                            .frame(width: 9, height: 9)
                    }
                }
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
