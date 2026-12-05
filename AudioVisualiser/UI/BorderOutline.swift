import AppKit

/// The visible shape of a screen, walked clockwise from the top-left, in top-left coordinates.
struct BorderOutline {
    enum Limit {
        case x(CGFloat, CGFloat)
        case y(CGFloat, CGFloat)
        case corner
        case free
    }

    struct Point {
        let distance: CGFloat
        let position: CGPoint
        let inward: CGVector
        let limit: Limit
    }

    let size: CGSize
    /// How far the notch hangs below the top edge; zero on screens without one.
    let notchHeight: CGFloat
    private(set) var points: [Point] = []
    private(set) var length: CGFloat = 0

    private static let spacing: CGFloat = 8

    init(screen: NSScreen) {
        size = screen.frame.size
        let width = size.width, height = size.height
        var notch: (left: CGFloat, right: CGFloat)?
        if screen.safeAreaInsets.top > 0, let before = screen.auxiliaryTopLeftArea, let after = screen.auxiliaryTopRightArea {
            notch = (before.width, width - after.width)
        }
        notchHeight = notch == nil ? 0 : screen.safeAreaInsets.top
        // Notched MacBook panels have rounded top corners; other displays are square.
        let radius: CGFloat = notch == nil ? 0 : 12

        if let notch {
            let bend: CGFloat = 9
            line(from: CGPoint(x: radius, y: 0), to: CGPoint(x: notch.left, y: 0), limit: .x(0, notch.left))
            line(from: CGPoint(x: notch.left, y: 0), to: CGPoint(x: notch.left, y: notchHeight - bend), limit: .y(0, .infinity))
            arc(center: CGPoint(x: notch.left + bend, y: notchHeight - bend), radius: bend, from: 180, to: 90, outward: false, limit: .free)
            line(from: CGPoint(x: notch.left + bend, y: notchHeight), to: CGPoint(x: notch.right - bend, y: notchHeight), limit: .free)
            arc(center: CGPoint(x: notch.right - bend, y: notchHeight - bend), radius: bend, from: 90, to: 0, outward: false, limit: .free)
            line(from: CGPoint(x: notch.right, y: notchHeight - bend), to: CGPoint(x: notch.right, y: 0), limit: .y(0, .infinity))
            line(from: CGPoint(x: notch.right, y: 0), to: CGPoint(x: width - radius, y: 0), limit: .x(notch.right, width))
        } else {
            line(from: CGPoint(x: 0, y: 0), to: CGPoint(x: width, y: 0), limit: .x(0, width))
        }
        arc(center: CGPoint(x: width - radius, y: radius), radius: radius, from: 270, to: 360, outward: true, limit: .corner)
        line(from: CGPoint(x: width, y: radius), to: CGPoint(x: width, y: height), limit: .y(0, height))
        line(from: CGPoint(x: width, y: height), to: CGPoint(x: 0, y: height), limit: .x(0, width))
        line(from: CGPoint(x: 0, y: height), to: CGPoint(x: 0, y: radius), limit: .y(0, height))
        arc(center: CGPoint(x: radius, y: radius), radius: radius, from: 180, to: 270, outward: true, limit: .corner)
    }

    /// The inner edge of a ribbon of the given depth, mitred so neighbouring edges never cross.
    func inner(_ point: Point, depth: CGFloat) -> CGPoint {
        var result = CGPoint(x: point.position.x + point.inward.dx * depth, y: point.position.y + point.inward.dy * depth)
        func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { min(max(value, low + depth), high - depth) }
        switch point.limit {
        case let .x(low, high): result.x = clamp(result.x, low, high)
        case let .y(low, high): result.y = clamp(result.y, low, high)
        case .corner:
            result.x = clamp(result.x, 0, size.width)
            result.y = clamp(result.y, 0, size.height)
        case .free: break
        }
        return result
    }

    private mutating func line(from a: CGPoint, to b: CGPoint, limit: Limit) {
        let run = hypot(b.x - a.x, b.y - a.y)
        guard run > 0 else { return }
        // Clockwise travel keeps the inside of the screen on the right-hand side.
        let normal = CGVector(dx: -(b.y - a.y) / run, dy: (b.x - a.x) / run)
        let steps = max(1, Int(run / Self.spacing))
        for i in 0..<steps {
            let t = CGFloat(i) / CGFloat(steps)
            points.append(Point(distance: length + run * t, position: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), inward: normal, limit: limit))
        }
        length += run
    }

    private mutating func arc(center: CGPoint, radius: CGFloat, from: CGFloat, to: CGFloat, outward: Bool, limit: Limit) {
        guard radius > 0 else { return }
        let run = radius * abs(to - from) * .pi / 180
        let steps = 6
        for i in 0..<steps {
            let t = CGFloat(i) / CGFloat(steps)
            let angle = (from + (to - from) * t) * .pi / 180
            let direction = CGVector(dx: cos(angle), dy: sin(angle))
            let sign: CGFloat = outward ? -1 : 1
            points.append(Point(distance: length + run * t,
                                position: CGPoint(x: center.x + direction.dx * radius, y: center.y + direction.dy * radius),
                                inward: CGVector(dx: direction.dx * sign, dy: direction.dy * sign), limit: limit))
        }
        length += run
    }
}
