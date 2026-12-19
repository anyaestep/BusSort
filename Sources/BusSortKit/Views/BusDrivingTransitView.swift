import SwiftUI

/// Precomputed corner-filleted polyline path and cumulative arc-length table so 60–120fps
/// `Animatable` bus driving animations sample position & heading without per-frame array allocations.
struct SmoothedPolylinePath {
    private let points: [CGPoint]
    private let cumulativeLengths: [CGFloat]
    private let totalLength: CGFloat
    private let fallbackAngleDeg: Double

    init(waypoints pts: [CGPoint], cornerRadius: CGFloat = 14.0, fallbackAngleDeg: Double) {
        self.fallbackAngleDeg = fallbackAngleDeg

        var dense: [CGPoint] = []
        if pts.count <= 2 {
            dense = pts
        } else {
            dense.reserveCapacity(pts.count * 7)
            dense.append(pts[0])
            for i in 1..<(pts.count - 1) {
                let prev = pts[i - 1]
                let curr = pts[i]
                let next = pts[i + 1]
                let d1 = hypot(curr.x - prev.x, curr.y - prev.y)
                let d2 = hypot(next.x - curr.x, next.y - curr.y)
                let r = min(cornerRadius, d1 * 0.42, d2 * 0.42)
                if r < 1.0 {
                    dense.append(curr)
                    continue
                }
                let entry = CGPoint(
                    x: curr.x - (curr.x - prev.x) / d1 * r,
                    y: curr.y - (curr.y - prev.y) / d1 * r
                )
                let exit = CGPoint(
                    x: curr.x + (next.x - curr.x) / d2 * r,
                    y: curr.y + (next.y - curr.y) / d2 * r
                )
                let filletSteps = 6
                for s in 0...filletSteps {
                    let u = CGFloat(s) / CGFloat(filletSteps)
                    let inv = 1.0 - u
                    let fx = inv * inv * entry.x + 2.0 * inv * u * curr.x + u * u * exit.x
                    let fy = inv * inv * entry.y + 2.0 * inv * u * curr.y + u * u * exit.y
                    dense.append(CGPoint(x: fx, y: fy))
                }
            }
            dense.append(pts[pts.count - 1])
        }

        var cumLen: [CGFloat] = [0]
        cumLen.reserveCapacity(dense.count)
        if dense.count > 1 {
            for i in 1..<dense.count {
                let d = hypot(dense[i].x - dense[i - 1].x, dense[i].y - dense[i - 1].y)
                cumLen.append(cumLen[i - 1] + d)
            }
        }

        self.points = dense
        self.cumulativeLengths = cumLen
        self.totalLength = max(0.001, cumLen.last ?? 0.001)
    }

    func sample(at t: CGFloat) -> (point: CGPoint, angleDeg: Double) {
        guard points.count >= 2 else {
            return (points.first ?? .zero, fallbackAngleDeg)
        }
        let targetDist = max(0, min(totalLength, t * totalLength))

        // Binary search cumulativeLengths for the active segment
        var low = 0
        var high = cumulativeLengths.count - 2
        while low < high {
            let mid = (low + high + 1) / 2
            if cumulativeLengths[mid] <= targetDist {
                low = mid
            } else {
                high = mid - 1
            }
        }
        let seg = low
        let s0 = cumulativeLengths[seg]
        let s1 = cumulativeLengths[min(seg + 1, cumulativeLengths.count - 1)]
        let frac = (s1 > s0) ? (targetDist - s0) / (s1 - s0) : 0
        let p0 = points[seg]
        let p1 = points[min(seg + 1, points.count - 1)]
        let pt = CGPoint(x: p0.x + (p1.x - p0.x) * frac, y: p0.y + (p1.y - p0.y) * frac)

        let dx = p1.x - p0.x
        let dy = p1.y - p0.y
        let angleDeg: Double
        if hypot(dx, dy) > 0.01 {
            angleDeg = Double(atan2(dy, dx)) * 180.0 / .pi + 90.0
        } else {
            angleDeg = fallbackAngleDeg
        }
        return (pt, angleDeg)
    }
}

/// Host wrapper driving the `Animatable` lot-to-bay bus transit animation from `0 -> 1`.
struct BusDrivingTransitHostView: View {
    let transit: ActiveBusTransit
    let cellSize: CGFloat
    let boardAnchors: BoardAnchors
    var isWildcard: Bool = false
    var hasAdoptedWildcardColor: Bool = false
    var isFeverMode: Bool = false
    var busVisualStyle: BusVisualStyle = .clayExtruded

