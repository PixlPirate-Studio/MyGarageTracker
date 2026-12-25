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

/// One coloured stat chip: count of speeding, phone use, fast starts, hard braking.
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
                                        .foregroundStyle(person.riskyEvents == 0 ? .green : .orange)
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

    private var color: Color { score >= 85 ? .green : score >= 70 ? .orange : .red }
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
    let driver: Driver
    @State private var weeks: [Int: FamilyWeek.Person] = [:]
    @State private var selectedWeek = 0
    @State private var metric: Metric = .speeding
    @State private var grow = 0.0
    @State private var recent: [DriveSummary] = []

    enum Metric: String, CaseIterable, Identifiable {
        case speeding, phone, accel, braking
        var id: String { rawValue }
        var label: String {
            switch self {
            case .speeding: return "Speeding"
            case .phone: return "Phone use"
            case .accel: return "Fast starts"
            case .braking: return "Hard braking"
            }
        }
        var symbol: String {
            switch self {
            case .speeding: return "gauge.with.dots.needle.67percent"
            case .phone: return "iphone"
            case .accel: return "hare.fill"
            case .braking: return "exclamationmark.octagon.fill"
            }
        }
        var color: Color {
            switch self {
            case .speeding: return .eventSpeeding
            case .phone: return .eventPhone
            case .accel: return .eventAccel
            case .braking: return .eventBraking
            }
        }
        func value(_ p: FamilyWeek.Person?) -> Double {
            guard let p else { return 0 }
            switch self {
            case .speeding: return Double(p.speedingSeconds) / 60
            case .phone: return Double(p.phoneSeconds) / 60
            case .accel: return Double(p.rapidAccels)
            case .braking: return Double(p.hardBrakes)
            }
        }
        func text(_ p: FamilyWeek.Person?) -> String {
            guard let p else { return "0" }
            switch self {
            case .speeding: return minutesText(p.speedingSeconds)
            case .phone: return minutesText(p.phoneSeconds)
            case .accel: return "\(p.rapidAccels)"
            case .braking: return "\(p.hardBrakes)"
            }
        }
    }

    private var current: FamilyWeek.Person? { weeks[selectedWeek] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    PersonAvatar(driver: driver, size: 60)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(driver.name).font(.hubTitle).lineLimit(1).minimumScaleFactor(0.7)
                        Text("\(current?.drives ?? 0) drives · \(Format.distance(km: current?.distanceKm ?? 0))")
                            .font(.rounded(15)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let score = current?.score { ScoreRing(score: score, size: 52) }
                }

                HStack {
                    Button { if selectedWeek < 3 { selectedWeek += 1 } } label: { Image(systemName: "chevron.left") }
                        .disabled(selectedWeek >= 3)
                        .accessibilityLabel("Earlier week")
                    Spacer()
                    Text(weekTitle(selectedWeek)).font(.rounded(17, .bold))
                    Spacer()
                    Button { if selectedWeek > 0 { selectedWeek -= 1 } } label: { Image(systemName: "chevron.right") }
                        .disabled(selectedWeek == 0)
                        .accessibilityLabel("Later week")
                }
                .font(.system(size: 17, weight: .bold))
                .padding(.horizontal, 6)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(Metric.allCases) { option in
                        Button { metric = option } label: {
                            DrivingStatChip(symbol: option.symbol, color: option.color, value: option.text(current), label: option.label, selected: metric == option)
                        }
                        .buttonStyle(.plain)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("\(metric.label), last 4 weeks").font(.rounded(17, .bold))
                    Chart {
                        ForEach((0..<4).reversed(), id: \.self) { n in
                            BarMark(
                                x: .value("Week", n == 0 ? "This wk" : n == 1 ? "Last wk" : "\(n) wks ago"),
                                y: .value(metric.label, metric.value(weeks[n]) * grow)
                            )
                            .foregroundStyle(n == selectedWeek ? metric.color : metric.color.opacity(0.35))
                            .cornerRadius(8)
                        }
                    }
                    .chartYAxis { AxisMarks(position: .leading) }
                    .frame(height: 170)
                    .growIn($grow, key: metric.label)
                }
                .card()

                Text("Recent drives").font(.rounded(20, .heavy))
                if recent.isEmpty {
                    Text("No drives to show.").font(.rounded(15)).foregroundStyle(.secondary)
                }
                ForEach(recent) { drive in
                    DriveSummaryCard(drive: drive)
                }
            }
            .padding(20)
        }
        .background(Color.hubBackground)
        .navigationTitle("Driving")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            for n in 0..<4 {
                if let person = await app.familyWeek(weeksAgo: n)?.people.first(where: { $0.userId == driver.userId }) {
                    weeks[n] = person
                }
            }
            recent = await app.drivingReport(userId: driver.userId)?.recent ?? []
        }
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
                    Label("\(drive.events)", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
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
