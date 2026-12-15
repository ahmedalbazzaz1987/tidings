import SwiftUI
import AppKit

// MARK: - Design tokens

/// Colours and sizes for the 1.4 look: floating rounded panels over a backdrop,
/// quiet borders, monospaced labels and numbers.
enum DS {
    static let gap: CGFloat = 12
    static let radius: CGFloat = 22

    /// Panel glass tint (drawn over a blur).
    static func panel(_ s: ColorScheme) -> Color { s == .dark ? Color(hex: 0x0E1118) : Color.white }
    /// Hairline around floating panels.
    static func edge(_ s: ColorScheme) -> Color { s == .dark ? Color.white.opacity(0.10) : Color.white.opacity(0.85) }
    /// Inner rows / cards inside a panel.
    static func card(_ s: ColorScheme) -> Color { s == .dark ? Color.white.opacity(0.05) : Color.white.opacity(0.72) }
    static func cardEdge(_ s: ColorScheme) -> Color { s == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.95) }
    /// Dividers.
    static func border(_ s: ColorScheme) -> Color { s == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07) }
    static func hover(_ s: ColorScheme) -> Color { s == .dark ? Color.white.opacity(0.05) : Color.white.opacity(0.55) }
    static func selected(_ s: ColorScheme) -> Color { s == .dark ? Color.white.opacity(0.09) : Color.white.opacity(0.92) }
    static func track(_ s: ColorScheme) -> Color { s == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.07) }
    /// Ink used for the strongest selection (dark tile in Light mode).
    static let ink = Color(hex: 0x141B26)
    /// Main action colour: ink in Light mode, the theme accent in Dark mode.
    static func primary(_ s: ColorScheme) -> Color { s == .dark ? Preferences.shared.theme.accent : ink }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight).monospacedDigit()
    }
}

// MARK: - Panel

/// A floating glass panel: frosted (or solid), rounded, hairline edge and soft shadow.
struct PanelModifier: ViewModifier {
    @ObservedObject private var prefs = Preferences.shared
    @Environment(\.colorScheme) private var scheme
    var radius: CGFloat = DS.radius
    var fill = true

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .frame(maxWidth: fill ? .infinity : nil, maxHeight: fill ? .infinity : nil)
            .background {
                ZStack {
                    if prefs.glassPanels { Rectangle().fill(.ultraThinMaterial) }
                    DS.panel(scheme).opacity(prefs.glassPanels ? (scheme == .dark ? 0.62 : 0.50) : (scheme == .dark ? 1 : 0.96))
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(DS.edge(scheme), lineWidth: 1))
            .shadow(color: scheme == .dark ? .black.opacity(0.45) : Color(hex: 0x28405A).opacity(0.13), radius: 22, y: 10)
    }
}

/// A card inside a panel.
struct CardModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var radius: CGFloat = 16
    var padding: CGFloat = 14

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .padding(padding)
            .background(shape.fill(DS.card(scheme)))
            .overlay(shape.strokeBorder(DS.cardEdge(scheme), lineWidth: 1))
    }
}

extension View {
    func panel(radius: CGFloat = DS.radius, fill: Bool = true) -> some View { modifier(PanelModifier(radius: radius, fill: fill)) }
    func card(radius: CGFloat = 16, padding: CGFloat = 14) -> some View { modifier(CardModifier(radius: radius, padding: padding)) }
}

// MARK: - Small pieces

/// Small uppercase monospaced label, e.g. "NAVIGATION".
struct MonoLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.5)
            .foregroundStyle(.secondary)
    }
}

/// A count in a small pill.
struct CountPill: View {
    let count: Int
    var highlighted = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text("\(count)")
            .font(DS.mono(10.5, .semibold))
            .foregroundStyle(highlighted ? Color.white : Color.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(highlighted ? DS.primary(scheme) : DS.track(scheme))
            }
    }
}

/// Square icon button that highlights under the pointer.
struct ToolButton: View {
    let symbol: String
    let help: String
    var size: CGFloat = 30
    var active = false
    let action: () -> Void
    @ViewState private var hover = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(hover || active ? DS.selected(scheme) : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(hover || active ? Color.primary : Color.secondary)
        .help(help)
        .onHover { hover = $0 }
    }
}

