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
    @State private var showDetails = false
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
            VStack(alignment: .leading, spacing: 10) {
                hero
                VStack(alignment: .leading, spacing: 12) {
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
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 30)
        }
        .ignoresSafeArea(edges: .top)
        .background(Color.hubBackground)
        .navigationTitle("Garage")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .fontDesign(.default)
        .toolbar {
            Button { sheet = .edit } label: { Image(systemName: "square.and.pencil") }
                .accessibilityLabel("Edit vehicle")
            Menu {
                Button { sheet = .export } label: { Label("Export records", systemImage: "square.and.arrow.up") }
                Button(role: .destructive) { confirmDelete = true } label: { Label("Delete vehicle", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis")
            }
            .accessibilityLabel("More")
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

    /// The vehicle full width at the top, with its name and odometer on a
    /// glass card over the bottom of the picture.
    private var hero: some View {
        ZStack(alignment: .bottom) {
            // A fixed-size box the picture fills, so a photo can't widen the page.
            Color.clear.frame(height: 400).frame(maxWidth: .infinity)
                .overlay { heroPicture }
                .clipped()
                .overlay(
                    LinearGradient(colors: [.black.opacity(0.35), .clear, .clear, Color.hubBackground.opacity(0.9), Color.hubBackground],
                                   startPoint: .top, endPoint: .bottom)
                )
            Button { withAnimation(.snappy) { showDetails.toggle() } } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        if let year = car.year { chip(String(year)) }
                        if !car.plate.isEmpty { chip(car.plate.uppercased()) }
                        if app.drive.activeCarID == car.id && app.drive.obd.state == .connected {
                            Label("Connected", systemImage: "checkmark")
                                .font(.rounded(13, .semibold)).foregroundStyle(Color.brand)
                                .padding(.horizontal, 8).frame(height: 26)
                                .background(Color.brand.opacity(0.18), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Color.brand.opacity(0.4), lineWidth: 1))
                        } else if car.status != .good {
                            StatusTag(status: car.status)
                        }
                        Spacer(minLength: 4)
                        Label("Odometer", systemImage: "gauge.with.dots.needle.33percent")
                            .font(.rounded(14)).foregroundStyle(.secondary)
                    }
                    HStack(alignment: .center) {
                        Text(car.title).font(.rounded(30, .bold)).lineLimit(1).minimumScaleFactor(0.6)
                        Spacer(minLength: 8)
                        if car.odometerKm > 0 {
                            HStack(alignment: .lastTextBaseline, spacing: 4) {
                                OdometerDigits(text: Units.number(Units.displayDistance(km: car.odometerKm)))
                                Text(Units.distanceUnit).font(.rounded(16, .medium)).foregroundStyle(.secondary)
                            }
                        } else {
                            Text("Add odometer").font(.rounded(15, .semibold)).foregroundStyle(Color.brand)
                        }
                    }
                    HStack(spacing: 8) {
                        Text(heroDetail).font(.rounded(13)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 8)
                        if car.odometerKm > 0 {
                            // Where it is between services (or just a marker).
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.15))
                                    Capsule().fill(Color.primary.opacity(0.7))
                                        .frame(width: max(6, geo.size.width * oilFraction))
                                }
                            }
                            .frame(width: 110, height: 6)
                        }
                    }
                    if showDetails {
                        Divider().padding(.vertical, 4)
                        detailsGrid
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(showDetails ? 180 : 0))
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(showDetails ? "Show less" : "Show vehicle details")
                }
                .foregroundStyle(.primary)
                .padding(16)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white.opacity(0.18), lineWidth: 1))
                .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder private var heroPicture: some View {
        if let data = car.photo, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            LinearGradient(
                colors: car.cardColor.isEmpty ? [Color.brand.opacity(0.9), Color.navy] : CardPalette.colors(car.cardColor, kind: "car"),
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .overlay(
                VehicleGlyph(type: car.vehicleType)
                    .frame(width: 230, height: 130)
                    .foregroundStyle(.white.opacity(0.9))
                    .offset(y: -40)
            )
        }
    }

    private var heroDetail: String {
        var parts: [String] = []
        if let at = car.odometerUpdated { parts.append("Updated \(at.formatted(date: .abbreviated, time: .omitted))") }
        if let perMonth = monthlyDistance { parts.append("Avg: \(Units.number(perMonth)) \(Units.distanceUnit)/mo") }
        if parts.isEmpty, let subtitle = car.subtitle { parts.append(subtitle) }
        return parts.joined(separator: " • ")
    }

    /// Oil life left: from the next-oil-change reminder when it was set from
    /// the latest oil change, otherwise straight from that oil change.
    static func oilLeft(_ car: Car) -> Double? {
        let last = car.lastOilChange
        if let oil = car.openReminders.first(where: { $0.code == "engine_oil_filter" }) {
            // Only trust it if it counts from the latest oil change.
            var fresh = true
            if let last, let due = oil.dueDate, let months = oil.repeatMonths,
               let start = Calendar.current.date(byAdding: .month, value: -months, to: due) {
                fresh = start >= last.date.addingTimeInterval(-86_400)
            }
            if fresh { return oil.lifeLeft(odometerKm: car.odometerKm) }
        }
        return car.oilLife
    }

    /// How much of the oil life is left, for the little bar on the hero.
    private var oilFraction: Double {
        let left = Self.oilLeft(car) ?? 0.5
        return max(0, min(1, left))
    }

    private func chip(_ text: String) -> some View {
        Text(text).font(.rounded(13, .medium)).foregroundStyle(.primary)
            .padding(.horizontal, 9).frame(height: 26)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Color.primary.opacity(0.15), lineWidth: 1))
    }

    private var odometerCard: some View {
        Button { sheet = .odometer } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Odometer", systemImage: "gauge.with.dots.needle.33percent").font(.rounded(12, .semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "pencil").foregroundStyle(Color.brand)
                }
                if car.odometerKm > 0 {
                    BigNumber(value: Units.number(Units.displayDistance(km: car.odometerKm)), unit: Units.distanceUnit, size: 33)
                    if let at = car.odometerUpdated {
                        Text("Last updated \(at.formatted(date: .abbreviated, time: .omitted))").font(.rounded(11)).foregroundStyle(.secondary)
                    }
                    if let perMonth = monthlyDistance {
                        Divider().padding(.vertical, 2)
                        Text("Average: about \(Units.number(perMonth)) \(Units.distanceUnit) / month").font(.rounded(11)).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Tap to add the odometer").font(.rounded(15, .bold))
                    Text("Type it or take a photo of the dash.").font(.rounded(11)).foregroundStyle(.secondary)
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
                    Text("Economy").font(.rounded(11, .semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "leaf.fill").foregroundStyle(Color.brand)
                }
                if let avg = car.averageLPer100km {
                    BigNumber(value: Units.number(value(avg), digits: 1), unit: unit, size: 24)
                    if let last = points.last {
                        let better = Units.miles ? value(last.lPer100km) >= value(avg) : last.lPer100km <= avg
                        Label("Last \(Units.number(value(last.lPer100km), digits: 1))", systemImage: better ? "arrow.up.right" : "arrow.down.right")
                            .font(.rounded(10, .bold)).foregroundStyle(better ? Color.brand : Color.brandDeep)
                    }
                } else {
                    Text("-").font(.rounded(20, .bold))
                    Text("After 2 full fill-ups").font(.rounded(10)).foregroundStyle(.secondary)
                }
            }
            .card(padding: 14, radius: 22)
        }
        .buttonStyle(.plain)
    }

    private var oilCard: some View {
        let life = Self.oilLeft(car)
        return NavigationLink { OilLifeView(car: car) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Oil life").font(.rounded(11, .semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "drop.fill").foregroundStyle(Color.brandDeep)
                }
                Text(life.map { "\(Int(($0 * 100).rounded()))%" } ?? "-").font(.rounded(20, .bold))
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
                Label("Log service", systemImage: "wrench.adjustable")
                    .font(.rounded(14, .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .background(Color(hex: 0x3A4658), in: Capsule())
            }
            .buttonStyle(.plain)
            Button { sheet = .fuel } label: {
                Label("Add fill-up", systemImage: "fuelpump.fill")
                    .font(.rounded(14, .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 44)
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
                Text("What's due").font(.rounded(16, .bold))
                Spacer()
                NavigationLink("All reminders (\(car.remindersByUrgency.filter(\.enabled).count))") { RemindersHubView(carID: car.id) }
                    .font(.rounded(12, .bold))
            }
            .padding(.bottom, 10)
            if list.isEmpty {
                HStack {
                    Text("Nothing due. Log a regular job, like an oil change, and the next one is tracked for you.")
                        .font(.rounded(11)).foregroundStyle(.secondary)
                    Spacer()
                }
                .card()
                Button { sheet = .reminder } label: { Label("Add a reminder", systemImage: "bell.badge") }
                    .font(.rounded(12, .bold)).padding(.top, 8)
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
                Text("Documents").font(.rounded(16, .bold))
                Spacer()
                NavigationLink("See all (\(docs.count))") { DocumentsView(car: car) }.font(.rounded(12, .bold))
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
                                Text("Add \(CarDocument.label(kind).lowercased())").font(.rounded(13, .bold))
                                Text("Get a heads-up before it runs out").font(.rounded(10)).foregroundStyle(.secondary)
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

    private func linkRow<Destination: View>(_ symbol: String, _ title: String, _ detail: String, tint: Color = Color.brand,
                                            @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 30, height: 30)
                    .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.rounded(15, .semibold)).foregroundStyle(.primary)
                    Text(detail).font(.rounded(12)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var tiles: some View {
        let year = Calendar.current.component(.year, from: Date())
        let start = Calendar.current.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
        let spent = CostBook.spends([car]).filter { $0.date >= start }.reduce(0) { $0 + $1.amount }
        let last = car.sortedServices.first?.date
        return VStack(spacing: 10) {
            NavigationLink { ServiceTimelineView(car: car) } label: {
                HStack(spacing: 6) {
                    (Text("Service History: ").bold() + Text("\(car.sortedServices.count) \(car.sortedServices.count == 1 ? "record" : "records")\(last.map { " • Last service \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "")"))
                        .font(.rounded(14)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    if car.overdueCount > 0 {
                        Text("\(car.overdueCount)").font(.rounded(11, .bold)).foregroundStyle(.white)
                            .frame(minWidth: 18, minHeight: 18).background(Color.red, in: Circle())
                    }
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(.tertiary)
                }
                .card(padding: 14, radius: 14)
            }
            .buttonStyle(.plain)
            VStack(spacing: 0) {
                linkRow("fuelpump.fill", "Fuel", "\(car.sortedFuelings.count) fill-ups") { FuelLogView(carID: car.id) }
                Divider().padding(.leading, 52)
                linkRow("chart.bar.fill", "Cost analysis", "\(moneyShort(spent)) this year") { CostReportView(carID: car.id) }
                Divider().padding(.leading, 52)
                linkRow("road.lanes", "Trips", "\(car.sortedTrips.count) drives") { TripsListView(car: car) }
                Divider().padding(.leading, 52)
                linkRow("doc.richtext.fill", "Resale report", "Service history as a PDF") { ResaleReportView(car: car) }
                if recallsOn {
                    Divider().padding(.leading, 52)
                    linkRow("exclamationmark.shield.fill", "Recalls", recallLine, tint: .red) { RecallsView(car: car) }
                }
            }
            .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
            .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
        }
    }

    private var recallLine: String {
        guard Recalls.lastChecked(car) != nil else { return "Check for safety recalls" }
        let marks = Recalls.statuses(for: car)
        let open = Recalls.saved(for: car).filter { marks[$0.campaign] == nil }.count
        return open == 0 ? "No open recalls" : open == 1 ? "1 open recall" : "\(open) open recalls"
    }

    // MARK: - Health and parking

    @ViewBuilder private var healthCard: some View {
        let live = app.drive.activeCarID == car.id && app.drive.obd.state == .connected
        NavigationLink { VehicleHealthView(car: car) } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Health").font(.rounded(16, .bold))
                    Spacer()
                    if live { Label("Live", systemImage: "dot.radiowaves.left.and.right").font(.rounded(11, .bold)).foregroundStyle(Color.brand) }
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(.tertiary)
                }
                if !live && car.fuelLevelPct == nil && car.batteryVolts == nil && car.troubleCodes.isEmpty {
                    Text(app.drive.obd.rememberedID == nil ? "Connect an OBD2 dongle for check engine codes, battery and live numbers." : "Live numbers show up when the dongle connects.")
                        .font(.rounded(12)).foregroundStyle(.secondary)
                }
                if let fuel = car.fuelLevelPct {
                    gaugeRow("Fuel", "fuelpump.fill", fuel / 100, "\(Int(fuel))%", fuel < 20 ? Color.important : Color.brand)
                }
                if let volts = car.batteryVolts {
                    HStack {
                        Label("Battery", systemImage: "minus.plus.batteryblock.fill")
                        Spacer()
                        Text(String(format: "%.1f V", volts)).font(.rounded(13, .bold)).foregroundStyle(volts < 12.2 ? Color.important : .primary)
                    }
                    .font(.rounded(12, .semibold))
                }
                ForEach(car.troubleCodes.split(separator: ",").map(String.init), id: \.self) { code in
                    VStack(alignment: .leading, spacing: 2) {
                        Label(code, systemImage: "engine.combustion.fill").font(.rounded(12, .bold)).foregroundStyle(Color.important)
                        Text(TroubleCodeInfo.describe(code)).font(.rounded(11)).foregroundStyle(.secondary)
                    }
                }
            }
            .foregroundStyle(.primary)
            .card()
        }
        .buttonStyle(.plain)
    }

    private func gaugeRow(_ title: String, _ symbol: String, _ value: Double, _ text: String, _ color: Color) -> some View {
        HStack {
            Label(title, systemImage: symbol).font(.rounded(12, .semibold))
            Spacer()
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.chip)
                    Capsule().fill(color).frame(width: max(6, geo.size.width * value))
                }
            }
            .frame(width: 98, height: 7)
            Text(text).font(.rounded(12, .bold)).monospacedDigit().frame(width: 48, alignment: .trailing)
        }
    }

    @ViewBuilder private var parkedCard: some View {
        if let lat = car.parkedLatitude, let lon = car.parkedLongitude {
            let spot = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Parked").font(.rounded(16, .bold))
                    Spacer()
                    if let at = car.parkedAt { Text(Format.ago(at)).font(.rounded(11)).foregroundStyle(.secondary) }
                }
                Map(initialPosition: .region(MKCoordinateRegion(center: spot, latitudinalMeters: 500, longitudinalMeters: 500))) {
                    Marker(car.title, image: vehicleAsset(car.vehicleType), coordinate: spot)
                }
                .frame(height: 139)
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
                Label("Shared with your family", systemImage: "checkmark.icloud.fill").font(.rounded(13, .bold)).foregroundStyle(Color.brand)
                Text("Services and fill-ups logged here also show on the website, with its reminders and reports.")
                    .font(.rounded(11)).foregroundStyle(.secondary)
                HStack {
                    NavigationLink { VehicleDetailView(vin: serverVIN) } label: { Text("More details") }
                        .font(.rounded(12, .bold))
                    Spacer()
                    Button("Not the same vehicle", role: .destructive) {
                        car.serverVIN = nil
                        try? context.save()
                    }
                    .font(.rounded(11, .semibold))
                }
            }
            .card()
        }
    }

    /// Make, model, trim and the rest, shown when you tap the top card.
    private var detailsGrid: some View {
        let rows: [(String, String)] = [
            ("Make", car.make), ("Model", car.model), ("Trim", car.trim), ("Engine", car.engine), ("Fuel", car.fuelType),
            ("VIN", car.vin.hasPrefix("DEMO") ? "" : car.vin), ("Plate", car.plate), ("Type", car.vehicleType),
        ].filter { !$0.1.isEmpty }
        return LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 10) {
            ForEach(rows.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 2) {
                    Text(rows[i].0).font(.system(size: 12)).foregroundStyle(.secondary)
                    Text(rows[i].1).font(.system(size: 15, weight: .semibold)).lineLimit(2).textSelection(.enabled)
                }
            }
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
        VStack(alignment: .leading, spacing: 12) {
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
        .padding(16)
        .background(Color.hubBackground)
        .fontDesign(.default)
    }
}

