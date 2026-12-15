import SwiftUI
import AppKit
import WebKit
import QuickLookUI
import UniformTypeIdentifiers

struct DetailContainer: View {
    @EnvironmentObject var store: MailStore
    @EnvironmentObject var prefs: Preferences

    var body: some View {
        let selected = store.selectedMessages
        VStack(spacing: 0) {
            ReaderToolbar(list: selected)
            Group {
                if selected.count == 1, let m = selected.first {
                    MessageReaderView(summary: m)
                        .id(m.id)
                } else if selected.count > 1 {
                    MultiSelectionView(list: selected)
                } else {
                    VStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .fill(prefs.theme.softGradient)
                                .frame(width: 96, height: 96)
                            Image(systemName: "envelope.open")
                                .font(.system(size: 38, weight: .light))
                                .foregroundStyle(prefs.theme.gradient)
                        }
                        Text("No Message Selected")
                            .font(.title3.weight(.semibold))
                        Text(store.totalInboxUnread > 0 ? "\(store.totalInboxUnread) UNREAD IN YOUR INBOXES" : "YOU’RE ALL CAUGHT UP")
                            .font(DS.mono(10.5))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }
}

/// Breadcrumb and message actions at the top of the reader panel.
private struct ReaderToolbar: View {
    @EnvironmentObject var store: MailStore
    let list: [MessageSummary]

    private var crumb: String {
        guard let m = list.first else { return store.selectionTitle }
        if list.count > 1 { return "\(store.selectionTitle)  ›  \(list.count) selected" }
        let folder = store.folders[m.accountID]?.first(where: { $0.path == m.folderPath })?.displayName ?? m.folderPath
        return "\(folder)  ›  \(m.from.displayName)"
    }

    var body: some View {
        let none = list.isEmpty
        HStack(spacing: 2) {
            Text(crumb.uppercased())
                .font(DS.mono(10.5))
                .tracking(0.6)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 10)
            Group {
                ToolButton(symbol: "archivebox", help: "Archive (⌃⌘A)") { store.archive(list) }
                ToolButton(symbol: "trash", help: "Delete (⌘⌫)") { store.delete(list) }
                ToolButton(symbol: list.contains(where: \.isUnread) ? "envelope.open" : "envelope.badge",
                           help: "Mark as Read / Unread (⇧⌘U)") { store.toggleRead(list) }
                ToolButton(symbol: !none && list.allSatisfy(\.isFlagged) ? "star.fill" : "star",
                           help: "Star (⇧⌘L)", active: !none && list.allSatisfy(\.isFlagged)) { store.toggleFlag(list) }
                Menu { SnoozeItems(list: list) } label: { Image(systemName: "clock").font(.system(size: 13, weight: .medium)) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: 30, height: 30)
                    .help("Snooze / Remind Me")
                Menu {
                    MoveItems(list: list)
                    Divider()
                    Button("Move to Junk") { store.markJunk(list) }
                } label: { Image(systemName: "folder").font(.system(size: 13, weight: .medium)) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: 30, height: 30)
                    .help("Move to Folder")
            }
            .disabled(none)
            .opacity(none ? 0.4 : 1)
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .frame(height: 50)
        .background(WindowDragArea())
    }
}

private struct MultiSelectionView: View {
    @EnvironmentObject var store: MailStore
    let list: [MessageSummary]

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                ForEach(0..<min(3, list.count), id: \.self) { i in
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
                        .frame(width: 150, height: 100)
                        .rotationEffect(.degrees(Double(i) * 5 - 5))
                        .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
                }
                Text("\(list.count)").font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(Preferences.shared.theme.gradient)
            }
            Text("\(list.count) messages selected").font(.title3).foregroundStyle(.secondary)
            HStack {
                Button { store.archive(list) } label: { Label("Archive", systemImage: "archivebox") }
                Button { store.toggleRead(list) } label: { Label("Read / Unread", systemImage: "envelope.badge") }
                Button { store.toggleFlag(list) } label: { Label("Star", systemImage: "star") }
                Button(role: .destructive) { store.delete(list) } label: { Label("Delete", systemImage: "trash") }
            }
            .buttonStyle(PillButtonStyle(theme: Preferences.shared.theme))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Reader

struct MessageReaderView: View {
    @EnvironmentObject var store: MailStore
    @EnvironmentObject var prefs: Preferences
    @Environment(\.colorScheme) private var colorScheme
    let summary: MessageSummary

    @ViewState private var parsed: ParsedMessage? = nil
    @ViewState private var error: String? = nil
    @ViewState private var allowRemoteOnce = false
    @ViewState private var showDetails = false
    @ViewState private var report: SecurityReport? = nil
    @ViewState private var warningDismissed = false
    @EnvironmentObject var bills: BillRadar

    private var senderTrusted: Bool {
        prefs.trustedSenders.contains(summary.from.email.lowercased())
    }

    private var remoteAllowed: Bool { prefs.loadRemoteImages || allowRemoteOnce || senderTrusted }

    var body: some View {
        let theme = prefs.theme
        VStack(spacing: 0) {
            header(theme)
            if let report, !report.isClean, !warningDismissed {
                SecurityBanner(report: report,
                               onSafe: { withAnimation { warningDismissed = true } },
                               onJunk: { store.markJunk([summary]) })
            }
            if let bill = bills.bill(for: summary.id) {
                BillCard(bill: bill)
            }
            if let parsed {
                if MailHTML.hasRemoteContent(parsed) && !remoteAllowed {
                    privacyBanner(theme)
                }
                if !parsed.attachments.filter({ !$0.isInline }).isEmpty {
                    AttachmentStrip(attachments: parsed.attachments.filter { !$0.isInline })
                }
                MailWebView(html: MailHTML.render(parsed, allowRemote: remoteAllowed && (report?.level ?? .caution) != .danger,
                                                  blockTrackers: prefs.blockTrackers, dark: colorScheme == .dark),
                            suspiciousHosts: report?.suspiciousHosts ?? [])
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DS.border(colorScheme)))
                    .padding(.horizontal, 14)
                    .padding(.bottom, 14)
            } else if let error {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 34)).foregroundStyle(.orange)
                    Text("Couldn’t load this message").font(.headline)
                    Text(error).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Try Again") { Task { await load() } }.buttonStyle(PillButtonStyle(theme: theme))
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text(summary.snippet).foregroundStyle(.secondary).lineLimit(4)
                    ProgressView().controlSize(.small)
                }
                .padding(28)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .task(id: summary.id) { await load() }
    }

    private func load() async {
        error = nil
        do {
            let content = try await store.loadContent(summary)
            parsed = content
            store.noteOpened(summary)
            let analysis = PhishingShield.analyze(content)
            report = analysis
            store.updateRisk(summary, risk: analysis.level?.rawValue ?? 0)
            if prefs.markReadOnOpen && summary.isUnread {
                try? await Task.sleep(nanoseconds: 600_000_000)
                if store.selectedIDs.contains(summary.id) || store.selectedIDs.isEmpty {
                    store.setRead([summary], read: true)
                }
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: Header

    private func header(_ theme: AppTheme) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(summary.subject.isEmpty ? "(No Subject)" : summary.subject)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if summary.isFlagged {
                    Image(systemName: "star.fill").foregroundStyle(Color(hex: 0xF59E0B))
                }
            }
            HStack(alignment: .center, spacing: 12) {
                Monogram(address: summary.from, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.from.displayName)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .textSelection(.enabled)
                    if !summary.from.name.isEmpty {
                        Text(summary.from.email)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { showDetails.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            Text("to " + recipientLine).lineLimit(showDetails ? nil : 1)
                            Image(systemName: showDetails ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .bold))
                        }
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .layoutPriority(1)
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(summary.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                        .font(.system(size: 12, weight: .semibold))
                    Text(summary.date.formatted(date: .omitted, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if showDetails {
                VStack(alignment: .leading, spacing: 4) {
                    if !(parsed?.cc ?? summary.cc).isEmpty {
                        Text("Cc: " + (parsed?.cc ?? summary.cc).map(\.encodedForDisplay).joined(separator: ", "))
                            .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    if let acc = store.account(summary.accountID) {
                        Text("Account: \(acc.email) · Folder: \(store.folders[acc.id]?.first(where: { $0.path == summary.folderPath })?.displayName ?? summary.folderPath)")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                }
                .padding(.leading, 56)
            }
            // Full labels when there is room, icons only in a narrow window.
            ViewThatFits(in: .horizontal) {
                actionRow(theme, compact: false)
                actionRow(theme, compact: true)
            }
        }
        .card(radius: 16, padding: 18)
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private func actionRow(_ theme: AppTheme, compact: Bool) -> some View {
        HStack(spacing: 8) {
            Button { ComposeWindow.open(.reply(summary, all: false)) } label: { actionLabel("Reply", "arrowshape.turn.up.left.fill", compact) }
                .buttonStyle(GradientButtonStyle(theme: theme))
                .help("Reply (⌘R)")
            Button { ComposeWindow.open(.reply(summary, all: true)) } label: { actionLabel("Reply All", "arrowshape.turn.up.left.2", compact) }
                .buttonStyle(PillButtonStyle(theme: theme))
                .help("Reply All (⇧⌘R)")
            Button { ComposeWindow.open(.forward(summary)) } label: { actionLabel("Forward", "arrowshape.turn.up.right", compact) }
                .buttonStyle(PillButtonStyle(theme: theme))
                .help("Forward (⇧⌘F)")
            Spacer(minLength: 4)
            if let unsub = parsed?.listUnsubscribe, let url = MailHTML.unsubscribeURL(unsub) {
                Button { NSWorkspace.shared.open(url) } label: { actionLabel("Unsubscribe", "hand.wave", compact) }
                    .buttonStyle(PillButtonStyle(theme: theme))
                    .help("Opens the sender’s unsubscribe page in your browser")
            }
            Menu {
                SnoozeMenu(list: [summary])
                MoveMenu(list: [summary])
                Divider()
                Button("Mark as Unread") { store.setRead([summary], read: false) }
                Button("Move to Junk") { store.markJunk([summary]) }
                Button("Open in New Window") { ReaderWindow.open(summary) }
                Divider()
                Button("View Source") { ReaderWindow.openSource(summary) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 30, height: 26)
                    .background(Circle().fill(theme.accent.opacity(0.12)))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More actions")
        }
    }

    @ViewBuilder
    private func actionLabel(_ title: String, _ symbol: String, _ compact: Bool) -> some View {
        if compact { Image(systemName: symbol) } else { Label(title, systemImage: symbol) }
    }

    private var recipientLine: String {
        let to = parsed?.to ?? summary.to
        if to.isEmpty { return "undisclosed recipients" }
        return to.map { $0.name.isEmpty ? $0.email : $0.name }.joined(separator: ", ")
    }

    private func privacyBanner(_ theme: AppTheme) -> some View {
        ViewThatFits(in: .horizontal) {
            privacyContent(theme, text: "Remote images blocked — the sender can’t see that you opened this.", short: false)
            privacyContent(theme, text: "Remote images blocked.", short: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.softGradient))
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    private func privacyContent(_ theme: AppTheme, text: String, short: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "shield.lefthalf.filled")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.gradient)
            Text(text)
                .font(.callout)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 6)
            Button(short ? "Load" : "Load Once") { allowRemoteOnce = true }
                .buttonStyle(PillButtonStyle(theme: theme))
            Button(short ? "Always" : "Always for Sender") {
                var t = prefs.trustedSenders
                t.insert(summary.from.email.lowercased())
                prefs.trustedSenders = t
            }
            .buttonStyle(PillButtonStyle(theme: theme))
            .help("Always load images from \(summary.from.email)")
        }
    }
}

extension MailAddress {
    var encodedForDisplay: String { name.isEmpty ? email : "\(name) <\(email)>" }
}

// MARK: - Attachments

struct AttachmentStrip: View {
    let attachments: [MailAttachment]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(attachments) { a in
                    AttachmentChip(attachment: a)
                }
                if attachments.count > 1 {
                    Button("Save All…") { AttachmentActions.saveAll(attachments) }
                        .buttonStyle(.link)
                        .font(.callout)
                        .padding(.leading, 4)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
        }
    }
}

private struct AttachmentChip: View {
    let attachment: MailAttachment
    @ViewState private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(for: AttachmentActions.contentType(attachment)))
                .resizable()
                .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(attachment.filename).font(.callout).lineLimit(1).truncationMode(.middle)
                Text(attachment.sizeText).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: 170, alignment: .leading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9).fill(hovering ? Color.primary.opacity(0.08) : Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.separator.opacity(0.6)))
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { AttachmentActions.open(attachment) }
        .onTapGesture { AttachmentActions.quickLook(attachment) }
        .contextMenu {
            Button("Open") { AttachmentActions.open(attachment) }
            Button("Quick Look") { AttachmentActions.quickLook(attachment) }
            Button("Save As…") { AttachmentActions.save(attachment) }
        }
        .help("Click to preview, double-click to open")
    }
}

