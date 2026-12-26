import Charts
import SwiftUI

// The family's weekly driving report and one person's driving over the
// last few weeks.

/// "This week", "Last week", "Dec 8 – 14".
private func weekTitle(_ weeksAgo: Int) -> String {
    switch weeksAgo {
    case 0: return "This week"
    case 1: return "Last week"
    default:
        let calendar = Calendar(identifier: .iso8601)
        let day = Date().addingTimeInterval(Double(-weeksAgo) * 7 * 86_400)
        guard let week = calendar.dateInterval(of: .weekOfYear, for: day) else { return "\(weeksAgo) weeks ago" }
        let end = week.end.addingTimeInterval(-1)
        return "\(week.start.formatted(.dateTime.month(.abbreviated).day())) – \(end.formatted(.dateTime.day()))"
    }
}

private func minutesText(_ seconds: Int) -> String {
    seconds == 0 ? "0" : seconds < 60 ? "<1 min" : "\(seconds / 60) min"
}

/// One colored stat chip: count of speeding, phone use, fast starts, hard braking.
struct DrivingStatChip: View {
    let symbol: String
    let color: Color
    let value: String
    let label: String
    var selected = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(color, in: Circle())
            Text(value).font(.rounded(20, .bold)).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.rounded(12, .semibold)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(selected ? color : .clear, lineWidth: 2.5))
        .shadow(color: .black.opacity(0.05), radius: 5, y: 2)
    }
}

/// The Drive tab: the family's weekly report for a group, with a
/// leaderboard. Tap a driver for their own Driving Insights.
struct FamilyDrivingView: View {
    @Environment(AppModel.self) private var app
    @State private var weeksAgo = 0
    @State private var week: FamilyWeek?
    @State private var loading = true
    @State private var explaining: DriveEventKind?
    @State private var groups: [CircleInfo] = []
    @AppStorage("drive.groupId") private var groupId = 0

    private var group: CircleInfo? { groups.first { $0.id == groupId } }
    private var groupName: String { group?.name ?? (app.isDemo ? "Rivera family" : "Everyone") }

