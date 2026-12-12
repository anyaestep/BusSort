import SwiftUI

/// Calm matte-enamel design tokens shared by every surface so the whole board speaks one visual language:
/// cool neutral canvases, crisp asphalt contrast, deep ink text/icons, and calibrated depth.
public enum Theme {
    // Canvases
    public static let meadowTop = Color(red: 0.80, green: 0.88, blue: 0.81)
    public static let meadowBottom = Color(red: 0.75, green: 0.85, blue: 0.77)
    public static let lotTop = Color(red: 0.851, green: 0.875, blue: 0.910)
    public static let lotBottom = Color(red: 0.812, green: 0.839, blue: 0.882)

    // Surfaces
    public static let card = Color(red: 0.980, green: 0.984, blue: 0.992)
    public static let track = Color(red: 0.955, green: 0.962, blue: 0.975)
    public static let trackEdge = Color(red: 0.74, green: 0.79, blue: 0.76)
    public static let slot = Color(red: 0.522, green: 0.565, blue: 0.635)
    public static let slotEdge = Color(red: 0.886, green: 0.906, blue: 0.937)
    public static let road = Color(red: 0.431, green: 0.471, blue: 0.537)

    // Ink & accents
    public static let ink = Color(red: 0.118, green: 0.141, blue: 0.188)
    public static let inkSoft = Color(red: 0.322, green: 0.361, blue: 0.431)
    public static let inkFaint = Color(red: 0.541, green: 0.580, blue: 0.651)
    public static let accent = Color(red: 0.231, green: 0.357, blue: 0.859)
    public static let positive = Color(red: 0.169, green: 0.620, blue: 0.353)
    public static let gold = Color(red: 0.902, green: 0.659, blue: 0.090)

    // Depth: crisp ambient shadow used across surfaces
    public static let ambientShadow = Color(red: 0.086, green: 0.106, blue: 0.149).opacity(0.16)
    public static let dangerAmber = Color(red: 0.878, green: 0.427, blue: 0.106)
}

/// 5 curated pastel architectural district themes that evolve every 2 levels while keeping
/// calm neutral-tinted matte limestone contrast so game pieces always pop cleanly.
public enum WorldTheme: String, CaseIterable, Codable, Sendable {
    case morningMeadow
    case coastalPier
    case sakuraTerrace
    case sunsetPlaza
    case twilightTerminal

    public static func forLevel(_ level: Int) -> WorldTheme {
        let all = Self.allCases
        let chapter = max(0, (max(1, level) - 1) / 2)
        return all[chapter % all.count]
    }

    public var districtName: String {
        switch self {
        case .morningMeadow:    return "Morning Meadow"
        case .coastalPier:      return "Coastal Pier"
        case .sakuraTerrace:    return "Sakura Terrace"
        case .sunsetPlaza:      return "Sunset Plaza"
        case .twilightTerminal: return "Twilight Terminal"
        }
    }

    public var topGradientStart: Color {
        switch self {
        case .morningMeadow:    return Color(red: 0.77, green: 0.88, blue: 0.78) // Calm Sage Meadow
        case .coastalPier:      return Color(red: 0.76, green: 0.88, blue: 0.93) // Calm Coastal Sky
        case .sakuraTerrace:    return Color(red: 0.94, green: 0.84, blue: 0.87) // Soft Sakura Mist
        case .sunsetPlaza:      return Color(red: 0.94, green: 0.86, blue: 0.78) // Warm Sandstone Cream
        case .twilightTerminal: return Color(red: 0.82, green: 0.84, blue: 0.94) // Soft Periwinkle Dusk
        }
    }

    public var topGradientEnd: Color {
        switch self {
        case .morningMeadow:    return Color(red: 0.70, green: 0.83, blue: 0.72)
        case .coastalPier:      return Color(red: 0.69, green: 0.83, blue: 0.89)
        case .sakuraTerrace:    return Color(red: 0.90, green: 0.78, blue: 0.82)
        case .sunsetPlaza:      return Color(red: 0.90, green: 0.80, blue: 0.71)
        case .twilightTerminal: return Color(red: 0.75, green: 0.78, blue: 0.90)
        }
    }

    public var lotTop: Color {
        switch self {
        case .morningMeadow:    return Color(red: 0.855, green: 0.882, blue: 0.875)
        case .coastalPier:      return Color(red: 0.847, green: 0.878, blue: 0.906)
        case .sakuraTerrace:    return Color(red: 0.882, green: 0.863, blue: 0.882)
        case .sunsetPlaza:      return Color(red: 0.886, green: 0.871, blue: 0.855)
        case .twilightTerminal: return Color(red: 0.851, green: 0.863, blue: 0.910)
        }
    }

    public var lotBottom: Color {
        switch self {
        case .morningMeadow:    return Color(red: 0.808, green: 0.843, blue: 0.835)
        case .coastalPier:      return Color(red: 0.800, green: 0.839, blue: 0.875)
        case .sakuraTerrace:    return Color(red: 0.843, green: 0.816, blue: 0.843)
        case .sunsetPlaza:      return Color(red: 0.847, green: 0.827, blue: 0.808)
        case .twilightTerminal: return Color(red: 0.804, green: 0.820, blue: 0.878)
        }
    }

