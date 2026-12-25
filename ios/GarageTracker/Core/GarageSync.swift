import Foundation
import SwiftData

/// Sends services and fill-ups logged on this phone to the family server, for
/// vehicles joined to a server vehicle. Then the website shows the same
/// history, costs and reminders. Each record is sent once and updated when
/// it's changed; a deleted record is deleted there too.
@MainActor
enum GarageSync {
    private struct Saved: Decodable { let id: Int }
    private static var lastRun = Date.distantPast
    private static var running = false
    private static let deletesKey = "sync.deletes"

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Mark a record as needing to be sent again.
    static func touch(_ entry: ServiceEntry) { entry.needsSync = true }
    static func touch(_ entry: FuelEntry) { entry.needsSync = true }

    /// Remember to delete a sent record on the server too.
    static func forget(_ entry: ServiceEntry) {
        guard let id = entry.serverID, let vin = entry.car?.serverVIN else { return }
        queueDelete("/api/vehicles/\(vin)/service-visits/\(id)")
    }

    static func forget(_ entry: FuelEntry) {
        guard let id = entry.serverID, let vin = entry.car?.serverVIN else { return }
        queueDelete("/api/vehicles/\(vin)/fuel/\(id)")
    }

    private static func queueDelete(_ path: String) {
        var list = UserDefaults.standard.stringArray(forKey: deletesKey) ?? []
        list.append(path)
        UserDefaults.standard.set(list, forKey: deletesKey)
    }

    /// Send what's changed. Runs at most every couple of minutes unless forced.
    static func run(client: APIClient, context: ModelContext, force: Bool = false) async {
        guard !running, force || Date().timeIntervalSince(lastRun) > 120 else { return }
        running = true
        defer { running = false; lastRun = Date() }

        // Deletes first.
        var left: [String] = []
        for path in UserDefaults.standard.stringArray(forKey: deletesKey) ?? [] {
            do { try await client.sendNoContent("DELETE", path) } catch let error as APIError where error.status == 404 {
                // Already gone.
            } catch { left.append(path) }
        }
        UserDefaults.standard.set(left, forKey: deletesKey)

        let cars = (try? context.fetch(FetchDescriptor<Car>())) ?? []
        // A vehicle you said belongs to someone goes onto the family server
        // (it needs its VIN there), so it shows up with them on the map.
        for car in cars where car.serverVIN == nil && car.personUserId != nil && car.vin.count == 17 && !car.vin.hasPrefix("DEMO") {
            let known = ["Car", "Truck", "SUV", "Motorcycle", "ATV", "RV"]
            let body: [String: Any?] = [
                "vin": car.vin.uppercased(), "nickname": car.title,
                "year": car.year, "make": car.make.isEmpty ? nil : car.make, "model": car.model.isEmpty ? nil : car.model,
                "vehicle_type": known.contains(car.vehicleType) ? car.vehicleType : "Car",
                "license_plate": car.plate.isEmpty ? nil : car.plate,
            ]
            struct Made: Decodable { let vin: String }
            do {
                let made: Made = try await client.send("POST", "/api/vehicles", body: body)
                car.serverVIN = made.vin
            } catch let error as APIError where error.status == 400 || error.status == 409 {
                // Already on the server: use that one.
                car.serverVIN = car.vin.uppercased()
            } catch {}
        }
        for car in cars {
            guard let vin = car.serverVIN, vin.count == 17 else { continue }
            if !car.personSynced {
                struct Out: Decodable {}
                let body: [String: Any?] = ["user_id": car.personUserId]
                if (try? await client.send("PUT", "/api/vehicles/\(vin)/person", body: body) as Out) != nil {
                    car.personSynced = true
                }
            }
            for entry in car.services ?? [] where entry.needsSync {
                await send(entry, vin: vin, client: client)
            }
            for entry in car.fuelings ?? [] where entry.needsSync {
                await send(entry, vin: vin, client: client)
            }
        }
        try? context.save()
    }

    private static func send(_ entry: ServiceEntry, vin: String, client: APIClient) async {
        let kind = entry.catalog
        var items: [[String: Any]] = entry.lineItems.map { item in
            var line: [String: Any] = ["description": String(item.name.prefix(200)), "cost": round2(item.total)]
            if item.quantity != 1 { line["notes"] = "Qty \(Units.number(item.quantity, digits: 2)) × \(Units.money(item.unitPrice))" }
            return line
        }
        if items.isEmpty {
            var line: [String: Any] = ["description": String(entry.kind.prefix(200))]
            if let cost = entry.cost { line["cost"] = round2(cost) }
            items = [line]
        }
        // Tag the first line with the job type, so the server's reminders line up.
        if kind.code != "other_service", kind.code != "general_repair", kind.code != "modification", kind.code != "car_wash" {
            items[0]["maintenance_type"] = kind.code
        }
        let category = entry.category == "mod" ? "Upgrades" : kind.code == "state_inspection" ? "Inspection" : kind.code == "car_wash" ? "Detailing" : "Maintenance"
        for i in items.indices { items[i]["category"] = category }
        var notes = entry.notes
        if !entry.shop.isEmpty { notes = (notes.isEmpty ? "" : notes + "\n") + "Shop: \(entry.shop)" }
        let body: [String: Any?] = [
            "date": day.string(from: entry.date),
            "odometer_km": entry.odometerKm.map(round2),
            "notes": notes.isEmpty ? nil : notes,
            "service_category": category,
            "line_items": items,
        ]
        do {
            if let id = entry.serverID {
                var update = body.compactMapValues { $0 }.mapValues { Optional($0) }
                update.removeValue(forKey: "line_items")
                let _: Saved = try await client.send("PUT", "/api/vehicles/\(vin)/service-visits/\(id)", body: update)
            } else {
                let saved: Saved = try await client.send("POST", "/api/vehicles/\(vin)/service-visits", body: body)
                entry.serverID = saved.id
            }
            entry.needsSync = false
        } catch let error as APIError where error.status == 404 && entry.serverID != nil {
            entry.serverID = nil // Deleted on the website: send it fresh next time.
        } catch {}
    }

    private static func send(_ entry: FuelEntry, vin: String, client: APIClient) async {
        var body: [String: Any?] = [
            "vin": vin,
            "date": day.string(from: entry.date),
            "odometer_km": entry.odometerKm.map(round2),
            "liters": round3(entry.liters),
            "cost": entry.totalCost.map(round2),
            "is_full_tank": entry.fullTank,
            "notes": entry.notes.isEmpty ? nil : entry.notes,
        ]
        if !entry.station.isEmpty {
            body["station_name_freetext"] = String(entry.station.prefix(150))
            body["one_time_visit"] = true
        }
        do {
            if let id = entry.serverID {
                var update = body.compactMapValues { $0 }.mapValues { Optional($0) }
                update.removeValue(forKey: "vin")
                update.removeValue(forKey: "one_time_visit")
                let _: Saved = try await client.send("PUT", "/api/vehicles/\(vin)/fuel/\(id)", body: update)
            } else {
                let saved: Saved = try await client.send("POST", "/api/vehicles/\(vin)/fuel", body: body)
                entry.serverID = saved.id
            }
            entry.needsSync = false
        } catch let error as APIError where error.status == 404 && entry.serverID != nil {
            entry.serverID = nil
        } catch {}
    }

    private static func round2(_ v: Double) -> Double { (v * 100).rounded() / 100 }
    private static func round3(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }
}