    /// Only the people in the group you picked (everyone if none).
    private var shown: FamilyWeek? {
        guard let week else { return nil }
        guard let group else { return week }
        let ids = Set(group.members.map(\.userId))
        return FamilyWeek.from(weekStart: week.weekStart, people: week.people.filter { ids.contains($0.userId) })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                weekChips
                if let w = shown {
                    overview(w)
                    metrics(w)
                    leaderboard(w)
                } else if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                } else {
                    Text("Couldn't load the report. Pull down to try again.")
                        .font(.rounded(15)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 90)
        }
        .refreshable { await load() }
        .background(Color.hubBackground)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: weeksAgo) { await load() }
        .task { groups = await app.circles() }
        .sheet(item: $explaining) { kind in
            DriveEventExplainer(kind: kind, count: shown.map { count(kind, $0) } ?? 0, period: weeksAgo == 0 ? "this week" : "that week")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Menu {
                    Button("Everyone") { groupId = 0 }
                    ForEach(groups) { g in Button(g.name) { groupId = g.id } }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "person.2.fill").font(.system(size: 12))
                        Text(groupName).font(.system(size: 15, weight: .medium))
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary)
                }
                Text("Family Weekly Report").font(.system(size: 24, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 8)
            HStack(spacing: 10) {
                if let w = shown {
                    ShareLink(item: shareText(w)) { roundIcon("square.and.arrow.up") }
                        .accessibilityLabel("Share the report")
                }
                NavigationLink {
                    DrivingInsightsView()
                } label: {
                    roundIcon("person.3.fill")
                }
                .accessibilityLabel("Driving insights")
            }
        }
        .padding(.top, 6)
    }

    private func roundIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: 38, height: 38)
            .background(Color.card, in: Circle())
            .shadow(color: .black.opacity(0.1), radius: 5, y: 2)
    }

    private var weekChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(0..<6) { n in
                    Button { weeksAgo = n } label: {
                        Text(n == 0 ? "This Week" : n == 1 ? "Last Week" : weekTitle(n))
                            .font(.system(size: 14, weight: weeksAgo == n ? .medium : .regular))
                            .foregroundStyle(weeksAgo == n ? Color.white : .primary)
                            .padding(.horizontal, 13).frame(height: 32)
                            .background(weeksAgo == n ? Color.navy : Color.chip, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, -16)
        .contentMargins(.horizontal, 16, for: .scrollContent)
    }

    // MARK: - Overview

    private func familyScore(_ w: FamilyWeek) -> Int? {
        let scored = w.people.filter { $0.score != nil && $0.distanceKm > 0 }
        guard !scored.isEmpty else { return nil }
        let weight = scored.reduce(0) { $0 + $1.distanceKm }
        return Int((scored.reduce(0) { $0 + Double($1.score!) * $1.distanceKm } / weight).rounded())
    }

    /// About how many drives had no phone use.
    private func focusedPercent(_ w: FamilyWeek) -> Int {
        guard w.drives > 0 else { return 100 }
        let distracted = w.people.reduce(0) { $0 + min($1.drives, DriveEventKind.phone.count(hardBrakes: 0, rapidAccels: 0, speedingSeconds: 0, phoneSeconds: $1.phoneSeconds)) }
        return max(0, Int((Double(w.drives - distracted) / Double(w.drives) * 100).rounded()))
    }

    private func overview(_ w: FamilyWeek) -> some View {
        let score = familyScore(w)
        let active = w.people.filter { $0.drives > 0 }.count
        return HStack(spacing: 10) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.08), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: Double(score ?? 0) / 100)
                    .stroke(AngularGradient(colors: [Color.navy, Color.brandDeep, Color.brand], center: .center),
                            style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(score.map { "\($0)" } ?? "–").font(.system(size: 30, weight: .semibold))
            }
            .frame(width: 76, height: 76)
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Family Driving Overview").font(.system(size: 15, weight: .semibold))
                    Text("Average Family Score • \(paceText(score))").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Text("\(active) active \(active == 1 ? "driver" : "drivers") • \(w.drives) total \(w.drives == 1 ? "drive" : "drives") • \(Format.distance(km: w.distanceKm))")
                    .font(.system(size: 11))
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.horizontal, 6).padding(.vertical, 4)
                    .background(Color.card.opacity(0.8), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.brand.opacity(0.3), lineWidth: 1))
                Label("\(focusedPercent(w))% of family trips were fully focused", systemImage: "checkmark")
                    .font(.system(size: 11))
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(Color.brandDeep)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.brand.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .padding(14)
        .background(
            LinearGradient(colors: [Color.brand.opacity(0.13), Color.brand.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.brand.opacity(0.18), lineWidth: 1))
        .shadow(color: .black.opacity(0.07), radius: 8, y: 3)
    }

    private func paceText(_ score: Int?) -> String {
        guard let score else { return "No drives yet" }
        return score >= 90 ? "Great Pace" : score >= 80 ? "Good Pace" : score >= 70 ? "Room to Improve" : "Needs Attention"
    }

    // MARK: - Metrics

    private enum Level { case good, okay, alert }

    private func metrics(_ w: FamilyWeek) -> some View {
        let drivers = w.people.filter { $0.drives > 0 }.count
        let topName = w.people.first { $0.userId == w.topSpeedUserId }?.driver.firstName
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Weekly Driving Metrics").font(.system(size: 17, weight: .semibold))
                Text("Across all \(drivers) \(drivers == 1 ? "driver" : "drivers")").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                metric(.speeding, "Speeding:", value: minutes(w.speedingSeconds),
                       detail: w.topSpeedKmh > 0 ? "Top speed: \(Format.speed(kmh: w.topSpeedKmh))\(topName.map { " (\($0))" } ?? "")" : "No speeding",
                       tag: w.speedingSeconds == 0 ? ("None", .good) : w.speedingSeconds < 600 ? ("Minor alert", .okay) : ("Slow down", .alert))
                metric(.phone, "Phone Distraction:", value: minutes(w.phoneSeconds),
                       detail: "Across \(w.drives) \(w.drives == 1 ? "drive" : "drives")",
                       tag: w.phoneSeconds < 300 ? ("Great focus", .good) : w.phoneSeconds < 900 ? ("Some distraction", .okay) : ("Too much", .alert))
                metric(.accel, "Rapid Accelerations:", value: "\(w.rapidAccels)",
                       detail: w.rapidAccels <= 3 ? "Smooth starts overall" : "Some quick starts",
                       tag: w.rapidAccels <= 3 ? ("Low occurrence", .good) : w.rapidAccels <= 8 ? ("Moderate", .okay) : ("High", .alert))
                metric(.braking, "Hard Braking:", value: "\(w.hardBrakes) \(w.hardBrakes == 1 ? "event" : "events")",
                       detail: w.hardBrakes == 0 ? "Smooth stops" : "Sudden stops",
                       tag: w.hardBrakes <= 2 ? ("Low", .good) : w.hardBrakes <= 6 ? ("Moderate", .okay) : ("High", .alert))
            }
        }
    }

    private func metric(_ kind: DriveEventKind, _ title: String, value: String, detail: String, tag: (String, Level)) -> some View {
        Button { explaining = kind } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(color(tag.1) == .red ? Color.red : Color.brandDeep)
                    .frame(width: 32, height: 32)
                    .background((color(tag.1) == .red ? Color.red : Color.brand).opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    Text(value).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    Text(tag.0)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(color(tag.1))
                        .lineLimit(1)
                        .padding(.horizontal, 6).frame(height: 18)
                        .background(color(tag.1).opacity(0.14), in: Capsule())
                        .padding(.top, 3)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.1), lineWidth: 1))
            .shadow(color: .black.opacity(0.04), radius: 4, y: 1)
        }
        .buttonStyle(.plain)
    }

    private func color(_ level: Level) -> Color {
        switch level {
        case .good: return Color.brandDeep
        case .okay: return Color.orange
        case .alert: return Color.red
        }
    }

    // MARK: - Leaderboard

    private func leaderboard(_ w: FamilyWeek) -> some View {
        let ranked = w.people.sorted { ($0.score ?? -1, $0.distanceKm) > ($1.score ?? -1, $1.distanceKm) }
        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Driver Leaderboard").font(.system(size: 17, weight: .semibold))
                Text("\(ranked.count) \(ranked.count == 1 ? "Member" : "Members")").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .padding(.bottom, 4)
            if ranked.isEmpty {
                Text("No drives \(weeksAgo == 0 ? "this week" : "that week") yet.").font(.system(size: 14)).foregroundStyle(.secondary)
            }
            ForEach(Array(ranked.enumerated()), id: \.element.id) { index, person in
                NavigationLink {
                    DrivingInsightsView(personId: person.userId)
                } label: {
                    leaderRow(person, first: index == 0)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func leaderRow(_ p: FamilyWeek.Person, first: Bool) -> some View {
        let alerts = DriveEventKind.allCases.reduce(0) { $0 + count($1, p) }
        let tag: (String, Level) = first && (p.score ?? 0) >= 80 ? ("Top Score", .good)
            : (p.score ?? 100) >= 85 ? ("Steady Driver", .good)
            : (p.score ?? 100) >= 75 ? ("Room to Improve", .okay) : ("Needs Caution", .alert)
        return HStack(spacing: 12) {
            PersonAvatar(driver: p.driver, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Text("\(p.drives) \(p.drives == 1 ? "drive" : "drives") • \(Format.distance(km: p.distanceKm)) • \(alerts) \(alerts == 1 ? "alert" : "alerts")\(alerts > 3 && p.maxSpeedKmh > 0 ? " (max \(Format.speed(kmh: p.maxSpeedKmh)))" : "")")
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 6)
            VStack(spacing: 3) {
                if let score = p.score {
                    ZStack {
                        Circle().stroke(Color.primary.opacity(0.08), lineWidth: 3)
                        Circle().trim(from: 0, to: Double(score) / 100)
                            .stroke(color(tag.1), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(score)").font(.system(size: 12, weight: .semibold))
                    }
                    .frame(width: 28, height: 28)
                }
                Text(tag.0)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(color(tag.1))
                    .padding(.horizontal, 6).frame(height: 16)
                    .background(color(tag.1).opacity(0.14), in: Capsule())
                    .lineLimit(1).fixedSize()
            }
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12).padding(.vertical, 12)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.1), lineWidth: 1))
        .shadow(color: .black.opacity(0.04), radius: 4, y: 1)
    }

    // MARK: - Helpers

    private func count(_ kind: DriveEventKind, _ w: FamilyWeek) -> Int {
        w.people.reduce(0) { $0 + count(kind, $1) }
    }

    private func count(_ kind: DriveEventKind, _ p: FamilyWeek.Person) -> Int {
        kind.count(hardBrakes: p.hardBrakes, rapidAccels: p.rapidAccels, speedingSeconds: p.speedingSeconds, phoneSeconds: p.phoneSeconds)
    }

    private func minutes(_ seconds: Int) -> String {
        seconds == 0 ? "0 min" : seconds < 60 ? "<1 min" : "\(seconds / 60) min"
    }

    private func shareText(_ w: FamilyWeek) -> String {
        var lines = ["\(groupName): driving \(weeksAgo == 0 ? "this week" : weeksAgo == 1 ? "last week" : weekTitle(weeksAgo))"]
        if let score = familyScore(w) { lines.append("Family score: \(score)") }
        lines.append("\(w.drives) drives • \(Format.distance(km: w.distanceKm))")
        for p in w.people.sorted(by: { ($0.score ?? 0) > ($1.score ?? 0) }) {
            lines.append("\(p.name): \(p.score.map { "\($0)" } ?? "–") (\(p.drives) drives)")
        }
        return lines.joined(separator: "\n")
    }

    private func load() async {
        loading = true
        week = await app.familyWeek(weeksAgo: weeksAgo)
        loading = false
    }
}

