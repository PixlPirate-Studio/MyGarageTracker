import MapKit
import SwiftData
import SwiftUI

/// One vehicle on this phone: odometer, economy, what's due, documents, and
/// tiles for its history, fuel, costs and trips.
struct CarDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var car: Car

    @State private var sheet: Sheet?
    @State private var confirmDelete = false
    @AppStorage(FeatureFlag.recalls.key) private var recallsOn = true

    enum Sheet: Identifiable {
        case edit, service, fuel, reminder, odometer, export
        case document(String)
        case editReminder(ReminderItem)
        case log(String)

        var id: String {
            switch self {
            case .edit: return "edit"
            case .service: return "service"
            case .fuel: return "fuel"
            case .reminder: return "reminder"
            case .odometer: return "odometer"
            case .export: return "export"
            case let .document(kind): return "doc-\(kind)"
            case let .editReminder(item): return "r-\(item.id)"
            case let .log(code): return "log-\(code)"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                hero
                VStack(alignment: .leading, spacing: 14) {
                    odometerCard
                    HStack(spacing: 12) {
                        economyCard
                        oilCard
                    }
                    actions
                    dueCard
                    documentsStrip
                    tiles
                    healthCard
                    parkedCard
                    serverCard
                    detailsCard
                    Button("Delete vehicle", role: .destructive) { confirmDelete = true }
                        .font(.rounded(16, .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 30)
        }
        .background(Color.hubBackground)
        .navigationTitle("Garage")
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.default)
        .toolbar {
            Button { sheet = .export } label: { Image(systemName: "square.and.arrow.up") }
                .font(.rounded(15, .bold))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
                .accessibilityLabel("Export records")
            Button("Edit") { sheet = .edit }
                .font(.rounded(15, .bold))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .edit: CarEditView(car: car)
            case .service: LogServiceSheet(car: car)
            case .fuel: FuelEditView(car: car, entry: nil)
            case .reminder: ReminderEditView(car: car, item: nil)
            case .odometer: OdometerUpdateView(car: car).presentationDetents([.medium])
            case .export: ExportSheet(car: car)
            case let .document(kind): DocumentEditView(car: car, document: nil, kind: kind)
            case let .editReminder(item): ReminderEditView(car: car, item: item)
            case let .log(code): ServiceEditView(car: car, entry: nil, preset: code)
            }
        }
        .confirmationDialog("Delete \(car.title)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete vehicle and all its records", role: .destructive) {
                for reminder in car.reminders ?? [] { Notifier.cancel(reminder) }
                for doc in car.documents ?? [] { Notifier.cancel(doc) }
                context.delete(car)
                try? context.save()
                dismiss()
            }
        }
    }

    // MARK: - Top

    private var hero: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    if let year = car.year { chip(String(year)) }
                    if !car.plate.isEmpty { chip(car.plate.uppercased()) }
                    if app.drive.activeCarID == car.id && app.drive.obd.state == .connected {
                        Label("Connected", systemImage: "checkmark")
                            .font(.rounded(13, .semibold)).foregroundStyle(Color.brandDeep)
                            .padding(.horizontal, 8).frame(height: 26)
                            .background(Color.brand.opacity(0.13), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    } else if car.status != .good {
                        StatusTag(status: car.status)
                    }
                }
                Text(car.title).font(.rounded(32, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                if let subtitle = car.subtitle {
                    Text(subtitle).font(.rounded(16)).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            CarThumb(car: car, width: 150, height: 100)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private func chip(_ text: String) -> some View {
        Text(text).font(.rounded(13, .semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 8).frame(height: 26)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Color.primary.opacity(0.15), lineWidth: 1))
    }

    private var odometerCard: some View {
        Button { sheet = .odometer } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Odometer", systemImage: "gauge.with.dots.needle.33percent").font(.rounded(15, .semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "pencil").foregroundStyle(Color.brand)
                }
                if car.odometerKm > 0 {
                    BigNumber(value: Units.number(Units.displayDistance(km: car.odometerKm)), unit: Units.distanceUnit, size: 40)
                    if let at = car.odometerUpdated {
                        Text("Last updated \(at.formatted(date: .abbreviated, time: .omitted))").font(.rounded(13)).foregroundStyle(.secondary)
                    }
                    if let perMonth = monthlyDistance {
                        Divider().padding(.vertical, 2)
                        Text("Average: about \(Units.number(perMonth)) \(Units.distanceUnit) / month").font(.rounded(13)).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Tap to add the odometer").font(.rounded(18, .bold))
                    Text("Type it or take a photo of the dash.").font(.rounded(13)).foregroundStyle(.secondary)
                }
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    /// How far it goes in a month, from the oldest fill-up or service with a reading.
    private var monthlyDistance: Double? {
        var readings: [(Date, Double)] = []
        for f in car.sortedFuelings { if let km = f.odometerKm, km > 0 { readings.append((f.date, km)) } }
        for s in car.sortedServices { if let km = s.odometerKm, km > 0 { readings.append((s.date, km)) } }
        guard let first = readings.min(by: { $0.0 < $1.0 }), car.odometerKm > first.1 else { return nil }
        let months = Date().timeIntervalSince(first.0) / (30.44 * 86400)
        guard months >= 1 else { return nil }
        return Units.displayDistance(km: (car.odometerKm - first.1) / months)
    }

    private var economyCard: some View {
        let points = car.economyPoints
        let unit = Units.miles ? "MPG" : "L/100"
        func value(_ l: Double) -> Double { Units.gallons ? 235.214583 / l : Units.miles ? 282.480936 / l : l }
        return NavigationLink { FuelLogView(carID: car.id) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Economy").font(.rounded(14, .semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "leaf.fill").foregroundStyle(Color.brand)
                }
                if let avg = car.averageLPer100km {
                    BigNumber(value: Units.number(value(avg), digits: 1), unit: unit, size: 24)
                    if let last = points.last {
                        let better = Units.miles ? value(last.lPer100km) >= value(avg) : last.lPer100km <= avg
                        Label("Last \(Units.number(value(last.lPer100km), digits: 1))", systemImage: better ? "arrow.up.right" : "arrow.down.right")
                            .font(.rounded(12, .bold)).foregroundStyle(better ? Color.brand : Color.brandDeep)
                    }
                } else {
                    Text("-").font(.rounded(24, .heavy))
                    Text("After 2 full fill-ups").font(.rounded(12)).foregroundStyle(.secondary)
                }
            }
            .card(padding: 14, radius: 22)
        }
        .buttonStyle(.plain)
    }

    private var oilCard: some View {
        let oil = car.openReminders.first { $0.code == "engine_oil_filter" }
        let life = oil?.lifeLeft(odometerKm: car.odometerKm) ?? car.oilLife
        return NavigationLink { OilLifeView(car: car) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Oil life").font(.rounded(14, .semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "drop.fill").foregroundStyle(Color.brandDeep)
                }
                Text(life.map { "\(Int(($0 * 100).rounded()))%" } ?? "-").font(.rounded(24, .heavy))
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.chip)
                        Capsule().fill((life ?? 1) < 0.15 ? Color.red : Color.brandDeep).frame(width: max(6, geo.size.width * (life ?? 0)))
                    }
                }
                .frame(height: 8)
            }
            .card(padding: 14, radius: 22)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Oil life and your oil changes")
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Button { sheet = .service } label: {
                Label("Log service", systemImage: "plus")
                    .font(.rounded(17, .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 54)
                    .background(Color(hex: 0x3A4658), in: Capsule())
            }
            .buttonStyle(.plain)
            Button { sheet = .fuel } label: {
                Label("Add fill-up", systemImage: "plus")
                    .font(.rounded(17, .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 54)
                    .background(Color.brand, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - What's due

    private var dueCard: some View {
        let starred = car.remindersByUrgency.filter(\.starred)
        let list = starred.isEmpty ? Array(car.remindersByUrgency.filter(\.enabled).prefix(3)) : starred
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("What's due").font(.rounded(20, .heavy))
                Spacer()
                NavigationLink("All reminders (\(car.remindersByUrgency.filter(\.enabled).count))") { RemindersHubView(carID: car.id) }
                    .font(.rounded(15, .bold))
            }
            .padding(.bottom, 10)
            if list.isEmpty {
                HStack {
                    Text("Nothing due. Log a regular job, like an oil change, and the next one is tracked for you.")
                        .font(.rounded(14)).foregroundStyle(.secondary)
                    Spacer()
                }
                .card()
                Button { sheet = .reminder } label: { Label("Add a reminder", systemImage: "bell.badge") }
                    .font(.rounded(15, .bold)).padding(.top, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(list) { reminder in
                        ReminderRow(car: car, reminder: reminder, edit: { sheet = .editReminder(reminder) },
                                    log: { sheet = .log(reminder.code.isEmpty ? reminder.title : reminder.code) })
                        if reminder.id != list.last?.id { Divider().padding(.leading, 74) }
                    }
                }
                .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
            }
        }
    }

    // MARK: - Documents

    private var documentsStrip: some View {
        let docs = car.currentDocuments
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Documents").font(.rounded(20, .heavy))
                Spacer()
                NavigationLink("See all (\(docs.count))") { DocumentsView(car: car) }.font(.rounded(15, .bold))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(docs) { doc in
                        NavigationLink { DocumentDetailView(document: doc) } label: {
                            DocumentCard(document: doc, compact: true).frame(width: 260)
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(["insurance", "registration"].filter { kind in !docs.contains { $0.kind == kind } }, id: \.self) { kind in
                        Button { sheet = .document(kind) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Image(systemName: CarDocument.symbol(kind)).font(.title2).foregroundStyle(Color.brand)
                                Text("Add \(CarDocument.label(kind).lowercased())").font(.rounded(16, .bold))
                                Text("Get a heads-up before it runs out").font(.rounded(12)).foregroundStyle(.secondary)
                            }
                            .frame(width: 200, alignment: .leading)
                            .card(padding: 14, radius: 22)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 2)
            }
        }
    }

    // MARK: - Tiles

    private var tiles: some View {
        let year = Calendar.current.component(.year, from: Date())
        let start = Calendar.current.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
        let spent = CostBook.spends([car]).filter { $0.date >= start }.reduce(0) { $0 + $1.amount }
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            NavigationLink { ServiceTimelineView(car: car) } label: {
                GarageTile(title: "History", value: "\(car.sortedServices.count)", detail: car.sortedServices.count == 1 ? "record" : "records",
                           symbol: "wrench.and.screwdriver.fill", color: Color.brandDeep, badge: car.overdueCount)
            }
            NavigationLink { FuelLogView(carID: car.id) } label: {
                GarageTile(title: "Fuel", value: "\(car.sortedFuelings.count)", detail: "fill-ups", symbol: "fuelpump.fill", color: Spend.Category.fuel.color)
            }
            NavigationLink { CostReportView(carID: car.id) } label: {
                GarageTile(title: "Costs", value: moneyShort(spent), detail: "this year", symbol: "chart.bar.fill", color: Color.brandNavy)
            }
            NavigationLink { DongleView(car: car) } label: {
                GarageTile(title: "Dongle", value: app.drive.obd.state == .connected && app.drive.activeCar?.id == car.id ? "Live" : "Connect",
                           detail: "check engine, live data", symbol: "dot.radiowaves.left.and.right", color: Color.brand)
            }
            NavigationLink { TripsListView(car: car) } label: {
                GarageTile(title: "Trips", value: "\(car.sortedTrips.count)", detail: "drives", symbol: "road.lanes", color: .blue)
            }
            NavigationLink { ResaleReportView(car: car) } label: {
                GarageTile(title: "Resale", value: "PDF", detail: "service report", symbol: "doc.richtext.fill", color: Color.brandSky)
            }
            if recallsOn {
                NavigationLink { List { RecallsSection(car: car) }.navigationTitle("Recalls") } label: {
                    GarageTile(title: "Recalls", value: "Check", detail: "safety recalls", symbol: "exclamationmark.shield.fill", color: .red)
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Health and parking

    @ViewBuilder private var healthCard: some View {
        let live = app.drive.activeCarID == car.id && app.drive.obd.state == .connected
        if live || car.fuelLevelPct != nil || car.batteryVolts != nil || !car.troubleCodes.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Health").font(.rounded(20, .heavy))
                    Spacer()
                    if live { Label("Live", systemImage: "dot.radiowaves.left.and.right").font(.rounded(13, .bold)).foregroundStyle(Color.brand) }
                }
                if let fuel = car.fuelLevelPct {
                    gaugeRow("Fuel", "fuelpump.fill", fuel / 100, "\(Int(fuel))%", fuel < 20 ? Color.important : Color.brand)
                }
                if let volts = car.batteryVolts {
                    HStack {
                        Label("Battery", systemImage: "minus.plus.batteryblock.fill")
                        Spacer()
                        Text(String(format: "%.1f V", volts)).font(.rounded(16, .bold)).foregroundStyle(volts < 12.2 ? Color.important : .primary)
                    }
                    .font(.rounded(15, .semibold))
                }
                ForEach(car.troubleCodes.split(separator: ",").map(String.init), id: \.self) { code in
                    VStack(alignment: .leading, spacing: 2) {
                        Label(code, systemImage: "engine.combustion.fill").font(.rounded(15, .bold)).foregroundStyle(Color.important)
                        Text(TroubleCodeInfo.describe(code)).font(.rounded(13)).foregroundStyle(.secondary)
                    }
                }
            }
            .card()
        }
    }

    private func gaugeRow(_ title: String, _ symbol: String, _ value: Double, _ text: String, _ color: Color) -> some View {
        HStack {
            Label(title, systemImage: symbol).font(.rounded(15, .semibold))
            Spacer()
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.chip)
                    Capsule().fill(color).frame(width: max(6, geo.size.width * value))
                }
            }
            .frame(width: 120, height: 8)
            Text(text).font(.rounded(15, .bold)).monospacedDigit().frame(width: 48, alignment: .trailing)
        }
    }

    @ViewBuilder private var parkedCard: some View {
        if let lat = car.parkedLatitude, let lon = car.parkedLongitude {
            let spot = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Parked").font(.rounded(20, .heavy))
                    Spacer()
                    if let at = car.parkedAt { Text(Format.ago(at)).font(.rounded(14)).foregroundStyle(.secondary) }
                }
                Map(initialPosition: .region(MKCoordinateRegion(center: spot, latitudinalMeters: 500, longitudinalMeters: 500))) {
                    Marker(car.title, image: vehicleAsset(car.vehicleType), coordinate: spot)
                }
                .frame(height: 170)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .allowsHitTesting(false)
                Button {
                    let item = MKMapItem(placemark: MKPlacemark(coordinate: spot))
                    item.name = car.title
                    item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                } label: { Label("Walk back to it", systemImage: "figure.walk") }
                .buttonStyle(.pill(.soft))
            }
            .card()
        }
    }

    @ViewBuilder private var serverCard: some View {
        if app.isConnected, let serverVIN = car.serverVIN {
            VStack(alignment: .leading, spacing: 10) {
                Label("Shared with your family", systemImage: "checkmark.icloud.fill").font(.rounded(16, .bold)).foregroundStyle(Color.brand)
                Text("Services and fill-ups logged here also show on the website, with its reminders and reports.")
                    .font(.rounded(13)).foregroundStyle(.secondary)
                HStack {
                    NavigationLink { VehicleDetailView(vin: serverVIN) } label: { Text("More details") }
                        .font(.rounded(15, .bold))
                    Spacer()
                    Button("Not the same vehicle", role: .destructive) {
                        car.serverVIN = nil
                        try? context.save()
                    }
                    .font(.rounded(14, .semibold))
                }
            }
            .card()
        }
    }

    @ViewBuilder private var detailsCard: some View {
        let rows: [(String, String)] = [
            ("Make", car.make), ("Model", car.model), ("Trim", car.trim), ("Engine", car.engine), ("Fuel", car.fuelType),
            ("VIN", car.vin.hasPrefix("DEMO") ? "" : car.vin), ("Plate", car.plate),
        ].filter { !$0.1.isEmpty }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Vehicle details").font(.rounded(20, .heavy))
                    Spacer()
                    Button { sheet = .edit } label: { Image(systemName: "pencil") }
                }
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 12) {
                    ForEach(rows.indices, id: \.self) { i in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rows[i].0).font(.rounded(12)).foregroundStyle(.secondary)
                            Text(rows[i].1).font(.rounded(16, .semibold)).lineLimit(2).textSelection(.enabled)
                        }
                    }
                }
            }
            .card()
        }
    }
}