@MainActor
enum AttachmentActions {
    static func contentType(_ a: MailAttachment) -> UTType {
        let ext = (a.filename as NSString).pathExtension
        return UTType(filenameExtension: ext) ?? UTType(mimeType: a.mimeType) ?? .data
    }

    /// Writes to a private temporary folder that is emptied when Tidings quits.
    static func tempURL(_ a: MailAttachment) -> URL? {
        let dir = AppPaths.attachmentsTemp.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safe = a.filename.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        let url = dir.appendingPathComponent(safe.isEmpty ? "attachment" : safe)
        do { try a.data.write(to: url) } catch { return nil }
        return url
    }

    static func open(_ a: MailAttachment) {
        guard let url = tempURL(a) else { return }
        NSWorkspace.shared.open(url)
    }

    static func save(_ a: MailAttachment) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = a.filename
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url { try? a.data.write(to: url) }
    }

    static func saveAll(_ list: [MailAttachment]) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Save Here"
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        for a in list {
            var url = dir.appendingPathComponent(a.filename)
            var n = 2
            while FileManager.default.fileExists(atPath: url.path) {
                let base = (a.filename as NSString).deletingPathExtension
                let ext = (a.filename as NSString).pathExtension
                url = dir.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
                n += 1
            }
            try? a.data.write(to: url)
        }
    }

    static func quickLook(_ a: MailAttachment) {
        guard let url = tempURL(a) else { return }
        QuickLookCoordinator.shared.show(url)
    }
}

