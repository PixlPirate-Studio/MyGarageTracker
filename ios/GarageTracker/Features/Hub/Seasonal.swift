import CoreLocation
import SwiftUI

// Little seasonal touches (snow in winter, hearts on Valentine's Day, a Santa
// to follow on Christmas Eve) and nudges: preset reactions people send each
// other, shown with an animation. Nothing here is a message: no one can type.

// MARK: - Seasons

enum Season: Equatable {
    case none, winter, christmas, newYear, valentines, stPatricks, independence, halloween, thanksgiving

    static func current(_ date: Date = Date()) -> Season {
        let parts = Calendar.current.dateComponents([.month, .day], from: date)
        let month = parts.month ?? 1, day = parts.day ?? 1
        switch (month, day) {
        case (12, 24...25): return .christmas
        case (12, 31), (1, 1): return .newYear
        case (12, _), (1, 2...10): return .winter
        case (2, 13...14): return .valentines
        case (3, 17): return .stPatricks
        case (7, 4): return .independence
        case (10, 25...31): return .halloween
        case (11, 22...28) where isThanksgivingWeek(date): return .thanksgiving
        default: return .none
        }
    }

    private static func isThanksgivingWeek(_ date: Date) -> Bool {
        // The fourth Thursday of November, and the day after.
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
        guard let day = parts.day, let weekday = parts.weekday else { return false }
        return (weekday == 5 || weekday == 6) && day >= 22 && day <= 29
    }

    /// What falls across the map, if anything.
    var particles: [String] {
        switch self {
        case .winter, .christmas: return ["❄︎", "❅", "•"]
        case .newYear: return ["✨", "🎉", "⭐️"]
        case .valentines: return ["❤️", "💕", "💗"]
        case .stPatricks: return ["☘️", "🍀"]
        case .independence: return ["✨", "🎆", "⭐️"]
        case .halloween: return ["🦇", "🍂", "🎃"]
        case .thanksgiving: return ["🍂", "🍁"]
        case .none: return []
        }
    }

    /// Snow is drawn white; the rest are emoji.
    var isSnow: Bool { self == .winter || self == .christmas }

    var greeting: String? {
        switch self {
        case .christmas: return "Merry Christmas from GarageTracker"
        case .newYear: return "Happy New Year!"
        case .valentines: return "Happy Valentine's Day"
        case .stPatricks: return "Happy St. Patrick's Day"
        case .independence: return "Happy Fourth of July"
        case .halloween: return "Happy Halloween"
        case .thanksgiving: return "Happy Thanksgiving"
        default: return nil
        }
    }
}

