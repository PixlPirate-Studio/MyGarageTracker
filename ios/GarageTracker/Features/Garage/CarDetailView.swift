import MapKit
import SwiftData
import SwiftUI

/// One vehicle on this phone: live numbers, oil life, service, fuel, reminders and trips.
struct CarDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var car: Car

    @State private var sheet: Sheet?
    @State private var confirmDelete = false
    @AppStorage(FeatureFlag.recalls.key) private var recallsOn = true

    enum Sheet: Identifiable {
        case edit, service, fuel, reminder
        case editService(ServiceEntry), editFuel(FuelEntry), editReminder(ReminderItem)

        var id: String {
            switch self {
            case .edit: return "edit"
            case .service: return "service"
            case .fuel: return "fuel"
            case .reminder: return "reminder"
            case let .editService(e): return "s-\(e.id)"
            case let .editFuel(e): return "f-\(e.id)"
            case let .editReminder(e): return "r-\(e.id)"
            }
        }
    }

    var body: some View {
        List {
            Section {
                CarPhoto(car: car, height: 200)
                    .listRowInsets(EdgeInsets())
                if let subtitle = car.subtitle {
                    LabeledContent("Vehicle", value: subtitle)
                }
                if car.odometerKm > 0 {
                    LabeledContent("Odometer", value: Format.distance(km: car.odometerKm))
                }
                if !car.engine.isEmpty { LabeledContent("Engine", value: car.engine) }
                if !car.vin.isEmpty, !car.vin.hasPrefix("DEMO") {
                    LabeledContent("VIN", value: car.vin).textSelection(.enabled)
                }
            }

            if app.isConnected, let serverVIN = car.serverVIN {
                Section {
                    NavigationLink {
                        VehicleDetailView(vin: serverVIN)
                    } label: {
                        Label("See it on your family server", systemImage: "checkmark.icloud")
                    }
                    Button("This isn't the same vehicle", role: .destructive) {
                        car.serverVIN = nil
                        try? context.save()
                    }
                } footer: {
                    Text("Joined to a vehicle on your family server, so it shows once in your garage. Its drives count for that vehicle too.")
                }
            }

            healthSection
            parkedSection

            Section {
                ForEach(car.openReminders) { reminder in
                    Button {
                        sheet = .editReminder(reminder)
                    } label: {
                        HStack {
                            Image(systemName: reminder.isDue(odometerKm: car.odometerKm) ? "exclamationmark.circle.fill" : "bell")
                                .foregroundStyle(reminder.isDue(odometerKm: car.odometerKm) ? .orange : .secondary)
                            VStack(alignment: .leading) {
                                Text(reminder.title)
                                Text(reminder.dueText).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button("Done") { complete(reminder) }.tint(.green)
                    }
                }
                Button {
                    sheet = .reminder
                } label: {
                    Label("Add a reminder", systemImage: "plus")
                }
            } header: {
                Text("Reminders")
            } footer: {
                if !car.openReminders.isEmpty { Text("Swipe left on a reminder to mark it done.") }
            }

            if recallsOn {
                RecallsSection(car: car)
            }

            Section("Service") {
                ForEach(car.sortedServices.prefix(20)) { entry in
                    Button {
                        sheet = .editService(entry)
                    } label: {
                        RecordRow(
                            title: entry.kind,
                            detail: [entry.shop, entry.odometerKm.map { Format.distance(km: $0) }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
                            date: entry.date,
                            amount: entry.cost.map(Units.money)
                        )
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { delete(car.sortedServices, at: $0) }
                Button {
                    sheet = .service
                } label: {
                    Label("Add service", systemImage: "wrench.and.screwdriver")
                }
            }

            Section {
                ForEach(car.sortedFuelings.prefix(20)) { entry in
                    Button {
                        sheet = .editFuel(entry)
                    } label: {
                        RecordRow(
                            title: "\(Units.number(Units.displayVolume(liters: entry.liters), digits: 2)) \(Units.volumeUnit)"
                                + (entry.fullTank ? "" : " (partial)"),
                            detail: entry.pricePerLiter.map(Units.unitPrice(perLiter:)) ?? entry.station,
                            date: entry.date,
                            amount: entry.totalCost.map(Units.money)
                        )
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { delete(car.sortedFuelings, at: $0) }
                Button {
                    sheet = .fuel
                } label: {
                    Label("Add a fill-up", systemImage: "fuelpump")
                }
            } header: {
                Text("Fuel")
            } footer: {
                if let economy = car.averageLPer100km {
                    Text("Average: \(Format.economy(lPer100km: economy))")
                }
            }

            if !car.sortedTrips.isEmpty {
                Section("Recent trips") {
                    ForEach(car.sortedTrips.prefix(10)) { trip in
                        NavigationLink {
                            TripDetailView(trip: trip)
                        } label: {
                            TripRow(trip: trip)
                        }
                    }
                }
            }

            Section {
                Button("Delete vehicle", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle(car.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Edit") { sheet = .edit }
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .edit: CarEditView(car: car)
            case .service: ServiceEditView(car: car, entry: nil)
            case .fuel: FuelEditView(car: car, entry: nil)
            case .reminder: ReminderEditView(car: car, item: nil)
            case let .editService(entry): ServiceEditView(car: car, entry: entry)
            case let .editFuel(entry): FuelEditView(car: car, entry: entry)
            case let .editReminder(item): ReminderEditView(car: car, item: item)
            }
        }
        .confirmationDialog("Delete \(car.title)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete vehicle and all its records", role: .destructive) {
                for reminder in car.reminders ?? [] { Notifier.cancel(reminder) }
                context.delete(car)
                try? context.save()
                dismiss()
            }
        }
    }

    // MARK: - Sections

    @ViewBuilder private var healthSection: some View {
        let live = app.drive.activeCarID == car.id && app.drive.obd.state == .connected
        Section {
            if live {
                Label("Connected to the car now", systemImage: "dot.radiowaves.left.and.right")
                    .foregroundStyle(.green)
            }
            if let fuel = car.fuelLevelPct {
                HStack {
                    Label("Fuel", systemImage: "fuelpump.fill")
                    Spacer()
                    Gauge(value: fuel, in: 0...100) { EmptyView() }
                        .gaugeStyle(.accessoryLinearCapacity)
                        .tint(fuel < 20 ? .orange : .green)
                        .frame(width: 120)
                    Text("\(Int(fuel))%").monospacedDigit()
                }
            }
            if let life = car.oilLife {
                HStack {
                    Label("Oil life", systemImage: "drop.fill")
                    Spacer()
                    Gauge(value: life, in: 0...1) { EmptyView() }
                        .gaugeStyle(.accessoryLinearCapacity)
                        .tint(life < 0.15 ? .orange : .green)
                        .frame(width: 120)
                    Text("\(Int(life * 100))%").monospacedDigit()
                }
            } else {
                Text("Log an oil change to see oil life.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let volts = car.batteryVolts {
                LabeledContent("Battery", value: String(format: "%.1f V", volts))
            }
            if !car.troubleCodes.isEmpty {
                ForEach(car.troubleCodes.split(separator: ",").map(String.init), id: \.self) { code in
                    VStack(alignment: .leading, spacing: 2) {
                        Label(code, systemImage: "engine.combustion.fill").foregroundStyle(.orange)
                        Text(TroubleCodeInfo.describe(code)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Health")
        } footer: {
            if car.obdPeripheralID == nil {
                Text("Plug in an OBD2 dongle and connect it on the Drive tab to see live fuel level, battery and check-engine codes.")
            }
        }
    }

    @ViewBuilder private var parkedSection: some View {
        if let lat = car.parkedLatitude, let lon = car.parkedLongitude {
            let spot = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            Section("Parked") {
                Map(initialPosition: .region(MKCoordinateRegion(center: spot, latitudinalMeters: 500, longitudinalMeters: 500))) {
                    Marker(car.title, image: vehicleAsset(car.vehicleType), coordinate: spot)
                }
                .frame(height: 180)
                .listRowInsets(EdgeInsets())
                if let at = car.parkedAt {
                    LabeledContent("Since", value: Format.ago(at))
                }
                Button {
                    let item = MKMapItem(placemark: MKPlacemark(coordinate: spot))
                    item.name = car.title
                    item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                } label: {
                    Label("Walk back to it", systemImage: "figure.walk")
                }
            }
        }
    }

    // MARK: - Actions

    private func complete(_ reminder: ReminderItem) {
        reminder.done = true
        Notifier.cancel(reminder)
        // Repeating reminders come back.
        if reminder.repeatMonths != nil || reminder.repeatKm != nil {
            let next = ReminderItem(
                title: reminder.title,
                dueDate: reminder.repeatMonths.flatMap { Calendar.current.date(byAdding: .month, value: $0, to: Date()) },
                dueOdometerKm: reminder.repeatKm.map { car.odometerKm + $0 },
                repeatMonths: reminder.repeatMonths,
                repeatKm: reminder.repeatKm
            )
            context.insert(next)
            next.car = car
            Notifier.schedule(next)
        }
        try? context.save()
    }

    private func delete<T: PersistentModel>(_ list: [T], at offsets: IndexSet) {
        for index in offsets { context.delete(list[index]) }
        try? context.save()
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
