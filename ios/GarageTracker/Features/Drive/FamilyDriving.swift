import Charts
import SwiftUI

// The family's weekly driving report and one person's driving over the
// last few weeks. Everything comes from the family server.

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
            Text(value).font(.rounded(20, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.rounded(12, .semibold)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(selected ? color : .clear, lineWidth: 2.5))
        .shadow(color: .black.opacity(0.05), radius: 5, y: 2)
    }
}

struct FamilyDrivingView: View {
    @Environment(AppModel.self) private var app
    @State private var weeksAgo = 0
    @State private var week: FamilyWeek?
    @State private var loading = true
    @State private var showTopSpeed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(0..<6) { n in
                            ChipButton(selected: weeksAgo == n) { weeksAgo = n } label: { Text(weekTitle(n)) }
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 2)
                }

                Text("Weekly driving report").font(.hubTitle)

                if let week {
                    HStack(spacing: 8) {
                        DrivingStatChip(symbol: "gauge.with.dots.needle.67percent", color: .eventSpeeding, value: minutesText(week.speedingSeconds), label: "Speeding")
                        DrivingStatChip(symbol: "iphone", color: .eventPhone, value: minutesText(week.phoneSeconds), label: "Phone use")
                    }
                    HStack(spacing: 8) {
                        DrivingStatChip(symbol: "hare.fill", color: .eventAccel, value: "\(week.rapidAccels)", label: "Fast starts")
                        DrivingStatChip(symbol: "exclamationmark.octagon.fill", color: .eventBraking, value: "\(week.hardBrakes)", label: "Hard braking")
                    }

                    HStack(spacing: 10) {
                        Button { showTopSpeed = true } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Label("Top speed", systemImage: "info.circle").font(.rounded(14, .semibold)).foregroundStyle(.secondary)
                                Text(week.topSpeedKmh > 0 ? Format.speed(kmh: week.topSpeedKmh) : "-").font(.rounded(24, .heavy))
                                if let who = week.people.first(where: { $0.userId == week.topSpeedUserId }) {
                                    Text(who.driver.firstName).font(.rounded(13)).foregroundStyle(.secondary)
                                }
                            }
                            .card()
                        }
                        .buttonStyle(.plain)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Drives").font(.rounded(14, .semibold)).foregroundStyle(.secondary)
                            Text("\(week.drives)").font(.rounded(24, .heavy))
                            Text(Format.distance(km: week.distanceKm)).font(.rounded(13)).foregroundStyle(.secondary)
                        }
                        .card()
                    }

                    Text("Drivers").font(.rounded(20, .heavy)).padding(.top, 4)
                    if week.people.isEmpty {
                        Text("Nobody you can see drove this week.").font(.rounded(15)).foregroundStyle(.secondary)
                    }
                    ForEach(week.people) { person in
                        NavigationLink {
                            PersonDrivingView(driver: person.driver)
                        } label: {
                            HStack(spacing: 14) {
                                PersonAvatar(driver: person.driver, size: 50)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(person.name).font(.rounded(17, .bold))
                                    Text("\(person.drives) \(person.drives == 1 ? "drive" : "drives") · \(Format.distance(km: person.distanceKm))")
                                        .font(.rounded(14)).foregroundStyle(.secondary)
                                    Text(person.riskyEvents == 0 ? "No risky moments" : "\(person.riskyEvents) risky \(person.riskyEvents == 1 ? "moment" : "moments")")
                                        .font(.rounded(13, .semibold))
                                        .foregroundStyle(person.riskyEvents == 0 ? Color.brand : Color.brandDeep)
                                }
                                Spacer()
                                if let score = person.score {
                                    ScoreRing(score: score, size: 46)
                                }
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                            .card(padding: 14, radius: 22)
                        }
                        .buttonStyle(.plain)
                    }
                    Text("Only people who share \"Everything\" with you are shown. Their phones measure speed, braking and phone use on each drive; nothing leaves your family server.")
                        .font(.rounded(13)).foregroundStyle(.secondary)
                } else if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                } else {
                    Text("Couldn't load the report. Check your family server connection.")
                        .font(.rounded(15)).foregroundStyle(.secondary)
                }
            }
            .padding(20)
        }
        .background(Color.hubBackground)
        .navigationTitle("Family driving")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: weeksAgo) {
            loading = true
            week = await app.familyWeek(weeksAgo: weeksAgo)
            loading = false
        }
        .sheet(isPresented: $showTopSpeed) {
            TopSpeedExplainer().presentationDetents([.medium])
        }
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
            Text("\(score)").font(.rounded(size * 0.34, .heavy))
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Score \(score) out of 100")
    }

    private var color: Color { score >= 85 ? Color.brand : score >= 70 ? Color.brandDeep : .red }
}