/// A row of pill-shaped choices inside one capsule (like a segmented control).
struct PillPicker<T: Hashable>: View {
    let items: [(T, String)]
    @Binding var selection: T
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.0) { item in
                let on = item.0 == selection
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { selection = item.0 }
                } label: {
                    Text(item.1)
                        .font(.system(size: 12, weight: on ? .semibold : .medium))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(scheme == .dark ? Color.white.opacity(0.12) : Color.white)
                                    .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.08), radius: 2, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(on ? Color.primary : Color.secondary)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
    }
}

/// Lets the window be dragged (and zoomed with a double-click) from empty header areas.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                window?.performZoom(nil)
            } else {
                window?.performDrag(with: event)
            }
        }
    }

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}
}

/// Shows the sidebar button (and leaves room for the window buttons) when the sidebar is hidden.
struct SidebarRevealButton: View {
    @AppStorage("sidebarVisible") private var sidebarVisible = true

    var body: some View {
        if !sidebarVisible {
            ToolButton(symbol: "sidebar.left", help: "Show Mailboxes (⌃⌘S)") {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { sidebarVisible = true }
            }
        }
    }
}

// MARK: - Dot-matrix numbers

/// Numbers drawn as dots, like an LED display.
struct DotMatrixText: View {
    let text: String
    var dot: CGFloat = 5
    var spacing: CGFloat = 2
    var color: Color = .primary

    private static let glyphs: [Character: [String]] = [
        "0": ["01110", "10001", "10011", "10101", "11001", "10001", "01110"],
        "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
        "2": ["01110", "10001", "00001", "00010", "00100", "01000", "11111"],
        "3": ["11111", "00010", "00100", "00010", "00001", "10001", "01110"],
        "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
        "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
        "6": ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
        "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
        "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
        "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
        "$": ["00100", "01111", "10100", "01110", "00101", "11110", "00100"],
        ":": ["0", "1", "0", "0", "0", "1", "0"],
        ".": ["0", "0", "0", "0", "0", "0", "1"],
        "-": ["000", "000", "000", "111", "000", "000", "000"],
        "k": ["1000", "1000", "1001", "1010", "1100", "1010", "1001"],
        " ": ["00", "00", "00", "00", "00", "00", "00"],
    ]

    private var columns: Int {
        text.reduce(0) { $0 + (DotMatrixText.glyphs[$1]?.first?.count ?? 5) + 1 } - 1
    }

    var body: some View {
        let step = dot + spacing
        Canvas { ctx, _ in
            var x: CGFloat = 0
            for ch in text {
                let g = DotMatrixText.glyphs[ch] ?? DotMatrixText.glyphs[" "]!
                for (row, line) in g.enumerated() {
                    for (col, bit) in line.enumerated() where bit == "1" {
                        let r = CGRect(x: x + CGFloat(col) * step, y: CGFloat(row) * step, width: dot, height: dot)
                        ctx.fill(Path(ellipseIn: r), with: .color(color))
                    }
                }
                x += CGFloat((g.first?.count ?? 5) + 1) * step
            }
        }
        .frame(width: max(1, CGFloat(columns) * step - spacing), height: 7 * step - spacing)
        .accessibilityLabel(text)
    }
}

// MARK: - Backdrops

/// The choices for the window background.
struct BackdropOption: Identifiable, Hashable {
    let id: String
    let title: String

    static let scenes: [BackdropOption] = [
        .init(id: "alpine", title: "Alpine"),
        .init(id: "plain", title: "Plain"),
    ]

    static var all: [BackdropOption] {
        scenes + ArtStyle.allCases.filter { $0 != .classic }.map { .init(id: "art.\($0.rawValue)", title: $0.title) }
    }

    static var photoURL: URL { AppPaths.support.appendingPathComponent("backdrop-photo") }

    /// Backgrounds from the first 1.4 preview that were removed.
    static let retired: Set<String> = ["dunes", "dusk", "aurora", "wheat", "nebula", "graphite"]
}

