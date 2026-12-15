import SwiftUI
import AppKit

/// Numbers behind Home, worked out from the local cache (nothing leaves the Mac).
struct TodayStats {
    var unread = 0
    var unreadList: [MessageSummary] = []
    var needsReply: [MessageSummary] = []
    var repliedRecently = 0

    @MainActor
    static func compute(store: MailStore) -> TodayStats {
        var s = TodayStats()
        let now = Date()
        let recent = store.recentInbox(days: 14, limit: 4000)
        s.unread = store.totalInboxUnread
        s.unreadList = Array(recent.filter(\.isUnread).prefix(4))

        let mine = Set(store.accounts.map { $0.email.lowercased() })
        let fiveDays = now.addingTimeInterval(-5 * 86_400)
        let personal = recent.filter { m in
            m.date >= fiveDays
                && !TodayStats.isAutomated(m.from.email)
                && !mine.contains(m.from.email.lowercased())
                && m.to.contains(where: { mine.contains($0.email.lowercased()) })
        }
        s.repliedRecently = personal.filter { $0.flags.contains(.answered) }.count
        s.needsReply = Array(personal.filter { !$0.flags.contains(.answered) && ($0.isUnread || $0.isFlagged) }.prefix(4))
        return s
    }

    static func isAutomated(_ email: String) -> Bool {
        let e = email.lowercased()
        let words = ["noreply", "no-reply", "donotreply", "do-not-reply", "notification", "newsletter", "mailer",
                     "marketing", "news@", "info@", "updates@", "alerts@", "promo", "offers", "bounce", "support@", "hello@"]
        return words.contains { e.contains($0) }
    }
}

/// Home: a calm dashboard of glass cards over the backdrop.
struct TodayView: View {
    @EnvironmentObject var store: MailStore
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var radar: BillRadar
    @ViewState private var stats = TodayStats()
    @Environment(\.colorScheme) private var scheme
    /// Width available to Home; below ~1080 the cards flow into a grid instead of fixed rows.
    var width: CGFloat = 1200

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        let part = h < 12 ? "Good morning" : (h < 18 ? "Good afternoon" : "Good evening")
        let first = NSFullUserName().split(separator: " ").first.map(String.init) ?? ""
        return first.isEmpty ? part : "\(part), \(first)"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                topBar
                clock
                searchBar
                if width >= 1080 {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(spacing: 16) {
                            HStack(alignment: .top, spacing: 16) {
                                UnreadCard(list: stats.unreadList)
                                QuickAccessCard()
                                ReplyCard(list: stats.needsReply, replied: stats.repliedRecently)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            HStack(alignment: .top, spacing: 16) {
                                NoteCard()
                                QuoteCard()
                                RecentCard()
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        VStack(spacing: 16) {
                            NextBillCard()
                            FocusCard()
                        }
                        .frame(width: 280)
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16, alignment: .top)], spacing: 16) {
                        NextBillCard()
                        UnreadCard(list: stats.unreadList)
                        QuickAccessCard()
                        ReplyCard(list: stats.needsReply, replied: stats.repliedRecently)
                        FocusCard()
                        NoteCard()
                        QuoteCard()
                        RecentCard()
                    }
                }
                statusPill
            }
            .padding(.horizontal, 6)
            .padding(.top, 14)
            .padding(.bottom, 10)
        }
        .scrollIndicators(.never)
        .onAppear { stats = TodayStats.compute(store: store) }
        .onChange(of: store.syncing) { _ in stats = TodayStats.compute(store: store) }
    }

    // MARK: Header

    private var topBar: some View {
        HStack {
            Text(greeting)
                .font(.system(size: 14, weight: .medium))
                .padding(.horizontal, 18)
                .frame(height: 44)
                .glassPill()
            Spacer()
            HStack(spacing: 0) {
                ToolButton(symbol: "square.and.pencil", help: "New Message (⌘N)", size: 36) { ComposeWindow.open(.new) }
                Rectangle().fill(DS.track(scheme)).frame(width: 1, height: 18).padding(.horizontal, 4)
                ToolButton(symbol: scheme == .dark ? "moon" : "sun.max", help: "Light / Dark", size: 36) {
                    prefs.appearance = scheme == .dark ? "light" : "dark"
                    prefs.darkSetByStyle = false
                    prefs.applyAppearance()
                }
                Rectangle().fill(DS.track(scheme)).frame(width: 1, height: 18).padding(.horizontal, 4)
                ToolButton(symbol: "gearshape", help: "Settings (⌘,)", size: 36) {
                    NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                }
            }
            .padding(.horizontal, 4)
            .frame(height: 44)
            .glassPill()
        }
        .background(WindowDragArea())
    }

    private var clock: some View {
        TimelineView(.everyMinute) { ctx in
            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(ctx.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                        .font(.system(size: 104, weight: .ultraLight))
                        .tracking(-2)
                    Text(ctx.date.formatted(.dateTime.hour(.defaultDigits(amPM: .abbreviated))).filter { $0.isLetter })
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(.secondary)
                }
                Text(ctx.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var searchBar: some View {
        Button { withAnimation(.easeOut(duration: 0.15)) { store.showPalette = true } } label: {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium))
                Text("Search mail or type a command").font(.system(size: 14))
                Spacer()
                Text("⌘K").font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
            .frame(width: min(540, max(300, width - 40)), height: 50)
            .glassPill(radius: 25)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var statusPill: some View {
        HStack(spacing: 8) {
            if store.syncing.isEmpty {
                Circle().fill(Color(hex: 0x22A35A)).frame(width: 7, height: 7)
                Text(stats.unread > 0 ? "\(stats.unread) unread · up to date" : "All caught up · up to date")
            } else {
                ProgressView().controlSize(.mini)
                Text("Checking for mail…")
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 18)
        .frame(height: 36)
        .glassPill(radius: 18)
    }
}

// MARK: - Glass helpers

private extension View {
    func glassPill(radius: CGFloat = 14) -> some View { panel(radius: radius, fill: false) }

    func homeCard(_ title: String) -> some View { homeCard(title) { EmptyView() } }

    /// A Home card: padded content on a floating glass panel.
    func homeCard<T: View>(_ title: String, @ViewBuilder trailing: () -> T) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.system(size: 15, weight: .semibold))
                Spacer()
                trailing()
            }
            .frame(height: 28)
            self
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panel(radius: 22, fill: false)
    }
}

