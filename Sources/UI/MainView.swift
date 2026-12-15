import SwiftUI
import AppKit

struct MainView: View {
    @EnvironmentObject var store: MailStore
    @EnvironmentObject var prefs: Preferences
    @AppStorage("sidebarVisible") private var sidebarVisible = true
    @AppStorage("listWidth") private var listWidth: Double = 380

    var body: some View {
        ZStack {
            BackdropView(id: prefs.backdrop, theme: prefs.theme)
                .ignoresSafeArea()
            if store.accounts.isEmpty {
                WelcomeView()
            } else {
                workspace
            }
            if store.showPalette {
                CommandPalette()
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .tint(prefs.theme.accent)
        .onChange(of: prefs.appearance) { _ in prefs.applyAppearance() }
        .sheet(isPresented: $store.showAddAccount) { AddAccountView() }
        .overlay(alignment: .bottom) { ToastView() }
        .background(WindowReader { MainView.configure($0) }.frame(width: 0, height: 0))
    }

    private var workspace: some View {
        HStack(spacing: DS.gap) {
            RailView()
                .padding(.top, 30)   // room for the window buttons above the bar
            GeometryReader { g in
                content(width: g.size.width)
                    .frame(width: g.size.width, height: g.size.height)
            }
        }
        .padding(DS.gap)
        .ignoresSafeArea()
    }

    /// Fixed sizes used to fit the columns into the window.
    private enum Col {
        static let mailboxes: CGFloat = 236
        static let listMin: CGFloat = 300
        static let readerMin: CGFloat = 340
    }

    @ViewBuilder
    private func content(width: CGFloat) -> some View {
        switch store.selection {
        case .today:
            TodayView(width: width)
        case .calendar:
            CalendarView()
        default:
            // Hide the mailboxes column when the window is too narrow for all three columns.
            let roomForMailboxes = width >= Col.mailboxes + DS.gap + Col.listMin + DS.gap + Col.readerMin
            let mailboxes = showsMailboxes && roomForMailboxes
            let rest = width - (mailboxes ? Col.mailboxes + DS.gap : 0) - DS.gap
            let list = max(Col.listMin, min(CGFloat(listWidth), rest - Col.readerMin))
            HStack(spacing: 0) {
                if mailboxes {
                    SidebarView()
                        .panel()
                        .frame(width: Col.mailboxes)
                        .padding(.trailing, DS.gap)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                Group {
                    if store.selection == .bills { BillsView() } else { MessageListView() }
                }
                .panel()
                .frame(width: list)
                ResizeHandle(width: $listWidth, range: 300...620)
                DetailContainer()
                    .panel()
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var showsMailboxes: Bool {
        switch store.selection {
        case .today, .calendar: return false
        default: return sidebarVisible
        }
    }

    /// Transparent title bar with the window buttons sitting inside the first panel.
    static func configure(_ w: NSWindow) {
        guard w.identifier?.rawValue.hasPrefix("main") ?? true else { return }
        if w.toolbar?.identifier == "tidings.main" { w.toolbar = nil }
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.titlebarSeparatorStyle = .none
        w.styleMask.insert(.fullSizeContentView)
        w.isMovableByWindowBackground = false
        w.backgroundColor = .clear
        TrafficLights.reset(w)
    }
}

/// Keeps the window buttons in their standard place (an earlier build moved them,
/// which changed the title bar height and made the layout overflow).
enum TrafficLights {
    static func reset(_ w: NSWindow) {
        guard let close = w.standardWindowButton(.closeButton),
              let container = close.superview?.superview else { return }
        let standard: CGFloat = 28
        if container.frame.height > standard + 0.5 {
            var f = container.frame
            f.size.height = standard
            f.origin.y = w.frame.height - standard
            container.frame = f
        }
    }
}

/// The draggable gap between the message list and the reader.
struct ResizeHandle: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    @ViewState private var start: Double? = nil
    @ViewState private var hover = false

    var body: some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: DS.gap)
            .overlay(Capsule().fill(Color.primary.opacity(hover ? 0.25 : 0)).frame(width: 3, height: 44))
            .contentShape(Rectangle())
            .onHover { h in
                hover = h
                if h { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { v in
                        if start == nil { start = width }
                        width = min(range.upperBound, max(range.lowerBound, (start ?? width) + Double(v.translation.width)))
                    }
                    .onEnded { _ in start = nil }
            )
    }
}

// MARK: - Toast

struct ToastView: View {
    @EnvironmentObject var store: MailStore
    @EnvironmentObject var prefs: Preferences

    var body: some View {
        if let text = store.toast {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(prefs.theme.gradient)
                Text(text).font(.callout.weight(.medium))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(prefs.theme.accent.opacity(0.25)))
            .shadow(color: .black.opacity(0.15), radius: 14, y: 6)
            .padding(.bottom, 24)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: text) {
                try? await Task.sleep(nanoseconds: 2_600_000_000)
                withAnimation(.easeOut(duration: 0.25)) { store.toast = nil }
            }
        }
    }
}

// MARK: - Welcome

struct WelcomeView: View {
    @EnvironmentObject var store: MailStore
    @EnvironmentObject var prefs: Preferences

    var body: some View {
        let theme = prefs.theme
        ZStack {
            // Soft aurora background
            ZStack {
                Circle().fill(theme.colors[0].opacity(0.35)).frame(width: 520).blur(radius: 120).offset(x: -260, y: -200)
                Circle().fill(theme.colors[2].opacity(0.30)).frame(width: 480).blur(radius: 120).offset(x: 280, y: 180)
                Circle().fill(theme.colors[1].opacity(0.20)).frame(width: 380).blur(radius: 110).offset(x: 200, y: -240)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            VStack(spacing: 24) {
                Spacer()
                AppGlyph(size: 112)
                VStack(spacing: 8) {
                    Text("Welcome to Tidings")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                    Text("A calm, private home for all your email.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 18) {
                    Feature(symbol: "tray.2.fill", colors: [Color(hex: 0x6366F1), Color(hex: 0x3B82F6)],
                            title: "Every inbox", text: "Gmail, iCloud, Outlook, Yahoo and your own domain in one place.")
                    Feature(symbol: "hand.raised.fill", colors: [Color(hex: 0xEC4899), Color(hex: 0xF43F5E)],
                            title: "Private by design", text: "Trackers and remote images blocked. Passwords stay in your Keychain.")
                    Feature(symbol: "bolt.fill", colors: [Color(hex: 0xF59E0B), Color(hex: 0xF97316)],
                            title: "Light and fast", text: "Native, tiny, instant push. Removes itself cleanly.")
                }
                .frame(maxWidth: 780)
                .padding(.top, 6)
                Button {
                    store.showAddAccount = true
                } label: {
                    Label("Add an Account", systemImage: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                }
                .buttonStyle(GradientButtonStyle(theme: theme))
                Spacer()
                Text("Nothing is sent anywhere except to your own mail servers.")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .padding(.bottom, 18)
            }
            .padding(.horizontal, 30)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .panel()
        .padding(DS.gap)
        .ignoresSafeArea()
    }

    struct Feature: View {
        let symbol: String
        let colors: [Color]
        let title: String
        let text: String
        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                IconTile(symbol: symbol, colors: colors, size: 34)
                Text(title).font(.headline)
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 160, alignment: .topLeading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
            .shadow(color: .black.opacity(0.06), radius: 12, y: 6)
        }
    }
}

/// The app icon itself, shown on the welcome screen.
struct AppGlyph: View {
    var size: CGFloat
    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size * 1.2, height: size * 1.2)
    }
}

// MARK: - Avatar

struct Avatar: View {
    let address: MailAddress
    var size: CGFloat = 34

    var body: some View {
        let (c1, c2) = AvatarPalette.pair(for: address.email)
        Circle()
            .fill(LinearGradient(colors: [c1, c2], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(
                Text(address.initials)
                    .font(.system(size: size * 0.38, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            )
            .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
            .frame(width: size, height: size)
    }
}
