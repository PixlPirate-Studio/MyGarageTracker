import SwiftData
import SwiftUI

/// The garage on this phone, plus any vehicles on a connected family server.
struct GarageScreen: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \Car.createdAt) private var cars: [Car]
    @State private var adding = false
    @State private var match: GarageMatch?
    @State private var sheet: Sheet?
    @State private var path = NavigationPath()

    enum Sheet: Identifiable {
        case log(Car, String?), fuel(Car, scan: Bool = false), document(Car)
        var id: String {
            switch self {
            case let .document(car): return "doc-\(car.id)"
            case let .log(car, code): return "log-\(car.id)-\(code ?? "")"
            case let .fuel(car, _): return "fuel-\(car.id)"
            }
        }
    }

    enum Page: Hashable { case reminders, costs, fuel, shops }

    /// Server vehicles not already joined to a vehicle on this phone.
    private var serverOnly: [GarageVehicle] {
        let linked = Set(cars.compactMap(\.serverVIN))
        return app.vehicles.filter { !linked.contains($0.vin) }
    }

    private var overdue: Int { cars.reduce(0) { $0 + $1.overdueCount } }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if cars.isEmpty && (!app.isConnected || app.vehicles.isEmpty) {
                        emptyState
                    } else if !cars.isEmpty {
                        summaryCard
                    }
                    ForEach(cars) { car in
                        CarCard(car: car, path: $path) { code in
                            sheet = .log(car, code)
                        } fillUp: {
                            sheet = .fuel(car)
                        }
                    }
                    if !cars.isEmpty {
                        HStack(spacing: 10) {
                            shortcut("Fuel", "fuelpump.fill", Spend.Category.fuel.color, .fuel)
                            shortcut("Shops", "wrench.and.screwdriver.fill", Color.brandDeep, .shops)
                        }
                    }

                    if app.isConnected && !serverOnly.isEmpty {
                        Text(cars.isEmpty ? "Your family's vehicles" : "Shared with your family")
                            .font(.rounded(20, .heavy))
                            .padding(.top, cars.isEmpty ? 0 : 8)
                        ForEach(serverOnly) { vehicle in
                            NavigationLink(value: vehicle.vin) {
                                VehicleCard(vehicle: vehicle)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
            }
            .background(Color.hubBackground)
            .refreshable { await app.refresh() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { id in
                if let car = cars.first(where: { $0.id == id }) { CarDetailView(car: car) }
            }
            .navigationDestination(for: String.self) { vin in
                VehicleDetailView(vin: vin)
            }
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .reminders: RemindersHubView()
                case .costs: CostReportView()
                case .fuel: FuelLogView()
                case .shops: ShopsView()
                }
            }
            .fullScreenCover(isPresented: $adding) { AddVehicleFlow() }
            .sheet(item: $sheet) { which in
                switch which {
                case let .log(car, code):
                    if let code { ServiceEditView(car: car, entry: nil, preset: code) } else { LogServiceSheet(car: car) }
                case let .fuel(car, scan): FuelEditView(car: car, entry: nil, scanFirst: scan)
                case let .document(car): DocumentEditView(car: car, document: nil, kind: "insurance")
                }
            }
            // A widget asked to open a vehicle, or to log something.
            .onChange(of: app.route, initial: true) { _, route in
                guard let route else { return }
                func pick(_ id: UUID?) -> Car? { id.flatMap { id in cars.first { $0.id == id } } ?? cars.first }
                switch route {
                case let .car(id):
                    app.route = nil
                    if cars.contains(where: { $0.id == id }) { path = NavigationPath([id]) }
                case let .log(id, code):
                    app.route = nil
                    if let car = pick(id) { sheet = .log(car, code) }
                case let .fuel(id, scan):
                    app.route = nil
                    if let car = pick(id) { sheet = .fuel(car, scan: scan) }
                case let .document(id):
                    app.route = nil
                    if let car = pick(id) { sheet = .document(car) }
                case .addVehicle:
                    app.route = nil
                    adding = true
                case .person:
                    break
                }
            }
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

    private var header: some View {
        HStack(spacing: 10) {
            Text(app.isDemo ? "Garage (demo)" : "Garage").font(.hubTitle)
            Spacer()
            Button { path.append(Page.reminders) } label: {
                Image(systemName: "bell.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(Color.card, in: Circle())
                    .overlay(alignment: .topTrailing) {
                        if overdue > 0 {
                            Text("\(overdue)").font(.rounded(11, .heavy)).foregroundStyle(.white)
                                .frame(minWidth: 18, minHeight: 18).background(Color.red, in: Circle())
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(overdue > 0 ? "Reminders, \(overdue) overdue" : "Reminders")
            Button { adding = true } label: {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .bold))
                    .frame(width: 44, height: 44)
                    .foregroundStyle(Color.onStrong)
                    .background(Color.strong, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add a vehicle")
        }
        .padding(.top, 8)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "car.side.fill").font(.system(size: 54)).foregroundStyle(Color.brand)
            Text("Add your first vehicle").font(.rounded(22, .heavy))
            Text("Type or scan the VIN and GarageTracker fills in the rest. Then log fill-ups and services and it keeps track of what's due.")
                .font(.rounded(15)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Add a vehicle") { adding = true }.buttonStyle(.pill(.strong))
        }
        .frame(maxWidth: .infinity)
        .card(padding: 24)
        .padding(.top, 20)
    }

    /// "Spent this year $2,654 · about $230 a month" and what's due next.
    private var summaryCard: some View {
        let year = Calendar.current.component(.year, from: Date())
        let start = Calendar.current.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
        let spent = CostBook.spends(cars).filter { $0.date >= start }.reduce(0) { $0 + $1.amount }
        let months = max(1.0, Date().timeIntervalSince(start) / (30.44 * 86400))
        return Button { path.append(Page.costs) } label: {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("SPENT THIS YEAR").font(.rounded(12, .heavy)).tracking(1).foregroundStyle(.secondary)
                    Text(moneyShort(spent)).font(.rounded(30, .heavy))
                    Text(spent > 0 ? "About \(moneyShort(spent / months)) a month" : "Fill-ups and services add up here")
                        .font(.rounded(14)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chart.bar.fill").font(.title2).foregroundStyle(Color.brand)
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    private func shortcut(_ title: String, _ symbol: String, _ color: Color, _ page: Page) -> some View {
        Button { path.append(page) } label: {
            HStack {
                Image(systemName: symbol).foregroundStyle(color)
                Text(title).font(.rounded(16, .bold))
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .card(padding: 14, radius: 20)
        }
        .buttonStyle(.plain)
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
        return "\(lead)Is \"\(phone)\" on this phone the same as \"\(server)\"\(details.isEmpty || details == server ? "" : " (\(details))") in your family's garage? If so, they're shown as one vehicle."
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

/// A vehicle's photo, or its color and icon.
struct CarPhoto: View {
    let car: Car
    var height: CGFloat = 170

    var body: some View {
        // The photo is laid over a fixed-size box, so a wide photo can never
        // make the page wider than the screen (that looked like a stuck zoom).
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .overlay {
                if let data = car.photo, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    LinearGradient(
                        colors: car.cardColor.isEmpty
                            ? [Color.brand.opacity(0.85), Color.brand.opacity(0.45)]
                            : CardPalette.colors(car.cardColor, kind: "car"),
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
            .clipped()
    }
}

/// A vehicle in the garage: photo, chips, what's due next and quick buttons.
struct CarCard: View {
    @Environment(AppModel.self) private var app
    let car: Car
    @Binding var path: NavigationPath
    var log: (String?) -> Void
    var fillUp: () -> Void

    var body: some View {
        let urgent = car.mostUrgent
        let status = urgent?.status(odometerKm: car.odometerKm) ?? .good
        VStack(alignment: .leading, spacing: 0) {
            Button { path.append(car.id) } label: {
                ZStack(alignment: .bottomLeading) {
                    CarPhoto(car: car, height: 170)
                    LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            if let year = car.year { InfoChip(text: String(year), onDark: true) }
                            if !car.plate.isEmpty { InfoChip(text: car.plate.uppercased(), onDark: true) }
                            if !car.personName.isEmpty, car.personUserId != app.profile?.userId {
                                InfoChip(text: "\(car.personName.split(separator: " ").first.map(String.init) ?? car.personName)'s", symbol: "person.fill", onDark: true)
                            }
                            if app.isConnected && car.serverVIN != nil { InfoChip(text: "Synced", symbol: "checkmark.icloud.fill", onDark: true) }
                        }
                        Text(car.title).font(.rounded(22, .heavy)).foregroundStyle(.white).lineLimit(1)
                        if let subtitle = car.subtitle {
                            Text(subtitle).font(.rounded(14, .semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                        }
                    }
                    .padding(14)
                }
                .overlay(alignment: .topTrailing) {
                    HStack(spacing: 6) {
                        if app.drive.activeCarID == car.id && app.drive.obd.state == .connected {
                            Label("Live", systemImage: "dot.radiowaves.left.and.right")
                                .font(.rounded(12, .bold)).padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Color.brand, in: Capsule()).foregroundStyle(.white)
                        }
                        if urgent != nil { StatusTag(status: status) }
                    }
                    .padding(12)
                }
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    if let urgent {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(urgent.title.uppercased()).font(.rounded(12, .heavy)).tracking(0.8).foregroundStyle(.secondary)
                            Text(urgent.nextText(odometerKm: car.odometerKm).replacingOccurrences(of: "Next in about ", with: "In "))
                                .font(.rounded(17, .bold))
                                .foregroundStyle(status == .good ? Color.primary : status.color)
                                .lineLimit(2)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("NEXT UP").font(.rounded(12, .heavy)).tracking(0.8).foregroundStyle(.secondary)
                            Text("Log an oil change to start reminders").font(.rounded(15, .semibold)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if car.odometerKm > 0 {
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("ODOMETER").font(.rounded(12, .heavy)).tracking(0.8).foregroundStyle(.secondary)
                            BigNumber(value: Units.number(Units.displayDistance(km: car.odometerKm)), unit: Units.distanceUnit, size: 20)
                        }
                    }
                }
                HStack(spacing: 8) {
                    if let urgent, status == .overdue || status == .soon {
                        Button { log(urgent.code.isEmpty ? urgent.title : urgent.code) } label: {
                            Text("Log \(urgent.title.lowercased()) now").lineLimit(1)
                        }
                        .buttonStyle(PillButtonStyle(kind: status == .overdue ? .danger : .strong))
                    } else {
                        Button { log(nil) } label: { Label("Log service", systemImage: "wrench.adjustable") }
                            .buttonStyle(.pill(.soft))
                    }
                    Button(action: fillUp) { Label("Fill up", systemImage: "fuelpump.fill") }
                        .buttonStyle(.pill(.brand))
                        .frame(maxWidth: 130)
                }
                if !car.troubleCodes.isEmpty {
                    Label("Check engine light: \(car.troubleCodes.replacingOccurrences(of: ",", with: ", "))", systemImage: "engine.combustion.fill")
                        .font(.rounded(13, .bold)).foregroundStyle(Color.brandDeep)
                }
            }
            .padding(14)
        }
        .background(Color.card)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(alignment: .leading) {
            if status == .overdue {
                RoundedRectangle(cornerRadius: 2).fill(Color.red).frame(width: 4).padding(.vertical, 24)
            }
        }
        .shadow(color: .black.opacity(0.07), radius: 10, y: 4)
    }
}
