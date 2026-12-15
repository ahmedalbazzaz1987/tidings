import SwiftUI
import AppKit

// MARK: - Icon rail

/// The slim floating bar on the left: app mark, sections, and quick actions.
struct RailView: View {
    @EnvironmentObject var store: MailStore
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var radar: BillRadar
    @Environment(\.colorScheme) private var scheme

    private var inMail: Bool {
        switch store.selection {
        case .allInboxes, .folder, .none: return true
        default: return false
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 44, height: 44)
                .help("Tidings \(Updater.currentVersion)")
            divider
            RailButton(symbol: "house", help: "Home (⌘1)", selected: store.selection == .today) { store.selection = .today }
            RailButton(symbol: "tray", help: "All Inboxes (⌘3)", selected: inMail, badge: store.totalInboxUnread > 0) {
                store.selection = .allInboxes
            }
            RailButton(symbol: "calendar", help: "Calendar (⌘2)", selected: store.selection == .calendar) { store.selection = .calendar }
            RailButton(symbol: "star", help: "Starred", selected: store.selection == .flagged) { store.selection = .flagged }
            RailButton(symbol: "clock", help: "Snoozed", selected: store.selection == .snoozed) { store.selection = .snoozed }
            RailButton(symbol: "doc.text", help: "Bills", selected: store.selection == .bills, badge: radar.attentionCount > 0) {
                store.selection = .bills
            }
            divider
            RailButton(symbol: "plus", help: "New Message (⌘N)", selected: false, filled: true) { ComposeWindow.open(.new) }
            Spacer(minLength: 8)
            RailButton(symbol: "magnifyingglass", help: "Search & Commands (⌘K)", selected: false) {
                withAnimation(.easeOut(duration: 0.15)) { store.showPalette = true }
            }
            RailButton(symbol: scheme == .dark ? "moon" : "sun.max", help: "Light / Dark", selected: false) {
                prefs.appearance = scheme == .dark ? "light" : "dark"
                prefs.darkSetByStyle = false
                prefs.applyAppearance()
            }
            RailButton(symbol: "gearshape", help: "Settings (⌘,)", selected: false) {
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            }
        }
        .padding(.vertical, 10)
        .frame(width: 64)
        .frame(maxHeight: .infinity)
        .panel(fill: false)
    }

    private var divider: some View {
        Rectangle().fill(DS.track(scheme)).frame(width: 30, height: 1).padding(.vertical, 4)
    }
}

private struct RailButton: View {
    let symbol: String
    let help: String
    let selected: Bool
    var badge = false
    var filled = false
    let action: () -> Void
    @ViewState private var hover = false
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var prefs = Preferences.shared

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(background)
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(border, lineWidth: 1))
                    .overlay(Image(systemName: symbol)
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.85)))
                if badge {
                    Circle().fill(prefs.theme.accent).frame(width: 7, height: 7).padding(7)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hover = $0 }
    }

    private var background: Color {
        if selected { return scheme == .dark ? Color.white.opacity(0.07) : DS.ink }
        if filled { return DS.card(scheme) }
        return hover ? DS.hover(scheme) : .clear
    }

    private var border: Color {
        if selected { return scheme == .dark ? prefs.theme.accent.opacity(0.75) : DS.ink }
        if filled { return DS.cardEdge(scheme) }
        return .clear
    }
}

// MARK: - Mailboxes panel

/// Smart mailboxes and each account's folders.
struct SidebarView: View {
    @EnvironmentObject var store: MailStore
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var radar: BillRadar
    @ViewState private var collapsed: Set<UUID> = []
    @AppStorage("sidebarVisible") private var sidebarVisible = true
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("Mailboxes").font(.system(size: 18, weight: .semibold))
                Spacer()
                ToolButton(symbol: "square.and.pencil", help: "New Message (⌘N)") { ComposeWindow.open(.new) }
                ToolButton(symbol: "sidebar.left", help: "Hide Mailboxes (⌃⌘S)") {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { sidebarVisible = false }
                }
            }
            .padding(.leading, 18)
            .padding(.trailing, 10)
            .padding(.top, 14)
            .padding(.bottom, 8)
            .background(WindowDragArea())

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    row(.allInboxes, "All Inboxes", "square.stack.3d.up", tint: FolderRole.all.tint(scheme),
                        count: store.totalInboxUnread)
                    row(.flagged, "Starred", "star", tint: FolderRole.flagged.tint(scheme))
                    row(.snoozed, "Snoozed", "clock", tint: Color(hex: scheme == .dark ? 0xC4B5FD : 0x6D28D9))
                    row(.bills, "Bills", "doc.text", tint: FolderRole.junk.tint(scheme), count: radar.attentionCount)

                    ForEach(store.accounts) { account in
                        AccountHeader(account: account, collapsed: collapsed.contains(account.id)) {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                if collapsed.contains(account.id) { collapsed.remove(account.id) } else { collapsed.insert(account.id) }
                            }
                        }
                        .padding(.top, 14)
                        if !collapsed.contains(account.id) {
                            ForEach(store.folders[account.id] ?? []) { folder in
                                row(.folder(account.id, folder.path), folder.displayName, folder.role.symbol,
                                    tint: folder.role.tint(scheme),
                                    count: folder.role == .inbox || folder.role == .other ? folder.unread : 0,
                                    indent: folder.depth)
                                .dropDestination(for: String.self) { ids, _ in
                                    let list = store.messages.filter { ids.contains($0.id) }
                                    store.move(list, to: folder)
                                    return !list.isEmpty
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.never)
            SidebarFooter()
        }
        .onChange(of: store.selection) { item in
            if case .folder(let a, let p) = item { store.syncFolder(a, p) }
        }
    }

    private func row(_ tag: SidebarItem, _ title: String, _ symbol: String, tint: Color,
                     count: Int = 0, indent: Int = 0) -> some View {
        MailboxRow(title: title, symbol: symbol, tint: tint, count: count, indent: indent,
                   selected: store.selection == tag)
            .onTapGesture { store.selection = tag }
    }
}