    @State private var progress: CGFloat = 0.0
    @State private var cachedGeometry: TransitRenderGeometry? = nil

    var body: some View {
        let geometry = cachedGeometry ?? computeTransitGeometry()
        BusDrivingTransitView(
            transit: transit,
            geometry: geometry,
            isWildcard: isWildcard,
            hasAdoptedWildcardColor: hasAdoptedWildcardColor,
            isFeverMode: isFeverMode,
            busVisualStyle: busVisualStyle,
            progress: progress
        )
        .onAppear {
            if cachedGeometry == nil {
                cachedGeometry = computeTransitGeometry()
            }
            withAnimation(.easeInOut(duration: transit.duration)) {
                progress = 1.0
            }
        }
    }

    private func computeTransitGeometry() -> TransitRenderGeometry? {
        guard let lotFrame = boardAnchors.lotGridFrame,
              let bayFrame = boardAnchors.bayFrames[transit.targetBayIndex] else {
            return nil
        }

        let bayScale = boardAnchors.bayScale ?? 1.0
        let busThickness = HoldingBaysView.gridBusWidth(for: cellSize)
        let cellSpan = CGFloat(max(2, transit.cells.count))
        let busLength = max(busThickness * 1.4, cellSpan * cellSize - 2.6)

        // Exact lot center in `"BusSortBoard"` coordinates
        let bounds = GridCoord.bounds(of: transit.cells)
        let spanCols = CGFloat(bounds.maxCol - bounds.minCol + 1)
        let spanRows = CGFloat(bounds.maxRow - bounds.minRow + 1)
        let startPt = CGPoint(
            x: lotFrame.minX + (CGFloat(bounds.minCol) + spanCols * 0.5) * cellSize,
            y: lotFrame.minY + (CGFloat(bounds.minRow) + spanRows * 0.5) * cellSize
        )

        // Exact parked center inside the fixed `-35°` echelon bay (nose-anchored at `padding(.top, 3.2)` curb)
        let scaledLength = busLength * bayScale
        let targetAngleDeg = HoldingBaysView.echelonAngleDegrees
        let targetTheta = targetAngleDeg * .pi / 180.0
        let dyLocal = -bayFrame.height * 0.5 + 3.2 + scaledLength * 0.5
        let endPt = CGPoint(
            x: bayFrame.midX - dyLocal * CGFloat(sin(targetTheta)),
            y: bayFrame.midY + dyLocal * CGFloat(cos(targetTheta))
        )

        let startAngleDeg = Self.degrees(for: transit.direction)
        let smoothedPath: SmoothedPolylinePath?
        if transit.isVIP {
            smoothedPath = nil
        } else {
            let waypoints = Self.buildDrivingWaypoints(
                start: startPt,
                end: endPt,
                direction: transit.direction,
                lotFrame: lotFrame,
                targetAngleDegrees: targetAngleDeg
            )
            smoothedPath = SmoothedPolylinePath(waypoints: waypoints, fallbackAngleDeg: startAngleDeg)
        }

        return TransitRenderGeometry(
            startPt: startPt,
            endPt: endPt,
            startAngleDeg: startAngleDeg,
            targetAngleDeg: targetAngleDeg,
            bayScale: bayScale,
            busThickness: busThickness,
            busLength: busLength,
            smoothedPath: smoothedPath
        )
    }

    private static func degrees(for dir: GridDirection) -> Double {
        switch dir {
        case .up:    return 0
        case .right: return 90
        case .down:  return 180
        case .left:  return -90
        }
    }

