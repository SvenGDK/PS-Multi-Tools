import SwiftUI

/// An icon of the desktop program: strokes on a grid of 24 x 24. The build writes one for each icon, for example `AppIcon.search`.
struct AppIcon: Hashable, Sendable {
    let name: String
    fileprivate let path: String

    init(_ name: String, _ path: String) {
        self.name = name
        self.path = path
    }

    static func == (a: AppIcon, b: AppIcon) -> Bool { a.name == b.name }

    func hash(into hasher: inout Hasher) { hasher.combine(name) }

    /// Icons that show a direction are mirrored for languages that run from right to left.
    fileprivate var isMirrored: Bool { Self.mirrored.contains(name) }

    private static let mirrored: Set<String> = ["ArrowLeft", "ArrowRight", "ChevronLeft", "ChevronRight", "Undo2", "Redo2", "ListTree", "TextCursorInput", "LogOut", "ExternalLink"]
}

/// Draws an icon in the current foreground color.
struct IconView: View {
    let icon: AppIcon
    var size: CGFloat = 22
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    init(_ icon: AppIcon, size: CGFloat = 22) {
        self.icon = icon
        self.size = size
    }

    var body: some View {
        let side = size * min(scale, 1.5)
        IconShape(icon: icon)
            .stroke(style: StrokeStyle(lineWidth: side * 1.9 / 24, lineCap: .round, lineJoin: .round))
            .frame(width: side, height: side)
            .flipsForRightToLeftLayoutDirection(icon.isMirrored)
            .accessibilityHidden(true)
    }
}

private struct IconShape: Shape {
    let icon: AppIcon

    func path(in area: CGRect) -> Path { IconPaths.of(icon).applying(CGAffineTransform(scaleX: area.width / 24, y: area.height / 24)) }
}

/// The icons as images, for the bars of the system.
@MainActor
enum IconImages {
    private static var drawn: [String: UIImage] = [:]

    static func image(_ icon: AppIcon, size: CGFloat = 24) -> UIImage {
        let key = "\(icon.name) \(size)"
        if let known = drawn[key] { return known }
        let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { context in
            let scale = size / 24
            context.cgContext.scaleBy(x: scale, y: scale)
            context.cgContext.addPath(IconPaths.of(icon).cgPath)
            context.cgContext.setLineWidth(1.9)
            context.cgContext.setLineCap(.round)
            context.cgContext.setLineJoin(.round)
            context.cgContext.strokePath()
        }.withRenderingMode(.alwaysTemplate)
        drawn[key] = image
        return image
    }
}

extension Image {
    /// For places that only take images, for example tabs, menus and buttons in a bar.
    @MainActor
    init(icon: AppIcon, size: CGFloat = 22) { self.init(uiImage: IconImages.image(icon, size: size)) }
}

/// Reads the path of an icon once and keeps it.
private enum IconPaths {
    private static let known = Atomic<[String: Path]>([:])

    static func of(_ icon: AppIcon) -> Path {
        known.run {
            if let path = $0[icon.name] { return path }
            var reader = PathReader(icon.path)
            let path = reader.read()
            $0[icon.name] = path
            return path
        }
    }
}

/// Reads the path language of SVG: moves, lines, curves and arcs.
struct PathReader {
    private let signs: [UInt8]
    private var position = 0
    private var path = Path()
    private var point = CGPoint.zero
    private var start = CGPoint.zero
    private var control: CGPoint?

    init(_ text: String) { signs = Array(text.utf8) }

    mutating func read() -> Path {
        var command: UInt8 = 0
        while true {
            skipSpace()
            if position == signs.count { return path }
            if isLetter(signs[position]) {
                command = signs[position]
                position += 1
            } else if command == 77 {
                command = 76
            } else if command == 109 {
                command = 108
            }
            let before = position
            run(command)
            // A path that cannot be read must not keep the app busy for ever.
            if position == before && command != 90 && command != 122 { return path }
        }
    }

    private func isLetter(_ sign: UInt8) -> Bool { (65...90).contains(sign) || ((97...122).contains(sign) && sign != 101) }