/// Type the odometer, or read it from a photo of the dash.
struct OdometerUpdateView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let car: Car
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SheetHeader(title: "Odometer") { dismiss() }.padding(.horizontal, -16)
            OdometerField(label: "What does it say now?", text: $text, latest: car.odometerKm > 0 ? Units.displayDistance(km: car.odometerKm) : nil)
            Button("Save") {
                if let value = parseNumber(text) {
                    let km = Units.km(fromDisplay: value)
                    // Allow fixing a typo downwards too.
                    car.odometerKm = km
                    car.odometerUpdated = Date()
                    try? context.save()
                }
                dismiss()
            }
            .buttonStyle(.pill(.strong))
            .disabled(parseNumber(text) == nil)
            Spacer()
        }
        .padding(20)
        .background(Color.hubBackground)
        .fontDesign(.default)
    }
}

/// Every drive in this vehicle.
struct TripsListView: View {
    let car: Car

    var body: some View {
        List {
            if car.sortedTrips.isEmpty {
                Text("Drives show up here when the app records them, or when an OBD2 dongle is connected.").foregroundStyle(.secondary)
            }
            ForEach(car.sortedTrips) { trip in
                NavigationLink { TripDetailView(trip: trip) } label: { TripRow(trip: trip) }
            }
        }
        .navigationTitle("Trips")
        .fontDesign(.default)
    }
}

struct RecordRow: View {
    let title: String
    let detail: String
    let date: Date
    let amount: String?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text([date.formatted(date: .abbreviated, time: .omitted), detail].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let amount { Text(amount).foregroundStyle(.secondary) }
        }
    }
}


/// The oil page: the last oil change with its life gauge, or a prompt to log one.
struct OilLifeView: View {
    @Bindable var car: Car
    @State private var logging = false

    private var last: ServiceEntry? { car.sortedServices.first { $0.code == "engine_oil_filter" } }

    var body: some View {
        Group {
            if let last {
                ServiceDetailView(entry: last)
            } else {
                VStack(spacing: 16) {
                    KindIcon(kind: ServiceCatalog.kind("engine_oil_filter")!, size: 90)
                    Text("No oil change yet").font(.hubTitle)
                    Text("Log your last oil change and GarageTracker counts down the miles and months to the next one.")
                        .font(.rounded(16)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Log an oil change") { logging = true }.buttonStyle(.pill(.strong))
                }
                .padding(30)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.hubBackground)
            }
        }
        .sheet(isPresented: $logging) { ServiceEditView(car: car, entry: nil, preset: "engine_oil_filter") }
    }
}