extension FamilyWeek {
    /// A week's totals from its people.
    static func from(weekStart: String, people: [Person]) -> FamilyWeek {
        let top = people.max { $0.maxSpeedKmh < $1.maxSpeedKmh }
        return FamilyWeek(
            weekStart: weekStart,
            drives: people.reduce(0) { $0 + $1.drives },
            distanceKm: people.reduce(0) { $0 + $1.distanceKm },
            hardBrakes: people.reduce(0) { $0 + $1.hardBrakes },
            rapidAccels: people.reduce(0) { $0 + $1.rapidAccels },
            speedingSeconds: people.reduce(0) { $0 + $1.speedingSeconds },
            phoneSeconds: people.reduce(0) { $0 + $1.phoneSeconds },
            topSpeedKmh: top?.maxSpeedKmh ?? 0,
            topSpeedUserId: top?.userId,
            people: people
        )
    }
}

struct ScoreRing: View {
    let score: Int
    var size: CGFloat = 50

    var body: some View {
        ZStack {
            Circle().stroke(Color.chip, lineWidth: size * 0.11)
            Circle()
                .trim(from: 0, to: Double(score) / 100)
                .stroke(color, style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(score)").font(.rounded(size * 0.34, .bold))
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Score \(score) out of 100")
    }

    private var color: Color { score >= 85 ? Color.brand : score >= 70 ? Color.brandDeep : .red }
}

struct TopSpeedExplainer: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SheetHeader(title: "") { dismiss() }.padding(.horizontal, -16)
            Image(systemName: "gauge.with.dots.needle.100percent")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(Color.eventSpeeding)
            Text("Top speed").font(.hubTitle)
            Text("The fastest anyone went this week, from their phone's GPS. GPS can jump now and then, so one odd number on its own isn't a worry. A pattern of high speeds is worth a chat.")
                .font(.rounded(16)).foregroundStyle(.secondary)
            Text("You set what counts as speeding on the Drive tab.")
                .font(.rounded(15, .semibold))
            Spacer()
        }
        .padding(20)
    }
}