    public var trackEdge: Color {
        switch self {
        case .morningMeadow:    return Color(red: 0.71, green: 0.78, blue: 0.73)
        case .coastalPier:      return Color(red: 0.68, green: 0.77, blue: 0.81)
        case .sakuraTerrace:    return Color(red: 0.81, green: 0.72, blue: 0.75)
        case .sunsetPlaza:      return Color(red: 0.81, green: 0.74, blue: 0.67)
        case .twilightTerminal: return Color(red: 0.70, green: 0.73, blue: 0.82)
        }
    }
}

/// Selectable visual rendering styles for buses across the parking lot, holding bays, and transit overlay.
public enum BusVisualStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case clayExtruded = "Soft Clay 2.5D"
    case mattePillow = "Matte Pillow 3D"
    case classicSatin = "Classic Satin"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .clayExtruded: return "Tactile 2.5D extruded clay"
        case .mattePillow:  return "Soft pillowy 3D matte"
        case .classicSatin: return "Clean satin enamel finish"
        }
    }
}

/// Calibrated, eye-friendly matte-enamel passenger and bus colors with high perceptual separation.
public enum PassengerColor: String, CaseIterable, Codable, Sendable, Identifiable {
    case crimson = "Red"
    case cyan = "Teal"
    case cobalt = "Blue"
    case emerald = "Green"
    case amber = "Yellow"
    case tangerine = "Orange"
    case amethyst = "Purple"
    case magenta = "Pink"
    case coral = "Charcoal"
    case lime = "Mint"
    case indigo = "Navy"
    case mint = "Peach"

    public var id: String { rawValue }

    /// User-facing color name (keeps `rawValue` unchanged for Codable save compatibility).
    public var displayName: String {
        switch self {
        case .lime:  return "Lime"
        case .mint:  return "Peach"
        case .coral: return "Charcoal"
        default:     return rawValue
        }
    }

    /// Whether this color is a Rare Specialty hue (appears sparingly on 1–2 buses in mid/late levels for strategic hunts).
    public var isRare: Bool {
        switch self {
        case .coral, .lime, .mint, .indigo:
            return true
        default:
            return false
        }
    }

    /// Ordered high-contrast matte-enamel core hues (8 colors) followed by 4 Rare Specialty hues.
    public static let cheerfulCoreOrder: [PassengerColor] = [
        .crimson, .cyan, .tangerine, .emerald, .cobalt, .amethyst, .amber, .magenta
    ]

    public static let rareSpecialtyOrder: [PassengerColor] = [
        .coral, .lime, .mint, .indigo
    ]

    /// Perceptually maximally separated 12-color matte-enamel palette (high hue + luminance contrast, zero neon glare)
    /// so every color block pops cleanly in both the carousel and the 16x16 parking lot.
    private var baseRGB: (Double, Double, Double) {
        switch self {
        case .crimson:   return (0.851, 0.220, 0.282) // Matte Crimson Red
        case .cyan:      return (0.090, 0.647, 0.722) // Calm Lagoon Teal
        case .cobalt:    return (0.180, 0.400, 0.831) // Deep Cobalt Blue
        case .emerald:   return (0.180, 0.620, 0.337) // Botanical Emerald Green
        case .amber:     return (0.922, 0.753, 0.141) // Warm Marigold Yellow
        case .tangerine: return (0.910, 0.447, 0.145) // Matte Tangerine Orange
        case .amethyst:  return (0.549, 0.278, 0.788) // Rich Amethyst Purple
        case .magenta:   return (0.851, 0.302, 0.580) // Berry Rose Pink
        case .coral:     return (0.235, 0.263, 0.322) // Rare: Matte Slate Charcoal
        case .lime:      return (0.490, 0.769, 0.169) // Rare: Crisp Orchard Lime
        case .mint:      return (0.941, 0.580, 0.439) // Rare: Warm Apricot Peach
        case .indigo:    return (0.208, 0.196, 0.549) // Rare: Royal Midnight Indigo
        }
    }

    private func mixed(with target: Double, amount t: Double) -> Color {
        let (r, g, b) = baseRGB
        return Color(red: r + (target - r) * t, green: g + (target - g) * t, blue: b + (target - b) * t)
    }

    public var primaryColor: Color {
        let (r, g, b) = baseRGB
        return Color(red: r, green: g, blue: b)
    }

    /// Lighter tint (roof glaze / specular); extra lift for Charcoal so windshields stay distinct.
    public var highlightColor: Color {
        mixed(with: 1.0, amount: self == .coral ? 0.46 : 0.32)
    }

    /// Slightly deeper tone (depth lip / shoulders).
    public var accentColor: Color { mixed(with: 0.0, amount: 0.18) }

    /// Deep tone used sparingly for 1–2pt depth edges.
    public var deepShadowColor: Color { mixed(with: 0.0, amount: 0.34) }

    public var symbolName: String {
        switch self {
        case .crimson:   return "flame.fill"
        case .cobalt:    return "drop.fill"
        case .emerald:   return "leaf.fill"
        case .amber:     return "bolt.fill"
        case .amethyst:  return "sparkles"
        case .tangerine: return "sun.max.fill"
        case .cyan:      return "snowflake"
        case .magenta:   return "heart.fill"
        case .lime:      return "star.fill"
        case .coral:     return "moon.stars.fill"
        case .indigo:    return "diamond.fill"
        case .mint:      return "cloud.fill"
        }
    }
}
