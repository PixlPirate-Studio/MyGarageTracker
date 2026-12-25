import MapKit
import SwiftUI

/// Someone's card inside the map's pull-up panel (the map stays bright and
/// usable above it): where they are and for how long, their battery, today's
/// stops and drives, and their driving this week.
struct PersonPanelContent: View {
    @Environment(AppModel.self) private var app
    let person: LivePerson
    /// Tells the map how long they've been where they are, for its bubble.
    var onSince: (Date?) -> Void = { _ in }

    @AppStorage(FeatureFlag.timeline.key) private var showTimeline = true
    @State private var address: String?
    @State private var day: HistoryDay?
    @State private var drives: [DayDrive] = []
    @State private var report: DrivingReport?
    @State private var showDriving = false
    @State private var loaded = false

    private var isMe: Bool { person.driver.userId == app.profile?.userId }

    /// The stop they're at now, if they're still there.
    private var currentStop: HistoryDay.Stop? {
        guard let last = day?.stops.max(by: { $0.startedAt < $1.startedAt }),
              Date().timeIntervalSince(last.endedAt) < 15 * 60 else { return nil }
        return last
    }

    private var isDriving: Bool {
        Date().timeIntervalSince(person.timestamp) < MapLabel.liveWindow && (person.speedKmh ?? 0) >= 8
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            statusCard
            if !person.isPaused && showTimeline { todaySection }
            if let report, report.drives > 0 {
                Button { showDriving = true } label: { drivingCard(report) }
                    .buttonStyle(PressableStyle())
            }
        }
        .sheet(isPresented: $showDriving) {
            NavigationStack { PersonDrivingView(driver: person.driver) }
        }
        .task(id: person.driver.userId) {
            loaded = false
            address = person.isApproximate
                ? await PersonDetailView.area(for: person.coordinate)
                : await PersonDetailView.address(for: person.coordinate)
            if !person.isPaused {
                day = await app.historyDay(userId: person.driver.userId, date: Date())
                report = await app.drivingReport(userId: person.driver.userId)
                if let day { drives = DayDrive.split(day, summaries: report?.recent ?? []) }
            }
            onSince(currentStop?.startedAt)
            loaded = true
        }
    }

    // MARK: Where they are

    private var statusCard: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(headline).font(.sentient(24, .bold)).lineLimit(2)
                    if Date().timeIntervalSince(person.timestamp) < MapLabel.liveWindow {
                        Circle().fill(Color.brand).frame(width: 10, height: 10).accessibilityLabel("Live")
                    }
                }
                if let since = currentStop?.startedAt, !isDriving {
                    Text("Since \(since.formatted(.dateTime.weekday(.abbreviated).hour().minute()))")
                        .font(.rounded(16)).foregroundStyle(.secondary)
                }
                if let address, person.atPlace == nil || isDriving {
                    Text(person.isApproximate ? "Near \(address)" : address)
                        .font(.rounded(15)).foregroundStyle(.secondary).lineLimit(2)
                }
                Text("Updated \(Format.ago(person.timestamp))").font(.rounded(13)).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
            GTIcon(name: placeIconName, symbol: placeSymbol, size: 46)
                .foregroundStyle(Color.brand)
                .frame(width: 84, height: 84)
                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .card()
    }

    private var headline: String {
        if let note = person.privacyNote { return note }
        if isDriving { return "Driving · \(Format.speed(kmh: person.speedKmh ?? 0))" }
        if let place = person.atPlace { return "At \(place)" }
        if let name = currentStop?.placeName { return "At \(name)" }
        return Date().timeIntervalSince(person.timestamp) < MapLabel.liveWindow ? "Here now" : "Last seen \(Format.ago(person.timestamp))"
    }

    private var placeIconName: String {
        if isDriving { return "place-driving" }
        let name = (person.atPlace ?? "").lowercased()
        if name.contains("home") { return "place-home" }
        if name.contains("work") { return "place-work" }
        if name.contains("school") { return "place-school" }
        return "place-other"
    }

    private var placeSymbol: String {
        switch placeIconName {
        case "place-driving": return "car.fill"
        case "place-home": return "house.fill"
        case "place-work": return "briefcase.fill"
        case "place-school": return "graduationcap.fill"
        default: return "mappin.circle.fill"
        }
    }

    // MARK: Today

    /// Stops and drives in time order, newest first.
    private enum Item: Identifiable {
        case stop(HistoryDay.Stop)
        case drive(DayDrive)
        var id: Date {
            switch self {
            case let .stop(s): return s.startedAt
            case let .drive(d): return d.start.addingTimeInterval(0.5)
            }
        }
        var time: Date { id }
    }

    private var items: [Item] {
        let stops = (day?.stops ?? []).map(Item.stop)
        return (stops + drives.map(Item.drive)).sorted { $0.time > $1.time }
    }

    private var todaySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                .font(.sentient(22, .bold))
                .padding(.top, 4)
            if !loaded {
                ProgressView().frame(maxWidth: .infinity).padding()
            } else if items.isEmpty {
                Text("Nothing yet today.").font(.rounded(15)).foregroundStyle(.secondary).card()
            }
            ForEach(items) { item in
                switch item {
                case let .drive(drive): DriveCard(drive: drive, driver: person.driver)
                case let .stop(stop): StopCard(stop: stop, isNow: stop.id == currentStop?.id)
                }
            }
        }
    }

    private func drivingCard(_ report: DrivingReport) -> some View {
        HStack(spacing: 14) {
            if let score = report.score { ScoreRing(score: score, size: 52) }
            VStack(alignment: .leading, spacing: 3) {
                Text("Driving this week").font(.rounded(18, .bold))
                Text("\(report.drives) drives · \(Format.distance(km: report.distanceKm)) · top \(Format.speed(kmh: report.maxSpeedKmh))")
                    .font(.rounded(14)).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }
        .foregroundStyle(.primary)
        .card()
    }
}

