import SwiftUI
import AppKit

/// Decorative background styles. Each style draws an illustration at the bottom of
/// the sidebar and a banner at the top of the reader. "Classic" draws nothing.
enum ArtStyle: String, CaseIterable, Identifiable {
    case classic, prism, bauhaus, tide, midnight, blueprint, origami
    case mosaic, contour, memphis, dunes, halftone, terrazzo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classic: return "Classic"
        case .prism: return "Prism"
        case .bauhaus: return "Bauhaus"
        case .tide: return "Tide"
        case .midnight: return "Midnight"
        case .blueprint: return "Blueprint"
        case .origami: return "Origami"
        case .mosaic: return "Mosaic"
        case .contour: return "Contour"
        case .memphis: return "Memphis"
        case .dunes: return "Dunes"
        case .halftone: return "Halftone"
        case .terrazzo: return "Terrazzo"
        }
    }

    var subtitle: String {
        switch self {
        case .classic: return "Plain, no artwork"
        case .prism: return "Low-poly facets"
        case .bauhaus: return "Bold primary shapes"
        case .tide: return "Layered waves"
        case .midnight: return "Stars, dark mode"
        case .blueprint: return "Grid and cubes"
        case .origami: return "Folded paper"
        case .mosaic: return "Tiles and arcs"
        case .contour: return "Map contour lines"
        case .memphis: return "Playful 80s shapes"
        case .dunes: return "Hills and sun"
        case .halftone: return "Print dot fade"
        case .terrazzo: return "Stone chips"
        }
    }

    /// Colour theme picked automatically with the style (the user can change it after).
    var suggestedTheme: AppTheme {
        switch self {
        case .classic: return .aurora
        case .prism: return .indigo
        case .bauhaus: return .crimson
        case .tide: return .lagoon
        case .midnight: return .amber
        case .blueprint: return .cobalt
        case .origami: return .coral
        case .mosaic: return .ocean
        case .contour: return .forest
        case .memphis: return .berry
        case .dunes: return .sunset
        case .halftone: return .graphite
        case .terrazzo: return .coral
        }
    }

    var prefersDark: Bool { self == .midnight }
}

// MARK: - Colour helpers

extension Color {
    /// Blends this colour toward another (fraction 0 = self, 1 = other).
    func mixed(with other: Color, _ fraction: CGFloat) -> Color {
        let a = NSColor(self).usingColorSpace(.sRGB) ?? NSColor.gray
        let b = NSColor(other).usingColorSpace(.sRGB) ?? NSColor.gray
        return Color(nsColor: a.blended(withFraction: fraction, of: b) ?? a)
    }
}

/// Six shades from the theme, light to dark.
private func shades(_ theme: AppTheme) -> [Color] {
    let c = theme.colors
    return [c[2].mixed(with: .white, 0.55), c[2], c[1], c[0],
            c[0].mixed(with: .black, 0.3), c[0].mixed(with: .black, 0.55)]
}

private enum Fixed {
    static let bauhaus = [Color(hex: 0xE63946), Color(hex: 0x1D4E89), Color(hex: 0xF2B134), Color(hex: 0x1A1A1A), Color(hex: 0xFFFDF8)]
    static let origami = [Color(hex: 0xF2C2A8), Color(hex: 0xE9967A), Color(hex: 0xD9785A), Color(hex: 0xB9CCB5), Color(hex: 0x9DB39A), Color(hex: 0xCFDDCB)]
    static let memphis = [Color(hex: 0xFF6B9A), Color(hex: 0xFFD23F), Color(hex: 0x3BCEAC), Color(hex: 0x7B61FF), Color(hex: 0x1A1A2E)]
    static let terrazzo = [Color(hex: 0xE07A5F), Color(hex: 0x3D405B), Color(hex: 0x81B29A), Color(hex: 0xF2CC8F), Color(hex: 0xF4A261)]
    static let star = Color(hex: 0xFBCB6A)
    static let starLine = Color(hex: 0x3B4A7A)
    static let night = Color(hex: 0x121A36)
}

