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
