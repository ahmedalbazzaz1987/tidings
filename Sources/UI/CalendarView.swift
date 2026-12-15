import SwiftUI
import AppKit
import EventKit

// MARK: - Calendar access

/// Reads events from the Mac's Calendar app (only after the user allows it).
@MainActor
final class CalendarStore: ObservableObject {
    static let shared = CalendarStore()

    enum Access { case unknown, granted, denied }

    let store = EKEventStore()
    @Published private(set) var access: Access = .unknown
    @Published private(set) var revision = 0
    private var observer: NSObjectProtocol?

    private init() {
        updateAccess()
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.revision += 1 }
        }
    }

    private func updateAccess() {
        // Raw values: 0 not determined, 1 restricted, 2 denied, 3 full access, 4 write only.
        switch EKEventStore.authorizationStatus(for: .event).rawValue {
        case 3: access = .granted
        case 0: access = .unknown
        default: access = .denied
        }
    }

    func requestAccess() {
        let done: (Bool, Error?) -> Void = { _, _ in
            Task { @MainActor in
                CalendarStore.shared.updateAccess()
                CalendarStore.shared.revision += 1
            }
        }
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents(completion: done)
        } else {
            store.requestAccess(to: .event, completion: done)
        }
    }

    func events(from: Date, to: Date) -> [EKEvent] {
        guard access == .granted, from < to else { return [] }
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: nil)
        return store.events(matching: predicate)
    }
}

// MARK: - Agenda items

struct AgendaItem: Identifiable {
    enum Kind { case event, bill, snooze }
    let id: String
    let date: Date
    let allDay: Bool
    let title: String
    let subtitle: String
    let color: Color
    let kind: Kind
    var message: MessageSummary? = nil
}

@MainActor
enum Agenda {
    /// Calendar events, bill due dates and returning snoozed mail between two dates, in order.
    static func items(from: Date, to: Date) -> [AgendaItem] {
        var out: [AgendaItem] = []
        for ev in CalendarStore.shared.events(from: from, to: to) {
            out.append(AgendaItem(id: "ev-" + (ev.eventIdentifier ?? UUID().uuidString) + "\(ev.startDate.timeIntervalSince1970)",
                                  date: ev.startDate, allDay: ev.isAllDay,
                                  title: ev.title ?? "Event",
                                  subtitle: ev.isAllDay ? "All day" : ev.startDate.formatted(date: .omitted, time: .shortened),
                                  color: Color(nsColor: ev.calendar?.color ?? .systemBlue), kind: .event))
        }
        for bill in BillRadar.shared.bills where bill.status != .paid {
            guard let due = bill.info.dueDate, due >= Calendar.current.startOfDay(for: from) || bill.status == .overdue, due <= to else { continue }
            out.append(AgendaItem(id: "bill-" + bill.id, date: due, allDay: true,
                                  title: "\(bill.vendor) bill",
                                  subtitle: bill.info.amountText ?? (bill.status == .overdue ? "Overdue" : "Due"),
                                  color: bill.status == .overdue ? Color(hex: 0xEF4444) : Color(hex: 0xF59E0B),
                                  kind: .bill, message: bill.message))
        }
        for m in MailDatabase.shared.snoozed() {
            guard let d = m.snoozeUntil, d >= from, d <= to else { continue }
            out.append(AgendaItem(id: "snz-" + m.id, date: d, allDay: false,
                                  title: m.subject.isEmpty ? "(No Subject)" : m.subject,
                                  subtitle: "Snoozed · " + d.formatted(date: .omitted, time: .shortened),
                                  color: Color(hex: 0xA855F7), kind: .snooze, message: m))
        }
        return out.sorted { $0.date < $1.date }
    }

    static func open(_ item: AgendaItem) {
        if let m = item.message {
            MailStore.shared.reveal(m)
        } else if let url = URL(string: "ical://") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// One agenda entry: date tile, title, coloured underline.
struct AgendaRow: View {
    let item: AgendaItem
    @ViewState private var hover = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 0) {
                Text(item.date.formatted(.dateTime.day()))
                    .font(.system(size: 16, weight: .semibold, design: .monospaced))
                Text(item.date.formatted(.dateTime.month(.abbreviated)).uppercased())
                    .font(DS.mono(9))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 42, height: 42)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.07)))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                Text(item.subtitle).font(DS.mono(10)).foregroundStyle(.secondary).lineLimit(1)
                Capsule().fill(item.color).frame(width: 26, height: 3)
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hover ? DS.hover(scheme) : Color.clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { Agenda.open(item) }
        .help(item.kind == .event ? "Open in Calendar" : "Show the message")
    }
}

// MARK: - Calendar view

