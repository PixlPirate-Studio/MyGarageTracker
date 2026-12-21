import MapKit
import SwiftUI

/// One family member: where they are, their day, and their driving.
struct PersonDetailView: View {
    @Environment(AppModel.self) private var app
    let person: LivePerson

    @State private var address: String?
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
                    if let address {
                        Label(address, systemImage: "mappin.and.ellipse")
                    }
                    LabeledContent("Updated", value: Format.ago(person.timestamp))
                    if let battery = person.batteryPct {
                        LabeledContent("Phone battery") {
                            Label("\(Int(battery))%", systemImage: battery <= 15 ? "battery.25percent" : "battery.75percent")
                                .foregroundStyle(battery <= 15 ? .red : .primary)
                        }
                    }
                    Button {
                        let item = MKMapItem(placemark: MKPlacemark(coordinate: person.coordinate))
                        item.name = person.driver.name
                        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
                    } label: {
                        Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    }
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

                if let report {
                    DrivingReportSection(report: report, title: "Driving, last 7 days")
                }
            }
            .navigationTitle(person.driver.firstName)
            .navigationBarTitleDisplayMode(.inline)
            .task {
                address = await Self.address(for: person.coordinate)
                route = await app.history(userId: person.driver.userId, date: Date())
                report = await app.drivingReport(userId: person.driver.userId)
            }
        }
    }

    private var status: String {
        let full = MapLabel.person(person)
        let first = person.driver.firstName
        return full.hasPrefix(first) ? String(full.dropFirst(first.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ·")).capitalizedFirstLetter : full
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
