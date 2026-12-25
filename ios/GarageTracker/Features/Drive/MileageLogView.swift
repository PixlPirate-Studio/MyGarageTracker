import CoreLocation
import SwiftData
import SwiftUI

/// Business and personal drives for a year, with totals, and a CSV export
/// (date, from, to, distance, purpose, note, vehicle) for taxes or work.
struct MileageLogView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Trip.start, order: .reverse) private var allTrips: [Trip]
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var filter = "all"
    /// Dollars per mile (or per km). Check the current IRS rate; it changes.
    @AppStorage("mileage.rate") private var rate = Units.miles ? 0.76 : 0.0
    @State private var exportURL: URL?
    @State private var preparing = false

    private var yearTrips: [Trip] {
        allTrips.filter { Calendar.current.component(.year, from: $0.start) == year && $0.distanceKm > 0.1 }
    }

    private var shown: [Trip] {
        switch filter {
        case "business": return yearTrips.filter { $0.purpose == "business" }
        case "personal": return yearTrips.filter { $0.purpose == "personal" }
        case "unmarked": return yearTrips.filter { $0.purpose.isEmpty }
        default: return yearTrips
        }
    }

    private var years: [Int] {
        let found = Set(allTrips.map { Calendar.current.component(.year, from: $0.start) })
        return found.union([Calendar.current.component(.year, from: Date())]).sorted(by: >)
    }

    private func total(_ purpose: String) -> Double {
        yearTrips.filter { $0.purpose == purpose }.reduce(0) { $0 + $1.distanceKm }
    }

    var body: some View {
        List {
            Section {
                Picker("Year", selection: $year) {
                    ForEach(years, id: \.self) { Text(String($0)).tag($0) }
                }
                LabeledContent("Business", value: Format.distance(km: total("business")))
                LabeledContent("Personal", value: Format.distance(km: total("personal")))
                LabeledContent("Not marked yet", value: Format.distance(km: total("")))
                HStack {
                    Text("Rate per \(Units.distanceUnit)")
                    Spacer()
                    TextField("Rate", value: $rate, format: .currency(code: Units.currencyCode))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 120)
                }
                if rate > 0 {
                    LabeledContent("Business deduction (about)", value: Units.money(Units.displayDistance(km: total("business")) * rate))
                }
            } header: {
                Text("Totals")
            } footer: {
                Text("The IRS business rate changes, sometimes during the year. Check irs.gov for the current rate, and ask a tax professional if you're unsure what counts.")
            }

            Section {
                Picker("Show", selection: $filter) {
                    Text("All").tag("all")
                    Text("Business").tag("business")
                    Text("Personal").tag("personal")
                    Text("Not marked").tag("unmarked")
                }
                .pickerStyle(.segmented)
                ForEach(shown) { trip in
                    HStack {
                        NavigationLink {
                            TripDetailView(trip: trip)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(trip.start.formatted(date: .abbreviated, time: .shortened))
                                Text([Format.distance(km: trip.distanceKm), trip.note].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Menu {
                            Button("Business") { mark(trip, "business") }
                            Button("Personal") { mark(trip, "personal") }
                            Button("Not marked") { mark(trip, "") }
                        } label: {
                            Text(trip.purpose.isEmpty ? "Mark" : trip.purpose.capitalized)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(badge(trip.purpose)))
                                .foregroundStyle(trip.purpose.isEmpty ? Color.primary : .white)
                        }
                    }
                }
                if shown.isEmpty {
                    Text("No drives here.").foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Mileage log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let exportURL {
                    ShareLink(item: exportURL) { Label("Export", systemImage: "square.and.arrow.up") }
                } else {
                    Button {
                        Task { await export() }
                    } label: {
                        if preparing { ProgressView() } else { Label("Export", systemImage: "square.and.arrow.up") }
                    }
                    .disabled(preparing || yearTrips.isEmpty)
                }
            }
        }
        .onChange(of: year) { exportURL = nil }
    }

    private func badge(_ purpose: String) -> Color {
        switch purpose {
        case "business": return .blue
        case "personal": return Color.brand
        default: return Color.secondary.opacity(0.2)
        }
    }

    private func mark(_ trip: Trip, _ purpose: String) {
        trip.purpose = purpose
        try? context.save()
        exportURL = nil
    }

    /// Fill in start and end addresses (once), then write the CSV.
    private func export() async {
        preparing = true
        defer { preparing = false }
        let geocoder = CLGeocoder()
        for trip in yearTrips where trip.startName == nil || trip.endName == nil {
            let route = trip.route.filter { $0.count >= 2 }
            guard let first = route.first, let last = route.last else { continue }
            if trip.startName == nil {
                trip.startName = await name(geocoder, first[0], first[1])
            }
            if trip.endName == nil {
                trip.endName = await name(geocoder, last[0], last[1])
            }
        }
        try? context.save()

        var lines = ["Date,Start time,From,To,Distance (\(Units.distanceUnit)),Purpose,Note,Vehicle"]
        for trip in yearTrips.sorted(by: { $0.start < $1.start }) {
            let fields = [
                trip.start.formatted(.iso8601.year().month().day()),
                trip.start.formatted(date: .omitted, time: .shortened),
                trip.startName ?? "",
                trip.endName ?? "",
                String(format: "%.1f", Units.displayDistance(km: trip.distanceKm)),
                trip.purpose.isEmpty ? "" : trip.purpose.capitalized,
                trip.note,
                trip.car?.title ?? "",
            ]
            lines.append(fields.map(csv).joined(separator: ","))
        }
        let business = Units.displayDistance(km: total("business"))
        lines.append("")
        lines.append("Business total,,,," + String(format: "%.1f", business) + ",,,")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Mileage log \(year).csv")
        do {
            try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            exportURL = url
        } catch {
            exportURL = nil
        }
    }

    private func name(_ geocoder: CLGeocoder, _ lat: Double, _ lon: Double) async -> String? {
        // Apple limits how fast addresses can be looked up.
        try? await Task.sleep(for: .milliseconds(300))
        guard let place = try? await geocoder.reverseGeocodeLocation(CLLocation(latitude: lat, longitude: lon)).first else { return nil }
        let street = [place.subThoroughfare, place.thoroughfare].compactMap { $0 }.joined(separator: " ")
        return [street.isEmpty ? place.name : street, place.locality].compactMap { $0 }.joined(separator: ", ")
    }

    private func csv(_ value: String) -> String {
        value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" })
            ? "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            : value
    }
}
