import Foundation
import SwiftUI

/// Safety recalls for the phone's own vehicles, from the US government's free
/// recall list (NHTSA). Only the make, model and year are sent. Checked about
/// once a week; a new recall gets a notification.
struct Recall: Codable, Hashable, Identifiable {
    let campaign: String
    let component: String
    let summary: String
    let remedy: String
    let reportDate: String
    var consequence: String? = nil
    var notes: String? = nil
    var manufacturer: String? = nil
    var parkIt: Bool? = nil
    var parkOutside: Bool? = nil

    var id: String { campaign }

    /// Parking it, a fire, a crash or stalling: needs attention first.
    var urgent: Bool {
        if parkIt == true || parkOutside == true { return true }
        let text = (consequence ?? summary).lowercased()
        return ["fire", "crash", "stall", "injury", "loss of steering", "brak"].contains { text.contains($0) }
    }

    /// When NHTSA got the report.
    var issued: Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for format in ["dd/MM/yyyy", "yyyy-MM-dd", "MM/dd/yyyy"] {
            f.dateFormat = format
            if let d = f.date(from: reportDate) { return d }
        }
        return nil
    }

    /// The first phone number in the notes (the maker's customer line).
    var phone: String? {
        let text = (notes ?? "") + " " + remedy
        guard let match = text.range(of: #"1-\d{3}-\d{3}-\d{4}"#, options: .regularExpression) else { return nil }
        return String(text[match])
    }

    /// The part name: "Seat Belts:Rear" → "Seat Belts: Rear".
    var title: String {
        let base = component.isEmpty ? "Safety recall" : component
        return base.replacingOccurrences(of: ":", with: ": ").replacingOccurrences(of: "  ", with: " ")
    }
}

/// What you've done about a recall, kept on this phone.
enum RecallStatus: String, Codable { case open, completed, notMine }

extension Recalls {
    private static func statusKey(_ car: Car) -> String { "recalls.status.\(car.id.uuidString)" }

    static func statuses(for car: Car) -> [String: RecallStatus] {
        guard let data = UserDefaults.standard.data(forKey: statusKey(car)) else { return [:] }
        return (try? JSONDecoder().decode([String: RecallStatus].self, from: data)) ?? [:]
    }

    static func setStatus(_ status: RecallStatus, for recall: Recall, car: Car) {
        var all = statuses(for: car)
        all[recall.campaign] = status == .open ? nil : status
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: statusKey(car))
    }
}

enum Recalls {
    private static let checkEvery: TimeInterval = 6 * 24 * 3600

    private struct Response: Decodable {
        struct Item: Decodable {
            let NHTSACampaignNumber: String?
            let Component: String?
            let Summary: String?
            let Remedy: String?
            let ReportReceivedDate: String?
            let Consequence: String?
            let Notes: String?
            let Manufacturer: String?
            let parkIt: Bool?
            let parkOutSide: Bool?
        }

        let results: [Item]
    }

    private static func key(_ car: Car) -> String { "recalls.\(car.id.uuidString)" }
    private static func checkedKey(_ car: Car) -> String { "recalls.checked.\(car.id.uuidString)" }

    /// What was found last time.
    static func saved(for car: Car) -> [Recall] {
        guard let data = UserDefaults.standard.data(forKey: key(car)) else { return [] }
        return (try? JSONDecoder().decode([Recall].self, from: data)) ?? []
    }

    static func lastChecked(_ car: Car) -> Date? {
        UserDefaults.standard.object(forKey: checkedKey(car)) as? Date
    }

