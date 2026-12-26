import CoreLocation
import SwiftUI

/// One risky moment on a drive: when, how bad, and where.
struct DrivingEvent: Identifiable, Hashable {
    enum Severity: String { case minor = "Minor", moderate = "Moderate", severe = "Severe" }

    let id: String
    let kind: DriveEventKind
    let time: Date
    /// How long it lasted (speeding and phone use).
    var seconds: Int = 0
    var speedKmh: Double? = nil
    var limitKmh: Double? = nil
    var place: String? = nil
    let severity: Severity

    /// "74 mph in a 55 mph zone (+19 mph)", "Phone picked up for 2 min".
    var detail: String {
        switch kind {
        case .speeding:
            if let speedKmh, let limitKmh {
                let s = Units.displaySpeed(kmh: speedKmh), l = Units.displaySpeed(kmh: limitKmh)
                return "\(Int(s.rounded())) \(Units.speedUnit) in a \(Int(l.rounded())) \(Units.speedUnit) zone (+\(Int((s - l).rounded())) \(Units.speedUnit))"
            }
            return "Over your speeding setting"
        case .phone: return "Phone used while moving"
        case .accel:
            return speedKmh.map { "Sped up hard to \(Int(Units.displaySpeed(kmh: $0).rounded())) \(Units.speedUnit)" } ?? "Sudden burst of speed"
        case .braking:
            return speedKmh.map { "Sudden stop from \(Int(Units.displaySpeed(kmh: $0).rounded())) \(Units.speedUnit)" } ?? "Sudden stop"
        }
    }
}

/// What a kind of event means, and each time it happened.
struct EventDetailSheet: View {
    let kind: DriveEventKind
    let count: Int
    let events: [DrivingEvent]
    let periodWord: String
    let rangeText: String
    /// Tap a time to watch that drive from the moment it happened.
    var onOpen: ((DrivingEvent) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    private var totalSeconds: Int { events.reduce(0) { $0 + $1.seconds } }

    private var subtitle: String {
        var parts = ["\(count) \(count == 1 ? "time" : "times") \(periodWord)"]
        if (kind == .speeding || kind == .phone), totalSeconds > 0 {
            parts.append("\(max(1, totalSeconds / 60)) min total" + (kind == .speeding ? " over the limit" : ""))
        }
        return parts.joined(separator: " • ")
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Image(systemName: kind.symbol)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(kind.color)
                            .frame(width: 52, height: 52)
                            .background(kind.color.opacity(0.16), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(kind.title).font(.system(size: 26, weight: .bold))
                            Text(subtitle).font(.system(size: 14)).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.top, 8)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("WHAT IS \(kind.title.uppercased())?").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                        Text(kind.explanation + " Each one takes points off the safety score.").font(.system(size: 15))
                    }

                    if count == 0 {
                        Label("None \(periodWord). Nice driving!", systemImage: "checkmark.seal.fill")
                            .font(.system(size: 15, weight: .medium)).foregroundStyle(Color.brand)
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.brand.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else if events.isEmpty {
                        Text("The time and place of each one show up in the drive it happened on.")
                            .font(.system(size: 14)).foregroundStyle(.secondary)
                    } else {
                        Text("WHEN IT HAPPENED (\(rangeText.uppercased()))").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                        ForEach(events) { event in
                            if let onOpen {
                                Button { onOpen(event) } label: { row(event) }.buttonStyle(.plain)
                            } else {
                                row(event)
                            }
                        }
                        let counts = [DrivingEvent.Severity.severe, .moderate, .minor].compactMap { level -> String? in
                            let n = events.filter { $0.severity == level }.count
                            return n == 0 ? nil : "\(n) \(level.rawValue)"
                        }
                        Text(counts.joined(separator: " • "))
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 10).frame(height: 28)
                            .background(Color.chip, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 12)
            }
            Button { dismiss() } label: {
                Text("Got it").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 52)
                    .background(Color.navy, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 18).padding(.bottom, 8)
        }
        .padding(.top, 12)
        .background(Color.hubBackground)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func row(_ event: DrivingEvent) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(event.time.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()) + " • " + event.time.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                severityTag(event.severity)
            }
            .foregroundStyle(.primary)
            HStack(spacing: 8) {
                Image(systemName: kind.symbol).foregroundStyle(kind.color)
                Text(event.detail)
            }
            .font(.system(size: 15))
            let extra = [event.seconds > 0 ? "Duration: \(max(1, event.seconds / 60)) min" : nil, event.place].compactMap { $0 }
            HStack {
                if !extra.isEmpty {
                    Text(extra.joined(separator: " • ")).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                if onOpen != nil {
                    Label("Watch", systemImage: "play.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.brand)
                }
            }
        }
        .padding(12)
        .padding(.leading, 4)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(kind.color).frame(width: 4).padding(.vertical, 10).padding(.leading, 4)
        }
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
    }

    private func severityTag(_ level: DrivingEvent.Severity) -> some View {
        let color: Color = level == .severe ? .red : level == .moderate ? .orange : Color(red: 0.85, green: 0.6, blue: 0)
        return Label(level.rawValue, systemImage: level == .severe ? "octagon.fill" : "exclamationmark.triangle.fill")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 8).frame(height: 26)
            .background(color.opacity(0.14), in: Capsule())
    }
}