/// Every drive in this vehicle.
/// A vehicle's trips: filters, a summary line, and a card per trip with its
/// route, score, economy, cost and drive type.
struct TripsListView: View {
    let car: Car
    @State private var filter = "all"
    @AppStorage(FeatureFlag.mileageLog.key) private var mileageLogOn = true

    private var trips: [Trip] {
        let all = car.sortedTrips.filter { $0.end != nil }
        switch filter {
        case "week":
            let week = Calendar(identifier: .iso8601).dateInterval(of: .weekOfYear, for: Date())
            return all.filter { week?.contains($0.start) ?? false }
        case "business": return all.filter { $0.purpose == "business" }
        case "personal": return all.filter { $0.purpose == "personal" }
        default: return all
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("all", "All")
                        chip("week", "This Week")
                        if mileageLogOn {
                            chip("business", "Business")
                            chip("personal", "Personal")
                        }
                    }
                }
                if !trips.isEmpty {
                    let distance = trips.reduce(0) { $0 + $1.distanceKm }
                    let avg = trips.reduce(0) { $0 + $1.score } / max(1, trips.count)
                    let first = trips.last?.start ?? Date()
                    let last = trips.first?.start ?? Date()
                    Text("\(first.formatted(.dateTime.month(.abbreviated).day())) – \(last.formatted(.dateTime.month(.abbreviated).day())) • \(trips.count) \(trips.count == 1 ? "Drive" : "Drives") • \(Format.distance(km: distance)) total • \(avg) Avg Score")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                        .background(Color.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
                } else {
                    Text(car.sortedTrips.isEmpty
                         ? "Drives show up here when the app records them, or when an OBD2 dongle is connected."
                         : "No trips match.")
                        .font(.system(size: 14)).foregroundStyle(.secondary).padding(.top, 20)
                }
                ForEach(trips) { trip in
                    NavigationLink { TripDetailView(trip: trip) } label: { TripCard(trip: trip) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(Color.hubBackground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text("Recent Trips").font(.system(size: 17, weight: .semibold))
                    Text([car.title, car.subtitle].compactMap { $0 }.joined(separator: " • ")).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }

    private func chip(_ id: String, _ title: String) -> some View {
        Button { withAnimation(.snappy) { filter = id } } label: {
            Text(title).font(.system(size: 15, weight: filter == id ? .semibold : .regular))
                .foregroundStyle(filter == id ? Color.white : .primary)
                .padding(.horizontal, 14).frame(height: 36)
                .background(filter == id ? Color.navy : Color.chip, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// One trip in the list.
struct TripCard: View {
    let trip: Trip
    @AppStorage(FeatureFlag.driveCost.key) private var costOn = true
    @AppStorage(FeatureFlag.mileageLog.key) private var mileageLogOn = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(dayText) • \(trip.start.formatted(date: .omitted, time: .shortened))").font(.system(size: 13)).foregroundStyle(.secondary)
                Spacer()
                if Calendar.current.isDateInToday(trip.start) {
                    Label("Completed", systemImage: "circle.fill").labelStyle(.titleAndIcon)
                        .font(.system(size: 12)).foregroundStyle(Color.green)
                }
            }
            HStack(spacing: 12) {
                TripRouteThumb(trip: trip).frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(trip.startName ?? "Start") → \(trip.endName ?? "End")").font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    Text("\(Format.distance(km: trip.distanceKm)) • \(Int(trip.duration / 60)) min • \(Format.speed(kmh: trip.averageSpeedKmh)) avg")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                    HStack(spacing: 5) {
                        tag("Score \(trip.score)", color: trip.score >= 90 ? .green : trip.score >= 80 ? .orange : .red)
                        if let fuel = trip.fuelUsedLiters, fuel > 0, trip.distanceKm > 0 {
                            tag(Format.economy(lPer100km: fuel / trip.distanceKm * 100))
                        }
                        if costOn, let cost = trip.fuelCost { tag(Units.money(cost)) }
                        if mileageLogOn, !trip.purpose.isEmpty { tag(trip.purpose.capitalized) }
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(.tertiary)
            }
        }
        .padding(12)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private var dayText: String {
        let cal = Calendar.current
        if cal.isDateInToday(trip.start) { return "Today" }
        if cal.isDateInYesterday(trip.start) { return "Yesterday" }
        return trip.start.formatted(date: .abbreviated, time: .omitted)
    }

    private func tag(_ text: String, color: Color? = nil) -> some View {
        Text(text).font(.system(size: 11, weight: .medium))
            .foregroundStyle(color ?? .secondary)
            .padding(.horizontal, 6).frame(height: 20)
            .background((color ?? Color.primary).opacity(color == nil ? 0.08 : 0.15), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .lineLimit(1)
    }
}

/// A trip's route drawn small, with start and end dots.
struct TripRouteThumb: View {
    let trip: Trip

    var body: some View {
        let pts = trip.route.compactMap { $0.count >= 2 ? CGPoint(x: $0[1], y: $0[0]) : nil }
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.brand.opacity(0.12))
                if pts.count > 1 {
                    let minX = pts.map(\.x).min()!, maxX = pts.map(\.x).max()!
                    let minY = pts.map(\.y).min()!, maxY = pts.map(\.y).max()!
                    let span = max(maxX - minX, maxY - minY, 0.0001)
                    let inset: CGFloat = 10
                    let size = min(geo.size.width, geo.size.height) - inset * 2
                    let map: (CGPoint) -> CGPoint = { p in
                        CGPoint(x: inset + (p.x - minX) / span * size, y: inset + (maxY - p.y) / span * size)
                    }
                    Path { path in
                        path.move(to: map(pts[0]))
                        for p in pts.dropFirst() { path.addLine(to: map(p)) }
                    }
                    .stroke(Color.brand, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    Circle().fill(.white).frame(width: 8, height: 8).overlay(Circle().stroke(Color.brand, lineWidth: 2)).position(map(pts.first!))
                    Circle().fill(.white).frame(width: 8, height: 8).overlay(Circle().stroke(Color.brand, lineWidth: 2)).position(map(pts.last!))
                } else {
                    Image(systemName: "car.fill").foregroundStyle(Color.brand)
                }
            }
        }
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
                VStack(spacing: 12) {
                    KindIcon(kind: ServiceCatalog.kind("engine_oil_filter")!, size: 74)
                    Text("No oil change yet").font(.hubTitle)
                    Text("Log your last oil change and GarageTracker counts down the miles and months to the next one.")
                        .font(.rounded(13)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Log an oil change") { logging = true }.buttonStyle(.pill(.strong))
                }
                .padding(25)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.hubBackground)
            }
        }
        .sheet(isPresented: $logging) { ServiceEditView(car: car, entry: nil, preset: "engine_oil_filter") }
    }
}


/// The odometer as boxed digits, like a dashboard.
struct OdometerDigits: View {
    let text: String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, ch in
                if ch.isNumber {
                    Text(String(ch))
                        .font(.system(size: 26, weight: .semibold, design: .monospaced))
                        .frame(width: 20, height: 36)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(Color.primary.opacity(0.12), lineWidth: 1))
                } else {
                    Text(String(ch)).font(.system(size: 24, weight: .semibold))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}