    private static func buildDrivingWaypoints(
        start: CGPoint,
        end: CGPoint,
        direction: GridDirection,
        lotFrame: CGRect,
        targetAngleDegrees: Double
    ) -> [CGPoint] {
        let pad: CGFloat = 11.0
        let leftX = lotFrame.minX - pad
        let rightX = lotFrame.maxX + pad
        let bottomY = lotFrame.maxY + pad
        let theta = targetAngleDegrees * .pi / 180.0
        let approachPt = CGPoint(
            x: end.x - 14.0 * CGFloat(sin(theta)),
            y: end.y + 14.0 * CGFloat(cos(theta))
        )
        let topLaneY = min(lotFrame.minY - pad, max(approachPt.y + 14.0, (lotFrame.minY + approachPt.y) * 0.5))

        var raw: [CGPoint] = [start]
        switch direction {
        case .up:
            raw.append(CGPoint(x: start.x, y: topLaneY))
            raw.append(CGPoint(x: approachPt.x, y: topLaneY))
        case .left:
            raw.append(CGPoint(x: leftX, y: start.y))
            raw.append(CGPoint(x: leftX, y: topLaneY))
            raw.append(CGPoint(x: approachPt.x, y: topLaneY))
        case .right:
            raw.append(CGPoint(x: rightX, y: start.y))
            raw.append(CGPoint(x: rightX, y: topLaneY))
            raw.append(CGPoint(x: approachPt.x, y: topLaneY))
        case .down:
            let sideX = (start.x <= lotFrame.midX) ? leftX : rightX
            raw.append(CGPoint(x: start.x, y: bottomY))
            raw.append(CGPoint(x: sideX, y: bottomY))
            raw.append(CGPoint(x: sideX, y: topLaneY))
            raw.append(CGPoint(x: approachPt.x, y: topLaneY))
        }
        raw.append(approachPt)
        raw.append(end)

        // Collapse near-duplicate consecutive vertices so tangents stay clean
        var cleaned: [CGPoint] = []
        cleaned.reserveCapacity(raw.count)
        for pt in raw {
            if let last = cleaned.last, hypot(pt.x - last.x, pt.y - last.y) < 1.5 {
                continue
            }
            cleaned.append(pt)
        }
        return cleaned.count >= 2 ? cleaned : [start, end]
    }
}

private struct TransitRenderGeometry {
    let startPt: CGPoint
    let endPt: CGPoint
    let startAngleDeg: Double
    let targetAngleDeg: Double
    let bayScale: CGFloat
    let busThickness: CGFloat
    let busLength: CGFloat
    let smoothedPath: SmoothedPolylinePath?
}