/// A place they stayed: "At Home · 4:12 – 5:56pm · 1h 44m".
struct StopCard: View {
    let stop: HistoryDay.Stop
    let isNow: Bool
    @State private var name: String?

    private var length: String {
        let minutes = Int((isNow ? Date() : stop.endedAt).timeIntervalSince(stop.startedAt) / 60)
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("At \(stop.placeName ?? name ?? "…")").font(.sentient(21, .bold)).lineLimit(2)
                Text(isNow ? "Since \(stop.startedAt.formatted(date: .omitted, time: .shortened))"
                     : "\(stop.startedAt.formatted(date: .omitted, time: .shortened)) – \(stop.endedAt.formatted(date: .omitted, time: .shortened))")
                    .font(.rounded(15)).foregroundStyle(.secondary)
                Label(length, systemImage: "clock")
                    .font(.rounded(14, .bold))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Color.chip, in: Capsule())
            }
            Spacer()
            GTIcon(name: stop.placeName?.lowercased().contains("home") == true ? "place-home" : "place-other",
                   symbol: stop.placeName?.lowercased().contains("home") == true ? "house.fill" : "mappin.circle.fill", size: 34)
                .foregroundStyle(Color.brand)
                .frame(width: 64, height: 64)
                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .card()
        .task { if stop.placeName == nil { name = await PlaceNamer.name(for: stop.coordinate) } }
    }
}

/// The buttons along the bottom while someone's card is open: directions
/// (with how long it'd take), ring their phone, and a place alert.
struct PersonActionBar: View {
    @Environment(AppModel.self) private var app
    let person: LivePerson
    @State private var eta: TimeInterval?
    @State private var rang = false
    @State private var rule: ArrivalRule?
    @State private var members: [FamilyMember] = []

    private var isMe: Bool { person.driver.userId == app.profile?.userId }

    var body: some View {
        HStack(spacing: 10) {
            if !person.isPaused && !isMe {
                DirectionsButton(spot: person.coordinate, name: person.driver.name) {
                    chip(eta.map { "\(max(1, Int($0 / 60))) min" } ?? "Directions", "arrow.triangle.turn.up.right.diamond")
                }
            }
            if !isMe && (app.isConnected || app.isDemo) {
                Button {
                    Task {
                        try? await app.ring(person.driver.userId)
                        rang = true
                    }
                } label: { chip(rang ? "Ringing" : "Ring phone", rang ? "bell.and.waves.left.and.right.fill" : "bell") }
                Button {
                    Task {
                        members = (try? await app.members()) ?? []
                        let place = app.places.first
                        rule = ArrivalRule(id: 0, userId: person.driver.userId, placeId: place?.id ?? 0, kind: "arrive_by",
                                           days: "1111100", minute: 8 * 60, enabled: true,
                                           personName: person.driver.name, placeName: place?.name ?? "")
                    }
                } label: { chip("Place alert", "mappin.and.ellipse") }
            }
        }
        .buttonStyle(PressableStyle())
        .padding(.horizontal, 12)
        .sheet(item: $rule) { rule in
            NavigationStack { ArrivalRuleEditView(rule: rule, isNew: true, members: members) }
        }
        .task(id: person.driver.userId) {
            guard !isMe, !person.isPaused, let here = CLLocationManager().location?.coordinate else { return }
            let request = MKDirections.Request()
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: here))
            request.destination = MKMapItem(placemark: MKPlacemark(coordinate: person.coordinate))
            request.transportType = .automobile
            eta = try? await MKDirections(request: request).calculateETA().expectedTravelTime
        }
    }

    private func chip(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
            Text(title).font(.rounded(16, .bold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 54)
        .background(Color.card, in: Capsule())
        .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
    }
}
