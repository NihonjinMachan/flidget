import SwiftUI
import UIKit

/// A monochrome globe with country outlines, the great-circle route and green progress arrow.
/// Country borders come from Natural Earth (public domain), stored in `Resources/countries.bin`.
struct GlobeView: View {
    let origin: Airport?
    let destination: Airport?
    let fraction: Double
    var estimated: Bool = false
    var tint: Color = .flightGreen

    @State private var zoom: CGFloat = 1
    @State private var centerLat: Double = 15
    @State private var centerLon: Double = 10
    @State private var dragStart: (lat: Double, lon: Double)?
    @State private var pinchStart: (zoom: CGFloat, lat: Double, lon: Double)?

    private static let maxZoom: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            Canvas { context, size in
                draw(context: context, size: size, scale: zoom)
            }
            .contentShape(Rectangle())
            .gesture(dragGesture(size: geo.size))
            .simultaneousGesture(magnifyGesture(size: geo.size))
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipped()
        .onAppear { resetView() }
        .onChange(of: routeKey) { _, _ in resetView() }
    }

    private var routeKey: String {
        let o = origin.map { "\($0.lat),\($0.lon)" } ?? "-"
        let d = destination.map { "\($0.lat),\($0.lon)" } ?? "-"
        return "\(o)|\(d)"
    }

    private func resetView() {
        if let route = routeVectors() {
            let mid = coord(slerp(route.start, route.end, 0.5))
            centerLat = mid.lat
            centerLon = mid.lon
        } else {
            centerLat = 15
            centerLon = 10
        }
        zoom = 1
        dragStart = nil
        pinchStart = nil
    }

    // MARK: - Gestures

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                if dragStart == nil {
                    dragStart = (centerLat, centerLon)
                }
                guard let start = dragStart else { return }
                let baseRadius = max(min(size.width, size.height) / 2 - 4, 1)
                let radius = Double(baseRadius * zoom)
                let cosLat = max(cos(start.lat * Self.rad), 0.25)
                let dLon = -Double(value.translation.width) / radius / Self.rad / cosLat
                let dLat = Double(value.translation.height) / radius / Self.rad
                centerLon = Self.normalizeLon(start.lon + dLon)
                centerLat = min(max(start.lat + dLat, -85), 85)
            }
            .onEnded { _ in
                dragStart = nil
            }
    }

    private func magnifyGesture(size: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if pinchStart == nil {
                    pinchStart = (zoom, centerLat, centerLon)
                }
                guard let start = pinchStart else { return }
                let newZoom = min(max(start.zoom * value.magnification, 1), Self.maxZoom)
                let anchor = CGPoint(
                    x: value.startAnchor.x * size.width,
                    y: value.startAnchor.y * size.height
                )
                let newCenter = zoomedCenter(
                    startLat: start.lat,
                    startLon: start.lon,
                    startZoom: start.zoom,
                    newZoom: newZoom,
                    anchor: anchor,
                    size: size
                )
                zoom = newZoom
                centerLat = newCenter.lat
                centerLon = newCenter.lon
            }
            .onEnded { _ in
                pinchStart = nil
            }
    }

    /// New view center that keeps the point under the pinch anchor in place while zooming.
    private func zoomedCenter(
        startLat: Double,
        startLon: Double,
        startZoom: CGFloat,
        newZoom: CGFloat,
        anchor: CGPoint,
        size: CGSize
    ) -> (lat: Double, lon: Double) {
        let baseRadius = Double(max(min(size.width, size.height) / 2 - 4, 1))
        let r0 = baseRadius * Double(startZoom)
        var x = Double(anchor.x - size.width / 2) / r0
        var y = -Double(anchor.y - size.height / 2) / r0
        var r = hypot(x, y)
        guard r > 1e-6 else { return (startLat, startLon) }
        if r > 0.98 {
            let f = 0.98 / r
            x *= f
            y *= f
            r = 0.98
        }
        let alpha = asin(r)
        let k = Double(newZoom / startZoom)
        let rNew = min(r / k, 0.995)
        let alphaNew = asin(rNew)
        let delta = alpha - alphaNew

        let lat0 = startLat * Self.rad
        let lon0 = startLon * Self.rad
        let c0 = toVec(startLat, startLon)
        let right = Vec(x: Float(-sin(lon0)), y: Float(cos(lon0)), z: 0)
        let up = Vec(
            x: Float(-sin(lat0) * cos(lon0)),
            y: Float(-sin(lat0) * sin(lon0)),
            z: Float(cos(lat0))
        )
        let z = sqrt(max(1 - r * r, 0))
        let v = Vec(
            x: Float(x) * right.x + Float(y) * up.x + Float(z) * c0.x,
            y: Float(x) * right.y + Float(y) * up.y + Float(z) * c0.y,
            z: Float(x) * right.z + Float(y) * up.z + Float(z) * c0.z
        )
        // Tangent direction from the old center toward the anchor point.
        let sinAlpha = max(sin(alpha), 1e-6)
        let t = Vec(
            x: (v.x - c0.x * Float(cos(alpha))) / Float(sinAlpha),
            y: (v.y - c0.y * Float(cos(alpha))) / Float(sinAlpha),
            z: (v.z - c0.z * Float(cos(alpha))) / Float(sinAlpha)
        )
        let c1 = Vec(
            x: c0.x * Float(cos(delta)) + t.x * Float(sin(delta)),
            y: c0.y * Float(cos(delta)) + t.y * Float(sin(delta)),
            z: c0.z * Float(cos(delta)) + t.z * Float(sin(delta))
        )
        return coord(c1)
    }

    private static func normalizeLon(_ lon: Double) -> Double {
        var value = lon.truncatingRemainder(dividingBy: 360)
        if value > 180 { value -= 360 }
        if value < -180 { value += 360 }
        return value
    }

    // MARK: - Geometry

    fileprivate struct Vec {
        var x: Float
        var y: Float
        var z: Float
    }

    private static let rad = Double.pi / 180

    private func toVec(_ lat: Double, _ lon: Double) -> Vec {
        let la = lat * Self.rad
        let lo = lon * Self.rad
        return Vec(x: Float(cos(la) * cos(lo)), y: Float(cos(la) * sin(lo)), z: Float(sin(la)))
    }

    private func dot(_ a: Vec, _ b: Vec) -> Double {
        Double(a.x) * Double(b.x) + Double(a.y) * Double(b.y) + Double(a.z) * Double(b.z)
    }

    private func slerp(_ a: Vec, _ b: Vec, _ t: Double) -> Vec {
        let d = min(max(dot(a, b), -1), 1)
        let omega = acos(d)
        let sinOmega = sin(omega)
        if abs(sinOmega) < 1e-6 {
            return Vec(
                x: Float(Double(a.x) + (Double(b.x) - Double(a.x)) * t),
                y: Float(Double(a.y) + (Double(b.y) - Double(a.y)) * t),
                z: Float(Double(a.z) + (Double(b.z) - Double(a.z)) * t)
            )
        }
        let wa = sin((1 - t) * omega) / sinOmega
        let wb = sin(t * omega) / sinOmega
        return Vec(
            x: Float(Double(a.x) * wa + Double(b.x) * wb),
            y: Float(Double(a.y) * wa + Double(b.y) * wb),
            z: Float(Double(a.z) * wa + Double(b.z) * wb)
        )
    }

    private func coord(_ v: Vec) -> (lat: Double, lon: Double) {
        let len = sqrt(Double(v.x) * Double(v.x) + Double(v.y) * Double(v.y) + Double(v.z) * Double(v.z))
        let nz = max(-1, min(1, Double(v.z) / len))
        return (asin(nz) / Self.rad, atan2(Double(v.y), Double(v.x)) / Self.rad)
    }

    private func hasCoord(_ airport: Airport?) -> Bool {
        guard let airport else { return false }
        return !(airport.lat == 0 && airport.lon == 0)
    }

    // MARK: - Colors

    private static let oceanTop = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(white: 0.20, alpha: 1)
            : UIColor(white: 0.82, alpha: 1)
    })

    private static let oceanBottom = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(white: 0.11, alpha: 1)
            : UIColor(white: 0.66, alpha: 1)
    })

    private static let land = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(white: 0.36, alpha: 1)
            : UIColor(white: 0.97, alpha: 1)
    })

    private static let border = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(white: 0.50, alpha: 1)
            : UIColor(white: 0.62, alpha: 1)
    })

    // MARK: - Drawing

    private func draw(context: GraphicsContext, size: CGSize, scale: CGFloat) {
        let baseRadius = min(size.width, size.height) / 2 - 4
        guard baseRadius > 16 else { return }
        let radius = baseRadius * scale
        let center = CGPoint(x: size.width / 2, y: size.height / 2)

        let route = routeVectors()
        let lat0 = centerLat * Self.rad
        let lon0 = centerLon * Self.rad

        let sinLat0 = Float(sin(lat0))
        let cosLat0 = Float(cos(lat0))
        let sinLon0 = Float(sin(lon0))
        let cosLon0 = Float(cos(lon0))

        // Rotate a unit-sphere vector so the view center faces the viewer.
        func rotate(_ v: Vec) -> Vec {
            let cx = v.x * cosLon0 + v.y * sinLon0
            return Vec(
                x: v.y * cosLon0 - v.x * sinLon0,
                y: cosLat0 * v.z - sinLat0 * cx,
                z: sinLat0 * v.z + cosLat0 * cx
            )
        }

        func project(_ lat: Double, _ lon: Double) -> (point: CGPoint, z: Double) {
            let la = lat * Self.rad
            let dlon = lon * Self.rad - lon0
            let x = cos(la) * sin(dlon)
            let y = cos(lat0) * sin(la) - sin(lat0) * cos(la) * cos(dlon)
            let z = sin(lat0) * sin(la) + cos(lat0) * cos(la) * cos(dlon)
            return (CGPoint(x: center.x + CGFloat(x) * radius, y: center.y - CGFloat(y) * radius), z)
        }

        // Ocean sphere.
        let sphere = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        context.fill(
            sphere,
            with: .linearGradient(
                Gradient(colors: [Self.oceanTop, Self.oceanBottom]),
                startPoint: CGPoint(x: size.width * 0.15, y: 0),
                endPoint: CGPoint(x: size.width * 0.85, y: size.height)
            )
        )

        // Countries: clip each ring against the visible hemisphere, then fill all
        // rings as one even-odd path so lakes and holes stay open.
        var landPath = Path()
        for ring in CountryData.rings {
            let count = ring.count
            guard count >= 3 else { continue }

            var out: [CGPoint] = []
            out.reserveCapacity(count + 4)

            var prev = rotate(ring[count - 1])
            var prevIn = prev.z >= 0
            for i in 0..<count {
                let cur = rotate(ring[i])
                let curIn = cur.z >= 0
                if curIn {
                    if !prevIn {
                        out.append(clipPoint(prev, cur, center: center, radius: radius))
                    }
                    out.append(CGPoint(x: center.x + CGFloat(cur.x) * radius, y: center.y - CGFloat(cur.y) * radius))
                } else if prevIn {
                    out.append(clipPoint(prev, cur, center: center, radius: radius))
                }
                prev = cur
                prevIn = curIn
            }

            guard out.count >= 3 else { continue }
            landPath.move(to: out[0])
            for point in out.dropFirst() {
                landPath.addLine(to: point)
            }
            landPath.closeSubpath()
        }

        context.drawLayer { layer in
            layer.clip(to: sphere)
            layer.fill(landPath, with: .color(Self.land), style: FillStyle(eoFill: true))
            layer.stroke(landPath, with: .color(Self.border), style: StrokeStyle(lineWidth: 0.6, lineJoin: .round))
        }

        context.stroke(sphere, with: .color(Self.border.opacity(0.6)), lineWidth: 1)

        guard let route else { return }

        // Route samples along the great circle.
        let samples = 160
        var points: [(point: CGPoint, z: Double)] = []
        points.reserveCapacity(samples + 1)
        for i in 0...samples {
            let t = Double(i) / Double(samples)
            let c = coord(slerp(route.start, route.end, t))
            points.append(project(c.lat, c.lon))
        }

        let startPoint = points.first?.point ?? center
        let endPoint = points.last?.point ?? center

        // Full route underlay.
        var fullPath = Path()
        var started = false
        for p in points {
            if p.z >= 0 {
                if started { fullPath.addLine(to: p.point) } else { fullPath.move(to: p.point); started = true }
            } else {
                started = false
            }
        }
        context.stroke(
            fullPath,
            with: .color(.white.opacity(0.65)),
            style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: estimated ? [5, 4] : [])
        )

        // Flown part in green.
        let clamped = min(max(fraction, 0), 1)
        if clamped > 0.0005 {
            var progressPath = Path()
            var progressStarted = false
            for i in 0...samples {
                let t = Double(i) / Double(samples)
                guard t <= clamped + 1e-9 else { break }
                let p = points[i]
                if p.z >= 0 {
                    if progressStarted { progressPath.addLine(to: p.point) } else { progressPath.move(to: p.point); progressStarted = true }
                } else {
                    progressStarted = false
                }
            }
            if clamped < 1 {
                let c = coord(slerp(route.start, route.end, clamped))
                let p = project(c.lat, c.lon)
                if p.z >= 0 {
                    if progressStarted { progressPath.addLine(to: p.point) } else { progressPath.move(to: p.point) }
                }
            }
            let shading: GraphicsContext.Shading = estimated
                ? .color(tint.opacity(0.65))
                : .linearGradient(
                    Gradient(colors: [tint.opacity(0.55), tint]),
                    startPoint: startPoint,
                    endPoint: endPoint
                )
            context.stroke(
                progressPath,
                with: shading,
                style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round, dash: estimated ? [6, 5] : [])
            )
        }

        // Airport dots.
        for p in [points[0], points[samples]] where p.z >= 0 {
            let outer = Path(ellipseIn: CGRect(x: p.point.x - 4, y: p.point.y - 4, width: 8, height: 8))
            context.fill(outer, with: .color(.white.opacity(0.95)))
        }

        // Progress marker with an arrow pointing along the route.
        let markerCoord = coord(slerp(route.start, route.end, clamped))
        let marker = project(markerCoord.lat, markerCoord.lon)
        guard marker.z >= 0 else { return }

        let beforeCoord = coord(slerp(route.start, route.end, max(clamped - 0.01, 0)))
        let afterCoord = coord(slerp(route.start, route.end, min(clamped + 0.01, 1)))
        let before = project(beforeCoord.lat, beforeCoord.lon).point
        let after = project(afterCoord.lat, afterCoord.lon).point
        let angle = atan2(after.y - before.y, after.x - before.x)

        var markerContext = context
        markerContext.translateBy(x: marker.point.x, y: marker.point.y)
        markerContext.rotate(by: Angle(radians: Double(angle)))

        let markerRadius: CGFloat = 10
        let badge = Path(ellipseIn: CGRect(x: -markerRadius, y: -markerRadius, width: markerRadius * 2, height: markerRadius * 2))
        markerContext.fill(badge, with: .color(estimated ? tint.opacity(0.75) : tint))

        let arrow = Path { path in
            path.move(to: CGPoint(x: markerRadius * 0.62, y: 0))
            path.addLine(to: CGPoint(x: -markerRadius * 0.42, y: -markerRadius * 0.45))
            path.addLine(to: CGPoint(x: -markerRadius * 0.22, y: 0))
            path.addLine(to: CGPoint(x: -markerRadius * 0.42, y: markerRadius * 0.45))
            path.closeSubpath()
        }
        markerContext.fill(arrow, with: .color(.white))
    }

    /// Point where the segment between a visible and a hidden vector crosses the horizon.
    private func clipPoint(_ a: Vec, _ b: Vec, center: CGPoint, radius: CGFloat) -> CGPoint {
        let t = Double(a.z) / (Double(a.z) - Double(b.z))
        let x = Double(a.x) + (Double(b.x) - Double(a.x)) * t
        let y = Double(a.y) + (Double(b.y) - Double(a.y)) * t
        return CGPoint(x: center.x + CGFloat(x) * radius, y: center.y - CGFloat(y) * radius)
    }

    private func routeVectors() -> (start: Vec, end: Vec)? {
        guard hasCoord(origin), hasCoord(destination),
              let origin, let destination else { return nil }
        let start = toVec(origin.lat, origin.lon)
        let end = toVec(destination.lat, destination.lon)
        let d = dot(start, end)
        // Skip a route between nearly the same point or exact antipodes.
        guard d < 0.9999, d > -0.9999 else { return nil }
        return (start, end)
    }
}