// MARK: - One person

struct PersonDrivingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let driver: Driver
    @State private var weeks: [Int: FamilyWeek.Person] = [:]
    @State private var selectedWeek = 0
    @State private var metric: Metric = .drives
    @State private var grow = 0.0
    @State private var days: [(date: Date, drives: [DayDrive])] = []
    @State private var loadingDays = false
    @State private var pickingWeek = false

    enum Metric: String, CaseIterable, Identifiable {
        case drives, speeding, phone, accel, braking
        var id: String { rawValue }
        var label: String {
            switch self {
            case .drives: return "All drives"
            case .speeding: return "Speeding"
            case .phone: return "Phone use"
            case .accel: return "Fast starts"
            case .braking: return "Hard braking"
            }
        }
        var chartLabel: String {
            switch self {
            case .drives: return "Number of drives"
            case .speeding: return "Minutes speeding"
            case .phone: return "Minutes on the phone while driving"
            case .accel: return "Fast starts"
            case .braking: return "Hard braking"
            }
        }
        var color: Color {
            switch self {
            case .drives: return .strong
            case .speeding: return .eventSpeeding
            case .phone: return .eventPhone
            case .accel: return .eventAccel
            case .braking: return .eventBraking
            }
        }
        func value(_ p: FamilyWeek.Person?) -> Double {
            guard let p else { return 0 }
            switch self {
            case .drives: return Double(p.drives)
            case .speeding: return Double(p.speedingSeconds) / 60
            case .phone: return Double(p.phoneSeconds) / 60
            case .accel: return Double(p.rapidAccels)
            case .braking: return Double(p.hardBrakes)
            }
        }
        func text(_ p: FamilyWeek.Person?) -> String {
            guard let p else { return "0" }
            switch self {
            case .drives: return "\(p.drives)"
            case .speeding: return minutesText(p.speedingSeconds)
            case .phone: return minutesText(p.phoneSeconds)
            case .accel: return "\(p.rapidAccels)"
            case .braking: return "\(p.hardBrakes)"
            }
        }
    }

    private var current: FamilyWeek.Person? { weeks[selectedWeek] }

    /// Monday to Sunday of a week (0 = this week).
    private func week(_ weeksAgo: Int) -> DateInterval {
        let calendar = Calendar(identifier: .iso8601)
        let day = Date().addingTimeInterval(Double(-weeksAgo) * 7 * 86_400)
        return calendar.dateInterval(of: .weekOfYear, for: day) ?? DateInterval(start: day, duration: 7 * 86_400)
    }

    private func weekDetail(_ weeksAgo: Int) -> String {
        let range = week(weeksAgo)
        if weeksAgo == 0 { return "Since \(range.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))" }
        let end = range.end.addingTimeInterval(-1)
        return "\(range.start.formatted(.dateTime.month(.abbreviated).day())) – \(end.formatted(.dateTime.month(.abbreviated).day()))"
    }

    private func barLabel(_ weeksAgo: Int) -> String {
        switch weeksAgo {
        case 0: return "This week"
        case 1: return "Last week"
        default:
            let range = week(weeksAgo)
            return "\(range.start.formatted(.dateTime.month(.defaultDigits).day()))–\(range.end.addingTimeInterval(-1).formatted(.dateTime.month(.defaultDigits).day()))"
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                weekPicker
                metricTiles
                chart
                VStack(alignment: .leading, spacing: 10) {
                    if loadingDays {
                        ProgressView().frame(maxWidth: .infinity).padding(30)
                    } else if days.allSatisfy({ $0.drives.isEmpty }) {
                        Text("No drives this week.").font(.rounded(16)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity).padding(30)
                    }
                    ForEach(days.filter { !$0.drives.isEmpty }, id: \.date) { day in
                        Text(day.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                            .font(.system(size: 22, weight: .bold))
                            .padding(.top, 8)
                        ForEach(day.drives) { drive in
                            DayDriveCard(drive: drive, driver: driver)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 30)
        }
        .background(Color.hubBackground)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .top) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .bold))
                        .frame(width: 46, height: 46).background(Color.card, in: Circle())
                        .shadow(color: .black.opacity(0.1), radius: 4, y: 1)
                }
                .accessibilityLabel("Close")
                Spacer()
                Button { pickingWeek = true } label: {
                    Image(systemName: "calendar").font(.system(size: 18, weight: .semibold))
                        .frame(width: 46, height: 46).background(Color.card, in: Circle())
                        .shadow(color: .black.opacity(0.1), radius: 4, y: 1)
                }
                .accessibilityLabel("Pick a week")
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .sheet(isPresented: $pickingWeek) { weekSheet }
        .fontDesign(.default)
        .task {
            for n in 0..<4 {
                if let person = await app.familyWeek(weeksAgo: n)?.people.first(where: { $0.userId == driver.userId }) {
                    weeks[n] = person
                }
            }
        }
        .task(id: selectedWeek) { await loadDays() }
    }

    private var usualVehicle: String? {
        app.vehicles.first { $0.personUserId == driver.userId }?.title
    }

    private var header: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                PersonAvatar(driver: driver, size: 76, ring: .clear)
                    .padding(5)
                    .overlay(Circle().trim(from: 0, to: Double(current?.score ?? 100) / 100)
                        .stroke(AngularGradient(colors: [Color.brand, Color.brandDeep, Color.brand], center: .center), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90)))
                Circle().fill(Color.brand).frame(width: 16, height: 16)
                    .overlay(Circle().stroke(.white, lineWidth: 3))
                    .offset(x: -4, y: -4)
            }
            Text("\(driver.firstName)'s Driving").font(.system(size: 28, weight: .bold)).multilineTextAlignment(.center)
            HStack(spacing: 6) {
                Text("\(Format.distance(km: current?.distanceKm ?? 0)) · Top speed \(Format.speed(kmh: current?.maxSpeedKmh ?? 0))\(usualVehicle == nil ? "" : " ·")")
                    .font(.system(size: 15, weight: .medium))
                if let usualVehicle {
                    Text(usualVehicle).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                        .padding(.horizontal, 7).frame(height: 22)
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.secondary.opacity(0.5), lineWidth: 1))
                }
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            if let score = current?.score {
                HStack(spacing: 8) {
                    ScoreRing(score: score, size: 30)
                    Text("Safety score · \(score >= 90 ? "Great" : score >= 80 ? "Good" : score >= 70 ? "Fair" : "Needs work")")
                        .font(.system(size: 14)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.top, 10)
    }

    private var weekPicker: some View {
        HStack {
            Button { withAnimation(.snappy) { selectedWeek += 1 } } label: {
                Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .overlay(Circle().stroke(Color.primary.opacity(0.15), lineWidth: 1))
            }
            .disabled(selectedWeek >= 3)
            .accessibilityLabel("Earlier week")
            Spacer()
            VStack(spacing: 2) {
                Text(selectedWeek == 0 ? "This week" : selectedWeek == 1 ? "Last week" : "\(selectedWeek) weeks ago").font(.system(size: 16, weight: .semibold))
                Text(weekDetail(selectedWeek)).font(.system(size: 13)).foregroundStyle(.secondary)
            }
            .contentTransition(.opacity)
            Spacer()
            Button { withAnimation(.snappy) { selectedWeek -= 1 } } label: {
                Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .background(Color.primary.opacity(0.08), in: Circle())
            }
            .disabled(selectedWeek == 0)
            .accessibilityLabel("Later week")
        }
        .foregroundStyle(.primary)
        .padding(6)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    /// Four tiles; the one you tap is what the chart shows.
    private var metricTiles: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach([Metric.drives, .speeding, .phone, .braking]) { option in
                let now = option.value(weeks[selectedWeek])
                let before = option.value(weeks[selectedWeek + 1])
                Button { withAnimation(.snappy) { metric = option } } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(option.label).font(.system(size: 15, weight: .medium))
                            Spacer()
                            badge(option, now)
                        }
                        HStack(spacing: 6) {
                            if option == .drives {
                                Image(systemName: now < before ? "arrow.down.right" : now > before ? "arrow.up.right" : "arrow.right")
                                    .font(.system(size: 15, weight: .semibold))
                            }
                            Text(option.text(weeks[selectedWeek])).font(.system(size: 24, weight: .semibold))
                        }
                        Text(note(option, now)).font(.system(size: 12)).foregroundStyle(.secondary)
                            .opacity(note(option, now).isEmpty ? 0 : 1)
                    }
                    .foregroundStyle(.primary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(metric == option ? Color.primary.opacity(0.14) : Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(metric == option ? 0.3 : 0.08), lineWidth: 1))
                }
                .buttonStyle(PressableStyle())
                .accessibilityAddTraits(metric == option ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private func badge(_ option: Metric, _ value: Double) -> some View {
        switch option {
        case .speeding where value > 0:
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 13)).foregroundStyle(.orange)
        case .phone where value == 0:
            Image(systemName: "checkmark.circle.fill").font(.system(size: 14)).foregroundStyle(.green)
        case .braking:
            Image(systemName: "exclamationmark.octagon").font(.system(size: 13)).foregroundStyle(.secondary)
        default:
            EmptyView()
        }
    }

    private func note(_ option: Metric, _ value: Double) -> String {
        switch option {
        case .drives: return "Completed"
        case .braking: return value == 0 ? "Smooth driving" : "Sudden stops"
        case .speeding: return value == 0 ? "No speeding" : ""
        case .phone: return value == 0 ? "Fully focused" : ""
        default: return ""
        }
    }

    /// The last four weeks; tap a bar to see that week. Bars grow in when
    /// the week or the measure changes.
    private var chart: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(metric.chartLabel).font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                Text("Weekly history").font(.system(size: 14)).foregroundStyle(.secondary)
            }
            Chart {
                ForEach((0..<4).reversed(), id: \.self) { n in
                    BarMark(x: .value("Week", barLabel(n)), y: .value(metric.label, metric.value(weeks[n]) * grow))
                        .foregroundStyle(n == selectedWeek ? Color.primary : Color.primary.opacity(0.22))
                        .cornerRadius(8)
                        .annotation(position: .top) {
                            if n == selectedWeek {
                                Text(metric.text(weeks[n])).font(.system(size: 13, weight: .semibold))
                            }
                        }
                }
            }
            .chartYAxis { AxisMarks(position: .leading) }
            .chartXAxis {
                AxisMarks { _ in
                    AxisValueLabel().font(.system(size: 11))
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onTapGesture { location in
                            guard let plot = proxy.plotFrame else { return }
                            let x = location.x - geo[plot].origin.x
                            if let label: String = proxy.value(atX: x),
                               let n = (0..<4).first(where: { barLabel($0) == label }) {
                                withAnimation(.snappy) { selectedWeek = n }
                            }
                        }
                }
            }
            .frame(height: 190)
            .growIn($grow, key: "\(metric.rawValue)-\(selectedWeek)")
        }
        .padding(.top, 4)
    }

    private var weekSheet: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pick a week").font(.sentient(28, .bold)).padding(.top, 24)
            ForEach(0..<4, id: \.self) { n in
                Button {
                    selectedWeek = n
                    pickingWeek = false
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(n == 0 ? "This week" : n == 1 ? "Last week" : "\(n) weeks ago").font(.rounded(19, .bold))
                        Text(weekDetail(n)).font(.rounded(15)).foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(n == selectedWeek ? Color.primary : Color.secondary.opacity(0.2), lineWidth: n == selectedWeek ? 1.5 : 1))
                }
                .buttonStyle(PressableStyle())
            }
            Spacer()
        }
        .padding(.horizontal, 22)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
    }

    /// Each day of the week (newest first), split into drives.
    private func loadDays() async {
        loadingDays = true
        days = []
        let range = week(selectedWeek)
        let summaries = await app.drivingReport(userId: driver.userId)?.recent ?? []
        var out: [(date: Date, drives: [DayDrive])] = []
        var day = range.start
        while day < range.end && day <= Date() {
            if let history = await app.historyDay(userId: driver.userId, date: day) {
                out.append((day, DayDrive.split(history, summaries: summaries)))
            }
            day = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? range.end
        }
        days = out.reversed()
        loadingDays = false
    }
}