/// Draws the selected backdrop behind the panels.
struct BackdropView: View {
    let id: String
    let theme: AppTheme
    var dimInDark = true
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var prefs = Preferences.shared

    var body: some View {
        ZStack {
            scene
            if dimInDark && scheme == .dark && id != "alpine" && id != "plain" { Color.black.opacity(0.25) }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var scene: some View {
        switch id {
        case "alpine": AlpineScene(night: scheme == .dark).drawingGroup()
        case "photo": PhotoScene(blur: prefs.photoBlur)
        case let s where s.hasPrefix("art."):
            BannerArt(style: ArtStyle(rawValue: String(s.dropFirst(4))) ?? .prism, theme: theme)
        default:
            LinearGradient(colors: scheme == .dark ? [Color(hex: 0x0B0E14), Color(hex: 0x161B24)] : [Color(hex: 0xDCE4EB), Color(hex: 0xF0F3F6)],
                           startPoint: .top, endPoint: .bottom)
        }
    }
}

/// Misty mountains over a lake by day; the same valley under the moon at night.
private struct AlpineScene: View {
    let night: Bool

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            func pts(_ ys: [CGFloat]) -> [CGPoint] {
                ys.enumerated().map { CGPoint(x: CGFloat($0.offset) / CGFloat(ys.count - 1) * w, y: $0.element * h) }
            }
            func ridge(_ ys: [CGFloat], _ color: Color) {
                var p = Path()
                let list = pts(ys)
                p.move(to: CGPoint(x: 0, y: h))
                for pt in list { p.addLine(to: pt) }
                p.addLine(to: CGPoint(x: w, y: h))
                p.closeSubpath()
                ctx.fill(p, with: .color(color))
            }
            let far: [CGFloat] = [0.58, 0.48, 0.52, 0.39, 0.47, 0.36, 0.46, 0.38, 0.48, 0.37, 0.47, 0.41, 0.46]
            let near: [CGFloat] = [0.68, 0.56, 0.63, 0.52, 0.62, 0.53, 0.65, 0.56, 0.66, 0.57, 0.65]
            let lakeTop = h * 0.78

            if night {
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                    Gradient(colors: [Color(hex: 0x04060B), Color(hex: 0x0D1320), Color(hex: 0x161E2C)]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: lakeTop)))
                for i in 0..<90 {
                    let r = 0.5 + Pen0.rnd(i + 500) * 1.1
                    let c = CGPoint(x: Pen0.rnd(i) * w, y: Pen0.rnd(i + 200) * h * 0.45)
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                             with: .color(.white.opacity(0.35 + 0.5 * Double(Pen0.rnd(i + 900)))))
                }
                let moon = CGPoint(x: w * 0.74, y: h * 0.2), mr = h * 0.022
                ctx.fill(Path(ellipseIn: CGRect(x: moon.x - mr * 4, y: moon.y - mr * 4, width: mr * 8, height: mr * 8)),
                         with: .radialGradient(Gradient(colors: [Color(hex: 0xF2EBD6).opacity(0.18), .clear]), center: moon, startRadius: 0, endRadius: mr * 4))
                ctx.fill(Path(ellipseIn: CGRect(x: moon.x - mr, y: moon.y - mr, width: mr * 2, height: mr * 2)), with: .color(Color(hex: 0xF2EBD6)))
                ctx.fill(Path(ellipseIn: CGRect(x: moon.x - mr + mr * 0.45, y: moon.y - mr - mr * 0.3, width: mr * 1.9, height: mr * 1.9)), with: .color(Color(hex: 0x0B111C)))
                ridge(far, Color(hex: 0x1A2230))
                ridge(near, Color(hex: 0x10161F))
                ctx.fill(Path(CGRect(x: 0, y: lakeTop, width: w, height: h - lakeTop)), with: .linearGradient(
                    Gradient(colors: [Color(hex: 0x0B111B), Color(hex: 0x05080D)]),
                    startPoint: CGPoint(x: 0, y: lakeTop), endPoint: CGPoint(x: 0, y: h)))
                for i in 0..<7 {
                    let y = lakeTop + CGFloat(i + 1) * 9
                    let len = w * (0.08 - CGFloat(i) * 0.008)
                    ctx.fill(Path(roundedRect: CGRect(x: moon.x - len / 2, y: y, width: len, height: 2), cornerRadius: 1),
                             with: .color(Color(hex: 0xF2EBD6).opacity(0.22 - Double(i) * 0.025)))
                }
            } else {
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                    Gradient(colors: [Color(hex: 0xC6D4E0), Color(hex: 0xE6ECF1), Color(hex: 0xEEF2F5)]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: lakeTop)))
                ridge(far, Color(hex: 0xB2C2D0).opacity(0.85))
                ctx.fill(Path(CGRect(x: 0, y: h * 0.44, width: w, height: h * 0.26)), with: .linearGradient(
                    Gradient(colors: [.white.opacity(0), .white.opacity(0.7), .white.opacity(0)]),
                    startPoint: CGPoint(x: 0, y: h * 0.44), endPoint: CGPoint(x: 0, y: h * 0.70)))
                ridge(near, Color(hex: 0x96A9BA).opacity(0.9))
                ctx.fill(Path(CGRect(x: 0, y: lakeTop, width: w, height: h - lakeTop)), with: .linearGradient(
                    Gradient(colors: [Color(hex: 0xC1CFDA), Color(hex: 0xA8BACA)]),
                    startPoint: CGPoint(x: 0, y: lakeTop), endPoint: CGPoint(x: 0, y: h)))
                for i in 0..<6 {
                    let y = lakeTop + h * (0.03 + 0.035 * CGFloat(i))
                    ctx.fill(Path(CGRect(x: Pen0.rnd(i + 40) * w * 0.7, y: y, width: w * (0.12 + Pen0.rnd(i + 60) * 0.18), height: 1.5)),
                             with: .color(.white.opacity(0.45)))
                }
            }
            // pine trees at the water's edge
            let treeColor = night ? Color(hex: 0x070B11) : Color(hex: 0x6E8396).opacity(0.75)
            for i in 0..<9 {
                let x = w * (0.82 + CGFloat(i) * 0.022)
                let th = h * (0.06 + Pen0.rnd(i + 70) * 0.05)
                var p = Path()
                p.move(to: CGPoint(x: x, y: lakeTop - th))
                p.addLine(to: CGPoint(x: x + th * 0.28, y: lakeTop))
                p.addLine(to: CGPoint(x: x - th * 0.28, y: lakeTop))
                p.closeSubpath()
                ctx.fill(p, with: .color(treeColor))
            }
        }
    }
}

