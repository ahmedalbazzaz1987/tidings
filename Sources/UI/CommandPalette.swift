import SwiftUI
import AppKit

/// ⌘K: jump anywhere, run any command, or find a message — all from the keyboard.
struct CommandPalette: View {
    @EnvironmentObject var store: MailStore
    @EnvironmentObject var prefs: Preferences
    @ViewState private var query = ""
    @ViewState private var index = 0
    @Environment(\.colorScheme) private var scheme

    struct Item: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let symbol: String
        let shortcut: String
        let run: () -> Void
    }

    private func close() {
        withAnimation(.easeOut(duration: 0.12)) { store.showPalette = false }
    }

    private var commands: [Item] {
        var list: [Item] = [
            Item(id: "new", title: "New Message", subtitle: "Write an email", symbol: "square.and.pencil", shortcut: "⌘N") { ComposeWindow.open(.new) },
            Item(id: "today", title: "Home", subtitle: "Your dashboard", symbol: "square.grid.2x2", shortcut: "⌘1") { store.selection = .today },
            Item(id: "cal", title: "Calendar", subtitle: "Events, bills and reminders", symbol: "calendar", shortcut: "⌘2") { store.selection = .calendar },
            Item(id: "inbox", title: "All Inboxes", subtitle: "Every account", symbol: "tray.2", shortcut: "⌘3") { store.selection = .allInboxes },
            Item(id: "star", title: "Starred", subtitle: "Flagged messages", symbol: "star", shortcut: "") { store.selection = .flagged },
            Item(id: "snooze", title: "Snoozed", subtitle: "Coming back later", symbol: "clock", shortcut: "") { store.selection = .snoozed },
            Item(id: "bills", title: "Bills", subtitle: "Bills radar", symbol: "doc.text", shortcut: "") { store.selection = .bills },
            Item(id: "get", title: "Get New Mail", subtitle: "Check every account now", symbol: "arrow.clockwise", shortcut: "⇧⌘N") { store.refreshAll() },
            Item(id: "dark", title: "Switch Light / Dark", subtitle: "Change the appearance", symbol: "circle.lefthalf.filled", shortcut: "") {
                prefs.appearance = (NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua) ? "light" : "dark"
                prefs.darkSetByStyle = false
                prefs.applyAppearance()
            },
            Item(id: "side", title: "Show / Hide Sidebar", subtitle: "", symbol: "sidebar.left", shortcut: "⌃⌘S") {
                let d = UserDefaults.standard
                d.set(!(d.object(forKey: "sidebarVisible") as? Bool ?? true), forKey: "sidebarVisible")
            },
            Item(id: "settings", title: "Settings", subtitle: "Appearance, accounts, privacy", symbol: "gearshape", shortcut: "⌘,") {
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            },
            Item(id: "update", title: "Check for Updates", subtitle: "Tidings \(Updater.currentVersion)", symbol: "arrow.down.circle", shortcut: "") {
                Updater.shared.check(userInitiated: true)
            },
            Item(id: "add", title: "Add Account", subtitle: "Gmail, iCloud, Outlook, Yahoo, IMAP", symbol: "person.crop.circle.badge.plus", shortcut: "") {
                store.showAddAccount = true
            },
        ]
        for a in store.accounts {
            for f in (store.folders[a.id] ?? []) {
                list.append(Item(id: "f-\(a.id)-\(f.path)", title: f.displayName, subtitle: a.email, symbol: f.role.symbol, shortcut: "") {
                    store.selection = .folder(a.id, f.path)
                })
            }
        }
        return list
    }

    private var results: [Item] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let cmds = commands
        if q.isEmpty {
            let unread = store.recentInbox(days: 3, limit: 300).filter(\.isUnread).prefix(5)
            return Array(cmds.prefix(9)) + unread.map(messageItem)
        }
        let matching = cmds.filter { $0.title.lowercased().contains(q) || $0.subtitle.lowercased().contains(q) }
        let mail = q.count >= 2 ? MailDatabase.shared.search(q, limit: 12).map(messageItem) : []
        return Array(matching.prefix(8)) + mail
    }

    private func messageItem(_ m: MessageSummary) -> Item {
        Item(id: "m-" + m.id, title: m.subject.isEmpty ? "(No Subject)" : m.subject,
             subtitle: m.from.displayName + " · " + MessageRow.shortDate(m.date),
             symbol: m.isUnread ? "envelope.badge" : "envelope", shortcut: "") { store.reveal(m) }
    }

    var body: some View {
        let list = results
        ZStack(alignment: .top) {
            Color.black.opacity(scheme == .dark ? 0.35 : 0.15)
                .ignoresSafeArea()
                .onTapGesture { close() }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                    PaletteField(text: $query,
                                 onMove: { d in
                                     guard !list.isEmpty else { return }
                                     index = min(list.count - 1, max(0, index + d))
                                 },
                                 onEnter: {
                                     guard list.indices.contains(index) else { return }
                                     let item = list[index]
                                     close()
                                     DispatchQueue.main.async { item.run() }
                                 },
                                 onCancel: { close() })
                        .frame(height: 24)
                    Text("ESC").font(DS.mono(10, .semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
                }
                .padding(.horizontal, 16)
                .frame(height: 54)
                Rectangle().fill(DS.border(scheme)).frame(height: 1)

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 2) {
                            if list.isEmpty {
                                Text("No matches").foregroundStyle(.secondary).padding(24)
                            }
                            ForEach(Array(list.enumerated()), id: \.element.id) { i, item in
                                row(item, selected: i == index)
                                    .id(i)
                                    .onTapGesture {
                                        close()
                                        DispatchQueue.main.async { item.run() }
                                    }
                                    .onHover { if $0 { index = i } }
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxHeight: 380)
                    .onChange(of: index) { i in proxy.scrollTo(i) }
                }
            }
            .frame(width: 580)
            .fixedSize(horizontal: false, vertical: true)
            .panel(radius: 16, fill: false)
            .shadow(color: .black.opacity(0.3), radius: 40, y: 20)
            .padding(.top, 90)
        }
        .onChange(of: query) { _ in index = 0 }
    }

    private func row(_ item: Item, selected: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: item.symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(selected ? Color.white : Color.secondary)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? AnyShapeStyle(prefs.theme.gradient) : AnyShapeStyle(Color.primary.opacity(0.07))))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if !item.shortcut.isEmpty {
                Text(item.shortcut).font(DS.mono(11)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? DS.selected(scheme) : Color.clear))
        .contentShape(Rectangle())
    }
}

/// A borderless text field that takes focus at once and reports arrow keys, Return and Escape.
private struct PaletteField: NSViewRepresentable {
    @Binding var text: String
    let onMove: (Int) -> Void
    let onEnter: () -> Void
    let onCancel: () -> Void

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: PaletteField
        init(_ p: PaletteField) { parent = p }

        func controlTextDidChange(_ note: Notification) {
            if let f = note.object as? NSTextField { parent.text = f.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)): parent.onMove(-1); return true
            case #selector(NSResponder.moveDown(_:)): parent.onMove(1); return true
            case #selector(NSResponder.insertNewline(_:)): parent.onEnter(); return true
            case #selector(NSResponder.cancelOperation(_:)): parent.onCancel(); return true
            default: return false
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let f = NSTextField()
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.font = .systemFont(ofSize: 17)
        f.placeholderString = "Search mail or type a command…"
        f.delegate = context.coordinator
        DispatchQueue.main.async { f.window?.makeFirstResponder(f) }
        return f
    }

    func updateNSView(_ f: NSTextField, context: Context) {
        context.coordinator.parent = self
        if f.stringValue != text { f.stringValue = text }
    }
}