private struct MailboxRow: View {
    let title: String
    let symbol: String
    let tint: Color
    let count: Int
    let indent: Int
    let selected: Bool
    @ViewState private var hover = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 10) {
            FolderGlyph(symbol: symbol, tint: tint, size: indent > 0 ? 24 : 28)
            Text(title)
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .lineLimit(1)
            Spacer(minLength: 4)
            if count > 0 { CountPill(count: count, highlighted: selected) }
        }
        .padding(.leading, 8 + CGFloat(min(indent, 4)) * 16)
        .padding(.trailing, 8)
        .frame(height: 38)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? DS.selected(scheme) : (hover ? DS.hover(scheme) : Color.clear))
                .shadow(color: selected && scheme == .light ? Color(hex: 0x28405A).opacity(0.10) : .clear, radius: 6, y: 3)
        )
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

extension FolderRole {
    /// Quiet colour per folder type, readable in both appearances.
    func tint(_ scheme: ColorScheme) -> Color {
        let dark = scheme == .dark
        switch self {
        case .inbox: return Color(hex: dark ? 0x93C5FD : 0x2563EB)
        case .sent: return Color(hex: dark ? 0x5EEAD4 : 0x0F8A82)
        case .drafts: return Color(hex: dark ? 0xCBD5E1 : 0x475569)
        case .trash: return Color(hex: dark ? 0xFDA4AF : 0xBE123C)
        case .junk: return Color(hex: dark ? 0xFDBA74 : 0xC2410C)
        case .archive: return Color(hex: dark ? 0x86EFAC : 0x15803D)
        case .all: return Color(hex: dark ? 0xC4B5FD : 0x6D28D9)
        case .flagged: return Color(hex: dark ? 0xFCD34D : 0xA16207)
        case .other: return Color(hex: dark ? 0xCBD5E1 : 0x64748B)
        }
    }
}

private struct AccountHeader: View {
    @EnvironmentObject var store: MailStore
    let account: Account
    let collapsed: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(account.accentColor).frame(width: 7, height: 7)
            Text(account.email.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            if store.syncing.contains(account.id) {
                ProgressView().controlSize(.mini)
            } else if let err = store.errors[account.id] {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help(err)
            }
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.tertiary)
                .rotationEffect(.degrees(collapsed ? -90 : 0))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .contextMenu {
            Button("Get New Mail") { store.refresh(accountID: account.id, includeFolders: true) }
            Button(collapsed ? "Show Folders" : "Hide Folders", action: toggle)
            Divider()
            Text(account.email)
        }
    }
}

private struct SidebarFooter: View {
    @EnvironmentObject var store: MailStore
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var updater: Updater
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 8) {
            updateBanner
            HStack(spacing: 6) {
                if !store.syncing.isEmpty {
                    ProgressView().controlSize(.mini)
                    Text("Checking for mail…").font(.caption).foregroundStyle(.secondary)
                } else if !store.errors.isEmpty {
                    Image(systemName: "wifi.exclamationmark").foregroundStyle(.orange)
                    Text(store.errors.values.first ?? "")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .help(store.errors.values.joined(separator: "\n"))
                } else {
                    Circle().fill(Color(hex: 0x22A35A)).frame(width: 6, height: 6)
                    Text("Up to date").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                ToolButton(symbol: "person.crop.circle.badge.plus", help: "Add Account", size: 26) { store.showAddAccount = true }
                ToolButton(symbol: "arrow.clockwise", help: "Get New Mail (⇧⌘N)", size: 26) { store.refreshAll() }
            }
            .padding(.leading, 6)
        }
        .padding(12)
        .overlay(alignment: .top) { Rectangle().fill(DS.border(scheme)).frame(height: 1) }
    }

    @ViewBuilder
    private var updateBanner: some View {
        switch updater.state {
        case .available(let v, _, _):
            Button { updater.installAvailable() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill").font(.system(size: 15))
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Update available").font(.system(size: 12, weight: .semibold))
                        Text("Install Tidings \(v)").font(.system(size: 11)).opacity(0.85)
                    }
                    Spacer()
                }
                .foregroundStyle(.white)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DS.primary(scheme)))
            }
            .buttonStyle(.plain)
        case .downloading, .installing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(updater.state.message).font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
        default:
            EmptyView()
        }
    }
}