/// Smooth `Animatable` overlay rendering a bus driving from its exact lot stall out along its
/// exit lane, around the perimeter ring road, and nose-first (`-35°`) into its holding bay
/// (or arcing overhead via VIP Airlift).
private struct BusDrivingTransitView: View, Animatable {
    let transit: ActiveBusTransit
    let geometry: TransitRenderGeometry?
    let isWildcard: Bool
    let hasAdoptedWildcardColor: Bool
    let isFeverMode: Bool
    let busVisualStyle: BusVisualStyle
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        if let g = geometry {
            let t = max(0.0, min(1.0, progress))

            if transit.isVIP {
                // VIP Airlift: elevated parabolic Bézier arc straight over traffic into `-35°` VIP bay 0
                let midX = (g.startPt.x + g.endPt.x) * 0.5
                let midY = min(g.startPt.y, g.endPt.y) - 62.0
                let u = 1.0 - t
                let px = u * u * g.startPt.x + 2.0 * u * t * midX + t * t * g.endPt.x
                let py = u * u * g.startPt.y + 2.0 * u * t * midY + t * t * g.endPt.y
                let lift = sin(t * .pi)
                let baseScale = 1.0 + (g.bayScale - 1.0) * t
                let activeScale = baseScale * (1.0 + 0.18 * lift)
                let angleDeg = Self.lerpShortestDegrees(from: g.startAngleDeg, to: g.targetAngleDeg, t: t)
                let skirtDepth = max(2.4, min(3.6, g.busThickness * 0.16))

                ZStack {
                    Ellipse()
                        .fill(Theme.ink.opacity(max(0.06, 0.20 * (1.0 - lift * 0.45))))
                        .frame(
                            width: g.busThickness * (0.95 + 0.16 * lift),
                            height: g.busLength * (0.85 + 0.08 * lift)
                        )
                        .rotationEffect(.degrees(angleDeg))
                        .offset(y: 4 + 14 * lift)

                    ZStack {
                        if busVisualStyle == .clayExtruded {
                            BusExtrudedSkirtView(
                                color: transit.color,
                                secondaryColor: transit.secondaryColor,
                                thickness: g.busThickness,
                                length: g.busLength,
                                isWildcard: isWildcard,
                                hasAdoptedWildcardColor: hasAdoptedWildcardColor
                            )
                            .rotationEffect(.degrees(angleDeg))
                            .offset(y: skirtDepth)
                        }

                        UniformBusSpriteView(
                            color: transit.color,
                            secondaryColor: transit.secondaryColor,
                            capacity: transit.capacity,
                            thickness: g.busThickness,
                            length: g.busLength,
                            isWildcard: isWildcard,
                            hasAdoptedWildcardColor: hasAdoptedWildcardColor,
                            isRearCabinLocked: transit.secondaryColor != nil,
                            uprightCounterRotation: .degrees(-angleDeg),
                            style: busVisualStyle
                        )
                        .rotationEffect(.degrees(angleDeg))
                    }
                    .scaleEffect(activeScale)
                }
                .position(x: px, y: py)
            } else if let path = g.smoothedPath {
                // Normal Drive: precomputed corner-filleted polyline -> `-35°` nose-first into bay
                let sampled = path.sample(at: t)
                let finalApproachT = max(0.0, min(1.0, (t - 0.80) / 0.20))
                let blendedAngleDeg = Self.lerpShortestDegrees(from: sampled.angleDeg, to: g.targetAngleDeg, t: finalApproachT)
                let scaleT = max(0.0, min(1.0, (t - 0.65) / 0.35))
                let activeScale = 1.0 + (g.bayScale - 1.0) * scaleT
                let skirtDepth = max(2.4, min(3.6, g.busThickness * 0.16))
                let noseCorner = min(g.busThickness * 0.44, g.busLength * 0.28)
                let tailCorner = min(g.busThickness * 0.24, g.busLength * 0.16)
                let chassisDrop = UnevenRoundedRectangle(
                    topLeadingRadius: noseCorner,
                    bottomLeadingRadius: tailCorner,
                    bottomTrailingRadius: tailCorner,
                    topTrailingRadius: noseCorner,
                    style: .continuous
                )

                ZStack {
                    // Subtle fading motion/dust dots trailing behind the driving bus (warm gold during Express Chain Fever!)
                    ForEach(1...3, id: \.self) { trailIdx in
                        let trailT = max(0.0, t - CGFloat(trailIdx) * 0.032)
                        if trailT > 0.02 && t < 0.94 {
                            let trailPt = path.sample(at: trailT).point
                            Circle()
                                .fill(
                                    isFeverMode
                                        ? Theme.gold.opacity(0.82 - Double(trailIdx) * 0.18)
                                        : Theme.slot.opacity(0.48 - Double(trailIdx) * 0.12)
                                )
                                .frame(width: 5.5 - CGFloat(trailIdx) * 1.1, height: 5.5 - CGFloat(trailIdx) * 1.1)
                                .position(trailPt)
                        }
                    }

                    ZStack {
                        if busVisualStyle == .clayExtruded {
                            // Zero-blur 2-layer flat contact shadow matching ParkingLotBusView
                            chassisDrop
                                .fill(Color(red: 0.14, green: 0.18, blue: 0.26).opacity(0.06))
                                .frame(width: g.busThickness + 1.0, height: g.busLength + 0.6)
                                .rotationEffect(.degrees(blendedAngleDeg))
                                .offset(y: skirtDepth + 1.5)

                            chassisDrop
                                .fill(Color(red: 0.14, green: 0.18, blue: 0.26).opacity(0.16))
                                .frame(width: g.busThickness, height: g.busLength)
                                .rotationEffect(.degrees(blendedAngleDeg))
                                .offset(y: skirtDepth + 0.9)

                            // Screen-space 2.5D extruded lower skirt for seamless lot-to-bay continuity
                            BusExtrudedSkirtView(
                                color: transit.color,
                                secondaryColor: transit.secondaryColor,
                                thickness: g.busThickness,
                                length: g.busLength,
                                isWildcard: isWildcard,
                                hasAdoptedWildcardColor: hasAdoptedWildcardColor
                            )
                            .rotationEffect(.degrees(blendedAngleDeg))
                            .offset(y: skirtDepth)
                        }

                        UniformBusSpriteView(
                            color: transit.color,
                            secondaryColor: transit.secondaryColor,
                            capacity: transit.capacity,
                            thickness: g.busThickness,
                            length: g.busLength,
                            isWildcard: isWildcard,
                            hasAdoptedWildcardColor: hasAdoptedWildcardColor,
                            isRearCabinLocked: transit.secondaryColor != nil,
                            uprightCounterRotation: .degrees(-blendedAngleDeg),
                            style: busVisualStyle
                        )
                        .rotationEffect(.degrees(blendedAngleDeg))
                    }
                    .scaleEffect(activeScale)
                    .position(sampled.point)
                }
            }
        }
    }

    private static func lerpShortestDegrees(from a: Double, to b: Double, t: CGFloat) -> Double {
        var delta = (b - a).truncatingRemainder(dividingBy: 360.0)
        if delta > 180.0 { delta -= 360.0 }
        if delta < -180.0 { delta += 360.0 }
        return a + delta * Double(t)
    }
}