/// Gently falling particles over the map, drawn with Canvas.
struct SeasonalParticles: View {
    let season: Season
    private let seeds: [(x: Double, speed: Double, size: Double, drift: Double, symbol: Int)] = (0..<36).map { i in
        let r = { (n: Int) -> Double in Double((i * 7919 + n * 104_729) % 1000) / 1000 }
        return (r(1), 0.04 + r(2) * 0.06, 9 + r(3) * 12, r(4) * 2 - 1, Int(r(5) * 1000))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            Canvas { canvas, size in
                let t = context.date.timeIntervalSinceReferenceDate
                let symbols = season.particles
                guard !symbols.isEmpty else { return }
                for seed in seeds {
                    let y = (t * seed.speed + seed.x * 3).truncatingRemainder(dividingBy: 1.2) - 0.1
                    let x = seed.x + sin(t * 0.6 + seed.drift * 3) * 0.03
                    let point = CGPoint(x: x * size.width, y: y * size.height)
                    let symbol = symbols[seed.symbol % symbols.count]
                    var text = Text(symbol).font(.system(size: seed.size))
                    if season.isSnow { text = text.foregroundColor(.white.opacity(0.85)) }
                    canvas.draw(text, at: point)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Santa on Christmas Eve

/// A playful Santa that travels around the world on Christmas Eve, staying
/// where it's around midnight. Entirely made up, for fun.
enum Santa {
    static func isFlying(_ date: Date = Date()) -> Bool {
        Season.current(date) == .christmas
    }

    /// Where the sleigh is now: the line of longitude where it's midnight.
    static func position(_ date: Date = Date()) -> CLLocationCoordinate2D {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let parts = utc.dateComponents([.hour, .minute], from: date)
        let hours = Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
        var longitude = -hours * 15
        if longitude < -180 { longitude += 360 }
        let latitude = 25 * sin(hours * 1.7) + 20
        return .init(latitude: latitude, longitude: longitude)
    }

    struct Stat: Identifiable {
        let emoji: String
        let label: String
        let value: Int
        var id: String { label }
    }

    /// Made-up, ever-growing numbers for the night.
    static func stats(_ date: Date = Date()) -> [Stat] {
        let start = Calendar.current.date(from: DateComponents(year: Calendar.current.component(.year, from: date), month: 12, day: 24)) ?? date
        let seconds = max(0, date.timeIntervalSince(start))
        let base = Int(seconds)
        return [
            Stat(emoji: "🎁", label: "Presents dropped off", value: base * 11_211),
            Stat(emoji: "🍪", label: "Cookies nibbled", value: base * 553),
            Stat(emoji: "🥛", label: "Milk glasses emptied", value: base * 441),
            Stat(emoji: "🦌", label: "Carrots for the reindeer", value: base * 312),
            Stat(emoji: "🐾", label: "Pets who got a scratch", value: base * 66),
        ]
    }

    static func countdown(_ date: Date = Date()) -> DateComponents {
        let year = Calendar.current.component(.year, from: date)
        let christmas = Calendar.current.date(from: DateComponents(year: year, month: 12, day: 25)) ?? date
        return Calendar.current.dateComponents([.hour, .minute, .second], from: date, to: max(christmas, date))
    }
}

struct SantaCard: View {
    @AppStorage("feature.holidayFun") private var holidayFun = true

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Text("🎅").font(.system(size: 44))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Santa's out tonight").font(.hubHeadline)
                        Text(distanceText(context.date)).font(.rounded(15)).foregroundStyle(.secondary)
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(Santa.stats(context.date)) { stat in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(stat.emoji).font(.title2)
                            Text(stat.label).font(.rounded(13, .semibold)).foregroundStyle(.secondary)
                            Text(stat.value.formatted()).font(.rounded(20, .heavy)).monospacedDigit()
                                .contentTransition(.numericText())
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color.chip, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                let left = Santa.countdown(context.date)
                if (left.hour ?? 0) + (left.minute ?? 0) + (left.second ?? 0) > 0 {
                    HStack(spacing: 8) {
                        countdownBox(left.hour ?? 0, "hours")
                        countdownBox(left.minute ?? 0, "mins")
                        countdownBox(left.second ?? 0, "secs")
                    }
                }
                Button("Hide holiday fun") { holidayFun = false }
                    .font(.rounded(14, .semibold))
            }
            .card()
            .background(
                LinearGradient(colors: [.red.opacity(0.12), .green.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            )
        }
    }

    private func countdownBox(_ value: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text("\(value)").font(.rounded(24, .heavy)).foregroundStyle(Color.brand).monospacedDigit()
            Text(label).font(.rounded(12, .semibold)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func distanceText(_ date: Date) -> String {
        let spot = Santa.position(date)
        guard let me = CLLocationManager().location else { return "Making deliveries around the world" }
        let km = me.distance(from: CLLocation(latitude: spot.latitude, longitude: spot.longitude)) / 1000
        return "Making deliveries, about \(Format.distance(km: km)) from you"
    }
}

// MARK: - Nudges

/// The preset reactions people can send. No free text, ever.
struct NudgeKind: Identifiable, Hashable {
    let id: String
    let emoji: String
    let label: String
    /// What the other person sees: "Sam sent you love".
    let received: String
    let burst: [String]

    static let all: [NudgeKind] = [
        NudgeKind(id: "love", emoji: "❤️", label: "Love you", received: "sent you love", burst: ["❤️", "💕", "💖"]),
        NudgeKind(id: "hug", emoji: "🤗", label: "Hug", received: "sent you a hug", burst: ["🤗", "💛"]),
        NudgeKind(id: "thumbs_up", emoji: "👍", label: "Nice!", received: "gave you a thumbs up", burst: ["👍", "✨"]),
        NudgeKind(id: "drive_safe", emoji: "🚗", label: "Drive safe", received: "says drive safe", burst: ["🚗", "🛡️", "💙"]),
        NudgeKind(id: "come_home", emoji: "🏡", label: "Come home", received: "would like you to come home", burst: ["🏡", "💛"]),
        NudgeKind(id: "proud", emoji: "🌟", label: "Proud of you", received: "is proud of you", burst: ["🌟", "⭐️", "✨"]),
        NudgeKind(id: "miss_you", emoji: "🥺", label: "Miss you", received: "misses you", burst: ["🥺", "💞"]),
        NudgeKind(id: "snowball", emoji: "☃️", label: "Snowball", received: "threw a snowball at you!", burst: ["❄️", "⚪️", "❄️"]),
        NudgeKind(id: "pumpkin", emoji: "🎃", label: "Boo!", received: "says boo!", burst: ["🎃", "🦇", "👻"]),
        NudgeKind(id: "fireworks", emoji: "🎆", label: "Celebrate", received: "is celebrating with you", burst: ["🎆", "🎇", "✨"]),
        NudgeKind(id: "flowers", emoji: "💐", label: "Flowers", received: "sent you flowers", burst: ["💐", "🌷", "🌸"]),
    ]

    static func find(_ id: String) -> NudgeKind { all.first { $0.id == id } ?? all[0] }

    /// What to offer right now: the everyday ones, plus a seasonal one.
    static func available(_ season: Season = .current()) -> [NudgeKind] {
        var ids = ["love", "hug", "drive_safe", "come_home", "thumbs_up", "proud", "miss_you"]
        switch season {
        case .winter, .christmas: ids.insert("snowball", at: 0)
        case .halloween: ids.insert("pumpkin", at: 0)
        case .newYear, .independence: ids.insert("fireworks", at: 0)
        case .valentines: ids.insert("flowers", at: 0)
        default: break
        }
        return ids.map(find)
    }
}

/// A row of nudge chips to send someone.
struct NudgeRow: View {
    @Environment(AppModel.self) private var app
    let person: Driver
    @State private var sent: NudgeKind?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(NudgeKind.available()) { kind in
                        Button {
                            send(kind)
                        } label: {
                            HStack(spacing: 6) {
                                Text(kind.emoji)
                                Text(kind.label).font(.rounded(15, .semibold))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Color.card, in: Capsule())
                            .shadow(color: .black.opacity(0.08), radius: 4, y: 1)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Send \(kind.label)")
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 4)
            }
            if let error {
                Text(error).font(.footnote).foregroundStyle(.red)
            }
        }
        .overlay {
            if let sent {
                NudgeBurst(kind: sent, caption: nil) { self.sent = nil }
                    .allowsHitTesting(false)
            }
        }
    }

    private func send(_ kind: NudgeKind) {
        sent = kind
        error = nil
        Task {
            do { try await app.sendNudge(kind.id, to: person.userId) } catch {
                self.error = errorText(error)
            }
        }
    }
}

/// Emoji that pop up and float away, with an optional caption.
struct NudgeBurst: View {
    let kind: NudgeKind
    let caption: String?
    var done: () -> Void
    @State private var start = Date()

    static func size(_ i: Int) -> CGFloat {
        CGFloat(26 + (i * 13) % 22)
    }

    static func offset(_ i: Int, _ t: Double) -> CGSize {
        let angle = Double(i) * 0.9
        let speed = 120.0 + Double((i * 37) % 90)
        let x = cos(angle) * speed * min(t, 1.6) * 0.8
        let y = -abs(sin(angle)) * speed * t - 40 * t * t + 30
        return CGSize(width: x, height: y)
    }

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSince(start)
            ZStack {
                ForEach(0..<18, id: \.self) { i in
                    Text(kind.burst[i % kind.burst.count])
                        .font(.system(size: Self.size(i)))
                        .offset(Self.offset(i, t))
                        .opacity(max(0, 1 - t / 1.8))
                        .scaleEffect(min(1, t * 4))
                }
                if let caption {
                    Text(caption)
                        .font(.rounded(17, .bold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                        .opacity(t < 2.4 ? 1 : max(0, 1 - (t - 2.4) * 2))
                        .offset(y: 120)
                }
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(caption == nil ? 1.9 : 3))
            done()
        }
    }
}

/// Shows nudges that arrived for you, one after another, over everything.
struct IncomingNudges: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let next = app.incomingNudges.first {
            ZStack {
                Color.black.opacity(0.15).ignoresSafeArea()
                VStack(spacing: 10) {
                    PersonAvatar(driver: Driver(userId: next.fromUserId, name: next.fromName, avatarUrl: next.fromAvatarUrl, markerColor: nil, seenAt: nil), size: 84)
                    Text(NudgeKind.find(next.kind).emoji).font(.system(size: 56))
                }
                NudgeBurst(kind: NudgeKind.find(next.kind), caption: "\(next.fromName.split(separator: " ").first.map(String.init) ?? next.fromName) \(NudgeKind.find(next.kind).received)") {
                    if !app.incomingNudges.isEmpty { app.incomingNudges.removeFirst() }
                }
                .id(next.id)
            }
            .transition(.opacity)
            .onTapGesture { if !app.incomingNudges.isEmpty { app.incomingNudges.removeFirst() } }
            .sensoryFeedback(.success, trigger: next.id)
        }
    }
}