/// Small bordered button used in card headers ("View all", "Clear all").
private struct HeaderButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DS.card(scheme)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DS.cardEdge(scheme)))
        }
        .buttonStyle(.plain)
    }
}

/// A row inside a card: light pill with hover.
private struct CardRow<Content: View>: View {
    var height: CGFloat = 38
    let action: () -> Void
    @ViewBuilder var content: Content
    @ViewState private var hover = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) { content }
                .padding(.horizontal, 10)
                .frame(height: height)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(hover ? DS.selected(scheme) : DS.card(scheme)))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(DS.cardEdge(scheme)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Cards

private struct UnreadCard: View {
    @EnvironmentObject var store: MailStore
    let list: [MessageSummary]

    var body: some View {
        VStack(spacing: 6) {
            if list.isEmpty {
                Text("Nothing unread. Nice.").font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
            ForEach(list) { m in
                CardRow(action: { store.reveal(m) }) {
                    Monogram(address: m.from, size: 24)
                    Text(m.from.displayName).font(.system(size: 13, weight: .medium)).lineLimit(1).frame(width: 90, alignment: .leading)
                    Text(m.subject.isEmpty ? "(No Subject)" : m.subject).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
                }
            }
        }
        .homeCard("Unread") { HeaderButton(title: "View all") { store.filter = .unread; store.selection = .allInboxes } }
    }
}

private struct QuickAccessCard: View {
    @EnvironmentObject var store: MailStore
    @Environment(\.colorScheme) private var scheme

    private struct Tile: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let dot: Color?
        let action: () -> Void
    }

    private var tiles: [Tile] {
        var out: [Tile] = []
        for a in store.accounts.prefix(2) {
            out.append(Tile(id: "acc-\(a.id)", title: a.provider.title.components(separatedBy: " ").first ?? "Inbox",
                            symbol: "tray", dot: a.accentColor) {
                store.selection = .folder(a.id, store.inboxPath(a.id))
            })
        }
        let fixed: [Tile] = [
            Tile(id: "star", title: "Starred", symbol: "star", dot: nil) { store.selection = .flagged },
            Tile(id: "bills", title: "Bills", symbol: "doc.text", dot: nil) { store.selection = .bills },
            Tile(id: "cal", title: "Calendar", symbol: "calendar", dot: nil) { store.selection = .calendar },
            Tile(id: "snz", title: "Snoozed", symbol: "clock", dot: nil) { store.selection = .snoozed },
            Tile(id: "draft", title: "Drafts", symbol: "doc", dot: nil) {
                if let a = store.accounts.first, let f = store.folder(a.id, role: .drafts) { store.selection = .folder(a.id, f.path) }
            },
        ]
        out += fixed
        out = Array(out.prefix(7))
        out.append(Tile(id: "add", title: "Add", symbol: "plus", dot: nil) { store.showAddAccount = true })
        return out
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
            ForEach(tiles) { t in
                Button(action: t.action) {
                    VStack(spacing: 7) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: t.symbol).font(.system(size: 20, weight: .light))
                            if let dot = t.dot { Circle().fill(dot).frame(width: 7, height: 7).offset(x: 5, y: -3) }
                        }
                        .frame(height: 24)
                        Text(t.title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 72)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DS.card(scheme)))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DS.cardEdge(scheme)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .homeCard("Quick Access")
    }
}

