import SwiftUI

extension Color {
    static let flightGreen = Color(red: 0.13, green: 0.72, blue: 0.38)
    static let flightAmber = Color(red: 0.95, green: 0.62, blue: 0.15)
    /// Matches the turquoise of the app icon.
    static let flightTurquoise = Color(red: 0.09, green: 0.77, blue: 0.71)
}

/// Draws a route arc from departure to destination.
/// The part the plane has flown is green; a marker sits at the current progress.
struct RouteProgressView: View {
    let fraction: Double
    var estimated: Bool = false
    var lineWidth: CGFloat = 4
    var tint: Color = .flightGreen

    private var clamped: CGFloat {
        CGFloat(min(max(fraction, 0), 1))
    }

    var body: some View {
        Canvas { context, size in
            let inset = lineWidth + 4
            let start = CGPoint(x: inset, y: size.height - inset)
            let end = CGPoint(x: size.width - inset, y: size.height - inset)

            // Gentle arc: lift the midpoint up.
            let lift = min(size.width * 0.2, max(size.height - 2 * inset, 0))
            let control = CGPoint(x: (start.x + end.x) / 2, y: start.y - lift)

            let curve = RouteCurve(start: start, control: control, end: end, samples: 64)

            // Full route underlay.
            context.stroke(
                curve.fullPath,
                with: .color(.secondary.opacity(0.25)),
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
            )

            // Completed part.
            if clamped > 0.0005 {
                let progressPath = curve.path(upTo: clamped)
                if estimated {
                    context.stroke(
                        progressPath,
                        with: .color(tint.opacity(0.55)),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round, dash: [lineWidth, lineWidth * 0.9])
                    )
                } else {
                    context.stroke(
                        progressPath,
                        with: .linearGradient(
                            Gradient(colors: [tint.opacity(0.55), tint]),
                            startPoint: start,
                            endPoint: end
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                    )
                }
            }

            // Airport dots.
            let dotRadius = lineWidth * 0.85
            for point in [start, end] {
                let outer = Path(ellipseIn: CGRect(x: point.x - dotRadius, y: point.y - dotRadius, width: dotRadius * 2, height: dotRadius * 2))
                context.fill(outer, with: .color(.secondary.opacity(0.4)))
                let inner = Path(ellipseIn: CGRect(x: point.x - dotRadius * 0.4, y: point.y - dotRadius * 0.4, width: dotRadius * 0.8, height: dotRadius * 0.8))
                context.fill(inner, with: .color(.secondary.opacity(0.9)))
            }

            // Progress marker with an arrow pointing along the route.
            let marker = curve.point(at: clamped)
            var markerContext = context
            markerContext.translateBy(x: marker.point.x, y: marker.point.y)
            markerContext.rotate(by: Angle(radians: Double(marker.angle + .pi / 2)))

            let radius = lineWidth * 2.1
            let badge = Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
            markerContext.fill(badge, with: .color(estimated ? tint.opacity(0.75) : tint))

            let arrow = Path { path in
                path.move(to: CGPoint(x: 0, y: -radius * 0.55))
                path.addLine(to: CGPoint(x: radius * 0.48, y: radius * 0.45))
                path.addLine(to: CGPoint(x: 0, y: radius * 0.2))
                path.addLine(to: CGPoint(x: -radius * 0.48, y: radius * 0.45))
                path.closeSubpath()
            }
            markerContext.fill(arrow, with: .color(.white))
        }
    }
}

/// Quadratic Bézier curve sampled by arc length, so the marker moves at an even speed.
struct RouteCurve {
    let start: CGPoint
    let control: CGPoint
    let end: CGPoint

    private let points: [CGPoint]
    private let cumulative: [CGFloat]
    private let totalLength: CGFloat

    init(start: CGPoint, control: CGPoint, end: CGPoint, samples: Int = 64) {
        self.start = start
        self.control = control
        self.end = end

        var pts: [CGPoint] = []
        var cum: [CGFloat] = [0]
        var last = start
        var total: CGFloat = 0

        for i in 0...samples {
            let t = CGFloat(i) / CGFloat(samples)
            let p = RouteCurve.bezier(start, control, end, t)
            pts.append(p)
            if i > 0 {
                total += hypot(p.x - last.x, p.y - last.y)
                cum.append(total)
            }
            last = p
        }

        points = pts
        cumulative = cum
        totalLength = max(total, 0.001)
    }

    static func bezier(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        let mt = 1 - t
        let x = mt * mt * a.x + 2 * mt * t * c.x + t * t * b.x
        let y = mt * mt * a.y + 2 * mt * t * c.y + t * t * b.y
        return CGPoint(x: x, y: y)
    }

    /// Curve parameter for a share of the arc length (0...1).
    func parameter(for fraction: CGFloat) -> CGFloat {
        let target = min(max(fraction, 0), 1) * totalLength
        for i in 0..<cumulative.count {
            if cumulative[i] >= target {
                guard i > 0 else { return 0 }
                let segment = cumulative[i] - cumulative[i - 1]
                let local = segment > 0 ? (target - cumulative[i - 1]) / segment : 0
                return (CGFloat(i - 1) + local) / CGFloat(cumulative.count - 1)
            }
        }
        return 1
    }

    var fullPath: Path {
        var path = Path()
        path.addLines(points)
        return path
    }

    func path(upTo fraction: CGFloat) -> Path {
        var path = Path()
        guard fraction > 0 else { return path }
        let t = parameter(for: fraction)
        let steps = 48
        for i in 0...steps {
            let tt = t * CGFloat(i) / CGFloat(steps)
            let p = RouteCurve.bezier(start, control, end, tt)
            if i == 0 {
                path.move(to: p)
            } else {
                path.addLine(to: p)
            }
        }
        return path
    }

    func point(at fraction: CGFloat) -> (point: CGPoint, angle: CGFloat) {
        let t = parameter(for: fraction)
        let p = RouteCurve.bezier(start, control, end, t)
        let mt = 1 - t
        let dx = 2 * mt * (control.x - start.x) + 2 * t * (end.x - control.x)
        let dy = 2 * mt * (control.y - start.y) + 2 * t * (end.y - control.y)
        return (p, atan2(dy, dx))
    }
}