// MARK: - Country outlines

/// Loads country rings from the bundled binary file.
/// Format: UInt32 ring count, then for each ring: UInt32 point count and Int16 lon/lat pairs (degrees × 100).
private enum CountryData {
    static let rings: [[GlobeView.Vec]] = load()

    private static func load() -> [[GlobeView.Vec]] {
        guard let url = Bundle.main.url(forResource: "countries", withExtension: "bin"),
              let data = try? Data(contentsOf: url)
        else { return [] }

        let bytes = [UInt8](data)
        var offset = 0

        func readU32() -> UInt32? {
            guard offset + 4 <= bytes.count else { return nil }
            let value = UInt32(bytes[offset])
                | UInt32(bytes[offset + 1]) << 8
                | UInt32(bytes[offset + 2]) << 16
                | UInt32(bytes[offset + 3]) << 24
            offset += 4
            return value
        }

        func readI16() -> Int16? {
            guard offset + 2 <= bytes.count else { return nil }
            let bits = UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
            offset += 2
            return Int16(bitPattern: bits)
        }

        guard let ringCount = readU32() else { return [] }
        let rad = Double.pi / 180
        var rings: [[GlobeView.Vec]] = []
        rings.reserveCapacity(Int(ringCount))

        for _ in 0..<ringCount {
            guard let pointCount = readU32() else { break }
            var ring: [GlobeView.Vec] = []
            ring.reserveCapacity(Int(pointCount))
            for _ in 0..<pointCount {
                guard let lon = readI16(), let lat = readI16() else { break }
                let la = Double(lat) / 100 * rad
                let lo = Double(lon) / 100 * rad
                let cosLa = cos(la)
                ring.append(GlobeView.Vec(x: Float(cosLa * cos(lo)), y: Float(cosLa * sin(lo)), z: Float(sin(la))))
            }
            if ring.count >= 3 {
                rings.append(ring)
            }
        }
        return rings
    }
}
