import MapKit
import SwiftData
import SwiftUI

/// The Drive tab: "Driving Insights" for one person at a time (you first):
/// a weekly score, totals, a trips-per-day chart and their last drive, plus
/// their trips and a safety breakdown.
struct DrivingInsightsView: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \Trip.start, order: .reverse) private var trips: [Trip]

    enum Section: String, CaseIterable, Identifiable {
        case summary, trips, safety
        var id: String { rawValue }
    }

    @State private var section: Section = .summary
    @State private var weeksAgo = 0
    @State private var people: [FamilyMember] = []
    @State private var personId: Int?
    @State private var drives: [InsightDrive] = []
    /// Totals when there are no single drives to show (only the week's sums).
    @State private var totalsOnly: InsightTotals?
    @State private var previousScore: Int?
    @State private var loading = true
    @State private var explaining: DriveEventKind?
    @State private var notificationsOpen = false
    @State private var playing: DayDrive?
    /// Where the replay starts (a violation's time), if not the beginning.
    @State private var playFrom: Date?
    @State private var pendingPlay: (drive: DayDrive, at: Date)?
    /// A day picked on the trend chart (nil: the whole week).
    @State private var selectedDay: Date?
    @State private var grow = 1.0
    /// A range picked on the calendar (nil: a whole week).
    @State private var customRange: DateInterval?
    @State private var calendarOpen = false

    /// Whose insights to show first (nil: yours).
    init(personId: Int? = nil) {
        _personId = State(initialValue: personId)
    }

    private var me: Int? { app.profile?.userId }
    private var person: FamilyMember? {
        people.first { $0.userId == (personId ?? me) } ?? people.first { $0.isYou }
    }
    private var isMe: Bool { person?.isYou ?? true }
    private var firstName: String { person.map { $0.asDriver.firstName } ?? "You" }

    private var week: DateInterval {
        if let customRange { return customRange }
        let calendar = Calendar(identifier: .iso8601)
        let day = Date().addingTimeInterval(Double(-weeksAgo) * 7 * 86_400)
        return calendar.dateInterval(of: .weekOfYear, for: day) ?? DateInterval(start: day, duration: 7 * 86_400)
    }

    private var totals: InsightTotals { drives.isEmpty ? (totalsOnly ?? InsightTotals(drives: [])) : InsightTotals(drives: shownDrives) }

    /// The week's drives, or just the picked day's.
    private var shownDrives: [InsightDrive] {
        guard let selectedDay else { return drives }
        return drives.filter { Calendar.current.isDate($0.start, inSameDayAs: selectedDay) }
    }

    private var periodWord: String {
        if selectedDay != nil { return "that day" }
        if customRange != nil { return "in these days" }
        return weeksAgo == 0 ? "this week" : "that week"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                VStack(alignment: .leading, spacing: 4) {
                    Text("Driving Insights").font(.rounded(28, .bold))
                    Text(selectedDay.map { "\(firstName) • \($0.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))" } ?? "\(firstName) • \(periodTitle)")
                        .font(.rounded(14)).foregroundStyle(.secondary)
                        .contentTransition(.opacity)
                }
                segmentPicker
                if loading && drives.isEmpty && totalsOnly == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                } else {
                    switch section {
                    case .summary: summary
                    case .trips: tripsList
                    case .safety: safetyScores
                    }
                }
            }
            .padding(.horizontal, 15)
            .padding(.bottom, 30)
        }
        .refreshable { await load() }
        .background(Color.hubBackground)
        .toolbar(isPushed ? .visible : .hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .task { people = (try? await app.members()) ?? [] }
        .task(id: "\(weeksAgo)-\(personId ?? -1)-\(trips.count)-\(customRange?.start.timeIntervalSince1970 ?? 0)-\(customRange?.end.timeIntervalSince1970 ?? 0)") { await load() }
        .onChange(of: weeksAgo) { selectedDay = nil }
        .onChange(of: customRange) { selectedDay = nil }
        .onChange(of: personId) { selectedDay = nil }
        .sheet(item: $explaining, onDismiss: {
            // Tapped a time: go to that day and play the drive from that moment.
            guard let p = pendingPlay else { return }
            pendingPlay = nil
            section = .summary
            pick(Calendar.current.startOfDay(for: p.at))
            playFrom = p.at
            playing = p.drive
        }) { kind in
            EventDetailSheet(kind: kind, count: totals.count(kind), events: totals.events.filter { $0.kind == kind }, periodWord: periodWord, rangeText: periodTitle) { event in
                if let drive = drives.first(where: { $0.start <= event.time && $0.end >= event.time })?.dayDrive {
                    pendingPlay = (drive, event.time)
                }
                explaining = nil
            }
        }
        .sheet(isPresented: $notificationsOpen) {
            NavigationStack {
                MyNotificationsView(group: nil)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { notificationsOpen = false } } }
            }
        }
        .fullScreenCover(item: $playing) { drive in
            if let person { DrivePlaybackView(drive: drive, driver: person.asDriver, startAt: playFrom) }
        }
    }

    @Environment(\.isPresented) private var isPushed

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Menu {
                ForEach(people) { p in
                    Button(p.isYou ? "\(p.name) (you)" : p.name) { personId = p.userId }
                }
            } label: {
                HStack(spacing: 12) {
                    ZStack(alignment: .bottomTrailing) {
                        if let person {
                            PersonAvatar(driver: person.asDriver, size: 39)
                        } else {
                            Image(systemName: "person.crop.circle.fill").font(.system(size: 30)).foregroundStyle(Color.brand)
                        }
                        if activeNow {
                            Circle().fill(Color.green).frame(width: 13, height: 13)
                                .overlay(Circle().stroke(Color.hubBackground, lineWidth: 2.5))
                        }
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(person?.name ?? "You").font(.rounded(15, .bold))
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                        }
                        Text(statusText).font(.rounded(11)).foregroundStyle(.secondary)
                    }
                }
                .foregroundStyle(.primary)
            }
            Spacer()
            circleButton("bell", label: "Notifications") { notificationsOpen = true }
            circleButton("calendar.badge.clock", label: "Pick days") { calendarOpen = true }
                .popover(isPresented: $calendarOpen, arrowEdge: .top) {
                    InsightsCalendar(
                        driveDays: driveDays,
                        fullHistory: app.isConnected,
                        current: week,
                        onApply: { range, weeks in
                            customRange = range
                            if let weeks { weeksAgo = weeks }
                            calendarOpen = false
                        },
                        onCancel: { calendarOpen = false }
                    )
                    .presentationCompactAdaptation(.popover)
                }
        }
        .padding(.top, 6)
    }

    private func circleButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 41, height: 41)
                .background(Color.card, in: Circle())
                .shadow(color: .black.opacity(0.1), radius: 6, y: 2)
        }
        .accessibilityLabel(label)
    }

    private var livePerson: LivePerson? { app.live.people.first { $0.id == person?.userId } }
    private var activeNow: Bool {
        if isMe { return true }
        guard let seen = livePerson?.timestamp else { return false }
        return Date().timeIntervalSince(seen) < 600
    }
    private var statusText: String {
        if isMe || activeNow { return "Active now" }
        if let seen = livePerson?.timestamp { return "Seen \(Format.ago(seen))" }
        return "In your family"
    }

    private var periodTitle: String {
        guard let customRange else { return "\(weekName) (\(weekRange))" }
        let end = customRange.end.addingTimeInterval(-1)
        let days = (Calendar.current.dateComponents([.day], from: customRange.start, to: customRange.end).day ?? 0)
        if days <= 1 { return customRange.start.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) }
        return "\(customRange.start.formatted(.dateTime.month(.abbreviated).day()))–\(end.formatted(.dateTime.month(.abbreviated).day())) (\(days) days)"
    }

    /// Days with drives, for the dots on the calendar.
    private var driveDays: Set<Date> {
        let cal = Calendar.current
        var days = Set(drives.map { cal.startOfDay(for: $0.start) })
        if isMe { for t in trips where t.end != nil { days.insert(cal.startOfDay(for: t.start)) } }
        return days
    }

    private var weekName: String { weeksAgo == 0 ? "This Week" : weeksAgo == 1 ? "Last Week" : "Week of" }
    private var weekRange: String { range(for: weeksAgo) }

    private func range(for weeksAgo: Int) -> String {
        let calendar = Calendar(identifier: .iso8601)
        let day = Date().addingTimeInterval(Double(-weeksAgo) * 7 * 86_400)
        guard let w = calendar.dateInterval(of: .weekOfYear, for: day) else { return "" }
        let end = w.end.addingTimeInterval(-1)
        let sameMonth = calendar.component(.month, from: w.start) == calendar.component(.month, from: end)
        return "\(w.start.formatted(.dateTime.month(.abbreviated).day()))–\(sameMonth ? end.formatted(.dateTime.day()) : end.formatted(.dateTime.month(.abbreviated).day()))"
    }

    // MARK: - Segments

    private var segmentPicker: some View {
        HStack(spacing: 4) {
            ForEach(Section.allCases) { s in
                Button {
                    withAnimation(.snappy) { section = s }
                } label: {
                    Text(title(s))
                        .font(.rounded(14, section == s ? .bold : .medium))
                        .foregroundStyle(section == s ? .primary : .secondary)
                        .frame(maxWidth: .infinity).frame(height: 36)
                        .background {
                            if section == s {
                                Capsule().fill(Color.card).shadow(color: .black.opacity(0.1), radius: 4, y: 1)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color.chip, in: Capsule())
    }

    private func title(_ s: Section) -> String {
        switch s {
        case .summary: return "Summary"
        case .trips: return "Trips (\(totals.trips))"
        case .safety: return "Safety Scores"
        }
    }

    // MARK: - Summary

    @ViewBuilder private var summary: some View {
        scoreCard
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            statTile(symbol: "point.topleft.down.to.point.bottomright.curvepath", title: nil,
                     value: "\(totals.trips) \(totals.trips == 1 ? "Trip" : "Trips")",
                     note: "Total \(periodWord)", good: nil)
            Button { explaining = .speeding } label: {
                statTile(symbol: "gauge.with.needle", title: "Speeding",
                         value: minutes(totals.speedingSeconds) + " total",
                         note: totals.speedingSeconds < 120 ? "Normal" : "Slow down a little", good: totals.speedingSeconds < 120, check: true)
            }.buttonStyle(.plain)
            Button { explaining = .phone } label: {
                statTile(symbol: "iphone.gen3", title: "Phone use",
                         value: minutes(totals.phoneSeconds),
                         note: totals.phoneSeconds == 0 ? "Excellent focus" : totals.phoneSeconds < 120 ? "Mostly focused" : "Put the phone away", good: totals.phoneSeconds < 120)
            }.buttonStyle(.plain)
            Button { explaining = .braking } label: {
                statTile(symbol: "exclamationmark.octagon", title: "Hard braking",
                         value: "\(totals.hardBrakes) \(totals.hardBrakes == 1 ? "time" : "times")",
                         note: totals.hardBrakes == 0 ? "Smooth braking streak" : "Leave more room ahead", good: totals.hardBrakes == 0)
            }.buttonStyle(.plain)
        }
        if !drives.isEmpty {
            trendChart
            if let selectedDay {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Drives • \(selectedDay.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))").font(.rounded(16, .bold))
                        Spacer()
                        Button(customRange == nil ? "Whole week" : "All days") { pick(nil) }.font(.rounded(12, .semibold)).foregroundStyle(Color.brand)
                    }
                    if shownDrives.isEmpty {
                        Text("No drives this day.").font(.rounded(13)).foregroundStyle(.secondary).padding(.vertical, 8)
                    }
                    ForEach(shownDrives.sorted { $0.start > $1.start }) { drive in driveRow(drive) }
                    if let last = shownDrives.max(by: { $0.start < $1.start }) { lastDriveCard(last) }
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else if let last = drives.max(by: { $0.start < $1.start }) {
                lastDriveCard(last)
            }
        }
    }

    private var scoreCard: some View {
        let score = totals.score
        return HStack(alignment: .center, spacing: 12) {
            VStack(spacing: 6) {
                ScoreGauge(score: score)
                if let previousScore, let score {
                    let diff = score - previousScore
                    HStack(spacing: 3) {
                        Image(systemName: diff >= 0 ? "arrow.up" : "arrow.down").font(.system(size: 9, weight: .bold))
                        Text(diff == 0 ? "Same as last week" : "\(diff > 0 ? "+" : "")\(diff) pts").font(.rounded(11, .bold))
                        if diff != 0 { Text("from last week").font(.rounded(11)) }
                    }
                    .foregroundStyle(diff >= 0 ? Color.brand : Color.red)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    miniTile(Format.distance(km: totals.distanceKm), Units.miles ? "driven" : "driven")
                    miniTile(totals.topSpeedKmh > 0 ? Format.speed(kmh: totals.topSpeedKmh) : "–", "top speed")
                }
                miniTile(duration(totals.seconds), "duration")
                if let score, score >= 85 {
                    Label("Safe driver", systemImage: "checkmark.seal.fill")
                        .font(.rounded(11, .bold))
                        .foregroundStyle(Color.brand)
                        .padding(.horizontal, 10).frame(height: 23)
                        .background(Color.brand.opacity(0.12), in: Capsule())
                        .overlay(Capsule().stroke(Color.brand.opacity(0.3), lineWidth: 1))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(13)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
        .shadow(color: .black.opacity(0.06), radius: 10, y: 3)
    }

    private func miniTile(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.rounded(14, .bold)).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.rounded(11)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.1), lineWidth: 1))
    }

    private func statTile(symbol: String, title: String?, value: String, note: String, good: Bool?, check: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.brandDeep)
                .frame(width: 43, height: 43)
                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                if let title { Text(title).font(.rounded(11)).foregroundStyle(.secondary) }
                Text(value).font(.rounded(16, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                HStack(spacing: 4) {
                    if check, good == true { Image(systemName: "checkmark.circle.fill").font(.system(size: 10)) }
                    Text(note).font(.rounded(11)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .foregroundStyle(good == nil ? Color.secondary : good! ? Color.brand : Color.red)
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
        .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
    }

    // MARK: - Weekly trend

    private var days: [Date] {
        let count = max(1, Calendar.current.dateComponents([.day], from: week.start, to: week.end).day ?? 7)
        return (0..<count).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: week.start) }
    }

    private var trendChart: some View {
        let counts = days.map { day in drives.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }.count }
        let top = max(counts.max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 4) {
            Text(customRange == nil ? "Weekly Driving Trend" : "Driving Trend").font(.rounded(16, .bold))
            Text(selectedDay == nil ? "Trips per day • tap a day to see its drives" : customRange == nil ? "Tap the day again for the whole week" : "Tap the day again for all the days")
                .font(.rounded(12)).foregroundStyle(.secondary)
            ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(days.enumerated()), id: \.offset) { i, day in
                    let today = Calendar.current.isDateInToday(day)
                    let picked = selectedDay.map { Calendar.current.isDate($0, inSameDayAs: day) } ?? false
                    let dim = selectedDay != nil && !picked
                    Button { pick(picked ? nil : day) } label: {
                    VStack(spacing: 6) {
                        if today {
                            Text("Today").font(.rounded(10, .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 7).frame(height: 22)
                                .background(Color.secondary, in: Capsule())
                        }
                        Text("\(counts[i])").font(.rounded(13, .semibold))
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(picked ? Color.navy : dim ? Color.brand.opacity(0.3) : today ? Color.brandDeep : Color.brand.opacity(0.75))
                            .frame(width: days.count > 7 ? 26 : 34, height: max(8, CGFloat(counts[i]) / CGFloat(top) * 96 * (picked || selectedDay == nil ? grow : 1)))
                        Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.rounded(12, today || picked ? .bold : .regular))
                        Text(day.formatted(.dateTime.month(.abbreviated).day())).font(.rounded(9)).foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary)
                    .frame(width: days.count > 7 ? 44 : nil)
                    .frame(maxWidth: days.count > 7 ? nil : .infinity)
                    .padding(.vertical, 6)
                    .background(picked ? Color.brand.opacity(0.14) : today ? Color.chip : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(picked ? Color.brand.opacity(0.5) : .clear, lineWidth: 1.5))
                    .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .id(i)
                }
            }
            .frame(height: 210, alignment: .bottom)
            .containerRelativeFrame(.horizontal, alignment: .leading) { width, _ in days.count > 7 ? max(width, CGFloat(days.count) * 50) : width }
            }
            .scrollDisabled(days.count <= 7)
            .onAppear { if days.count > 7 { proxy.scrollTo(days.count - 1, anchor: .trailing) } }
            }
            .padding(.top, 8)
        }
        .padding(.top, 6)
    }

    private func pick(_ day: Date?) {
        grow = 0.1
        withAnimation(.snappy) { selectedDay = day }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.75).delay(0.05)) { grow = 1 }
    }

    // MARK: - Last drive

    private func lastDriveCard(_ drive: InsightDrive) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Last Drive • \(drive.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))").font(.rounded(16, .bold))
                Spacer()
                Text("\(drive.start.formatted(date: .omitted, time: .shortened)) – \(drive.end.formatted(date: .omitted, time: .shortened))")
                    .font(.rounded(11)).foregroundStyle(.secondary)
            }
            Button {
                playFrom = nil
                playing = drive.dayDrive
            } label: {
                VStack(spacing: 0) {
                    InsightRouteMap(coordinates: drive.coordinates)
                        .frame(height: 139)
                        .overlay(alignment: .bottomLeading) {
                            HStack(spacing: 10) {
                                Label(Format.distance(km: drive.distanceKm), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                                Label("\(drive.minutes) min", systemImage: "clock")
                                Label("\(drive.focusPercent)% Focused", systemImage: "eye")
                            }
                            .font(.rounded(11, .semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 10).frame(height: 25)
                            .background(Color.card, in: Capsule())
                            .padding(10)
                        }
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles").foregroundStyle(Color.brand)
                        Text(drive.achievement).font(.rounded(12)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                }
                .background(Color.card)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
                .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
            }
            .buttonStyle(.plain)
            .disabled(drive.dayDrive == nil)
        }
        .padding(.top, 6)
    }

    // MARK: - Trips

    @ViewBuilder private var tripsList: some View {
        if drives.isEmpty {
            Text(totals.trips == 0 ? "No trips \(weeksAgo == 0 ? "this week" : "that week") yet." : "\(totals.trips) trips. Open a drive from the map to see each one.")
                .font(.rounded(13)).foregroundStyle(.secondary).padding(.top, 20)
        }
        ForEach(drives.sorted { $0.start > $1.start }) { drive in driveRow(drive) }
    }

    private func driveRow(_ drive: InsightDrive) -> some View {
        Button { playFrom = nil; playing = drive.dayDrive } label: {
            HStack(spacing: 10) {
                Image(systemName: "car.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.brandDeep)
                    .frame(width: 38, height: 38)
                    .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(drive.fromName ?? "Start") → \(drive.toName ?? "End")").font(.rounded(13, .bold)).lineLimit(1)
                    Text("\(drive.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())), \(drive.start.formatted(date: .omitted, time: .shortened)) • \(Format.distance(km: drive.distanceKm)) • \(drive.minutes) min")
                        .font(.rounded(11)).foregroundStyle(.secondary)
                }
                Spacer()
                ScoreRing(score: drive.score, size: 33)
            }
            .padding(10)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .disabled(drive.dayDrive == nil)
    }

    // MARK: - Safety scores

    @ViewBuilder private var safetyScores: some View {
        HStack {
            ScoreGauge(score: totals.score)
            VStack(alignment: .leading, spacing: 6) {
                Text("Weekly score").font(.rounded(16, .bold))
                Text("Every drive starts at 100. Speeding, phone use, hard braking and rapid acceleration take points off.")
                    .font(.rounded(11)).foregroundStyle(.secondary)
            }
        }
        .padding(13)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
        ForEach(DriveEventKind.allCases) { kind in
            Button { explaining = kind } label: {
                HStack(spacing: 10) {
                    Image(systemName: kind.symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(kind.color)
                        .frame(width: 39, height: 39)
                        .background(kind.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.title).font(.rounded(14, .bold))
                        Text(eventLine(kind)).font(.rounded(11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(totals.count(kind))").font(.rounded(18, .bold))
                        .foregroundStyle(totals.count(kind) == 0 ? Color.brand : Color.red)
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
                .padding(11)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
        }
    }

    private func eventLine(_ kind: DriveEventKind) -> String {
        switch kind {
        case .speeding: return "\(minutes(totals.speedingSeconds)) over the limit"
        case .phone: return "\(minutes(totals.phoneSeconds)) on the phone while moving"
        case .accel: return "Sudden bursts of speed • tap to see when"
        case .braking: return "Sudden stops • tap to see when"
        }
    }

    // MARK: - Helpers

    private func minutes(_ seconds: Int) -> String {
        seconds == 0 ? "0 min" : seconds < 60 ? "<1 min" : String(format: "%.1f min", Double(seconds) / 60).replacingOccurrences(of: ".0 ", with: " ")
    }

    private func duration(_ seconds: Int) -> String {
        let h = seconds / 3600, m = (seconds % 3600) / 60
        return h > 0 ? "\(h)h \(m)m" : "\(m) min"
    }

    // MARK: - Loading

    private func load() async {
        loading = true
        defer { loading = false }
        if people.isEmpty { people = (try? await app.members()) ?? [] }
        let who = person
        var found: [InsightDrive] = []
        totalsOnly = nil

        // The demo family: made-up drives with real-looking moments.
        if app.isDemo, let who {
            found = DemoDrives.drives(userId: who.userId, in: week)
            drives = found
            let span = week.duration
            let before = DateInterval(start: week.start.addingTimeInterval(-span), duration: span)
            previousScore = InsightTotals(drives: DemoDrives.drives(userId: who.userId, in: before)).score
            return
        }
        // Their drives, day by day, from the map history.
        if let who, !app.usesCloud {
            let summaries = await app.drivingReport(userId: who.userId)?.recent ?? []
            var day = week.start
            while day < week.end && day <= Date() {
                if let history = await app.historyDay(userId: who.userId, date: day) {
                    for drive in DayDrive.split(history, summaries: summaries) { found.append(InsightDrive(drive)) }
                }
                day = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? week.end
            }
        }
        // Your own drives on this phone.
        if found.isEmpty && isMe {
            found = trips.filter { $0.end != nil && week.contains($0.start) }.map(InsightDrive.init)
        }
        drives = found

        // Someone else with only weekly totals.
        if customRange != nil {
            // Compare with the same number of days just before.
            let span = week.duration
            let before = DateInterval(start: week.start.addingTimeInterval(-span), duration: span)
            previousScore = isMe ? InsightTotals(drives: trips.filter { $0.end != nil && before.contains($0.start) }.map(InsightDrive.init)).score : nil
            return
        }
        let thisWeek = await app.familyWeek(weeksAgo: weeksAgo)
        if found.isEmpty, let p = thisWeek?.people.first(where: { $0.userId == who?.userId }) {
            totalsOnly = InsightTotals(person: p)
        }
        let lastWeek = await app.familyWeek(weeksAgo: weeksAgo + 1)
        if let p = lastWeek?.people.first(where: { $0.userId == who?.userId }) {
            previousScore = p.score
        } else if isMe {
            let calendar = Calendar(identifier: .iso8601)
            let before = calendar.dateInterval(of: .weekOfYear, for: week.start.addingTimeInterval(-86_400))
            let old = trips.filter { $0.end != nil && (before?.contains($0.start) ?? false) }.map(InsightDrive.init)
            previousScore = InsightTotals(drives: old).score
        } else {
            previousScore = nil
        }
    }
}

/// One drive for the insights page, from the map history or this phone.
struct InsightDrive: Identifiable {
    let id: String
    let start: Date
    let end: Date
    let distanceKm: Double
    let maxSpeedKmh: Double
    let hardBrakes: Int
    let rapidAccels: Int
    let speedingSeconds: Int
    let phoneSeconds: Int
    let coordinates: [CLLocationCoordinate2D]
    var fromName: String?
    var toName: String?
    var dayDrive: DayDrive?
    /// Each risky moment, when it's known (time, speed, where).
    var events: [DrivingEvent] = []

    var minutes: Int { max(1, Int(end.timeIntervalSince(start) / 60)) }
    var score: Int { InsightTotals.score(hardBrakes: hardBrakes, rapidAccels: rapidAccels, speedingSeconds: speedingSeconds, phoneSeconds: phoneSeconds) }
    var focusPercent: Int {
        let total = max(1, end.timeIntervalSince(start))
        return max(0, min(100, Int(((1 - Double(phoneSeconds) / total) * 100).rounded())))
    }
    var achievement: String {
        if hardBrakes == 0 && rapidAccels == 0 && speedingSeconds == 0 { return "Smooth drive: no sudden stops, starts or speeding" }
        if hardBrakes == 0 { return "Drive highlight: 0 sudden stops" }
        if phoneSeconds == 0 { return "Drive highlight: phone stayed down" }
        return "\(hardBrakes) sudden \(hardBrakes == 1 ? "stop" : "stops") on this drive"
    }

    init(_ drive: DayDrive) {
        let s = drive.summary ?? drive.estimatedSummary
        id = "d\(drive.id.timeIntervalSince1970)"
        start = drive.start
        end = drive.end
        distanceKm = drive.distanceKm
        maxSpeedKmh = max(s.maxSpeedKmh, drive.topSpeedKmh ?? 0)
        hardBrakes = s.hardBrakes
        rapidAccels = s.rapidAccels
        speedingSeconds = s.speedingSeconds
        phoneSeconds = s.phoneSeconds
        coordinates = drive.coordinates
        fromName = drive.fromPlace
        toName = drive.toPlace
        dayDrive = drive
    }

    init(id: String, start: Date, end: Date, distanceKm: Double, maxSpeedKmh: Double, events: [DrivingEvent],
         coordinates: [CLLocationCoordinate2D], fromName: String?, toName: String?, dayDrive: DayDrive?) {
        self.id = id
        self.start = start
        self.end = end
        self.distanceKm = distanceKm
        self.maxSpeedKmh = maxSpeedKmh
        hardBrakes = events.filter { $0.kind == .braking }.count
        rapidAccels = events.filter { $0.kind == .accel }.count
        speedingSeconds = events.filter { $0.kind == .speeding }.reduce(0) { $0 + $1.seconds }
        phoneSeconds = events.filter { $0.kind == .phone }.reduce(0) { $0 + $1.seconds }
        self.coordinates = coordinates
        self.fromName = fromName
        self.toName = toName
        self.dayDrive = dayDrive
        self.events = events
    }

    init(_ trip: Trip) {
        id = trip.id.uuidString
        start = trip.start
        end = trip.end ?? trip.start
        distanceKm = trip.distanceKm
        maxSpeedKmh = trip.maxSpeedKmh
        hardBrakes = trip.hardBrakes
        rapidAccels = trip.rapidAccels
        speedingSeconds = Int(trip.speedingSeconds)
        phoneSeconds = Int(trip.phoneSeconds)
        coordinates = trip.route.compactMap { $0.count >= 2 ? CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) : nil }
        fromName = trip.startName
        toName = trip.endName
    }
}

/// A week's totals for one person.
struct InsightTotals {
    var trips = 0
    var distanceKm = 0.0
    var topSpeedKmh = 0.0
    var seconds = 0
    var hardBrakes = 0
    var rapidAccels = 0
    var speedingSeconds = 0
    var phoneSeconds = 0
    var score: Int?
    var events: [DrivingEvent] = []

    init(drives: [InsightDrive]) {
        events = drives.flatMap(\.events).sorted { $0.time > $1.time }
        trips = drives.count
        distanceKm = drives.reduce(0) { $0 + $1.distanceKm }
        topSpeedKmh = drives.map(\.maxSpeedKmh).max() ?? 0
        seconds = Int(drives.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) })
        hardBrakes = drives.reduce(0) { $0 + $1.hardBrakes }
        rapidAccels = drives.reduce(0) { $0 + $1.rapidAccels }
        speedingSeconds = drives.reduce(0) { $0 + $1.speedingSeconds }
        phoneSeconds = drives.reduce(0) { $0 + $1.phoneSeconds }
        if !drives.isEmpty {
            let weight = drives.reduce(0) { $0 + max($1.distanceKm, 0.1) }
            score = Int((drives.reduce(0) { $0 + Double($1.score) * max($1.distanceKm, 0.1) } / weight).rounded())
        }
    }

    init(person p: FamilyWeek.Person) {
        trips = p.drives
        distanceKm = p.distanceKm
        topSpeedKmh = p.maxSpeedKmh
        seconds = Int(p.distanceKm / 45 * 3600) // about 45 km/h on average
        hardBrakes = p.hardBrakes
        rapidAccels = p.rapidAccels
        speedingSeconds = p.speedingSeconds
        phoneSeconds = p.phoneSeconds
        score = p.score
    }

    func count(_ kind: DriveEventKind) -> Int {
        let known = events.filter { $0.kind == kind }.count
        if known > 0 { return known }
        return kind.count(hardBrakes: hardBrakes, rapidAccels: rapidAccels, speedingSeconds: speedingSeconds, phoneSeconds: phoneSeconds)
    }

    /// Same as each trip's score: start at 100, take points off for each event.
    static func score(hardBrakes: Int, rapidAccels: Int, speedingSeconds: Int, phoneSeconds: Int) -> Int {
        let penalty = Double(hardBrakes) * 5 + Double(rapidAccels) * 3 + Double(speedingSeconds) / 60 * 2 + Double(phoneSeconds) / 60 * 4
        return max(0, min(100, Int((100 - penalty).rounded())))
    }
}

/// The big half-ring score: "92 · Score: Great".
struct ScoreGauge: View {
    let score: Int?

    private var label: String {
        guard let score else { return "No drives" }
        return score >= 90 ? "Great" : score >= 80 ? "Good" : score >= 70 ? "Fair" : "Needs work"
    }

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0, to: 0.75)
                .stroke(Color.chip, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle()
                .trim(from: 0, to: 0.75 * Double(score ?? 0) / 100)
                .stroke(
                    AngularGradient(colors: [Color.brandDeep, Color.brand], center: .center, startAngle: .degrees(135), endAngle: .degrees(405)),
                    style: StrokeStyle(lineWidth: 14, lineCap: .round)
                )
                .rotationEffect(.degrees(135))
            VStack(spacing: 0) {
                Text(score.map { "\($0)" } ?? "–").font(.rounded(38, .bold))
                (Text("Score: ").foregroundStyle(.secondary) + Text(label).foregroundStyle(Color.brand).bold())
                    .font(.rounded(11))
            }
            .offset(y: 4)
        }
        .frame(width: 123, height: 123)
        .accessibilityElement(children: .combine)
    }
}

/// A drive's route on a small map, with A and B pins.
struct InsightRouteMap: View {
    let coordinates: [CLLocationCoordinate2D]

    var body: some View {
        Map(initialPosition: coordinates.isEmpty ? .automatic : .rect(DriveCard.fit(coordinates))) {
            if coordinates.count > 1 {
                MapPolyline(coordinates: coordinates)
                    .stroke(Color.brand, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }
            if let first = coordinates.first {
                Annotation("", coordinate: first, anchor: .bottom) { pin("A") }
            }
            if let last = coordinates.last, coordinates.count > 1 {
                Annotation("", coordinate: last, anchor: .bottom) { pin("B") }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .allowsHitTesting(false)
    }

    private func pin(_ letter: String) -> some View {
        Text(letter)
            .font(.rounded(11, .bold))
            .foregroundStyle(.white)
            .frame(width: 23, height: 23)
            .background(Color.brandDeep, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
    }
}


/// Driving Insights opened over the map, with a close button.
struct InsightsSheet: View {
    let personId: Int?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DrivingInsightsView(personId: personId)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { dismiss() } label: { Image(systemName: "xmark") }
                            .accessibilityLabel("Close")
                    }
                }
        }
    }
}

/// Pick the days for Driving Insights: a month you can page through with a
/// dot on each day with drives, quick ranges, and any start and end day.
struct InsightsCalendar: View {
    let driveDays: Set<Date>
    /// Connected to your own server: every day can be picked.
    let fullHistory: Bool
    let current: DateInterval
    /// The range picked, and the week (weeks ago) when a whole week was picked.
    let onApply: (DateInterval?, Int?) -> Void
    let onCancel: () -> Void

    @State private var month = Date()
    @State private var start: Date?
    @State private var end: Date?
    @State private var preset: String?

    private var cal: Calendar { Calendar.current }
    private var today: Date { cal.startOfDay(for: Date()) }
    private var earliest: Date { cal.date(byAdding: .day, value: -29, to: today) ?? today }

    private func allowed(_ day: Date) -> Bool {
        day <= today && (fullHistory || day >= earliest)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { page(-1) } label: { Image(systemName: "chevron.left").frame(width: 30, height: 30) }
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year())).font(.system(size: 18, weight: .semibold))
                Spacer()
                Button { page(1) } label: { Image(systemName: "chevron.right").frame(width: 30, height: 30) }
                    .disabled(cal.isDate(month, equalTo: Date(), toGranularity: .month))
            }
            .foregroundStyle(.primary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip("This Week") { pickWeek() }
                    chip("Last 7 Days") { pickLast(7) }
                    chip("Last 30 Days") { pickLast(30) }
                }
            }
            Divider()
            grid
            Divider()
            if !fullHistory {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle").foregroundStyle(.secondary)
                    Text("Showing the past 30 days of driving kept on this phone. Connect your own GarageTracker server to keep and see your full driving history.")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            HStack {
                Button("Cancel", action: onCancel).font(.system(size: 17)).foregroundStyle(.primary)
                Spacer()
                Button(action: apply) {
                    Text("Apply Range").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 22).frame(height: 44)
                        .background(start == nil ? Color.brand.opacity(0.4) : Color.brand, in: Capsule())
                }
                .disabled(start == nil)
            }
        }
        .padding(16)
        .frame(width: 340)
        .onAppear {
            start = cal.startOfDay(for: current.start)
            end = cal.startOfDay(for: current.end.addingTimeInterval(-1))
            month = cal.date(from: cal.dateComponents([.year, .month], from: Date())) ?? Date()
        }
    }

    private var grid: some View {
        let first = cal.date(from: cal.dateComponents([.year, .month], from: month)) ?? month
        let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        let gridStart = cal.date(byAdding: .day, value: -lead, to: first) ?? first
        let cells = (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: gridStart) }
        let rows = cells.chunked(7).filter { row in row.contains { cal.isDate($0, equalTo: month, toGranularity: .month) } }
        return VStack(spacing: 4) {
            HStack(spacing: 0) {
                ForEach(Array(cal.veryShortWeekdaySymbols.rotated(cal.firstWeekday - 1).enumerated()), id: \.offset) { _, d in
                    Text(d).font(.system(size: 13)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 0) {
                    ForEach(row, id: \.self) { day in cell(day) }
                }
            }
        }
    }

    private func cell(_ day: Date) -> some View {
        let inMonth = cal.isDate(day, equalTo: month, toGranularity: .month)
        let ok = allowed(day)
        let lo = start.map { min($0, end ?? $0) }
        let hi = start.map { max($0, end ?? $0) }
        let inRange = lo.map { day >= $0 && day <= (hi ?? $0) } ?? false
        let isEdge = (lo.map { cal.isDate($0, inSameDayAs: day) } ?? false) || (hi.map { cal.isDate($0, inSameDayAs: day) } ?? false)
        return Button { tap(day) } label: {
            VStack(spacing: 2) {
                Text(day.formatted(.dateTime.day()))
                    .font(.system(size: 17, weight: isEdge ? .bold : .regular))
                    .foregroundStyle(isEdge ? Color.white : !inMonth || !ok ? Color.secondary.opacity(0.5) : .primary)
                    .frame(width: 36, height: 36)
                    .background(isEdge ? Color.brand : .clear, in: Circle())
                Circle().fill(driveDays.contains(day) && ok ? Color.brand : .clear).frame(width: 5, height: 5)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
            .background(inRange && !isEdge ? Color.brand.opacity(0.14) : .clear)
        }
        .buttonStyle(.plain)
        .disabled(!ok)
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 14, weight: preset == title ? .semibold : .regular))
                .foregroundStyle(preset == title ? Color.white : .primary)
                .padding(.horizontal, 12).frame(height: 30)
                .background(preset == title ? Color.brand : Color.brand.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(preset == title ? .isSelected : [])
    }

    private func tap(_ day: Date) {
        preset = nil
        if start == nil || end != nil && !cal.isDate(start!, inSameDayAs: end!) {
            start = day; end = day
        } else if let s = start, cal.isDate(s, inSameDayAs: end ?? s) {
            end = day
        } else {
            start = day; end = day
        }
    }

    private func page(_ by: Int) {
        if let next = cal.date(byAdding: .month, value: by, to: month) { month = next }
    }

    private func pickWeek() {
        preset = "This Week"
        let w = Calendar(identifier: .iso8601).dateInterval(of: .weekOfYear, for: Date())
        start = w.map { cal.startOfDay(for: $0.start) }
        end = w.map { cal.startOfDay(for: $0.end.addingTimeInterval(-1)) }
    }

    private func pickLast(_ n: Int) {
        preset = n == 7 ? "Last 7 Days" : "Last 30 Days"
        start = cal.date(byAdding: .day, value: -(n - 1), to: today)
        end = today
    }

    private func apply() {
        guard let s = start else { return }
        if preset == "This Week" { onApply(nil, 0); return }
        let lo = min(s, end ?? s), hi = max(s, end ?? s)
        let stop = cal.date(byAdding: .day, value: 1, to: hi) ?? hi
        onApply(DateInterval(start: lo, end: stop), nil)
    }
}

private extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }

    func rotated(_ by: Int) -> [Element] {
        guard !isEmpty else { return self }
        let k = ((by % count) + count) % count
        return Array(self[k...] + self[..<k])
    }
}