private struct ReplyCard: View {
    @EnvironmentObject var store: MailStore
    @Environment(\.colorScheme) private var scheme
    let list: [MessageSummary]
    let replied: Int

    var body: some View {
        let total = list.count + replied
        VStack(alignment: .leading, spacing: 6) {
            if list.isEmpty {
                Text("No one is waiting on you.").font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
            ForEach(list) { m in
                CardRow(height: 34, action: { store.reveal(m) }) {
                    Button { ComposeWindow.open(.reply(m, all: false)) } label: {
                        Circle().strokeBorder(Color.primary.opacity(0.35), lineWidth: 1.5).frame(width: 16, height: 16)
                    }
                    .buttonStyle(.plain)
                    .help("Reply")
                    Text("\(m.from.displayName) · \(m.subject.isEmpty ? "(No Subject)" : m.subject)")
                        .font(.system(size: 12.5)).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            if total > 0 {
                HStack(spacing: 10) {
                    Text("Replied \(replied) / \(total)").font(.system(size: 12)).foregroundStyle(.secondary)
                    GeometryReader { g in
                        Capsule().fill(DS.track(scheme))
                            .overlay(alignment: .leading) {
                                Capsule().fill(DS.primary(scheme)).frame(width: g.size.width * CGFloat(replied) / CGFloat(max(1, total)))
                            }
                    }
                    .frame(height: 4)
                }
                .padding(.top, 6)
            }
        }
        .homeCard("Waiting for reply")
    }
}

private struct NextBillCard: View {
    @EnvironmentObject var store: MailStore
    @EnvironmentObject var radar: BillRadar
    @Environment(\.colorScheme) private var scheme

    private var next: BillRadar.Bill? {
        radar.bills
            .filter { $0.status == .overdue || $0.status == .dueSoon || $0.status == .upcoming }
            .sorted { ($0.info.dueDate ?? .distantFuture) < ($1.info.dueDate ?? .distantFuture) }
            .first
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "doc.text")
                .font(.system(size: 18))
                .foregroundStyle(Preferences.shared.theme.accent)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Preferences.shared.theme.accent.opacity(0.14)))
            VStack(alignment: .leading, spacing: 3) {
                Text(next?.status == .overdue ? "Overdue bill" : "Next bill").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                if let b = next {
                    Text(b.info.amountText ?? "—").font(.system(size: 32, weight: .light)).lineLimit(1).minimumScaleFactor(0.6)
                    Text(b.vendor).font(.system(size: 14, weight: .medium)).lineLimit(1)
                    if let due = b.info.dueDate {
                        Text("Due " + due.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                } else {
                    Text("All clear").font(.system(size: 28, weight: .light))
                    Text("No bills coming up").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(radius: 22, fill: false)
        .contentShape(Rectangle())
        .onTapGesture { if let b = next { store.reveal(b.message) } else { store.selection = .bills } }
    }
}

/// Focus: holds new-mail banners for a while, with a countdown.
private struct FocusCard: View {
    @EnvironmentObject var prefs: Preferences
    @ViewState private var minutes: Double = 25
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let left = max(0, prefs.focusUntil - ctx.date.timeIntervalSince1970)
            let active = left > 0
            VStack(alignment: .leading, spacing: 0) {
                BackdropView(id: "alpine", theme: prefs.theme, dimInDark: false)
                    .frame(height: 190)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text("Focus").font(.system(size: 18, weight: .semibold)).padding(.top, 14)
                Text(active ? "New-mail alerts paused" : "Pause new-mail alerts for a while")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
                HStack(spacing: 22) {
                    Button("−5") { adjust(-5) }.buttonStyle(.plain).font(.system(size: 13, weight: .semibold))
                    Button {
                        prefs.focusUntil = active ? 0 : Date().timeIntervalSince1970 + minutes * 60
                    } label: {
                        Image(systemName: active ? "pause.fill" : "play.fill")
                            .font(.system(size: 17))
                            .foregroundStyle(active || scheme == .dark ? Color.white : DS.ink)
                            .frame(width: 52, height: 52)
                            .background(Circle().fill(active ? DS.primary(scheme) : DS.card(scheme)))
                            .overlay(Circle().strokeBorder(DS.cardEdge(scheme)))
                    }
                    .buttonStyle(.plain)
                    .help(active ? "End focus" : "Start focus")
                    Button("+5") { adjust(5) }.buttonStyle(.plain).font(.system(size: 13, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 16)
                HStack(spacing: 10) {
                    GeometryReader { g in
                        Capsule().fill(DS.track(scheme))
                            .overlay(alignment: .leading) {
                                Capsule().fill(DS.primary(scheme))
                                    .frame(width: active ? g.size.width * CGFloat(1 - left / (minutes * 60)) : 0)
                            }
                    }
                    .frame(height: 4)
                    Text(active ? String(format: "%d:%02d left", Int(left) / 60, Int(left) % 60) : "\(Int(minutes)) min")
                        .font(DS.mono(12)).foregroundStyle(.secondary)
                }
                .padding(.top, 16)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .panel(radius: 22, fill: false)
    }

    private func adjust(_ delta: Double) {
        let now = Date().timeIntervalSince1970
        if prefs.focusUntil > now {
            prefs.focusUntil = max(now + 60, prefs.focusUntil + delta * 60)
            minutes = max(5, minutes + delta)
        } else {
            minutes = min(180, max(5, minutes + delta))
        }
    }
}

private struct NoteCard: View {
    @EnvironmentObject var prefs: Preferences
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TextEditor(text: $prefs.quickNote)
            .font(.system(size: 13))
            .scrollContentBackground(.hidden)
            .padding(8)
            .frame(minHeight: 96)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DS.card(scheme)))
            .overlay(alignment: .topLeading) {
                if prefs.quickNote.isEmpty {
                    Text("Jot something down…").font(.system(size: 13)).foregroundStyle(.tertiary)
                        .padding(.horizontal, 13).padding(.vertical, 8).allowsHitTesting(false)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DS.cardEdge(scheme)))
            .homeCard("Quick note")
    }
}

private struct QuoteCard: View {
    private static let quotes: [(String, String)] = [
        ("Well begun is half done.", "Aristotle"),
        ("It does not matter how slowly you go as long as you do not stop.", "Confucius"),
        ("Luck is what happens when preparation meets opportunity.", "Seneca"),
        ("The secret of getting ahead is getting started.", "Mark Twain"),
        ("Simplicity is the ultimate sophistication.", "Leonardo da Vinci"),
        ("Patience is bitter, but its fruit is sweet.", "Aristotle"),
        ("Knowing is not enough; we must apply.", "Goethe"),
        ("Little by little, one travels far.", "Proverb"),
        ("We suffer more often in imagination than in reality.", "Seneca"),
        ("Order and simplification are the first steps toward mastery.", "Thomas Mann"),
    ]

    var body: some View {
        let day = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 0
        let q = QuoteCard.quotes[day % QuoteCard.quotes.count]
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "quote.opening").font(.system(size: 20, weight: .bold)).foregroundStyle(Preferences.shared.theme.accent)
            Text(q.0).font(.system(size: 15)).fixedSize(horizontal: false, vertical: true)
            Text("— " + q.1).font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panel(radius: 22, fill: false)
    }
}

private struct RecentCard: View {
    @EnvironmentObject var store: MailStore

    var body: some View {
        VStack(spacing: 6) {
            if store.recentlyOpened.isEmpty {
                Text("Messages you open show up here.").font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 90)
            }
            ForEach(store.recentlyOpened.prefix(3)) { r in
                CardRow(height: 32, action: { store.reveal(r) }) {
                    Monogram(address: MailAddress(name: r.fromName, email: r.fromEmail), size: 20)
                    Text(r.subject.isEmpty ? "(No Subject)" : r.subject).font(.system(size: 12.5)).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(r.fromName).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: 110, alignment: .trailing)
                    Text(r.opened.formatted(.relative(presentation: .named))).font(.system(size: 11)).foregroundStyle(.secondary)
                        .lineLimit(1).frame(width: 74, alignment: .trailing)
                }
            }
        }
        .homeCard("Recently opened") {
            if !store.recentlyOpened.isEmpty { HeaderButton(title: "Clear all") { store.clearRecentlyOpened() } }
        }
    }
}
