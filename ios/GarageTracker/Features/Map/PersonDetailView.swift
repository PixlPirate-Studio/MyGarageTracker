import MapKit
import SwiftUI

/// One family member: where they are, their day, their driving, and a few
/// things you can do (ring their phone, a no-show alert, a nudge).
struct PersonDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let person: LivePerson

    @State private var address: String?
    @State private var stops: [HistoryDay.Stop] = []
    @AppStorage(FeatureFlag.timeline.key) private var showTimeline = true
    @AppStorage(FeatureFlag.nudges.key) private var nudgesOn = true
    @State private var route: [CLLocationCoordinate2D] = []
    @State private var report: DrivingReport?
    @State private var rang = false
    @State private var note: String?
    @State private var noShow: ArrivalRule?
    @State private var members: [FamilyMember] = []
    @State private var showDriving = false

    private var isMe: Bool { person.driver.userId == app.profile?.userId }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    actions
                    if nudgesOn && !isMe && (app.isConnected || app.isDemo) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Send a nudge").font(.rounded(15, .bold)).foregroundStyle(.secondary)
                            NudgeRow(person: person.driver)
                        }
                    }
                    if let note {
                        Text(note).font(.rounded(14)).foregroundStyle(.secondary)
                    }
                    todayCard
                    if let report {
                        Button { showDriving = true } label: { drivingCard(report) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
            .background(Color.hubBackground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .navigationDestination(isPresented: $showDriving) {
                PersonDrivingView(driver: person.driver)
            }
            .sheet(item: $noShow) { rule in
                NavigationStack {
                    ArrivalRuleEditView(rule: rule, isNew: true, members: members)
                }
            }
            .task {
                address = person.isApproximate
                    ? await Self.area(for: person.coordinate)
                    : await Self.address(for: person.coordinate)
                let day = person.isPaused ? nil : await app.historyDay(userId: person.driver.userId, date: Date())
                route = day?.points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) } ?? []
                stops = day?.stops ?? []
                report = await app.drivingReport(userId: person.driver.userId)
            }
        }
        .fontDesign(.rounded)
    }

    private var header: some View {
        HStack(spacing: 16) {
            ZStack(alignment: .bottom) {
                DriverMapIcon(driver: person.driver, size: 76)
                if let battery = person.batteryPct {
                    BatteryChip(percent: battery).offset(y: 12)
                }
            }
            .padding(.bottom, person.batteryPct == nil ? 0 : 10)
            VStack(alignment: .leading, spacing: 4) {
                Text(person.driver.name).font(.hubTitle).lineLimit(1).minimumScaleFactor(0.7)
                Text(status).font(.rounded(16, .semibold)).foregroundStyle(Color.brand)
                if let address {
                    Text(person.privacyNote == nil ? address : "Near \(address)")
                        .font(.rounded(14)).foregroundStyle(.secondary).lineLimit(2)
                }
                Text("Updated \(Format.ago(person.timestamp))").font(.rounded(13)).foregroundStyle(.tertiary)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if !isMe && (app.isConnected || app.isDemo) {
                actionButton(rang ? "Ringing" : "Ring phone", "speaker.wave.3.fill") {
                    Task {
                        do {
                            try await app.ring(person.driver.userId)
                            rang = true
                            note = "\(person.driver.firstName)'s phone will ring loudly for 30 seconds if GarageTracker is open, or get an alert if it isn't."
                        } catch { note = errorText(error) }
                    }
                }
                actionButton("No-show alert", "clock.badge.exclamationmark") {
                    Task {
                        members = (try? await app.members()) ?? []
                        let place = app.places.first
                        noShow = ArrivalRule(
                            id: 0, userId: person.driver.userId, placeId: place?.id ?? 0, kind: "arrive_by",
                            days: "1111100", minute: 8 * 60, enabled: true,
                            personName: person.driver.name, placeName: place?.name ?? ""
                        )
                    }
                }
            }
            if !person.isPaused {
                actionButton("Directions", "arrow.triangle.turn.up.right.diamond.fill") {
                    let item = MKMapItem(placemark: MKPlacemark(coordinate: person.coordinate))
                    item.name = person.driver.name
                    item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
                }
            }
        }
    }

    private func actionButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 20, weight: .semibold))
                Text(title).font(.rounded(13, .bold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .foregroundStyle(Color.brand)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
    }

    private var todayCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Today").font(.rounded(20, .heavy))
            Map(initialPosition: .automatic) {
                if route.count >= 2 {
                    MapPolyline(coordinates: route).stroke(Color.brand, lineWidth: 4)
                }
                Annotation(person.driver.firstName, coordinate: person.coordinate) {
                    DriverMapIcon(driver: person.driver, size: 30)
                }
            }
            .frame(height: 200)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .allowsHitTesting(false)
            if person.isPaused {
                Text("\(person.driver.firstName) paused sharing, so the day's history is hidden.")
                    .font(.rounded(14)).foregroundStyle(.secondary)
            } else if showTimeline && !stops.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    TimelineMarker(title: "Started the day", detail: stops.first.map { $0.startedAt.formatted(date: .omitted, time: .shortened) } ?? "", symbol: "sunrise.fill", isLast: false)
                    ForEach(stops) { stop in
                        TimelineRow(stop: stop, isLast: false)
                            .padding(.bottom, 10)
                    }
                    TimelineMarker(title: "Now", detail: person.atPlace.map { "At \($0)" } ?? (address ?? ""), symbol: "location.fill", isLast: true)
                }
            } else if route.count < 2 {
                Text("No trips today yet.").font(.rounded(14)).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private func drivingCard(_ report: DrivingReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Driving this week").font(.rounded(20, .heavy))
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            HStack(spacing: 10) {
                statBox("\(report.drives)", report.drives == 1 ? "drive" : "drives")
                statBox(Format.distance(km: report.distanceKm), "driven")
                statBox(report.maxSpeedKmh > 0 ? Format.speed(kmh: report.maxSpeedKmh) : "-", "top speed")
            }
            let risky = report.hardBrakes + report.rapidAccels + report.speedingSeconds / 60 + report.phoneSeconds / 60
            Label(risky == 0 ? "No risky moments" : "\(risky) risky \(risky == 1 ? "moment" : "moments")",
                  systemImage: risky == 0 ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                .font(.rounded(15, .semibold))
                .foregroundStyle(risky == 0 ? Color.brand : Color.brandDeep)
        }
        .card()
    }

    private func statBox(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.rounded(19, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.rounded(13)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.chip, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var status: String {
        if let note = person.privacyNote { return note }
        let live = Date().timeIntervalSince(person.timestamp) < MapLabel.liveWindow
        if live, let speed = person.speedKmh, speed >= 5 { return "Driving · \(Format.speed(kmh: speed))" }
        if let place = person.atPlace {
            if let last = stops.last, Date().timeIntervalSince(last.endedAt) < 15 * 60 {
                return "At \(place) since \(last.startedAt.formatted(date: .omitted, time: .shortened))"
            }
            return "At \(place)"
        }
        return live ? "Here now" : "Last seen \(Format.ago(person.timestamp))"
    }

    /// Just the town, for a rough location.
    static func area(for spot: CLLocationCoordinate2D) async -> String? {
        let place = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: spot.latitude, longitude: spot.longitude)).first
        return place?.locality ?? place?.subAdministrativeArea
    }

    static func address(for spot: CLLocationCoordinate2D) async -> String? {
        let place = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: spot.latitude, longitude: spot.longitude)).first
        guard let place else { return nil }
        let street = [place.subThoroughfare, place.thoroughfare].compactMap { $0 }.joined(separator: " ")
        return [street.isEmpty ? place.name : street, place.locality].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Score, drives and events: the same for you (from this phone) and family (from the server).
