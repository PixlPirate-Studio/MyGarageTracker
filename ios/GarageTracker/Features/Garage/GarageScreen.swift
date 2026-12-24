import SwiftData
import SwiftUI

/// The garage on this phone, plus any vehicles on a connected family server.
struct GarageScreen: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \Car.createdAt) private var cars: [Car]
    @State private var adding = false
    @State private var match: GarageMatch?

    /// Server vehicles not already joined to a vehicle on this phone.
    private var serverOnly: [GarageVehicle] {
        let linked = Set(cars.compactMap(\.serverVIN))
        return app.vehicles.filter { !linked.contains($0.vin) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 16) {
                    if cars.isEmpty && (!app.isConnected || app.vehicles.isEmpty) {
                        ContentUnavailableView {
                            Label("Add your first vehicle", systemImage: "car.badge.gearshape")
                        } description: {
                            Text("Type or scan the VIN and GarageTracker fills in the rest.")
                        } actions: {
                            Button("Add a vehicle") { adding = true }
                                .buttonStyle(.borderedProminent)
                        }
                        .padding(.top, 40)
                    }
                    ForEach(cars) { car in
                        NavigationLink(value: car.id) {
                            CarCard(car: car)
                        }
                        .buttonStyle(.plain)
                    }

                    if app.isConnected && !serverOnly.isEmpty {
                        HStack {
                            Text(cars.isEmpty ? "Your family's vehicles" : "On your family server").font(.headline)
                            Spacer()
                        }
                        .padding(.top, cars.isEmpty ? 0 : 8)
                        ForEach(serverOnly) { vehicle in
                            NavigationLink(value: vehicle.vin) {
                                VehicleCard(vehicle: vehicle)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding()
            }
            .refreshable { await app.refresh() }
            .navigationTitle(app.isDemo ? "Garage (demo)" : "Garage")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        adding = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add a vehicle")
                }
            }
            .navigationDestination(for: UUID.self) { id in
                if let car = cars.first(where: { $0.id == id }) { CarDetailView(car: car) }
            }
            .navigationDestination(for: String.self) { vin in
                VehicleDetailView(vin: vin)
            }
            .sheet(isPresented: $adding) { CarEditView(car: nil) }
            // A vehicle on this phone that looks like one on the server: ask once.
            .task(id: matchKey) {
                guard match == nil, app.isConnected else { return }
                match = GarageMatch.find(cars: cars, server: app.vehicles)
            }
            .alert(
                "Same vehicle?",
                isPresented: Binding(get: { match != nil }, set: { if !$0 { match = nil } }),
                presenting: match
            ) { found in
                Button("Yes, it's the same") {
                    found.link()
                    match = nil
                }
                Button("No, they're different", role: .cancel) {
                    found.decline()
                    match = nil
                }
            } message: { found in
                Text(found.question)
            }
        }
    }

    private var matchKey: String {
        app.vehicles.map(\.vin).joined() + "|" + cars.map { "\($0.id)\($0.serverVIN ?? "")\($0.vin)\($0.model)" }.joined()
    }
}

/// A phone vehicle that seems to be the same as a family server vehicle.
struct GarageMatch: Identifiable {
    let car: Car
    let vehicle: GarageVehicle
    let sameVIN: Bool

    var id: String { "\(car.id.uuidString)|\(vehicle.vin)" }

    private static let declinedKey = "garage.notSame"

    var question: String {
        let phone = car.title
        let server = vehicle.title
        let details = [vehicle.year.map(String.init), vehicle.make, vehicle.model].compactMap { $0 }.joined(separator: " ")
        let lead = sameVIN ? "They have the same VIN. " : ""
        return "\(lead)Is \"\(phone)\" on this phone the same as \"\(server)\"\(details.isEmpty || details == server ? "" : " (\(details))") on your family server? If so, they're shown as one vehicle."
    }

    func link() {
        car.serverVIN = vehicle.vin
        if car.vin.isEmpty { car.vin = vehicle.vin }
        try? car.modelContext?.save()
    }

    func decline() {
        var declined = Set(UserDefaults.standard.stringArray(forKey: Self.declinedKey) ?? [])
        declined.insert(id)
        UserDefaults.standard.set(Array(declined), forKey: Self.declinedKey)
    }