/// A photo the user picked in Settings.
private struct PhotoScene: View {
    let blur: Double
    private static var cache: (Date, NSImage)?

    private var image: NSImage? {
        let url = BackdropOption.photoURL
        guard let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else { return nil }
        if let c = PhotoScene.cache, c.0 == date { return c.1 }
        guard let img = NSImage(contentsOf: url) else { return nil }
        PhotoScene.cache = (date, img)
        return img
    }

    var body: some View {
        GeometryReader { g in
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: g.size.width, height: g.size.height)
                    .clipped()
                    .blur(radius: CGFloat(blur))
            } else {
                LinearGradient(colors: [Color(hex: 0x6B7280), Color(hex: 0x374151)], startPoint: .top, endPoint: .bottom)
            }
        }
    }
}

/// Deterministic pseudo-random numbers for the scenes.
enum Pen0 {
    static func rnd(_ n: Int) -> CGFloat {
        let v = sin(CGFloat(n) * 12.9898 + 78.233) * 43758.5453
        return v - floor(v)
    }
}

// MARK: - Identity pieces

/// A sender's initial in a soft-tinted rounded square.
struct Monogram: View {
    let address: MailAddress
    var size: CGFloat = 36
    @Environment(\.colorScheme) private var scheme

    private static let light: [(UInt32, UInt32)] = [
        (0xDCE8FB, 0x2453B8), (0xF9E0EB, 0xA3245F), (0xDCF3E8, 0x17744A), (0xFBEFD5, 0x8A5A06),
        (0xE9E3FB, 0x5B3FB5), (0xFDE2E2, 0xB42318), (0xD8F1F4, 0x0E6E78), (0xEDE9E3, 0x5C4F3D),
    ]
    private static let dark: [(UInt32, UInt32)] = [
        (0x93C5FD, 0x93C5FD), (0xF9A8D4, 0xF9A8D4), (0x6EE7B7, 0x6EE7B7), (0xFCD34D, 0xFCD34D),
        (0xC4B5FD, 0xC4B5FD), (0xFCA5A5, 0xFCA5A5), (0x67E8F9, 0x67E8F9), (0xD6CFC4, 0xD6CFC4),
    ]