// MARK: - Drawing helpers

/// Maps unit coordinates (0…1) into a rectangle. Radii are given in units of the height.
private struct Pen {
    let ctx: GraphicsContext
    let rect: CGRect

    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
    }

    func poly(_ pts: [(CGFloat, CGFloat)], _ color: Color, _ opacity: Double = 1) {
        guard let first = pts.first else { return }
        var path = Path()
        path.move(to: p(first.0, first.1))
        for pt in pts.dropFirst() { path.addLine(to: p(pt.0, pt.1)) }
        path.closeSubpath()
        ctx.fill(path, with: .color(color.opacity(opacity)))
    }

    func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color, _ opacity: Double = 1) {
        let c = p(x, y)
        let rr = r * rect.height
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)), with: .color(color.opacity(opacity)))
    }

    func ring(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color, width: CGFloat = 1.2, dash: [CGFloat] = []) {
        let c = p(x, y)
        let rr = r * rect.height
        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                   with: .color(color), style: StrokeStyle(lineWidth: width, dash: dash))
    }

    /// Square whose side is measured in units of the height.
    func square(_ x: CGFloat, _ y: CGFloat, _ side: CGFloat, _ color: Color) {
        let o = p(x, y)
        let s = side * rect.height
        ctx.fill(Path(CGRect(x: o.x, y: o.y, width: s, height: s)), with: .color(color))
    }

    func halfCircle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color) {
        let c = p(x, y)
        var path = Path()
        Pen.arc(&path, center: c, radius: r * rect.height, from: 180, to: 360, start: true)
        path.closeSubpath()
        ctx.fill(path, with: .color(color))
    }

    func line(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), _ color: Color, width: CGFloat = 1, dash: [CGFloat] = []) {
        var path = Path()
        path.move(to: p(a.0, a.1))
        path.addLine(to: p(b.0, b.1))
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, dash: dash))
    }

    /// A band filled from a smooth wave down to the bottom edge.
    func wave(_ y: CGFloat, amp: CGFloat, phase: CGFloat, _ color: Color) {
        var path = Path()
        path.move(to: p(0, y))
        let steps = 40
        for i in 1...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let yy = y + amp * sin((t * 2.2 + phase) * .pi)
            path.addLine(to: p(t, yy))
        }
        path.addLine(to: p(1, 1.02))
        path.addLine(to: p(0, 1.02))
        path.closeSubpath()
        ctx.fill(path, with: .color(color))
    }

    /// Outline of an isometric cube; side measured in units of the height.
    func cube(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ color: Color, width: CGFloat = 1.3) {
        let c = p(x, y)
        let h = s * rect.height
        let dx = h * 0.87, dy = h * 0.5
        var path = Path()
        path.move(to: CGPoint(x: c.x - dx, y: c.y))
        path.addLine(to: CGPoint(x: c.x, y: c.y - dy))
        path.addLine(to: CGPoint(x: c.x + dx, y: c.y))
        path.addLine(to: CGPoint(x: c.x, y: c.y + dy))
        path.closeSubpath()
        path.move(to: CGPoint(x: c.x - dx, y: c.y))
        path.addLine(to: CGPoint(x: c.x - dx, y: c.y + h))
        path.addLine(to: CGPoint(x: c.x, y: c.y + dy + h))
        path.addLine(to: CGPoint(x: c.x + dx, y: c.y + h))
        path.addLine(to: CGPoint(x: c.x + dx, y: c.y))
        path.move(to: CGPoint(x: c.x, y: c.y + dy))
        path.addLine(to: CGPoint(x: c.x, y: c.y + dy + h))
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineJoin: .round))
    }

    /// Irregular closed rings, like map contours.
    func contours(_ x: CGFloat, _ y: CGFloat, count: Int, step: CGFloat, seed: CGFloat, _ color: Color) {
        let c = p(x, y)
        for k in 1...count {
            let base = CGFloat(k) * step * rect.height
            var path = Path()
            for i in 0...72 {
                let a = CGFloat(i) / 72 * 2 * .pi
                let r = base * (1 + 0.13 * sin(3 * a + seed + CGFloat(k) * 0.35) + 0.06 * sin(5 * a - seed))
                let pt = CGPoint(x: c.x + r * cos(a) * 1.25, y: c.y + r * sin(a))
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()
            ctx.stroke(path, with: .color(color.opacity(0.35 + 0.5 * Double(count - k) / Double(count))), lineWidth: 1.2)
        }
    }

    func grid(spacing: CGFloat, _ color: Color) {
        var path = Path()
        var x = rect.minX
        while x <= rect.maxX { path.move(to: CGPoint(x: x, y: rect.minY)); path.addLine(to: CGPoint(x: x, y: rect.maxY)); x += spacing }
        var y = rect.minY
        while y <= rect.maxY { path.move(to: CGPoint(x: rect.minX, y: y)); path.addLine(to: CGPoint(x: rect.maxX, y: y)); y += spacing }
        ctx.stroke(path, with: .color(color), lineWidth: 0.6)
    }

    func squiggle(_ x: CGFloat, _ y: CGFloat, length: CGFloat, _ color: Color, width: CGFloat = 4) {
        var path = Path()
        let start = p(x, y)
        let len = length * rect.width
        for i in 0...30 {
            let t = CGFloat(i) / 30
            let pt = CGPoint(x: start.x + t * len, y: start.y + 6 * sin(t * 4 * .pi))
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    /// Adds an arc point by point. Angles in degrees; 270 points up on screen.
    static func arc(_ path: inout Path, center: CGPoint, radius: CGFloat, from: CGFloat, to: CGFloat, start: Bool) {
        let steps = 32
        for i in 0...steps {
            let a = (from + (to - from) * CGFloat(i) / CGFloat(steps)) * .pi / 180
            let pt = CGPoint(x: center.x + radius * cos(a), y: center.y + radius * sin(a))
            if i == 0 && start { path.move(to: pt) } else { path.addLine(to: pt) }
        }
    }

    /// Deterministic pseudo-random number in 0…1.
    static func rnd(_ n: Int) -> CGFloat {
        let v = sin(CGFloat(n) * 12.9898 + 78.233) * 43758.5453
        return v - floor(v)
    }

    func chips(count: Int, palette: [Color], minSize: CGFloat, maxSize: CGFloat, seed: Int) {
        for i in 0..<count {
            let cx = rect.minX + Pen.rnd(seed + i * 3) * rect.width
            let cy = rect.minY + Pen.rnd(seed + i * 3 + 1) * rect.height
            let size = minSize + Pen.rnd(seed + i * 3 + 2) * (maxSize - minSize)
            let rot = Pen.rnd(seed + i * 7) * .pi
            var path = Path()
            let corners = 5
            for k in 0..<corners {
                let a = rot + CGFloat(k) / CGFloat(corners) * 2 * .pi
                let r = size * (0.55 + 0.45 * Pen.rnd(seed + i * 11 + k))
                let pt = CGPoint(x: cx + r * cos(a), y: cy + r * sin(a) * 0.8)
                if k == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()
            ctx.fill(path, with: .color(palette[i % palette.count]))
        }
    }

    func halftone(spacing: CGFloat, maxR: CGFloat, _ color: Color, fromLeft: Bool) {
        var y = rect.minY + spacing / 2
        while y < rect.maxY {
            var x = rect.minX + spacing / 2
            while x < rect.maxX {
                let tx = (x - rect.minX) / rect.width
                let ty = (y - rect.minY) / rect.height
                let t = fromLeft ? (1 - tx) * 0.6 + ty * 0.4 : tx * 0.6 + ty * 0.4
                let r = maxR * pow(max(0, min(1, t)), 1.6)
                if r > 0.4 {
                    ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(color))
                }
                x += spacing
            }
            y += spacing
        }
    }

    func mosaic(cell: CGFloat, palette: [Color], seed: Int, fadeTop: Bool) {
        let cols = Int(ceil(rect.width / cell))
        let rows = Int(ceil(rect.height / cell))
        for r in 0..<rows {
            for c in 0..<cols {
                let n = seed + r * 31 + c * 7
                let kind = Int(Pen.rnd(n) * 6)
                let color = palette[Int(Pen.rnd(n + 1) * CGFloat(palette.count)) % palette.count]
                let origin = CGPoint(x: rect.minX + CGFloat(c) * cell, y: rect.minY + CGFloat(r) * cell)
                let box = CGRect(origin: origin, size: CGSize(width: cell, height: cell))
                let alpha = fadeTop ? Double(r + 1) / Double(rows) : 1
                var path = Path()
                switch kind {
                case 0:
                    path.addEllipse(in: box.insetBy(dx: cell * 0.1, dy: cell * 0.1))
                case 1:
                    path.move(to: CGPoint(x: box.minX, y: box.maxY))
                    Pen.arc(&path, center: CGPoint(x: box.minX, y: box.maxY), radius: cell, from: 270, to: 360, start: false)
                    path.closeSubpath()
                case 2:
                    path.move(to: CGPoint(x: box.maxX, y: box.minY))
                    Pen.arc(&path, center: CGPoint(x: box.maxX, y: box.minY), radius: cell, from: 90, to: 180, start: false)
                    path.closeSubpath()
                case 3:
                    Pen.arc(&path, center: CGPoint(x: box.midX, y: box.midY), radius: cell / 2, from: 180, to: 360, start: true)
                    path.closeSubpath()
                case 4:
                    path.addRect(box.insetBy(dx: cell * 0.18, dy: cell * 0.18))
                default:
                    continue
                }
                ctx.fill(path, with: .color(color.opacity(alpha)))
            }
        }
    }
}

// MARK: - Sidebar artwork

/// Illustration that sits behind the bottom of the sidebar.
struct SidebarArt: View {
    let style: ArtStyle
    let theme: AppTheme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if style == .classic {
            EmptyView()
        } else {
            ZStack(alignment: .bottom) {
                if style == .blueprint || style == .halftone || style == .terrazzo {
                    // Patterns that cover the whole sidebar faintly.
                    Canvas { ctx, size in
                        let pen = Pen(ctx: ctx, rect: CGRect(origin: .zero, size: size))
                        let s = shades(theme)
                        switch style {
                        case .blueprint: pen.grid(spacing: 18, s[3].opacity(scheme == .dark ? 0.16 : 0.10))
                        case .terrazzo: pen.chips(count: 60, palette: Fixed.terrazzo.map { $0.opacity(0.18) }, minSize: 2, maxSize: 5, seed: 3)
                        default: break
                        }
                    }
                }
                Canvas { ctx, size in
                    drawSidebar(style, Pen(ctx: ctx, rect: CGRect(origin: .zero, size: size)))
                }
                .frame(height: 230)
                .mask(LinearGradient(colors: [.clear, .black.opacity(0.8), .black], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.55)))
                .opacity(scheme == .dark ? 0.42 : 0.34)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func drawSidebar(_ style: ArtStyle, _ pen: Pen) {
        let s = shades(theme)
        let ink = scheme == .dark ? Color(hex: 0xE8E2D4) : Color(hex: 0x1A1A1A)
        switch style {
        case .classic:
            break
        case .prism:
            pen.poly([(0, 0.27), (0.51, 0.52), (0, 1)], s[3])
            pen.poly([(0.51, 0.52), (1, 0.21), (1, 1), (0, 1)], s[4])
            pen.poly([(0.51, 0.52), (1, 0.21), (0.76, 0)], s[2])
            pen.poly([(0, 0.27), (0.76, 0), (0.51, 0.52)], s[3], 0.7)
            pen.poly([(0.25, 0.7), (1, 1), (0.17, 1)], s[1], 0.6)
            pen.poly([(0.51, 0.52), (1, 0.62), (0.85, 1)], s[5], 0.6)
        case .bauhaus:
            let f = Fixed.bauhaus
            pen.circle(0.25, 0.72, 0.3, f[0])
            pen.square(0.55, 0.42, 0.4, f[1])
            pen.halfCircle(0.75, 1.0, 0.27, f[2])
            pen.line((0, 0.33), (1, 0.33), ink, width: 3)
            pen.circle(0.83, 0.22, 0.05, ink)
        case .tide:
            pen.wave(0.25, amp: 0.05, phase: 0.1, s[4])
            pen.wave(0.45, amp: 0.05, phase: 0.6, s[3])
            pen.wave(0.65, amp: 0.05, phase: 1.1, s[2])
            pen.wave(0.84, amp: 0.04, phase: 1.6, s[0])
        case .midnight:
            let pts: [(CGFloat, CGFloat)] = [(0.13, 0.27), (0.38, 0.39), (0.64, 0.3), (0.85, 0.52), (0.47, 0.67), (0.21, 0.82)]
            let links = [(0, 1), (1, 2), (2, 3), (1, 4), (4, 3), (4, 5)]
            for (a, b) in links { pen.line(pts[a], pts[b], Fixed.starLine.mixed(with: .white, 0.25), width: 1) }
            for (i, pt) in pts.enumerated() { pen.circle(pt.0, pt.1, i % 2 == 0 ? 0.012 : 0.016, Fixed.star) }
            for i in 0..<14 { pen.circle(Pen.rnd(i), Pen.rnd(i + 40), 0.004, .white, 0.6) }
        case .blueprint:
            let line = scheme == .dark ? s[1] : s[4]
            pen.cube(0.5, 0.3, 0.2, line)
            pen.cube(0.74, 0.58, 0.16, line)
            pen.cube(0.22, 0.62, 0.12, line)
            pen.line((0.25, 0.95), (0.93, 0.95), line, width: 1, dash: [3, 4])
        case .origami:
            let f = Fixed.origami
            pen.poly([(0, 0.33), (0.38, 0), (0.38, 0.67)], f[1])
            pen.poly([(0.38, 0), (0.38, 0.67), (0.72, 0.42)], f[2])
            pen.poly([(0.38, 0.67), (0.72, 0.42), (1, 0.75), (1, 1), (0.25, 1)], f[4])
            pen.poly([(0.72, 0.42), (1, 0.17), (1, 0.75)], f[3])
            pen.poly([(0, 0.33), (0.38, 0.67), (0.25, 1), (0, 1)], f[0])
        case .mosaic:
            pen.mosaic(cell: pen.rect.width / 6, palette: [s[1], s[2], s[3], s[4]], seed: 5, fadeTop: true)
        case .contour:
            pen.contours(0.72, 0.78, count: 8, step: 0.075, seed: 1, s[3])
            pen.contours(0.12, 0.38, count: 4, step: 0.06, seed: 4, s[2])
        case .memphis:
            let f = Fixed.memphis
            pen.halfCircle(0.78, 1.0, 0.26, f[2])
            pen.circle(0.22, 0.78, 0.13, f[0])
            pen.poly([(0.5, 0.42), (0.68, 0.72), (0.32, 0.72)], f[1])
            pen.squiggle(0.08, 0.32, length: 0.45, f[3])
            pen.squiggle(0.5, 0.92, length: 0.3, ink, width: 3)
            for i in 0..<4 { for j in 0..<3 { pen.circle(0.72 + CGFloat(i) * 0.05, 0.3 + CGFloat(j) * 0.06, 0.008, ink) } }
        case .dunes:
            pen.circle(0.7, 0.3, 0.12, s[0])
            pen.wave(0.5, amp: 0.08, phase: 0.2, s[2])
            pen.wave(0.68, amp: 0.07, phase: 1.0, s[3])
            pen.wave(0.86, amp: 0.05, phase: 1.7, s[5])
        case .halftone:
            pen.halftone(spacing: 9, maxR: 4, s[3], fromLeft: false)
        case .terrazzo:
            pen.chips(count: 26, palette: Fixed.terrazzo, minSize: 4, maxSize: 11, seed: 9)
        }
    }
}

// MARK: - Banner artwork

/// Wide illustration used at the top of the reader and in the style picker.
struct BannerArt: View {
    let style: ArtStyle
    let theme: AppTheme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { ctx, size in
            draw(Pen(ctx: ctx, rect: CGRect(origin: .zero, size: size)))
        }
        .overlay(dims ? Color.black.opacity(0.22) : Color.clear)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Light banners are toned down a little in dark mode.
    private var dims: Bool { scheme == .dark && style != .midnight && style != .blueprint && style != .classic }

    private func fillBackground(_ pen: Pen, _ color: Color) {
        pen.ctx.fill(Path(pen.rect), with: .color(color))
    }

    private func draw(_ pen: Pen) {
        let s = shades(theme)
        switch style {
        case .classic:
            fillBackground(pen, s[0].opacity(0.35))
        case .prism:
            fillBackground(pen, s[0])
            pen.poly([(0, 0), (0.23, 0), (0.1, 1), (0, 1)], s[0])
            pen.poly([(0.23, 0), (0.49, 0), (0.33, 1), (0.1, 1)], s[1])
            pen.poly([(0.49, 0), (0.68, 0.47), (0.33, 1)], s[2])
            pen.poly([(0.49, 0), (0.77, 0), (0.68, 0.47)], s[3])
            pen.poly([(0.77, 0), (1, 0), (1, 0.6), (0.68, 0.47)], s[4])
            pen.poly([(0.68, 0.47), (1, 0.6), (1, 1), (0.54, 1)], s[5])
            pen.poly([(0.33, 1), (0.68, 0.47), (0.54, 1)], s[3], 0.8)
        case .bauhaus:
            let f = Fixed.bauhaus
            fillBackground(pen, f[2])
            pen.circle(0.15, 1.0, 0.73, f[0])
            pen.square(0.37, -0.13, 0.87, f[1])
            pen.halfCircle(0.8, 1.0, 0.6, f[3])
            pen.circle(0.85, 0.27, 0.15, f[4])
            pen.line((0.59, 0.73), (1, 0.73), f[3], width: 3)
        case .tide:
            fillBackground(pen, s[0].mixed(with: .white, 0.6))
            pen.circle(0.85, 0.25, 0.13, .white, 0.8)
            pen.wave(0.4, amp: 0.1, phase: 0.0, s[0])
            pen.wave(0.57, amp: 0.09, phase: 0.5, s[2])
            pen.wave(0.73, amp: 0.08, phase: 1.0, s[3])
            pen.wave(0.88, amp: 0.06, phase: 1.5, s[5])
        case .midnight:
            fillBackground(pen, Fixed.night)
            let pts: [(CGFloat, CGFloat)] = [(0.1, 0.67), (0.23, 0.4), (0.37, 0.53), (0.49, 0.2), (0.46, 0.83),
                                              (0.68, 0.27), (0.8, 0.6), (0.93, 0.4), (0.85, 0.87)]
            let links = [(0, 1), (1, 2), (2, 3), (2, 4), (5, 6), (6, 7), (6, 8)]
            for (a, b) in links { pen.line(pts[a], pts[b], Fixed.starLine, width: 1) }
            for (i, pt) in pts.enumerated() { pen.circle(pt.0, pt.1, i % 3 == 0 ? 0.03 : 0.022, Fixed.star) }
            for i in 0..<24 { pen.circle(Pen.rnd(i + 3), Pen.rnd(i + 70), 0.008, .white, 0.55) }
            pen.circle(0.59, 0.4, 0.13, Color(hex: 0xE6E9F5), 0.9)
            pen.circle(0.603, 0.35, 0.115, Fixed.night)
        case .blueprint:
            fillBackground(pen, s[4])
            pen.grid(spacing: 16, .white.opacity(0.1))
            pen.cube(0.7, 0.33, 0.33, .white.opacity(0.85))
            pen.cube(0.85, 0.6, 0.2, .white.opacity(0.85))
            pen.cube(0.89, 0.2, 0.12, .white.opacity(0.85))
            pen.ring(0.7, 0.5, 0.41, .white.opacity(0.4), width: 1, dash: [3, 4])
            pen.line((0.49, 0.5), (1, 0.5), .white.opacity(0.4), width: 1, dash: [3, 4])
        case .origami:
            let f = Fixed.origami
            fillBackground(pen, Color(hex: 0xF6EDDF))
            pen.poly([(0, 1), (0, 0.47), (0.18, 1)], f[0])
            pen.poly([(0, 0.47), (0.18, 1), (0.24, 0.27)], f[1])
            pen.poly([(0.24, 0.27), (0.18, 1), (0.42, 1)], f[2])
            pen.poly([(0.62, 1), (0.75, 0.2), (0.85, 1)], f[3])
            pen.poly([(0.75, 0.2), (0.85, 1), (1, 0.6), (1, 1)], f[4])
            pen.poly([(0.75, 0.2), (1, 0), (1, 0.6)], f[5])
            pen.poly([(0.49, 0.4), (0.54, 0.2), (0.57, 0.47)], f[1])
            pen.poly([(0.54, 0.2), (0.57, 0.47), (0.6, 0.3)], f[2])
        case .mosaic:
            fillBackground(pen, s[0].mixed(with: .white, 0.5))
            pen.mosaic(cell: pen.rect.height / 2, palette: [s[1], s[2], s[3], s[4], s[5]], seed: 11, fadeTop: false)
        case .contour:
            fillBackground(pen, s[0].mixed(with: .white, 0.7))
            pen.contours(0.78, 0.65, count: 9, step: 0.11, seed: 2, s[3])
            pen.contours(0.18, 0.25, count: 5, step: 0.09, seed: 5, s[2])
        case .memphis:
            let f = Fixed.memphis
            fillBackground(pen, Color(hex: 0xFFF4E6))
            pen.circle(0.12, 0.8, 0.45, f[0])
            pen.poly([(0.3, 0.15), (0.4, 0.75), (0.2, 0.75)], f[1])
            pen.halfCircle(0.62, 1.0, 0.5, f[2])
            pen.squiggle(0.42, 0.25, length: 0.2, f[3])
            pen.squiggle(0.78, 0.7, length: 0.18, f[4], width: 3)
            pen.square(0.85, 0.12, 0.3, f[3])
            for i in 0..<6 { for j in 0..<3 { pen.circle(0.47 + CGFloat(i) * 0.02, 0.6 + CGFloat(j) * 0.12, 0.02, f[4]) } }
        case .dunes:
            fillBackground(pen, s[0].mixed(with: .white, 0.65))
            pen.circle(0.78, 0.38, 0.25, s[0].mixed(with: .white, 0.2))
            pen.wave(0.45, amp: 0.12, phase: 0.3, s[1])
            pen.wave(0.65, amp: 0.1, phase: 1.1, s[3])
            pen.wave(0.84, amp: 0.07, phase: 1.8, s[5])
        case .halftone:
            fillBackground(pen, s[0].mixed(with: .white, 0.75))
            pen.halftone(spacing: 10, maxR: 4.6, s[3], fromLeft: false)
        case .terrazzo:
            fillBackground(pen, Color(hex: 0xF7F3EE))
            pen.chips(count: 70, palette: Fixed.terrazzo, minSize: 3, maxSize: 10, seed: 21)
        }
    }
}

// MARK: - Style picker tile

struct StyleTile: View {
    let style: ArtStyle
    let theme: AppTheme
    let selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            BannerArt(style: style, theme: theme)
                .frame(height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white, theme.accent)
                            .padding(5)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(selected ? theme.accent : Color.primary.opacity(0.08), lineWidth: selected ? 2.5 : 1))
            Text(style.title).font(.caption.weight(.semibold))
            Text(style.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .contentShape(Rectangle())
    }
}