/// The demo family's drives: the same made-up drives everywhere (weekly
/// report, insights, each drive), with different habits per person.
enum DemoDrives {
    private static let streets = ["I-70 Eastbound", "S Main St", "Columbus Ave", "Meridian St", "Washington St", "College Ave", "Keystone Ave", "I-465 North"]

    /// How each person drives: how many drives a day and how often things happen (out of 12).
    private struct Habits {
        let perDay: [Int]          // Mon...Sun
        let km: Double
        let speeding: Int
        let braking: Int
        let accel: Int
        let phone: Int
        let fast: Double           // how far over the limit, km/h
    }

    private static func habits(_ userId: Int) -> Habits {
        switch userId {
        case 2: return Habits(perDay: [2, 2, 2, 2, 2, 1, 0], km: 9, speeding: 1, braking: 2, accel: 0, phone: 3, fast: 14)
        case 3: return Habits(perDay: [1, 2, 1, 1, 2, 2, 1], km: 7, speeding: 6, braking: 5, accel: 4, phone: 3, fast: 26)
        default: return Habits(perDay: [2, 2, 2, 2, 2, 2, 1], km: 11, speeding: 2, braking: 1, accel: 1, phone: 0, fast: 16)
        }
    }

    static func drives(userId: Int, in range: DateInterval) -> [InsightDrive] {
        let cal = Calendar.current
        let h = habits(userId)
        var out: [InsightDrive] = []
        var day = cal.startOfDay(for: range.start)
        let now = Date()
        while day < range.end && day <= now {
            let weekday = (cal.component(.weekday, from: day) + 5) % 7 // Monday = 0
            let ordinal = Int(day.timeIntervalSince1970 / 86_400)
            for n in 0..<h.perDay[weekday] {
                let startHour = n == 0 ? 7.4 + Double(userId) * 0.2 : 17.3 + Double(userId) * 0.25
                let start = day.addingTimeInterval(startHour * 3600)
                let minutes = 18 + Double((ordinal + n * 5 + userId) % 12)
                let end = start.addingTimeInterval(minutes * 60)
                guard end <= now, range.contains(start) else { continue }
                let seed = ordinal * 31 + n * 7 + userId * 13
                let route = n == 0 ? DemoData.demoRoute : Array(DemoData.demoRoute.reversed())
                let basePoints = route.enumerated().map { i, p in
                    HistoryDay.Point(latitude: p[0], longitude: p[1],
                                     timestamp: start.addingTimeInterval(minutes * 60 * Double(i) / Double(route.count - 1)),
                                     speedKmh: 40 + Double((i * 17 + seed) % 45))
                }
                var events: [DrivingEvent] = []
                var points = basePoints
                func at(_ fraction: Double) -> Date { start.addingTimeInterval(minutes * 60 * fraction) }
                func street(_ k: Int) -> String { streets[(seed + k) % streets.count] }
                if seed % 12 < h.speeding {
                    let limit = [56.0, 64, 89, 72][seed % 4]
                    let over = h.fast * (0.6 + Double(seed % 5) / 10)
                    let secs = 120 + (seed % 5) * 60
                    events.append(DrivingEvent(id: "s\(seed)", kind: .speeding, time: at(0.4), seconds: secs, speedKmh: limit + over, limitKmh: limit,
                                               place: street(1), severity: over >= 24 ? .severe : over >= 16 ? .moderate : .minor))
                }
                if (seed / 3) % 12 < h.braking {
                    let from = 50 + Double(seed % 30)
                    events.append(DrivingEvent(id: "b\(seed)", kind: .braking, time: at(0.75), speedKmh: from, place: street(2),
                                               severity: from > 70 ? .severe : from > 60 ? .moderate : .minor))
                }
                if (seed / 5) % 12 < h.accel {
                    events.append(DrivingEvent(id: "a\(seed)", kind: .accel, time: at(0.1), speedKmh: 55 + Double(seed % 25), place: street(3),
                                               severity: seed % 3 == 0 ? .moderate : .minor))
                }
                if (seed / 7) % 12 < h.phone {
                    let secs = 40 + (seed % 4) * 30
                    events.append(DrivingEvent(id: "p\(seed)", kind: .phone, time: at(0.55), seconds: secs, place: street(4),
                                               severity: secs >= 120 ? .severe : secs >= 70 ? .moderate : .minor))
                }
                // Show the speeding on the replay too.
                for e in events where e.kind == .speeding {
                    if let i = points.indices.min(by: { abs(points[$0].timestamp!.timeIntervalSince(e.time)) < abs(points[$1].timestamp!.timeIntervalSince(e.time)) }) {
                        let p = points[i]
                        points[i] = HistoryDay.Point(latitude: p.latitude, longitude: p.longitude, timestamp: p.timestamp, speedKmh: e.speedKmh)
                    }
                }
                let km = h.km * (0.85 + Double(seed % 4) / 10)
                let top = events.compactMap(\.speedKmh).max() ?? (60 + Double(seed % 25))
                let sorted = events.sorted { $0.time > $1.time }
                let probe = InsightDrive(id: "", start: start, end: end, distanceKm: km, maxSpeedKmh: top, events: sorted,
                                         coordinates: [], fromName: nil, toName: nil, dayDrive: nil)
                var drive = DayDrive(id: start, start: start, end: end, points: points,
                                     from: points.first!.coordinate, to: points.last!.coordinate,
                                     fromPlace: n == 0 ? "Home" : "Work", toPlace: n == 0 ? "Work" : "Home",
                                     distanceKm: km, topSpeedKmh: top,
                                     summary: DriveSummary(id: seed, startedAt: start, endedAt: end, distanceKm: km, maxSpeedKmh: top,
                                                           hardBrakes: probe.hardBrakes, rapidAccels: probe.rapidAccels,
                                                           speedingSeconds: probe.speedingSeconds, phoneSeconds: probe.phoneSeconds, score: probe.score))
                drive.events = sorted
                out.append(InsightDrive(id: "demo-\(userId)-\(seed)", start: start, end: end, distanceKm: km, maxSpeedKmh: top,
                                        events: events.sorted { $0.time > $1.time }, coordinates: points.map(\.coordinate),
                                        fromName: drive.fromPlace, toName: drive.toPlace, dayDrive: drive))
            }
            day = cal.date(byAdding: .day, value: 1, to: day) ?? range.end
        }
        return out.sorted { $0.start > $1.start }
    }
}