    private var index: Int {
        var h: UInt64 = 5381
        for b in address.email.lowercased().utf8 { h = (h &* 33) &+ UInt64(b) }
        return Int(h % 8)
    }

    var body: some View {
        let pair = scheme == .dark ? Monogram.dark[index] : Monogram.light[index]
        let bg = scheme == .dark ? Color(hex: pair.0).opacity(0.16) : Color(hex: pair.0)
        RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
            .fill(bg)
            .overlay(Text(address.initials.prefix(1))
                .font(.system(size: size * 0.40, weight: .semibold))
                .foregroundStyle(Color(hex: pair.1)))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Folder icon: a thin line symbol in a small glass tile, tinted by folder type.
struct FolderGlyph: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 28
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
            .fill(DS.card(scheme))
            .overlay(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).strokeBorder(DS.cardEdge(scheme)))
            .overlay(Image(systemName: symbol)
                .font(.system(size: size * 0.48, weight: .regular))
                .foregroundStyle(tint))
            .frame(width: size, height: size)
    }
}

/// A small coloured label on a message: BILL, NEW, SALE, UPDATE, SUSPICIOUS.
struct SmartTag: View {
    let text: String
    let color: Color
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .bold))
            .tracking(0.5)
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .frame(height: 17)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(color.opacity(scheme == .dark ? 0.18 : 0.13)))
    }
}

/// A live analog clock face.
struct AnalogClock: View {
    var size: CGFloat = 124
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            Canvas { g, sz in
                let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
                let r = min(sz.width, sz.height) / 2
                let ink = scheme == .dark ? Color.white : DS.ink
                g.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                       with: .color(scheme == .dark ? Color.white.opacity(0.05) : Color.white.opacity(0.8)))
                for i in 0..<60 {
                    let a = CGFloat(i) / 60 * 2 * .pi
                    let big = i % 5 == 0
                    let r1 = r * (big ? 0.78 : 0.85), r2 = r * 0.92
                    var p = Path()
                    p.move(to: CGPoint(x: c.x + r1 * sin(a), y: c.y - r1 * cos(a)))
                    p.addLine(to: CGPoint(x: c.x + r2 * sin(a), y: c.y - r2 * cos(a)))
                    g.stroke(p, with: .color(ink.opacity(big ? 0.8 : 0.28)), style: StrokeStyle(lineWidth: big ? 2 : 1, lineCap: .round))
                }
                let comps = Calendar.current.dateComponents([.hour, .minute, .second], from: ctx.date)
                let sec = CGFloat(comps.second ?? 0), mins = CGFloat(comps.minute ?? 0) + sec / 60
                let hr = CGFloat((comps.hour ?? 0) % 12) + mins / 60
                func hand(_ frac: CGFloat, _ len: CGFloat, _ width: CGFloat, _ color: Color) {
                    let a = frac * 2 * .pi
                    var p = Path()
                    p.move(to: c)
                    p.addLine(to: CGPoint(x: c.x + r * len * sin(a), y: c.y - r * len * cos(a)))
                    g.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
                }
                hand(hr / 12, 0.5, 4, ink)
                hand(mins / 60, 0.72, 2.5, ink)
                hand(sec / 60, 0.8, 1, Preferences.shared.theme.accent)
                g.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(ink))
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(Date().formatted(date: .omitted, time: .shortened))
    }
}