struct DrivingReportSection: View {
    let report: DrivingReport
    let title: String

    var body: some View {
        Section(title) {
            HStack {
                ZStack {
                    Circle().stroke(.quaternary, lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: Double(report.score ?? 0) / 100)
                        .stroke(scoreColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(report.score.map(String.init) ?? "-").font(.title2.bold())
                }
                .frame(width: 70, height: 70)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(report.drives) \(report.drives == 1 ? "drive" : "drives") · \(Format.distance(km: report.distanceKm))")
                        .font(.subheadline.weight(.semibold))
                    if report.maxSpeedKmh > 0 {
                        Text("Top speed \(Format.speed(kmh: report.maxSpeedKmh))").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.leading, 8)
            }
            LabeledContent("Hard braking", value: "\(report.hardBrakes)")
            LabeledContent("Fast starts", value: "\(report.rapidAccels)")
            LabeledContent("Speeding", value: minutes(report.speedingSeconds))
            LabeledContent("Phone use while driving", value: minutes(report.phoneSeconds))
        }
    }

    private var scoreColor: Color {
        guard let score = report.score else { return .secondary }
        return score >= 85 ? Color.brand : score >= 70 ? Color.brandDeep : .red
    }

    private func minutes(_ seconds: Int) -> String {
        seconds < 60 ? (seconds == 0 ? "None" : "Under a minute") : "\(seconds / 60) min"
    }
}

extension String {
    var capitalizedFirstLetter: String { prefix(1).uppercased() + dropFirst() }
}

/// One stop on a day's timeline: "Home · 7:02 – 8:10 AM".
struct TimelineRow: View {
    let stop: HistoryDay.Stop
    let isLast: Bool
    @State private var name: String?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Circle().fill(Color.brand).frame(width: 10, height: 10).padding(.top, 5)
                if !isLast {
                    Rectangle().fill(Color.brand.opacity(0.3)).frame(width: 2).frame(maxHeight: .infinity)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(stop.placeName ?? name ?? "A stop")
                    .font(.subheadline.weight(.semibold))
                Text(times)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .task {
            if stop.placeName == nil { name = await PersonDetailView.address(for: stop.coordinate) }
        }
    }

    private var times: String {
        let start = stop.startedAt.formatted(date: .omitted, time: .shortened)
        if isLast && Date().timeIntervalSince(stop.endedAt) < 15 * 60 { return "Since \(start)" }
        let minutes = Int(stop.endedAt.timeIntervalSince(stop.startedAt) / 60)
        let length = minutes >= 60 ? "\(minutes / 60) hr \(minutes % 60) min" : "\(minutes) min"
        return "\(start) – \(stop.endedAt.formatted(date: .omitted, time: .shortened)) · \(length)"
    }
}

/// The first and last rows of a day's timeline ("Started the day", "Now").
struct TimelineMarker: View {
    let title: String
    let detail: String
    let symbol: String
    let isLast: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Color.brand, in: Circle())
                .padding(.leading, -6)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(15, .bold))
                if !detail.isEmpty {
                    Text(detail).font(.rounded(13)).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(.bottom, isLast ? 0 : 10)
    }
}
