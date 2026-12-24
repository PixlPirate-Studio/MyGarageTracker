import MapKit
import SwiftUI

/// One family member: where they are, their day, and their driving.
struct PersonDetailView: View {
    @Environment(AppModel.self) private var app
    let person: LivePerson

    @State private var address: String?
    @State private var stops: [HistoryDay.Stop] = []
    @AppStorage(FeatureFlag.timeline.key) private var showTimeline = true
    @State private var route: [CLLocationCoordinate2D] = []
    @State private var report: DrivingReport?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        DriverMapIcon(driver: person.driver, size: 56)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(person.driver.name).font(.title3.bold())
                            Text(status).foregroundStyle(.secondary)
                        }
                    }
                    if let note = person.privacyNote {
                        Label(note, systemImage: person.isPaused ? "pause.circle" : "circle.dashed")
                            .foregroundStyle(.orange)
                    }
                    if let address {
                        Label(person.privacyNote == nil ? address : "Near \(address)", systemImage: "mappin.and.ellipse")
                    }
                    LabeledContent("Updated", value: Format.ago(person.timestamp))
                    if let battery = person.batteryPct {
                        LabeledContent("Phone battery") {
                            Label("\(Int(battery))%", systemImage: battery <= 15 ? "battery.25percent" : "battery.75percent")
                                .foregroundStyle(battery <= 15 ? .red : .primary)
                        }
                    }
                    if !person.isPaused { Button {
                        let item = MKMapItem(placemark: MKPlacemark(coordinate: person.coordinate))
                        item.name = person.driver.name
                        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
                    } label: {
                        Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    } }
                }

                Section("Today") {
                    Map(initialPosition: .automatic) {
                        if route.count >= 2 {
                            MapPolyline(coordinates: route).stroke(Color.brand, lineWidth: 4)
                        }
                        Annotation(person.driver.firstName, coordinate: person.coordinate) {
                            DriverMapIcon(driver: person.driver, size: 30)
                        }
                    }
                    .frame(height: 220)
                    .listRowInsets(EdgeInsets())
                    if route.count < 2 {
                        Text("No trips today yet.").font(.footnote).foregroundStyle(.secondary)
                    }
                }

                if showTimeline && !stops.isEmpty {
                    Section("Timeline") {
                        ForEach(stops) { stop in
                            TimelineRow(stop: stop, isLast: stop.id == stops.last?.id)
                        }
                    }
                }

                if let report {
                    DrivingReportSection(report: report, title: "Driving, last 7 days")
                }
            }
            .navigationTitle(person.driver.firstName)
            .navigationBarTitleDisplayMode(.inline)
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
    }

    private var status: String {
        let full = MapLabel.person(person)
        let first = person.driver.firstName
        return full.hasPrefix(first) ? String(full.dropFirst(first.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ·")).capitalizedFirstLetter : full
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
        return score >= 85 ? .green : score >= 70 ? .orange : .red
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
