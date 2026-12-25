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
        let calendar = Calendar(identifier: .iso8601)
        let day = Date().addingTimeInterval(Double(-weeksAgo) * 7 * 86_400)
        return calendar.dateInterval(of: .weekOfYear, for: day) ?? DateInterval(start: day, duration: 7 * 86_400)
    }

    private var totals: InsightTotals { drives.isEmpty ? (totalsOnly ?? InsightTotals(drives: [])) : InsightTotals(drives: drives) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                VStack(alignment: .leading, spacing: 4) {
                    Text("Driving Insights").font(.rounded(34, .heavy))
                    Text("\(firstName) • \(weekName) (\(weekRange))").font(.rounded(17)).foregroundStyle(.secondary)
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
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
        }
        .refreshable { await load() }
        .background(Color.hubBackground)
        .toolbar(isPushed ? .visible : .hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .task { people = (try? await app.members()) ?? [] }
        .task(id: "\(weeksAgo)-\(personId ?? -1)-\(trips.count)") { await load() }
        .sheet(item: $explaining) { kind in
            DriveEventExplainer(kind: kind, count: totals.count(kind), period: weeksAgo == 0 ? "this week" : "that week")
        }
        .sheet(isPresented: $notificationsOpen) {
            NavigationStack {
                MyNotificationsView(group: nil)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { notificationsOpen = false } } }
            }
        }
        .fullScreenCover(item: $playing) { drive in
            if let person { DrivePlaybackView(drive: drive, driver: person.asDriver) }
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
                            PersonAvatar(driver: person.asDriver, size: 48)
                        } else {
                            Image(systemName: "person.crop.circle.fill").font(.system(size: 44)).foregroundStyle(Color.brand)
                        }
                        if activeNow {
                            Circle().fill(Color.green).frame(width: 13, height: 13)
                                .overlay(Circle().stroke(Color.hubBackground, lineWidth: 2.5))
                        }
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(person?.name ?? "You").font(.rounded(18, .bold))
                            Image(systemName: "chevron.down").font(.system(size: 11, weight: .heavy)).foregroundStyle(.secondary)
                        }
                        Text(statusText).font(.rounded(14)).foregroundStyle(.secondary)
                    }
                }
                .foregroundStyle(.primary)
            }
            Spacer()
            circleButton("bell", label: "Notifications") { notificationsOpen = true }
            Menu {
                ForEach(0..<6) { n in
                    Button(n == 0 ? "This week" : n == 1 ? "Last week" : range(for: n)) { weeksAgo = n }
                }
            } label: {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 50, height: 50)
                    .background(Color.card, in: Circle())
                    .shadow(color: .black.opacity(0.1), radius: 6, y: 2)
            }
            .accessibilityLabel("Pick a week")
        }
        .padding(.top, 6)
    }

    private func circleButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 50, height: 50)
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
                        .font(.rounded(17, section == s ? .bold : .medium))
                        .foregroundStyle(section == s ? .primary : .secondary)
                        .frame(maxWidth: .infinity).frame(height: 44)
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
                     note: weeksAgo == 0 ? "Total this week" : "Total that week", good: nil)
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
            if let last = drives.max(by: { $0.start < $1.start }) { lastDriveCard(last) }
        }
        if isMe {
            NavigationLink {
                MyTripsView()
            } label: {
                Label("Mileage log and my trips", systemImage: "road.lanes")
                    .font(.rounded(16, .semibold))
                    .foregroundStyle(Color.brand)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
        }
    }

    private var scoreCard: some View {
        let score = totals.score
        return HStack(alignment: .center, spacing: 16) {
            VStack(spacing: 6) {
                ScoreGauge(score: score)
                if let previousScore, let score {
                    let diff = score - previousScore
                    HStack(spacing: 3) {
                        Image(systemName: diff >= 0 ? "arrow.up" : "arrow.down").font(.system(size: 11, weight: .bold))
                        Text(diff == 0 ? "Same as last week" : "\(diff > 0 ? "+" : "")\(diff) pts").font(.rounded(13, .bold))
                        if diff != 0 { Text("from last week").font(.rounded(13)) }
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
                        .font(.rounded(13, .bold))
                        .foregroundStyle(Color.brand)
                        .padding(.horizontal, 10).frame(height: 28)
                        .background(Color.brand.opacity(0.12), in: Capsule())
                        .overlay(Capsule().stroke(Color.brand.opacity(0.3), lineWidth: 1))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
        .shadow(color: .black.opacity(0.06), radius: 10, y: 3)
    }

    private func miniTile(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.rounded(17, .bold)).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.rounded(13)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.1), lineWidth: 1))
    }

    private func statTile(symbol: String, title: String?, value: String, note: String, good: Bool?, check: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(Color.brandDeep)
                .frame(width: 52, height: 52)
                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                if let title { Text(title).font(.rounded(14)).foregroundStyle(.secondary) }
                Text(value).font(.rounded(19, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                HStack(spacing: 4) {
                    if check, good == true { Image(systemName: "checkmark.circle.fill").font(.system(size: 12)) }
                    Text(note).font(.rounded(14)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .foregroundStyle(good == nil ? Color.secondary : good! ? Color.brand : Color.red)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
        .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
    }

    // MARK: - Weekly trend

    private var days: [Date] {
        (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: week.start) }
    }

    private var trendChart: some View {
        let counts = days.map { day in drives.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }.count }
        let top = max(counts.max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 4) {
            Text("Weekly Driving Trend").font(.rounded(20, .bold))
            Text("Trips per day").font(.rounded(15)).foregroundStyle(.secondary)
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(days.enumerated()), id: \.offset) { i, day in
                    let today = Calendar.current.isDateInToday(day)
                    VStack(spacing: 6) {
                        if today {
                            Text("Today").font(.rounded(12, .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 7).frame(height: 22)
                                .background(Color.secondary, in: Capsule())
                        }
                        Text("\(counts[i])").font(.rounded(16, .semibold))
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(today ? Color.brandDeep : Color.brand.opacity(0.75))
                            .frame(width: 34, height: max(8, CGFloat(counts[i]) / CGFloat(top) * 96))
                        Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.rounded(15, today ? .bold : .regular))
                        Text(day.formatted(.dateTime.month(.abbreviated).day())).font(.rounded(11)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(today ? Color.chip : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .frame(height: 210, alignment: .bottom)
            .padding(.top, 8)
        }
        .padding(.top, 6)
    }

    // MARK: - Last drive

    private func lastDriveCard(_ drive: InsightDrive) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Last Drive • \(drive.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))").font(.rounded(19, .bold))
                Spacer()
                Text("\(drive.start.formatted(date: .omitted, time: .shortened)) – \(drive.end.formatted(date: .omitted, time: .shortened))")
                    .font(.rounded(14)).foregroundStyle(.secondary)
            }
            Button {
                playing = drive.dayDrive
            } label: {
                VStack(spacing: 0) {
                    InsightRouteMap(coordinates: drive.coordinates)
                        .frame(height: 170)
                        .overlay(alignment: .bottomLeading) {
                            HStack(spacing: 10) {
                                Label(Format.distance(km: drive.distanceKm), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                                Label("\(drive.minutes) min", systemImage: "clock")
                                Label("\(drive.focusPercent)% Focused", systemImage: "eye")
                            }
                            .font(.rounded(13, .semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 10).frame(height: 30)
                            .background(Color.card, in: Capsule())
                            .padding(10)
                        }
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles").foregroundStyle(Color.brand)
                        Text(drive.achievement).font(.rounded(15)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                    }
                    .padding(12)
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
                .font(.rounded(16)).foregroundStyle(.secondary).padding(.top, 20)
        }
        ForEach(drives.sorted { $0.start > $1.start }) { drive in
            Button { playing = drive.dayDrive } label: {
                HStack(spacing: 14) {
                    Image(systemName: "car.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.brandDeep)
                        .frame(width: 46, height: 46)
                        .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(drive.fromName ?? "Start") → \(drive.toName ?? "End")").font(.rounded(16, .bold)).lineLimit(1)
                        Text("\(drive.start.formatted(.dateTime.weekday(.abbreviated).hour().minute())) • \(Format.distance(km: drive.distanceKm)) • \(drive.minutes) min")
                            .font(.rounded(14)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    ScoreRing(score: drive.score, size: 40)
                }
                .padding(12)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
            .disabled(drive.dayDrive == nil)
        }
    }

    // MARK: - Safety scores

    @ViewBuilder private var safetyScores: some View {
        HStack {
            ScoreGauge(score: totals.score)
            VStack(alignment: .leading, spacing: 6) {
                Text("Weekly score").font(.rounded(19, .bold))
                Text("Every drive starts at 100. Speeding, phone use, hard braking and rapid acceleration take points off.")
                    .font(.rounded(14)).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
        ForEach(DriveEventKind.allCases) { kind in
            Button { explaining = kind } label: {
                HStack(spacing: 14) {
                    Image(systemName: kind.symbol)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Color.brandDeep)
                        .frame(width: 48, height: 48)
                        .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.title).font(.rounded(17, .bold))
                        Text(eventLine(kind)).font(.rounded(14)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(totals.count(kind))").font(.rounded(22, .heavy))
                        .foregroundStyle(totals.count(kind) == 0 ? Color.brand : Color.red)
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
                .padding(14)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
        }
    }

    private func eventLine(_ kind: DriveEventKind) -> String {
        switch kind {
        case .speeding: return "\(minutes(totals.speedingSeconds)) over your speeding setting"
        case .phone: return "\(minutes(totals.phoneSeconds)) on the phone while moving"
        case .accel: return "Sudden bursts of speed"
        case .braking: return "Sudden stops"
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

    init(drives: [InsightDrive]) {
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
        kind.count(hardBrakes: hardBrakes, rapidAccels: rapidAccels, speedingSeconds: speedingSeconds, phoneSeconds: phoneSeconds)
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
                Text(score.map { "\($0)" } ?? "–").font(.rounded(46, .heavy))
                (Text("Score: ").foregroundStyle(.secondary) + Text(label).foregroundStyle(Color.brand).bold())
                    .font(.rounded(14))
            }
            .offset(y: 4)
        }
        .frame(width: 150, height: 150)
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
            .font(.rounded(13, .heavy))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(Color.brandDeep, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
    }
}
