import SwiftUI

/// Shared board-space geometric anchors reported via `BoardAnchorsPreferenceKey` so
/// lot-to-bay driving animations and boarding flights align pixel-for-pixel across subviews.
public struct BoardAnchors: Equatable {
    public var lotGridFrame: CGRect?
    public var bayFrames: [Int: CGRect]
    public var bayScale: CGFloat?
    public var gatePoint: CGPoint?

    public init(
        lotGridFrame: CGRect? = nil,
        bayFrames: [Int: CGRect] = [:],
        bayScale: CGFloat? = nil,
        gatePoint: CGPoint? = nil
    ) {
        self.lotGridFrame = lotGridFrame
        self.bayFrames = bayFrames
        self.bayScale = bayScale
        self.gatePoint = gatePoint
    }

    public func isApproximatelyEqual(to other: BoardAnchors, tolerance: CGFloat = 0.5) -> Bool {
        if let a = lotGridFrame, let b = other.lotGridFrame {
            if abs(a.minX - b.minX) > tolerance || abs(a.minY - b.minY) > tolerance ||
                abs(a.width - b.width) > tolerance || abs(a.height - b.height) > tolerance {
                return false
            }
        } else if (lotGridFrame == nil) != (other.lotGridFrame == nil) {
            return false
        }

        if let a = bayScale, let b = other.bayScale {
            if abs(a - b) > tolerance { return false }
        } else if (bayScale == nil) != (other.bayScale == nil) {
            return false
        }

        if let a = gatePoint, let b = other.gatePoint {
            if abs(a.x - b.x) > tolerance || abs(a.y - b.y) > tolerance { return false }
        } else if (gatePoint == nil) != (other.gatePoint == nil) {
            return false
        }

        if bayFrames.count != other.bayFrames.count { return false }
        for (key, a) in bayFrames {
            guard let b = other.bayFrames[key] else { return false }
            if abs(a.minX - b.minX) > tolerance || abs(a.minY - b.minY) > tolerance ||
                abs(a.width - b.width) > tolerance || abs(a.height - b.height) > tolerance {
                return false
            }
        }
        return true
    }
}

public struct BoardAnchorsPreferenceKey: PreferenceKey {
    public static var defaultValue: BoardAnchors = BoardAnchors()

    public static func reduce(value: inout BoardAnchors, nextValue: () -> BoardAnchors) {
        let next = nextValue()
        if let lot = next.lotGridFrame {
            value.lotGridFrame = lot
        }
        if !next.bayFrames.isEmpty {
            value.bayFrames.merge(next.bayFrames) { _, new in new }
        }
        if let scale = next.bayScale {
            value.bayScale = scale
        }
        if let gate = next.gatePoint {
            value.gatePoint = gate
        }
    }
}
