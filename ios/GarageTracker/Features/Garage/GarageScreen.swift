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
                VStack(alignment: .leading, spacing: 12) {
                    if cars.isEmpty {
                        header.padding(.top, 54)
                        if !app.isConnected || app.vehicles.isEmpty { emptyState }
                    } else {
                        fleetHero.padding(.horizontal, -16)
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
                            .font(.rounded(16, .bold))
                            .padding(.top, cars.isEmpty ? 0 : 8)
                        ForEach(serverOnly) { vehicle in
                            NavigationLink(value: vehicle.vin) {
                                VehicleCard(vehicle: vehicle)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
            .ignoresSafeArea(edges: .top)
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

    /// A vehicle full width at the top, with the garage's name and buttons
    /// over it and a glass card of totals for the whole fleet.
    private var fleetHero: some View {
        ZStack(alignment: .bottom) {
            // The picture fills a fixed-size box; on its own a filled photo
            // would widen the whole page past the screen.
            Color.clear.frame(height: 440).frame(maxWidth: .infinity).overlay {
                if let data = cars.first(where: { $0.photo != nil })?.photo, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    LinearGradient(colors: [Color.brand.opacity(0.9), Color.navy], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay(VehicleGlyph(type: cars.first?.vehicleType ?? "Car").frame(width: 220, height: 120)
                            .foregroundStyle(.white.opacity(0.85)).offset(y: -50))
                }
            }
            .clipped()
            .overlay(LinearGradient(colors: [.black.opacity(0.35), .clear, .clear, Color.hubBackground.opacity(0.85), Color.hubBackground],
                                    startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .top) { glassHeader.padding(.top, 56).padding(.horizontal, 16) }
            fleetCard.padding(.horizontal, 16)
        }
    }

    private var familyName: String {
        app.isDemo ? "Rivera Family" : "Family"
    }

    private var glassHeader: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Family Garage").font(.rounded(17, .bold))
                let count = cars.count + (app.isConnected ? serverOnly.count : 0)
                Text("\(count) \(count == 1 ? "Vehicle" : "Vehicles") • \(familyName) Fleet").font(.rounded(12)).opacity(0.8)
            }
            .padding(.horizontal, 16).frame(height: 50)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 1))
            Spacer()
            Button { path.append(Page.reminders) } label: {
                Image(systemName: "bell")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 46, height: 46)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.25), lineWidth: 1))
                    .overlay(alignment: .topTrailing) {
                        if overdue > 0 {
                            Text("\(overdue)").font(.rounded(11, .bold)).foregroundStyle(.white)
                                .frame(minWidth: 18, minHeight: 18).background(Color.red, in: Circle())
                                .offset(x: 3, y: -3)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(overdue > 0 ? "Reminders, \(overdue) overdue" : "Reminders")
            Button { adding = true } label: {
                Label("Add", systemImage: "plus")
                    .font(.rounded(16, .semibold))
                    .padding(.horizontal, 16).frame(height: 46)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add a vehicle")
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    /// "Rivera Family Fleet": combined miles, spent this year, and status chips.
    private var fleetCard: some View {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: Date())
        let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
        let all = CostBook.spends(cars)
        let spent = all.filter { $0.date >= start }.reduce(0) { $0 + $1.amount }
        let months = max(1.0, Date().timeIntervalSince(start) / (30.44 * 86400))
        let bars: [Double] = (0..<8).reversed().map { back in
            guard let month = calendar.date(byAdding: .month, value: -back, to: Date()),
                  let range = calendar.dateInterval(of: .month, for: month) else { return 0 }
            return all.filter { range.contains($0.date) }.reduce(0) { $0 + $1.amount }
        }
        let top = max(bars.max() ?? 1, 1)
        let miles = cars.reduce(0) { $0 + $1.odometerKm }
        let connected = cars.filter { app.drive.activeCarID == $0.id && app.drive.obd.state == .connected }.count
        let attention = cars.filter { $0.status == .overdue }.count
        return Button { path.append(Page.costs) } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(familyName) Fleet").font(.rounded(22, .bold))
                Text("Total combined \(Units.distanceUnit == "mi" ? "miles" : "distance"): \(Units.number(Units.displayDistance(km: miles))) \(Units.distanceUnit)")
                    .font(.rounded(13)).foregroundStyle(.secondary)
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    Text(moneyShort(spent)).font(.rounded(20, .bold))
                    Text("Spent this year • Avg: \(moneyShort(spent / months)) / month").font(.rounded(13)).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach(Array(bars.enumerated()), id: \.offset) { i, value in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(i == 5 ? Color.brand : Color.primary.opacity(0.35))
                                .frame(width: 6, height: max(5, value / top * 30))
                        }
                    }
                    .frame(height: 30, alignment: .bottom)
                }
                HStack(spacing: 6) {
                    pill(connected > 0 ? "\(connected) connected" : "None connected", symbol: "wifi")
                    pill(attention == 0 ? "All good" : "\(attention) need attention", symbol: nil, alert: attention > 0)
                    pill("Updated \(Date().formatted(date: .omitted, time: .shortened))", symbol: nil)
                }
            }
            .foregroundStyle(.primary)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white.opacity(0.2), lineWidth: 1))
            .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
    }

    private func pill(_ text: String, symbol: String?, alert: Bool = false) -> some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)) }
            Text(text).lineLimit(1)
        }
        .font(.rounded(12))
        .foregroundStyle(alert ? Color.red : .secondary)
        .padding(.horizontal, 8).frame(height: 24)
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.primary.opacity(0.2), lineWidth: 1))
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(app.isDemo ? "Family Garage" : "Garage").font(.rounded(25, .bold))
                let count = cars.count + (app.isConnected ? serverOnly.count : 0)
                Text("\(count) \(count == 1 ? "vehicle" : "vehicles")").font(.rounded(12)).foregroundStyle(.secondary)
            }
            Spacer()
            Button { path.append(Page.reminders) } label: {
                Image(systemName: "bell")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 38, height: 38)
                    .background(Color.card, in: Circle())
                    .shadow(color: .black.opacity(0.08), radius: 5, y: 2)
                    .overlay(alignment: .topTrailing) {
                        if overdue > 0 {
                            Text("\(overdue)").font(.rounded(9, .bold)).foregroundStyle(.white)
                                .frame(minWidth: 18, minHeight: 18).background(Color.red, in: Circle())
                                .offset(x: 3, y: -3)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(overdue > 0 ? "Reminders, \(overdue) overdue" : "Reminders")
            Button { adding = true } label: {
                Label("Add", systemImage: "plus")
                    .font(.rounded(13, .semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 13).frame(height: 38)
                    .background(Color.card, in: Capsule())
                    .shadow(color: .black.opacity(0.08), radius: 5, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add a vehicle")
        }
        .padding(.top, 8)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "car.side.fill").font(.system(size: 36)).foregroundStyle(Color.brand)
            Text("Add your first vehicle").font(.rounded(18, .bold))
            Text("Type or scan the VIN and GarageTracker fills in the rest. Then log fill-ups and services and it keeps track of what's due.")
                .font(.rounded(12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Add a vehicle") { adding = true }.buttonStyle(.pill(.strong))
        }
        .frame(maxWidth: .infinity)
        .card(padding: 24)
        .padding(.top, 20)
    }

    /// "Spent this year $3,110 · Avg. $264 / month", with the last few months as bars.
    private var summaryCard: some View {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: Date())
        let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
        let all = CostBook.spends(cars)
        let spent = all.filter { $0.date >= start }.reduce(0) { $0 + $1.amount }
        let months = max(1.0, Date().timeIntervalSince(start) / (30.44 * 86400))
        let bars: [Double] = (0..<4).reversed().map { back in
            guard let month = calendar.date(byAdding: .month, value: -back, to: Date()),
                  let range = calendar.dateInterval(of: .month, for: month) else { return 0 }
            return all.filter { range.contains($0.date) }.reduce(0) { $0 + $1.amount }
        }
        let top = max(bars.max() ?? 1, 1)
        return Button { path.append(Page.costs) } label: {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Spent this year", systemImage: "dollarsign.circle")
                        .font(.rounded(13, .semibold))
                    Text(moneyShort(spent)).font(.rounded(30, .bold))
                    Text("Avg. \(moneyShort(spent / months)) / month • \(cars.count) \(cars.count == 1 ? "vehicle" : "vehicles")")
                        .font(.rounded(11)).foregroundStyle(.secondary)
                }
                Spacer()
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(Array(bars.enumerated()), id: \.offset) { _, value in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(LinearGradient(colors: [Color.brand, Color.brandDeep], startPoint: .top, endPoint: .bottom))
                            .frame(width: 16, height: max(8, value / top * 64))
                    }
                }
                .frame(height: 64, alignment: .bottom)
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(15)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
            .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
        }
        .buttonStyle(.plain)
    }

    private func shortcut(_ title: String, _ symbol: String, _ color: Color, _ page: Page) -> some View {
        Button { path.append(page) } label: {
            HStack {
                Image(systemName: symbol).foregroundStyle(color)
                Text(title).font(.rounded(13, .bold))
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
        let live = app.drive.activeCarID == car.id && app.drive.obd.state == .connected
        VStack(alignment: .leading, spacing: 10) {
            Button { path.append(car.id) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        if live {
                            tag("Connected • Live", symbol: "dot.radiowaves.left.and.right", color: Color.brand)
                        }
                        switch status {
                        case .overdue: tag("Needs attention", symbol: "exclamationmark.triangle.fill", color: .red)
                        case .soon: tag("Due soon", symbol: "clock.fill", color: .orange)
                        default: tag("Good status", symbol: nil, color: Color.brandDeep)
                        }
                        Spacer(minLength: 4)
                        if let year = car.year { plainChip(String(year)) }
                        if !car.plate.isEmpty { plainChip(car.plate.uppercased()) }
                    }
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(car.title).font(.rounded(21, .bold)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.7)
                            if let subtitle = car.subtitle {
                                Text(subtitle).font(.rounded(12)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            if !car.personName.isEmpty, car.personUserId != app.profile?.userId {
                                Label("\(car.personName.split(separator: " ").first.map(String.init) ?? car.personName)'s", systemImage: "person.fill")
                                    .font(.rounded(11, .semibold)).foregroundStyle(Color.brandDeep)
                            }
                        }
                        Spacer(minLength: 0)
                        CarThumb(car: car)
                    }
                }
            }
            .buttonStyle(.plain)

            HStack(spacing: 10) {
                infoTile(symbol: "oilcan.fill", title: urgent?.title ?? "Next service") {
                    if let urgent {
                        let text = urgent.nextText(odometerKm: car.odometerKm).replacingOccurrences(of: "Next in about ", with: "In ")
                        HStack(spacing: 5) {
                            if status == .overdue { Circle().fill(Color.red).frame(width: 8, height: 8) }
                            Text(text).font(.rounded(12, .bold))
                                .foregroundStyle(status == .overdue ? Color.red : .primary)
                                .lineLimit(2).minimumScaleFactor(0.8)
                        }
                    } else {
                        Text("Log a service to start").font(.rounded(11, .semibold)).foregroundStyle(.secondary)
                    }
                }
                infoTile(symbol: "gauge.with.dots.needle.33percent", title: "Odometer") {
                    Text(car.odometerKm > 0 ? "\(Units.number(Units.displayDistance(km: car.odometerKm))) \(Units.distanceUnit)" : "–")
                        .font(.rounded(12, .bold))
                }
            }

            if !car.troubleCodes.isEmpty {
                Label("Check engine light: \(car.troubleCodes.replacingOccurrences(of: ",", with: ", "))", systemImage: "exclamationmark.triangle.fill")
                    .font(.rounded(12, .medium))
                    .foregroundStyle(Color.orange)
                    .padding(.horizontal, 11).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(Color.orange.opacity(0.13), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack(spacing: 10) {
                if let urgent, status == .overdue {
                    Button { log(urgent.code.isEmpty ? urgent.title : urgent.code) } label: {
                        Label("Service due • Log", systemImage: "wrench.adjustable")
                            .font(.rounded(13, .semibold)).foregroundStyle(.red)
                            .frame(maxWidth: .infinity).frame(height: 39)
                            .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button { log(nil) } label: {
                        Label("Log service", systemImage: "wrench.adjustable")
                            .font(.rounded(13, .semibold)).foregroundStyle(.primary)
                            .frame(maxWidth: .infinity).frame(height: 39)
                            .background(Color.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                Button(action: fillUp) {
                    Label("Fill up", systemImage: "fuelpump.fill")
                        .font(.rounded(13, .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 39)
                        .background(Color.brand, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(15)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
        .shadow(color: .black.opacity(0.07), radius: 10, y: 4)
    }

    private func tag(_ text: String, symbol: String?, color: Color) -> some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
            Text(text).font(.rounded(11, .semibold)).lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 10).frame(height: 23)
        .background(color.opacity(0.13), in: Capsule())
    }

    private func plainChip(_ text: String) -> some View {
        Text(text).font(.rounded(11, .semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 8).frame(height: 26)
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Color.primary.opacity(0.15), lineWidth: 1))
    }

    private func infoTile<Value: View>(symbol: String, title: String, @ViewBuilder value: () -> Value) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.rounded(11)).foregroundStyle(.secondary).lineLimit(1)
                value()
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.12), lineWidth: 1))
    }
}

/// The vehicle's photo, or its picture on its color, to the right of its name.
struct CarThumb: View {
    let car: Car
    var width: CGFloat = 130
    var height: CGFloat = 80

    var body: some View {
        Group {
            if let data = car.photo, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(
                    colors: car.cardColor.isEmpty ? [Color.brand.opacity(0.85), Color.brand.opacity(0.45)] : CardPalette.colors(car.cardColor, kind: "car"),
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                .overlay(
                    VehicleGlyph(type: car.vehicleType)
                        .frame(width: width * 0.6, height: height * 0.55)
                        .foregroundStyle(.white.opacity(0.9))
                )
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