    private mutating func run(_ command: UInt8) {
        let isRelative = command >= 97
        let base = isRelative ? point : .zero
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: base.x + x, y: base.y + y) }
        let previous = control
        control = nil
        switch command & 0xDF {
        case 77: // M
            point = at(number(), number())
            start = point
            path.move(to: point)
        case 76: // L
            point = at(number(), number())
            path.addLine(to: point)
        case 72: // H
            point.x = base.x + number()
            path.addLine(to: point)
        case 86: // V
            point.y = base.y + number()
            path.addLine(to: point)
        case 67: // C
            let first = at(number(), number()), second = at(number(), number())
            point = at(number(), number())
            path.addCurve(to: point, control1: first, control2: second)
            control = second
        case 83: // S
            let first = previous.map { CGPoint(x: 2 * point.x - $0.x, y: 2 * point.y - $0.y) } ?? point
            let second = at(number(), number())
            point = at(number(), number())
            path.addCurve(to: point, control1: first, control2: second)
            control = second
        case 81: // Q
            let middle = at(number(), number())
            point = at(number(), number())
            path.addQuadCurve(to: point, control: middle)
        case 65: // A
            let radius = CGSize(width: abs(number()), height: abs(number()))
            let angle = number() * .pi / 180
            let isLarge = flag(), isSweep = flag()
            let end = at(number(), number())
            addArc(to: end, radius, angle, isLarge, isSweep)
            point = end
        case 90: // Z
            path.closeSubpath()
            point = start
        default: position = signs.count
        }
    }

    private mutating func skipSpace() {
        while position < signs.count, signs[position] == 32 || signs[position] == 44 || signs[position] == 10 || signs[position] == 13 || signs[position] == 9 { position += 1 }
    }

    private mutating func flag() -> Bool {
        skipSpace()
        guard position < signs.count else { return false }
        position += 1
        return signs[position - 1] == 49
    }

    private mutating func number() -> CGFloat {
        skipSpace()
        let begin = position
        var hasPoint = false
        while position < signs.count {
            let sign = signs[position]
            if (48...57).contains(sign) || ((sign == 45 || sign == 43) && position == begin) {
                position += 1
            } else if sign == 46 && !hasPoint {
                hasPoint = true
                position += 1
            } else {
                break
            }
        }
        return CGFloat(Double(String(decoding: signs[begin..<position], as: UTF8.self)) ?? 0)
    }

    /// Changes an arc between two points into curves, as the SVG standard describes it.
    private mutating func addArc(to end: CGPoint, _ size: CGSize, _ angle: CGFloat, _ isLarge: Bool, _ isSweep: Bool) {
        if size.width == 0 || size.height == 0 || point == end {
            path.addLine(to: end)
            return
        }
        let cosine = cos(angle), sine = sin(angle)
        let dx = (point.x - end.x) / 2, dy = (point.y - end.y) / 2
        let x = cosine * dx + sine * dy, y = -sine * dx + cosine * dy
        var rx = size.width, ry = size.height
        let tooFar = x * x / (rx * rx) + y * y / (ry * ry)
        if tooFar > 1 {
            rx *= sqrt(tooFar)
            ry *= sqrt(tooFar)
        }
        let top = rx * rx * ry * ry - rx * rx * y * y - ry * ry * x * x
        let factor = sqrt(max(0, top / (rx * rx * y * y + ry * ry * x * x))) * (isLarge == isSweep ? -1 : 1)
        let cx = factor * rx * y / ry, cy = -factor * ry * x / rx
        let center = CGPoint(x: cosine * cx - sine * cy + (point.x + end.x) / 2, y: sine * cx + cosine * cy + (point.y + end.y) / 2)
        let first = atan2((y - cy) / ry, (x - cx) / rx)
        var turn = atan2((-y - cy) / ry, (-x - cx) / rx) - first
        if isSweep && turn < 0 { turn += 2 * .pi } else if !isSweep && turn > 0 { turn -= 2 * .pi }
        let parts = max(1, Int(ceil(abs(turn) / (.pi / 2) - 0.0001)))
        let step = turn / CGFloat(parts)
        let reach = 4 / 3 * tan(step / 4)
        func place(_ u: CGFloat, _ v: CGFloat) -> CGPoint { CGPoint(x: center.x + cosine * rx * u - sine * ry * v, y: center.y + sine * rx * u + cosine * ry * v) }
        for i in 0..<parts {
            let a = first + CGFloat(i) * step, b = a + step
            path.addCurve(to: place(cos(b), sin(b)), control1: place(cos(a) - reach * sin(a), sin(a) + reach * cos(a)), control2: place(cos(b) + reach * sin(b), sin(b) - reach * cos(b)))
        }
    }
}