struct TopSpeedExplainer: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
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
            VStack(spacing: 18) {
                header
                weekPicker
                metricTiles
                chart
                VStack(alignment: .leading, spacing: 14) {
                    if loadingDays {
                        ProgressView().frame(maxWidth: .infinity).padding(30)
                    } else if days.allSatisfy({ $0.drives.isEmpty }) {
                        Text("No drives this week.").font(.rounded(16)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity).padding(30)
                    }
                    ForEach(days.filter { !$0.drives.isEmpty }, id: \.date) { day in
                        Text(day.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                            .font(.sentient(24, .bold))
                            .padding(.top, 8)
                        ForEach(day.drives) { drive in
                            DriveCard(drive: drive, driver: driver)
                        }
                    }
                }
            }
            .padding(20)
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
        .fontDesign(.rounded)
        .task {
            for n in 0..<4 {
                if let person = await app.familyWeek(weeksAgo: n)?.people.first(where: { $0.userId == driver.userId }) {
                    weeks[n] = person
                }
            }
        }
        .task(id: selectedWeek) { await loadDays() }
    }

    private var header: some View {
        VStack(spacing: 8) {
            PersonAvatar(driver: driver, size: 92)
            Text("\(driver.firstName)'s Driving").font(.sentient(32, .bold)).multilineTextAlignment(.center)
            Text("\(Format.distance(km: current?.distanceKm ?? 0)) · Top speed \(Format.speed(kmh: current?.maxSpeedKmh ?? 0))")
                .font(.rounded(17, .semibold))
            if let score = current?.score {
                HStack(spacing: 8) {
                    ScoreRing(score: score, size: 34)
                    Text("Safety score").font(.rounded(14)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.top, 12)
    }

    private var weekPicker: some View {
        HStack {
            Button { withAnimation(.snappy) { selectedWeek += 1 } } label: {
                Image(systemName: "chevron.left").font(.system(size: 17, weight: .bold))
                    .frame(width: 46, height: 46).background(Color.card, in: Circle())
                    .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
            }
            .disabled(selectedWeek >= 3)
            .accessibilityLabel("Earlier week")
            Spacer()
            VStack(spacing: 2) {
                Text(selectedWeek == 0 ? "This week" : selectedWeek == 1 ? "Last week" : "\(selectedWeek) weeks ago").font(.rounded(18, .bold))
                Text(weekDetail(selectedWeek)).font(.rounded(14)).foregroundStyle(.secondary)
            }
            .contentTransition(.opacity)
            Spacer()
            Button { withAnimation(.snappy) { selectedWeek -= 1 } } label: {
                Image(systemName: "chevron.right").font(.system(size: 17, weight: .bold))
                    .frame(width: 46, height: 46).background(Color.chip, in: Circle())
            }
            .disabled(selectedWeek == 0)
            .accessibilityLabel("Later week")
        }
        .foregroundStyle(.primary)
        .padding(8)
        .background(Color.card, in: Capsule())
        .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
    }

    private var metricTiles: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Metric.allCases) { option in
                    let now = option.value(weeks[selectedWeek])
                    let before = option.value(weeks[selectedWeek + 1])
                    Button { withAnimation(.snappy) { metric = option } } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(option.label).font(.rounded(16, .bold)).lineLimit(1)
                            HStack(spacing: 8) {
                                Image(systemName: now < before ? "arrow.down.right" : now > before ? "arrow.up.right" : "arrow.right")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(metric == option ? (option == .drives ? Color.onStrong : .primary) : (now < before ? Color.brand : now > before && option != .drives ? .red : .secondary))
                                Text(option.text(weeks[selectedWeek])).font(.figure(30))
                            }
                        }
                        .foregroundStyle(metric == option && option == .drives ? Color.onStrong : .primary)
                        .padding(16)
                        .frame(minWidth: 130, alignment: .leading)
                        .background(metric == option ? (option == .drives ? Color.strong : option.color.opacity(0.35)) : Color.card,
                                    in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .shadow(color: .black.opacity(0.06), radius: 5, y: 2)
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var chart: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(metric.chartLabel).font(.rounded(14, .bold)).foregroundStyle(.secondary)
            Chart {
                ForEach((0..<4).reversed(), id: \.self) { n in
                    BarMark(x: .value("Week", barLabel(n)), y: .value(metric.label, metric.value(weeks[n]) * grow))
                        .foregroundStyle(n == selectedWeek ? metric.color : metric.color.opacity(0.18))
                        .cornerRadius(12)
                        .annotation(position: .top) {
                            if n == selectedWeek {
                                Text(metric.text(weeks[n])).font(.rounded(13, .bold))
                            }
                        }
                }
            }
            .chartYAxis { AxisMarks(position: .leading) }
            .frame(height: 210)
            .growIn($grow, key: metric.rawValue)
        }
    }

    private var weekSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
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
            HStack(spacing: 14) {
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