    /// Ask NHTSA for this make, model and year.
    static func fetch(for car: Car) async throws -> [Recall] {
        guard let year = car.year, !car.make.isEmpty, !car.model.isEmpty else { return [] }
        var parts = URLComponents(string: "https://api.nhtsa.gov/recalls/recallsByVehicle")!
        parts.queryItems = [
            URLQueryItem(name: "make", value: car.make),
            URLQueryItem(name: "model", value: car.model),
            URLQueryItem(name: "modelYear", value: String(year)),
        ]
        let (data, response) = try await URLSession.shared.data(from: parts.url!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return [] }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        var seen = Set<String>()
        return decoded.results.compactMap { item in
            guard let campaign = item.NHTSACampaignNumber, seen.insert(campaign).inserted else { return nil }
            return Recall(
                campaign: campaign,
                component: (item.Component ?? "").capitalized,
                summary: item.Summary ?? "",
                remedy: item.Remedy ?? "",
                reportDate: item.ReportReceivedDate ?? "",
                consequence: item.Consequence,
                notes: item.Notes,
                manufacturer: item.Manufacturer,
                parkIt: item.parkIt,
                parkOutside: item.parkOutSide
            )
        }
    }

    /// Check one car now; returns the recalls that weren't known before.
    @discardableResult
    static func check(_ car: Car, notify: Bool) async -> [Recall] {
        guard let found = try? await fetch(for: car) else { return [] }
        let before = Set(saved(for: car).map(\.campaign))
        let hadChecked = lastChecked(car) != nil
        UserDefaults.standard.set(try? JSONEncoder().encode(found), forKey: key(car))
        UserDefaults.standard.set(Date(), forKey: checkedKey(car))
        let fresh = found.filter { !before.contains($0.campaign) }
        // The first check lists the old recalls without a notification.
        if notify, hadChecked, let first = fresh.first {
            let title = fresh.count == 1 ? "Recall for \(car.title)" : "\(fresh.count) recalls for \(car.title)"
            Notifier.now(id: "recall-\(car.id)-\(first.campaign)", title: title, body: first.component.isEmpty ? "Open GarageTracker to see it." : first.component)
        }
        return fresh
    }

    /// Check every car whose last check is a week old (when recall alerts are on).
    static func checkDue(_ cars: [Car]) async {
        guard FeatureFlag.recalls.isOn else { return }
        for car in cars {
            if let last = lastChecked(car), Date().timeIntervalSince(last) < checkEvery { continue }
            await check(car, notify: true)
        }
    }
}

/// The recalls part of a vehicle's page.
struct RecallsSection: View {
    let car: Car
    @State private var recalls: [Recall] = []
    @State private var checking = false
    @State private var open: Recall?

    var body: some View {
        Section {
            if recalls.isEmpty {
                Text(Recalls.lastChecked(car) == nil ? "Not checked yet." : "No recalls found.")
                    .foregroundStyle(.secondary)
            }
            ForEach(recalls) { recall in
                Button {
                    open = recall
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(recall.component.isEmpty ? "Recall" : recall.component)
                            .foregroundStyle(.primary)
                        Text("Campaign \(recall.campaign)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Button {
                checking = true
                Task {
                    await Recalls.check(car, notify: false)
                    recalls = Recalls.saved(for: car)
                    checking = false
                }
            } label: {
                if checking { ProgressView() } else { Label("Check for recalls", systemImage: "arrow.clockwise") }
            }
            .disabled(checking || car.year == nil || car.make.isEmpty)
            // On one row, not the whole section: a section hands its modifiers
            // to every row, which opened the recall and closed it again.
            .onAppear { recalls = Recalls.saved(for: car) }
            .sheet(item: $open) { recall in
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Text(recall.component).font(.title3.bold())
                            Text("Campaign \(recall.campaign)").font(.footnote).foregroundStyle(.secondary)
                            Text(recall.summary)
                            if !recall.remedy.isEmpty {
                                Text("The fix").font(.headline)
                                Text(recall.remedy)
                            }
                        }
                        .padding()
                    }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { open = nil } }
                    }
                }
            }
        } header: {
            Text("Recalls")
        } footer: {
            Text("From the US government recall list, by make, model and year. Your dealer fixes recalls for free; they can confirm whether yours is affected by its VIN.")
        }
    }
}