struct DriveSummaryCard: View {
    let drive: DriveSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(drive.startedAt.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(.rounded(16, .bold))
                    Text("\(drive.startedAt.formatted(date: .omitted, time: .shortened)) – \(drive.endedAt.formatted(date: .omitted, time: .shortened))")
                        .font(.rounded(14)).foregroundStyle(.secondary)
                }
                Spacer()
                ScoreRing(score: drive.score, size: 40)
            }
            HStack(spacing: 10) {
                Label(Format.distance(km: drive.distanceKm), systemImage: "road.lanes")
                Label(Format.speed(kmh: drive.maxSpeedKmh), systemImage: "speedometer")
                if drive.events > 0 {
                    Label("\(drive.events)", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.brandDeep)
                }
            }
            .font(.rounded(14, .semibold))
            .foregroundStyle(.secondary)
            if drive.events > 0 {
                HStack(spacing: 6) {
                    if drive.speedingSeconds > 30 { eventDot(.eventSpeeding, "Speeding") }
                    if drive.phoneSeconds > 30 { eventDot(.eventPhone, "Phone") }
                    if drive.rapidAccels > 0 { eventDot(.eventAccel, "\(drive.rapidAccels) fast start") }
                    if drive.hardBrakes > 0 { eventDot(.eventBraking, "\(drive.hardBrakes) hard brake") }
                }
            }
        }
        .card(padding: 14, radius: 22)
    }

    private func eventDot(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.rounded(12, .semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(color.opacity(0.14), in: Capsule())
    }
}