struct CalendarView: View {
    @EnvironmentObject var store: MailStore
    @EnvironmentObject var prefs: Preferences
    @ObservedObject private var calendar = CalendarStore.shared
    @ViewState private var month = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? Date()
    @ViewState private var selectedDay = Calendar.current.startOfDay(for: Date())
    @Environment(\.colorScheme) private var scheme

    private let cal = Calendar.current

    /// The 42 days shown in the grid (6 weeks).
    private var gridDays: [Date] {
        let weekday = cal.component(.weekday, from: month)
        let offset = (weekday - cal.firstWeekday + 7) % 7
        let start = cal.date(byAdding: .day, value: -offset, to: month) ?? month
        return (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        let days = gridDays
        let items = Agenda.items(from: days.first ?? month, to: cal.date(byAdding: .day, value: 1, to: days.last ?? month) ?? month)
        let byDay = Dictionary(grouping: items) { cal.startOfDay(for: $0.date) }
        let _ = calendar.revision

        HStack(spacing: DS.gap) {
            leftColumn(byDay: byDay)
                .panel()
                .frame(width: 300)
            monthGrid(days: days, byDay: byDay)
                .panel()
        }
    }

    // MARK: Left column

    private func leftColumn(byDay: [Date: [AgendaItem]]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Planner")
                .font(.system(size: 22, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
                .background(WindowDragArea())

            HStack(spacing: 16) {
                AnalogClock(size: 104)
                TimelineView(.everyMinute) { ctx in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ctx.date.formatted(date: .omitted, time: .shortened).lowercased())
                            .font(.system(size: 24, weight: .medium))
                        Text(ctx.date.formatted(.dateTime.weekday(.abbreviated).day().month(.wide)))
                            .font(.system(size: 12.5)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .card(radius: 20, padding: 14)

            MiniMonth(month: $month, selected: $selectedDay, marked: Set(byDay.keys))
                .card(radius: 16, padding: 12)

            HStack {
                MonoLabel(text: selectedDay.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                Spacer()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    let today = byDay[selectedDay] ?? []
                    if today.isEmpty {
                        Text("Nothing on this day.")
                            .font(.callout).foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                    }
                    ForEach(today) { AgendaRow(item: $0) }

                    let upcoming = Agenda.items(from: cal.date(byAdding: .day, value: 1, to: selectedDay) ?? selectedDay,
                                                to: cal.date(byAdding: .day, value: 15, to: selectedDay) ?? selectedDay).prefix(8)
                    if !upcoming.isEmpty {
                        MonoLabel(text: "Coming up").padding(.top, 12)
                        ForEach(Array(upcoming)) { AgendaRow(item: $0) }
                    }
                }
            }
            .scrollIndicators(.never)

            accessCard
        }
        .padding(14)
    }

    @ViewBuilder
    private var accessCard: some View {
        switch calendar.access {
        case .unknown:
            VStack(alignment: .leading, spacing: 8) {
                Text("Show your calendar").font(.system(size: 13, weight: .semibold))
                Text("Tidings can show events from the Calendar app next to your bills and snoozed mail. Nothing leaves your Mac.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Allow Access") { calendar.requestAccess() }
                    .buttonStyle(GradientButtonStyle(theme: prefs.theme))
            }
            .card(radius: 14, padding: 12)
        case .denied:
            VStack(alignment: .leading, spacing: 6) {
                Text("Calendar access is off").font(.system(size: 12.5, weight: .semibold))
                Text("Turn it on in System Settings ▸ Privacy & Security ▸ Calendars.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Open Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(PillButtonStyle(theme: prefs.theme))
            }
            .card(radius: 14, padding: 12)
        case .granted:
            EmptyView()
        }
    }

    // MARK: Month grid

    private func monthGrid(days: [Date], byDay: [Date: [AgendaItem]]) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    MonoLabel(text: month.formatted(.dateTime.year()))
                    Text(month.formatted(.dateTime.month(.wide)))
                        .font(.system(size: 28, weight: .bold))
                }
                ToolButton(symbol: "chevron.left", help: "Previous Month") { shift(-1) }
                ToolButton(symbol: "chevron.right", help: "Next Month") { shift(1) }
                Spacer()
                Button("Today") {
                    month = cal.date(from: cal.dateComponents([.year, .month], from: Date())) ?? Date()
                    selectedDay = cal.startOfDay(for: Date())
                }
                .buttonStyle(PillButtonStyle(theme: prefs.theme))
                Button { ComposeWindow.open(.new) } label: { Label("New Message", systemImage: "square.and.pencil") }
                    .buttonStyle(GradientButtonStyle(theme: prefs.theme))
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 12)
            .background(WindowDragArea())

            // Weekday names
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    let symbols = cal.shortWeekdaySymbols
                    Text(symbols[(i + cal.firstWeekday - 1) % 7].uppercased())
                        .font(DS.mono(10.5))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 6)

            GeometryReader { g in
                let cellH = (g.size.height - 5 * 6) / 6
                VStack(spacing: 6) {
                    ForEach(0..<6, id: \.self) { row in
                        HStack(spacing: 6) {
                            ForEach(0..<7, id: \.self) { col in
                                let day = days[row * 7 + col]
                                DayCell(day: day,
                                        inMonth: cal.isDate(day, equalTo: month, toGranularity: .month),
                                        isToday: cal.isDateInToday(day),
                                        isSelected: cal.isDate(day, inSameDayAs: selectedDay),
                                        items: byDay[cal.startOfDay(for: day)] ?? [],
                                        height: cellH)
                                    .onTapGesture { selectedDay = cal.startOfDay(for: day) }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
    }

    private func shift(_ n: Int) {
        withAnimation(.easeInOut(duration: 0.2)) {
            month = cal.date(byAdding: .month, value: n, to: month) ?? month
        }
    }
}

private struct DayCell: View {
    @EnvironmentObject var prefs: Preferences
    let day: Date
    let inMonth: Bool
    let isToday: Bool
    let isSelected: Bool
    let items: [AgendaItem]
    let height: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let maxChips = max(0, Int((height - 30) / 19))
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(day.formatted(.dateTime.day()))
                    .font(DS.mono(12, isToday ? .bold : .medium))
                    .foregroundStyle(isToday ? Color.white : (inMonth ? Color.primary : Color.secondary.opacity(0.6)))
                    .frame(width: 24, height: 24)
                    .background { if isToday { RoundedRectangle(cornerRadius: 7, style: .continuous).fill(DS.primary(scheme)) } }
                Spacer()
            }
            ForEach(items.prefix(maxChips)) { item in
                HStack(spacing: 4) {
                    Circle().fill(item.color).frame(width: 5, height: 5)
                    Text(item.title).font(.system(size: 10.5, weight: .medium)).lineLimit(1)
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(item.color.opacity(0.16)))
                .onTapGesture(count: 2) { Agenda.open(item) }
                .help(item.title + " — " + item.subtitle)
            }
            if items.count > maxChips && maxChips >= 0 && !items.isEmpty {
                Text("+\(items.count - maxChips) more").font(DS.mono(9.5)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .frame(maxWidth: .infinity)
        .frame(height: max(40, height), alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(inMonth ? DS.card(scheme) : DS.card(scheme).opacity(0.35))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isSelected ? DS.primary(scheme) : DS.cardEdge(scheme), lineWidth: isSelected ? 1.5 : 1)
        )
        .contentShape(Rectangle())
    }
}

/// The small month calendar in the left column.
private struct MiniMonth: View {
    @EnvironmentObject var prefs: Preferences
    @Environment(\.colorScheme) private var scheme
    @Binding var month: Date
    @Binding var selected: Date
    let marked: Set<Date>
    private let cal = Calendar.current

    var body: some View {
        let weekday = cal.component(.weekday, from: month)
        let offset = (weekday - cal.firstWeekday + 7) % 7
        let start = cal.date(byAdding: .day, value: -offset, to: month) ?? month
        let days = (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
        VStack(spacing: 8) {
            HStack {
                Text(month.formatted(.dateTime.month(.wide).year()))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button { month = cal.date(byAdding: .month, value: -1, to: month) ?? month } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                Button { month = cal.date(byAdding: .month, value: 1, to: month) ?? month } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
            .font(.system(size: 11, weight: .semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
                ForEach(0..<7, id: \.self) { i in
                    Text(String(cal.veryShortWeekdaySymbols[(i + cal.firstWeekday - 1) % 7]))
                        .font(DS.mono(9.5)).foregroundStyle(.secondary)
                }
                ForEach(days, id: \.self) { d in
                    let inMonth = cal.isDate(d, equalTo: month, toGranularity: .month)
                    let isSel = cal.isDate(d, inSameDayAs: selected)
                    let isToday = cal.isDateInToday(d)
                    VStack(spacing: 1) {
                        Text(d.formatted(.dateTime.day()))
                            .font(DS.mono(10.5, isSel || isToday ? .bold : .regular))
                            .foregroundStyle(isSel ? Color.white : (inMonth ? (isToday ? prefs.theme.accent : Color.primary) : Color.secondary.opacity(0.5)))
                            .frame(width: 24, height: 22)
                            .background {
                                if isSel { RoundedRectangle(cornerRadius: 7, style: .continuous).fill(DS.primary(scheme)) }
                            }
                        Circle().fill(marked.contains(cal.startOfDay(for: d)) && !isSel ? prefs.theme.accent : Color.clear)
                            .frame(width: 3.5, height: 3.5)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selected = cal.startOfDay(for: d)
                        if !inMonth { month = cal.date(from: cal.dateComponents([.year, .month], from: d)) ?? month }
                    }
                }
            }
        }
    }
}