    /// The first likely pair nobody has answered yet: same VIN, or same
    /// year, make and model.
    static func find(cars: [Car], server: [GarageVehicle]) -> GarageMatch? {
        let declined = Set(UserDefaults.standard.stringArray(forKey: declinedKey) ?? [])
        let linked = Set(cars.compactMap(\.serverVIN))
        let open = server.filter { !linked.contains($0.vin) }
        for car in cars where car.serverVIN == nil {
            for vehicle in open where !declined.contains("\(car.id.uuidString)|\(vehicle.vin)") {
                if !car.vin.isEmpty, car.vin.uppercased() == vehicle.vin.uppercased() {
                    return GarageMatch(car: car, vehicle: vehicle, sameVIN: true)
                }
                if similar(car, vehicle) {
                    return GarageMatch(car: car, vehicle: vehicle, sameVIN: false)
                }
            }
        }
        return nil
    }

    private static func similar(_ car: Car, _ vehicle: GarageVehicle) -> Bool {
        // Different real VINs are different vehicles.
        if car.vin.count == 17, vehicle.vin.count == 17, car.vin.uppercased() != vehicle.vin.uppercased() { return false }
        guard let year = car.year, year == vehicle.year else { return false }
        let make = car.make.lowercased(), theirMake = (vehicle.make ?? "").lowercased()
        let model = car.model.lowercased(), theirModel = (vehicle.model ?? "").lowercased()
        guard !make.isEmpty, make == theirMake, !model.isEmpty, !theirModel.isEmpty else { return false }
        return model == theirModel || model.hasPrefix(theirModel) || theirModel.hasPrefix(model)
    }
}

/// A vehicle's photo, or its colour and icon.
struct CarPhoto: View {
    let car: Car
    var height: CGFloat = 170

    var body: some View {
        Group {
            if let data = car.photo, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(
                    colors: [Color.brand.opacity(0.85), Color.brand.opacity(0.45)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .overlay(
                    VehicleGlyph(type: car.vehicleType)
                        .frame(width: height * 0.62, height: height * 0.5)
                        .foregroundStyle(.white.opacity(0.9))
                )
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .clipped()
    }
}

struct CarCard: View {
    @Environment(AppModel.self) private var app
    let car: Car

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                CarPhoto(car: car)
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                    .frame(height: 170)
                VStack(alignment: .leading, spacing: 2) {
                    Text(car.title).font(.title3.bold()).foregroundStyle(.white)
                    if let subtitle = car.subtitle {
                        Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                    }
                }
                .padding(14)
            }
            .overlay(alignment: .topLeading) {
                if app.isConnected && car.serverVIN != nil {
                    Label("Family server", systemImage: "checkmark.icloud.fill")
                        .font(.caption.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(10)
                }
            }
            .overlay(alignment: .topTrailing) {
                if app.drive.activeCarID == car.id && app.drive.obd.state == .connected {
                    Label("Live", systemImage: "dot.radiowaves.left.and.right")
                        .font(.caption.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.green, in: Capsule())
                        .foregroundStyle(.white)
                        .padding(10)
                }
            }

            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    StatPill(
                        symbol: "fuelpump.fill",
                        value: car.fuelLevelPct.map { "\(Int($0))%" } ?? "-",
                        label: "Fuel",
                        tint: (car.fuelLevelPct ?? 100) < 20 ? .orange : .secondary
                    )
                    StatPill(
                        symbol: "drop.fill",
                        value: car.oilLife.map { "\(Int($0 * 100))%" } ?? "-",
                        label: "Oil life",
                        tint: (car.oilLife ?? 1) < 0.15 ? .orange : .secondary
                    )
                    StatPill(
                        symbol: car.overdueCount > 0 ? "exclamationmark.triangle.fill" : "bell",
                        value: "\(car.openReminders.count)",
                        label: "Reminders",
                        tint: car.overdueCount > 0 ? .orange : .secondary
                    )
                }
                HStack {
                    if car.odometerKm > 0 {
                        Label(Format.distance(km: car.odometerKm), systemImage: "gauge.with.dots.needle.33percent")
                    }
                    Spacer()
                    if !car.troubleCodes.isEmpty {
                        Label("Check engine", systemImage: "engine.combustion.fill").foregroundStyle(.orange)
                    } else if let economy = car.averageLPer100km {
                        Label(Format.economy(lPer100km: economy), systemImage: "leaf")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .padding(14)
        }
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.quaternary))
    }
}