/// A drive in someone's week: its route with a Play button, where from and
/// to, when, how far, and whether anything happened.
struct DayDriveCard: View {
    let drive: DayDrive
    let driver: Driver
    @State private var playing = false
    @State private var from: String?
    @State private var to: String?

    var body: some View {
        let s = drive.summary ?? drive.estimatedSummary
        let events = s.hardBrakes + s.rapidAccels + (s.speedingSeconds > 30 ? 1 : 0) + (s.phoneSeconds > 30 ? 1 : 0)
        Button { playing = true } label: {
            VStack(alignment: .leading, spacing: 0) {
                InsightRouteMap(coordinates: drive.coordinates)
                    .frame(height: 130)
                    .overlay(alignment: .trailing) {
                        Label("Play", systemImage: "play.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 12).frame(height: 32)
                            .background(.regularMaterial, in: Capsule())
                            .padding(10)
                    }
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(from ?? "…") → \(to ?? "…") • \(drive.start.formatted(date: .omitted, time: .shortened)) • \(Format.distance(km: drive.distanceKm)) • \(drive.minutes) min")
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.75)
                    Label(events == 0 ? "Safe drive · 0 events" : "\(events) \(events == 1 ? "event" : "events")",
                          systemImage: events == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(events == 0 ? Color.secondary : Color.orange)
                        .padding(.horizontal, 8).frame(height: 24)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
                .padding(12)
            }
            .background(Color.card)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .fullScreenCover(isPresented: $playing) { DrivePlaybackView(drive: drive, driver: driver) }
        .task(id: drive.id) {
            from = drive.fromPlace
            to = drive.toPlace
            if from == nil { from = await PlaceNamer.name(for: drive.from) }
            if to == nil { to = await PlaceNamer.name(for: drive.to) }
        }
    }
}