final class QuickLookCoordinator: NSObject, QLPreviewPanelDataSource {
    static let shared = QuickLookCoordinator()
    private var url: URL?

    func show(_ url: URL) {
        self.url = url
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { url == nil ? 0 : 1 }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! { url as NSURL? }
}


// MARK: - Phishing shield banner

struct SecurityBanner: View {
    let report: SecurityReport
    let onSafe: () -> Void
    let onJunk: () -> Void
    @ViewState private var expanded = true

    private var danger: Bool { report.level == .danger }
    private var tint: Color { danger ? Color(hex: 0xE11D48) : Color(hex: 0xEA580C) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: danger ? "exclamationmark.shield.fill" : "shield.lefthalf.filled")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(danger ? "This message looks like a scam" : "Be careful with this message")
                        .font(.system(size: 13.5, weight: .bold))
                    Text(danger ? "Don’t click links, open attachments or reply with personal details."
                                : "Something about it doesn’t add up. Check before you click.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button { withAnimation(.easeInOut(duration: 0.15)) { expanded.toggle() } } label: {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .bold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            if expanded {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(report.findings) { f in
                        HStack(alignment: .top, spacing: 8) {
                            Circle().fill(f.level == .danger ? Color(hex: 0xE11D48) : Color(hex: 0xEA580C))
                                .frame(width: 7, height: 7)
                                .padding(.top, 5)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(f.title).font(.system(size: 12.5, weight: .semibold))
                                Text(f.detail).font(.system(size: 12)).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
                .padding(.leading, 30)
                HStack(spacing: 8) {
                    Spacer()
                    Button("I Trust This Message", action: onSafe)
                        .buttonStyle(.borderless)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Button {
                        onJunk()
                    } label: {
                        Label("Move to Junk", systemImage: "xmark.bin.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(tint))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(tint.opacity(0.10))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(tint.opacity(0.35)))
        )
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }
}
