import SwiftUI

/// Industrial-design "Soft Minimal" vehicle sprite shared across both grid and holding bays:
/// - **Proportional vehicle classes** (`3` seats = 2-cell Car, `9` seats = 3-cell Minibus, `18` seats = 4-cell Coach, `27` seats = 5-cell XL Coach).
/// - **Asymmetric silhouette for instant <100ms direction reads**: bold dark panoramic front windshield + warm LED
///   headlights on the front nose, 100% solid clean tail bumper at the rear, and a
///   large, high-contrast centered white directional arrow (`↑`) medallion on the roof.
/// - When `seatsFilled` is provided (in the Loading Dock), the roof displays the live Triad seat map (`1, 3, 6, or 9` groups).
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
    public let isRearCabinLocked: Bool
    public let chameleonAlternateColor: PassengerColor?
    public let requiredUnlockColor: PassengerColor?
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
        isRearCabinLocked: Bool = false,
        chameleonAlternateColor: PassengerColor? = nil,
        requiredUnlockColor: PassengerColor? = nil,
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
        self.isRearCabinLocked = isRearCabinLocked
        self.chameleonAlternateColor = chameleonAlternateColor
        self.requiredUnlockColor = requiredUnlockColor
        self.uprightCounterRotation = uprightCounterRotation
        self.style = style
    }

    private var isUnassignedWildcard: Bool { isWildcard && !hasAdoptedWildcardColor }
    private var noseCorner: CGFloat { min(thickness * 0.44, length * 0.28) }
    private var tailCorner: CGFloat { min(thickness * 0.24, length * 0.16) }
    private var bodyFill: Color { isMystery ? Color(red: 0.48, green: 0.52, blue: 0.60) : color.primaryColor }
    private var bodyHi: Color { isMystery ? Color(red: 0.62, green: 0.66, blue: 0.74) : color.highlightColor }
    private var bodyShade: Color { isMystery ? Color(red: 0.36, green: 0.40, blue: 0.48) : color.accentColor }

    private var chassisShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: noseCorner,
            bottomLeadingRadius: tailCorner,
            bottomTrailingRadius: tailCorner,
            topTrailingRadius: noseCorner,
            style: .continuous
        )
    }

    public var body: some View {
        let inset = max(2.0, thickness * 0.12)
        let roofW = max(6, thickness - inset * 2)
        let windshieldH = max(4.2, min(thickness * 0.34, length * 0.19))
        let nosePad = max(2.6, thickness * 0.13)
        let roofTop = nosePad + windshieldH + max(1.8, thickness * 0.08)
        let roofH = max(8, length - roofTop - inset - 2.2)

        ZStack(alignment: .top) {
            wheelsLayer
                .zIndex(-1)

            chassisFillLayer
                .overlay { styleSheenOverlay }
                .overlay { borderRimOverlay }
                .overlay { bevelOverlay }
                .frame(width: thickness, height: length)

            bumperLightsOverlay

            windshieldLayer(roofW: roofW, windshieldH: windshieldH)
                .offset(y: nosePad)

            roofDeckLayer(roofW: roofW, roofH: roofH)
                .offset(y: roofTop)

            if lockRemaining > 0 {
                chassisShape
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

    // MARK: - Sublayers

    private var wheelsLayer: some View {
        let wheelPairs: Int = capacity >= 18 ? 3 : 2
        let wheelWidth: CGFloat = max(1.4, thickness * 0.085)
        let wheelLength: CGFloat = max(3.8, min(6.5, length * 0.115))
        let tireColor = Color(red: 0.26, green: 0.30, blue: 0.38).opacity(0.50)

        return ZStack {
            ForEach(0..<wheelPairs, id: \.self) { idx in
                let frac: CGFloat = wheelPairs == 3
                    ? [0.22, 0.54, 0.82][idx]
                    : [0.24, 0.78][idx]
                let wy = (frac - 0.5) * length
                HStack {
                    Capsule().fill(tireColor).frame(width: wheelWidth, height: wheelLength)
                    Spacer(minLength: 0)
                    Capsule().fill(tireColor).frame(width: wheelWidth, height: wheelLength)
                }
                .frame(width: thickness + wheelWidth * 0.65)
                .offset(y: wy)
            }
        }
        .frame(width: thickness, height: length)
    }

    @ViewBuilder
    private var chassisFillLayer: some View {
        ZStack(alignment: .top) {
            if isUnassignedWildcard && !isMystery {
                switch style {
                case .clayExtruded:
                    chassisShape.fill(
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
                    chassisShape.fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.961, green: 0.863, blue: 0.518),
                                Color(red: 0.902, green: 0.659, blue: 0.090),
                                Color(red: 0.788, green: 0.541, blue: 0.071)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                case .classicSatin:
                    chassisShape.fill(Color(red: 0.910, green: 0.680, blue: 0.120))
                }
            } else {
                switch style {
                case .clayExtruded:
                    chassisShape.fill(
                        LinearGradient(
                            colors: [bodyHi, bodyFill, bodyFill],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                case .mattePillow:
                    chassisShape.fill(
                        LinearGradient(
                            colors: [bodyHi.opacity(0.95), bodyFill, bodyFill, bodyShade],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                case .classicSatin:
                    chassisShape.fill(bodyFill)
                }

                if let sec = secondaryColor, !isMystery {
                    // Rear cabin colored in `secondaryColor` with a crisp white articulated joint seam
                    VStack(spacing: 0) {
                        Color.clear.frame(height: length * 0.50)
                        Rectangle()
                            .fill(Color.white.opacity(0.88))
                            .frame(height: 1.8)
                        ZStack {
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
                            if isRearCabinLocked {
                                Color.black.opacity(0.16)
                            }
                        }
                    }
                    .clipShape(chassisShape)
                }
            }
        }
    }

    @ViewBuilder
    private var styleSheenOverlay: some View {
        let topSheen: Color = isMystery
            ? Color.white.opacity(0.14)
            : (isUnassignedWildcard ? Color.white.opacity(0.20) : Color.white.opacity(0.12))
        let bottomShade: Color = isMystery
            ? Color.black.opacity(0.16)
            : (isUnassignedWildcard ? Color(red: 0.56, green: 0.36, blue: 0.03).opacity(0.20) : color.deepShadowColor.opacity(0.20))

        switch style {
        case .clayExtruded:
            EmptyView()
        case .mattePillow:
            chassisShape.fill(
                LinearGradient(
                    colors: [topSheen, Color.clear, bottomShade],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        case .classicSatin:
            chassisShape.fill(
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

    @ViewBuilder
    private var borderRimOverlay: some View {
        if lockRemaining > 0 {
            chassisShape.strokeBorder(Color.white.opacity(0.92), lineWidth: 1.45)
        } else if let req = requiredUnlockColor, !isMystery {
            chassisShape.strokeBorder(req.primaryColor, lineWidth: 1.55)
        } else if let deadline = moveDeadline {
            chassisShape.strokeBorder(
                deadline <= 4 ? Color(red: 0.92, green: 0.24, blue: 0.26) : Theme.gold,
                lineWidth: 1.45
            )
        } else if let alt = chameleonAlternateColor, !isMystery {
            chassisShape.strokeBorder(
                LinearGradient(
                    colors: [color.accentColor, alt.primaryColor],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.45
            )
        } else if isUnassignedWildcard && !isMystery {
            chassisShape.strokeBorder(Theme.gold.opacity(0.85), lineWidth: 1.35)
        } else if isWildcard && hasAdoptedWildcardColor && !isMystery {
            chassisShape.strokeBorder(Theme.gold.opacity(0.75), lineWidth: 1.25)
        } else if color.isRare && !isMystery {
            chassisShape.strokeBorder(Theme.gold.opacity(0.82), lineWidth: 1.15)
        } else if let sec = secondaryColor, !isMystery {
            let splitOpacity: Double = style == .clayExtruded ? 0.32 : (style == .mattePillow ? 0.72 : 0.48)
            let topColor = style == .classicSatin ? color.deepShadowColor : color.accentColor
            let bottomColor = style == .classicSatin ? sec.deepShadowColor : sec.accentColor
            chassisShape.strokeBorder(
                LinearGradient(
                    colors: [topColor.opacity(splitOpacity), bottomColor.opacity(splitOpacity)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: style == .mattePillow ? 1.05 : 1.0
            )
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

    @ViewBuilder
    private var bevelOverlay: some View {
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

    @ViewBuilder
    private var bumperLightsOverlay: some View {
        // Twin warm-white front LED headlights on the nose bumper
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

        // Twin subtle ruby tail-light ticks on the rear bumper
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
    }

    private func windshieldLayer(roofW: CGFloat, windshieldH: CGFloat) -> some View {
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
        let windshieldShape = UnevenRoundedRectangle(
            topLeadingRadius: noseCorner * 0.65,
            bottomLeadingRadius: 2.0,
            bottomTrailingRadius: 2.0,
            topTrailingRadius: noseCorner * 0.65,
            style: .continuous
        )

        return ZStack {
            windshieldShape
                .fill(LinearGradient(colors: windshieldColors, startPoint: .top, endPoint: .bottom))
                .overlay(
                    windshieldShape.strokeBorder(
                        color == .coral ? Color.white.opacity(0.36) : Color.black.opacity(0.14),
                        lineWidth: 0.65
                    )
                )

            Capsule()
                .fill(Color.white.opacity(style == .classicSatin ? 0.36 : 0.45))
                .frame(width: roofW * 0.52, height: 1.2)
                .offset(x: -roofW * 0.06, y: -windshieldH * 0.16)
        }
        .frame(width: roofW, height: windshieldH)
    }

    private func roofDeckLayer(roofW: CGFloat, roofH: CGFloat) -> some View {
        let medallionBg: Color = isMystery
            ? Color.black.opacity(0.38)
            : (isUnassignedWildcard
                ? Color(red: 0.54, green: 0.34, blue: 0.04).opacity(0.45)
                : color.deepShadowColor.opacity(0.56))

        let roofGradient: LinearGradient = {
            if seatsFilled != nil {
                return LinearGradient(colors: [Color.black.opacity(0.24), Color.black.opacity(0.24)], startPoint: .top, endPoint: .bottom)
            }
            switch style {
            case .clayExtruded:
                let isBrightHue = !isMystery && (color == .amber || color == .lime || color == .cyan)
                let topGlossOpacity: Double = isBrightHue ? 0.18 : 0.28
                return LinearGradient(colors: [Color.white.opacity(topGlossOpacity), Color.white.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing)
            case .mattePillow:
                return LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing)
            case .classicSatin:
                return LinearGradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0.04)], startPoint: .top, endPoint: .bottom)
            }
        }()

        return ZStack {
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
                dockedSeatMap(filled: filled, roofW: roofW)
            } else {
                lotRoofMarkings(roofW: roofW, roofH: roofH, medallionBg: medallionBg)
            }
        }
        .frame(width: roofW, height: roofH)
    }

    @ViewBuilder
    private func dockedSeatMap(filled: Int, roofW: CGFloat) -> some View {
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
                ZStack {
                    SeatDotGrid(
                        groupCapacity: max(1, sCap / LevelConfig.groupBatchSize),
                        filledGroups: sBoarded / LevelConfig.groupBatchSize
                    )
                    .opacity(isRearCabinLocked ? 0.35 : 1.0)

                    if isRearCabinLocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: max(6.5, min(9.5, roofW * 0.44)), weight: .black))
                            .foregroundStyle(.white)
                    }
                }
            }
            .padding(max(1.5, roofW * 0.09))
        } else {
            SeatDotGrid(
                groupCapacity: max(1, capacity / LevelConfig.groupBatchSize),
                filledGroups: filled / LevelConfig.groupBatchSize
            )
            .padding(max(1.5, roofW * 0.09))
        }
    }

    @ViewBuilder
    private func lotRoofMarkings(roofW: CGFloat, roofH: CGFloat, medallionBg: Color) -> some View {
        let isVerticalBus = abs(sin(uprightCounterRotation.radians)) < 0.5
        let maxVerticalPillWidth = max(12, thickness - 1.5)
        let splitArrowOffsetY: CGFloat = secondaryColor != nil ? -roofH * 0.14 : 0

        // Subtle class roof accent seams for 3-cell Minibus, 4-cell City Coach, and 5-cell XL Coach (skipped on split buses)
        if secondaryColor == nil {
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
        }

        // Subtle color-symbol watermark near rear of roof (or rear-cabin lock seal on Sequential Split Coaches)
        if !isMystery && secondaryColor != nil && isRearCabinLocked && roofH >= 22 {
            ZStack {
                Circle()
                    .fill(Color.black.opacity(0.36))
                    .frame(width: min(12.5, roofW * 0.62), height: min(12.5, roofW * 0.62))
                Image(systemName: "lock.fill")
                    .font(.system(size: max(5.5, min(7.5, roofW * 0.38)), weight: .black))
                    .foregroundStyle(.white.opacity(0.95))
            }
            .rotationEffect(uprightCounterRotation)
            .offset(y: roofH * 0.24)
        } else if !isMystery && !isUnassignedWildcard && lockRemaining == 0 && requiredUnlockColor == nil && chameleonAlternateColor == nil && moveDeadline == nil && roofH >= 24 {
            Image(systemName: color.symbolName)
                .font(.system(size: min(8.0, roofW * 0.44), weight: .bold))
                .foregroundStyle(.white.opacity(0.24))
                .offset(y: roofH * 0.30)
        }

        // Clean roof medallion (Direction Arrow, Mystery `?`, VIP Wildcard `★`, Ice-Lock `🔒 N`, Color-Lock, Chameleon Flip, or Rush-Hour `⏱ N`)
        let badgeSize = min(roofW * 0.88, min(roofH * 0.78, 17.5))
        if lockRemaining > 0 {
            VStack(spacing: 1) {
                Image(systemName: "chevron.up")
                    .font(.system(size: max(6.5, badgeSize * 0.38), weight: .black))
                    .foregroundStyle(.white.opacity(0.92))
                if isVerticalBus {
                    VStack(spacing: 0.5) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: max(5.5, badgeSize * 0.34), weight: .bold))
                        Text("\(lockRemaining)")
                            .font(.system(size: max(7.0, badgeSize * 0.46), weight: .black, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(Color(red: 0.10, green: 0.28, blue: 0.48))
                    .padding(.horizontal, 2.0)
                    .padding(.vertical, 1.5)
                    .frame(maxWidth: maxVerticalPillWidth)
                    .background(RoundedRectangle(cornerRadius: 4.5, style: .continuous).fill(Color.white.opacity(0.92)))
                    .rotationEffect(uprightCounterRotation)
                } else {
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
            }
            .offset(y: splitArrowOffsetY)
        } else if !isMystery, let reqColor = requiredUnlockColor {
            VStack(spacing: 1.5) {
                Image(systemName: "chevron.up")
                    .font(.system(size: max(6.5, badgeSize * 0.38), weight: .black))
                    .foregroundStyle(.white.opacity(0.92))
                ZStack {
                    Circle()
                        .fill(reqColor.primaryColor)
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.4))
                        .frame(width: max(11.5, badgeSize * 0.90), height: max(11.5, badgeSize * 0.90))
                    Image(systemName: "lock.fill")
                        .font(.system(size: max(6.0, badgeSize * 0.46), weight: .black))
                        .foregroundStyle(.white)
                }
                .rotationEffect(uprightCounterRotation)
            }
            .offset(y: splitArrowOffsetY)
        } else if let deadline = moveDeadline {
            let isUrgent = deadline <= 4
            VStack(spacing: 1.5) {
                Image(systemName: "chevron.up")
                    .font(.system(size: max(6.5, badgeSize * 0.38), weight: .black))
                    .foregroundStyle(.white.opacity(0.92))
                if isVerticalBus {
                    VStack(spacing: 0.5) {
                        Image(systemName: "timer")
                            .font(.system(size: max(5.5, badgeSize * 0.34), weight: .black))
                        Text("\(deadline)")
                            .font(.system(size: max(7.0, badgeSize * 0.46), weight: .black, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(isUrgent ? .white : Color(red: 0.36, green: 0.18, blue: 0.02))
                    .padding(.horizontal, 2.0)
                    .padding(.vertical, 1.5)
                    .frame(maxWidth: maxVerticalPillWidth)
                    .background(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .fill(isUrgent ? Color(red: 0.94, green: 0.22, blue: 0.24) : Color(red: 1.0, green: 0.90, blue: 0.44))
                    )
                    .rotationEffect(uprightCounterRotation)
                } else {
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
            }
            .offset(y: splitArrowOffsetY)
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
                    .rotationEffect(uprightCounterRotation)
            }
        } else if let altColor = chameleonAlternateColor {
            VStack(spacing: 1.5) {
                Image(systemName: "chevron.up")
                    .font(.system(size: max(6.0, badgeSize * 0.36), weight: .black))
                    .foregroundStyle(.white.opacity(0.95))
                if isVerticalBus {
                    VStack(spacing: 0.5) {
                        Circle()
                            .fill(altColor.primaryColor)
                            .overlay(Circle().strokeBorder(Color.white, lineWidth: 0.9))
                            .frame(width: max(5.5, badgeSize * 0.38), height: max(5.5, badgeSize * 0.38))
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: max(5.0, badgeSize * 0.34), weight: .black))
                            .foregroundStyle(.white)
                            .minimumScaleFactor(0.75)
                    }
                    .padding(.horizontal, 2.0)
                    .padding(.vertical, 1.5)
                    .frame(maxWidth: maxVerticalPillWidth)
                    .background(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .fill(Color.black.opacity(0.42))
                            .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).strokeBorder(Color.white.opacity(0.75), lineWidth: 0.7))
                    )
                    .rotationEffect(uprightCounterRotation)
                } else {
                    HStack(spacing: 2.0) {
                        Circle()
                            .fill(altColor.primaryColor)
                            .overlay(Circle().strokeBorder(Color.white, lineWidth: 0.9))
                            .frame(width: max(6.0, badgeSize * 0.42), height: max(6.0, badgeSize * 0.42))
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: max(5.5, badgeSize * 0.38), weight: .black))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 3.0)
                    .padding(.vertical, 1.5)
                    .background(
                        Capsule()
                            .fill(Color.black.opacity(0.42))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.75), lineWidth: 0.7))
                    )
                    .rotationEffect(uprightCounterRotation)
                }
            }
            .offset(y: splitArrowOffsetY)
        } else {
            ZStack {
                Circle()
                    .fill(medallionBg)
                    .overlay(Circle().fill(Color.black.opacity(0.22)))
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
                        .offset(x: 2.5, y: 2.5)
                }
            }
            .offset(y: splitArrowOffsetY)
        }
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
