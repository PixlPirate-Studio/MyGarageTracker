import MapKit
import SwiftData
import SwiftUI

/// The Drive tab: the family driving report (everyone, you too). Without a
/// family server, your own driving. Your trips and mileage log are one tap away.
struct DriveScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            Group {
                if app.isConnected || app.isDemo {
                    FamilyDrivingView()
                        .toolbar {
                            ToolbarItem(placement: .primaryAction) {
                                NavigationLink { MyTripsView() } label: { Label("My trips", systemImage: "road.lanes") }
                            }
                        }
                } else {
                    MyTripsView()
                }
            }
        }
    }
}

/// Your own driving: the week's report, the speeding setting, the mileage log
/// and every trip.
struct MyTripsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \Car.createdAt) private var cars: [Car]
    @Query(sort: \Trip.start, order: .reverse) private var trips: [Trip]

    private var drive: DriveService { app.drive }

    private var weekTrips: [Trip] {
        let since = Date().addingTimeInterval(-7 * 86_400)
        return trips.filter { $0.start >= since && $0.end != nil }
    }

    /// This phone's own drives, in the same shape as a family member's report.
    private var weekReport: DrivingReport {
        let list = weekTrips
        let distance = list.reduce(0) { $0 + $1.distanceKm }
        let weight = list.reduce(0) { $0 + max($1.distanceKm, 0.1) }
        let score = list.isEmpty ? nil : Int((list.reduce(0) { $0 + Double($1.score) * max($1.distanceKm, 0.1) } / weight).rounded())
        return DrivingReport(
            userId: 0, name: "", days: 7, drives: list.count, distanceKm: distance,
            maxSpeedKmh: list.map(\.maxSpeedKmh).max() ?? 0,
            hardBrakes: list.reduce(0) { $0 + $1.hardBrakes },
            rapidAccels: list.reduce(0) { $0 + $1.rapidAccels },
            speedingSeconds: Int(list.reduce(0) { $0 + $1.speedingSeconds }),
            phoneSeconds: Int(list.reduce(0) { $0 + $1.phoneSeconds }),
            score: score
        )
    }
    @AppStorage(FeatureFlag.mileageLog.key) private var mileageLogOn = true

    var body: some View {
            List {
                if trips.isEmpty {
                    Section {
                        Text("Your drives show up here once GarageTracker has recorded one. Connect a dongle under your vehicle in Garage and trips start and stop by themselves.")
                            .foregroundStyle(.secondary)
                    }
                }
                if !weekTrips.isEmpty {
                    DrivingReportSection(report: weekReport, title: "Your driving, last 7 days")
                }
                Section {
                    Picker("Speeding means faster than", selection: Binding(
                        get: { Int((Units.displaySpeed(kmh: drive.speedingKmh) / 5).rounded() * 5) },
                        set: { drive.speedingKmh = Units.miles ? Double($0) * Units.kmPerMile : Double($0) }
                    )) {
                        ForEach(Units.miles ? [65, 70, 75, 80, 85, 90] : [100, 110, 120, 130, 140], id: \.self) { v in
                            Text("\(v) \(Units.speedUnit)").tag(v)
                        }
                    }
                } footer: {
                    Text("Each drive gets a score out of 100. Hard braking, fast starts, speeding and using your phone while moving lower it.")
                }
                if mileageLogOn && !trips.isEmpty {
                    Section {
                        NavigationLink {
                            MileageLogView()
                        } label: {
                            Label("Mileage log", systemImage: "list.bullet.rectangle")
                        }
                    } footer: {
                        Text("Mark drives as business or personal, then export a log for taxes or work.")
                    }
                }
                if !trips.isEmpty {
                    Section("Trips") {
                        ForEach(trips.prefix(30)) { trip in
                            NavigationLink {
                                TripDetailView(trip: trip)
                            } label: {
                                TripRow(trip: trip, showCar: cars.count > 1)
                            }
                        }
                        .onDelete { offsets in
                            for i in offsets { context.delete(trips[i]) }
                            try? context.save()
                        }
                    }
                }
            }
            .navigationTitle("My trips")
    }
}

/// A vehicle's OBD2 dongle: connect it, see live numbers, and read or clear
/// check engine codes. Lives under the vehicle in Garage.
struct DongleView: View {
    @Environment(AppModel.self) private var app
    let car: Car
    @Query(sort: \Car.createdAt) private var cars: [Car]
    @State private var pairing = false
    @State private var confirmClear = false

    private var drive: DriveService { app.drive }
    private var obd: OBDManager { app.drive.obd }

    var body: some View {
        List {
            dongleSection
            if obd.state == .connected {
                gaugesSection
                codesSection
            }
            if drive.isRecording {
                Section {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        HStack {
                            Label("Recording a trip", systemImage: "record.circle").foregroundStyle(.red)
                            Spacer()
                            Text(Format.distance(km: drive.tripDistanceKm)).monospacedDigit()
                        }
                    }
                } footer: {
                    Text("Trips start and stop by themselves with the car, and GarageTracker remembers where you parked.")
                }
            }
        }
        .navigationTitle("Dongle and check engine")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $pairing) { DonglePairingView() }
        .confirmationDialog("Clear the trouble codes?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear codes and turn off the light", role: .destructive) {
                Task { await obd.clearCodes() }
            }
        } message: {
            Text("Only do this after the problem is fixed. The light comes back if it isn't. Clearing also resets the car's emissions readiness checks.")
        }
    }

    // MARK: - Dongle

    @ViewBuilder private var dongleSection: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: obd.state == .connected ? "dot.radiowaves.left.and.right" : "cable.connector")
                    .font(.title2)
                    .foregroundStyle(obd.state == .connected ? Color.brand : .secondary)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(obd.connectedName ?? (obd.rememberedID != nil ? "OBD2 dongle" : "No dongle yet"))
                        .font(.headline)
                    Text(statusLine).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if obd.rememberedID == nil && !obd.isSimulated {
                Button {
                    pairing = true
                } label: {
                    Label("Connect an OBD2 dongle", systemImage: "plus.circle")
                }
            }
            if obd.state == .connected, cars.count > 1, let dongle = obd.connectedID {
                Picker("In which vehicle", selection: Binding(
                    get: { drive.activeCarID ?? UUID() },
                    set: { id in if let car = cars.first(where: { $0.id == id }) { drive.assign(dongle: dongle, to: car) } }
                )) {
                    ForEach(cars) { car in Text(car.title).tag(car.id) }
                }
            }
            if obd.rememberedID != nil && !obd.isSimulated {
                Button("Forget this dongle", role: .destructive) { obd.forget() }
            }
        } header: {
            Text("OBD2 dongle")
        } footer: {
            if obd.rememberedID == nil {
                Text("Plug a Bluetooth LE OBD2 dongle (like Vgate iCar Pro BLE, OBDLink CX or Veepeak BLE) into the port under the dashboard, turn the car on, then connect. After that it connects by itself every time you start the car.")
            }
        }
    }

    private var statusLine: String {
        if obd.state == .connected, let car = drive.activeCar { return "Connected · \(car.title)" }
        if obd.rememberedID != nil && obd.state == .connecting { return "Waiting for the car to start" }
        return obd.state.text
    }

    // MARK: - Live numbers

    @ViewBuilder private var gaugesSection: some View {
        let live = obd.live
        Section("Live") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                LiveTile(title: "Speed", value: live.speedKmh.map { Units.number(Units.displaySpeed(kmh: $0)) }, unit: Units.speedUnit)
                LiveTile(title: "RPM", value: live.rpm.map { Units.number($0) }, unit: "")
                LiveTile(
                    title: Units.gallons ? "MPG now" : "L/100 now",
                    value: live.instantLPer100km.map { Units.gallons ? Units.number(min(99, 235.214583 / max($0, 0.1)), digits: 1) : Units.number($0, digits: 1) },
                    unit: ""
                )
                LiveTile(title: "Fuel", value: live.fuelPct.map { Units.number($0) }, unit: "%")
                LiveTile(title: "Coolant", value: live.coolantC.map { temperature($0) }, unit: Units.miles ? "°F" : "°C")
                LiveTile(title: "Battery", value: live.volts.map { Units.number($0, digits: 1) }, unit: "V")
                LiveTile(title: "Load", value: live.loadPct.map { Units.number($0) }, unit: "%")
                LiveTile(title: "Throttle", value: live.throttlePct.map { Units.number($0) }, unit: "%")
                LiveTile(title: "Intake air", value: live.intakeC.map { temperature($0) }, unit: Units.miles ? "°F" : "°C")
            }
            .padding(.vertical, 6)
            if let odo = live.odometerKm {
                LabeledContent("Odometer (from the car)", value: Format.distance(km: odo))
            }
            if let vin = obd.vin, !vin.hasPrefix("DEMO") {
                LabeledContent("VIN (from the car)", value: vin)
            }
        }
    }

    private func temperature(_ c: Double) -> String {
        Units.number(Units.miles ? c * 9 / 5 + 32 : c)
    }

    @ViewBuilder private var codesSection: some View {
        Section {
            if obd.codes.isEmpty {
                Label("No trouble codes", systemImage: "checkmark.seal.fill").foregroundStyle(Color.brand)
            } else {
                ForEach(obd.codes, id: \.self) { code in
                    VStack(alignment: .leading, spacing: 2) {
                        Label(code, systemImage: "engine.combustion.fill").foregroundStyle(Color.important).font(.headline)
                        Text(TroubleCodeInfo.describe(code)).font(.subheadline)
                    }
                    .padding(.vertical, 2)
                }
                Button("Clear codes", role: .destructive) { confirmClear = true }
            }
            Button("Check again") { Task { await obd.readCodes() } }
        } header: {
            Text(obd.live.milOn ? "Check engine light is ON" : "Check engine")
        }
    }
}

private struct LiveTile: View {
    let title: String
    let value: String?
    let unit: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value ?? "-")
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(unit.isEmpty ? title : "\(title) · \(unit)")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Find a dongle nearby and connect to it.
struct DonglePairingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let obd = app.drive.obd
        NavigationStack {
            List {
                Section {
                    if obd.found.isEmpty {
                        HStack {
                            ProgressView()
                            Text("Looking for dongles…").foregroundStyle(.secondary).padding(.leading, 8)
                        }
                    }
                    ForEach(obd.found) { device in
                        Button {
                            obd.connect(device)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(device.name)
                                    if device.likely {
                                        Text("Looks like an OBD2 dongle").font(.caption).foregroundStyle(Color.brand)
                                    }
                                }
                                Spacer()
                                Image(systemName: device.rssi > -60 ? "wifi" : device.rssi > -80 ? "wifi.exclamationmark" : "wifi.slash")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                } footer: {
                    Text("Plug the dongle in and turn the car on. Pick it here, not in iPhone Bluetooth settings. Classic Bluetooth dongles (most cheap ones) don't work with iPhones; you need one that says BLE or iOS.")
                }
                if case let .failed(message) = obd.state {
                    Section { Text(message).foregroundStyle(Color.brandDeep) }
                }
            }
            .navigationTitle("Connect a dongle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear { obd.startScan() }
            .onDisappear { obd.stopScan() }
        }
    }
}

struct TripRow: View {
    let trip: Trip
    var showCar = false
    @AppStorage(FeatureFlag.driveCost.key) private var costOn = true
    @AppStorage(FeatureFlag.mileageLog.key) private var mileageLogOn = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(trip.start.formatted(date: .abbreviated, time: .shortened))
            Text(details).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var details: String {
        var parts = [Format.distance(km: trip.distanceKm), Duration.seconds(trip.duration).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)), "Score \(trip.score)"]
        if showCar, let car = trip.car { parts.insert(car.title, at: 0) }
        if let fuel = trip.fuelUsedLiters, fuel > 0, trip.distanceKm > 0 {
            parts.append(Format.economy(lPer100km: fuel / trip.distanceKm * 100))
        }
        if costOn, let cost = trip.fuelCost { parts.append(Units.money(cost)) }
        if mileageLogOn, !trip.purpose.isEmpty { parts.append(trip.purpose.capitalized) }
        return parts.joined(separator: " · ")
    }
}

struct TripDetailView: View {
    @Bindable var trip: Trip
    @Environment(\.modelContext) private var context
    @AppStorage(FeatureFlag.driveCost.key) private var costOn = true
    @AppStorage(FeatureFlag.mileageLog.key) private var mileageLogOn = true

    var body: some View {
        let points = trip.route.compactMap { p -> CLLocationCoordinate2D? in
            p.count >= 2 ? CLLocationCoordinate2D(latitude: p[0], longitude: p[1]) : nil
        }
        List {
            if points.count >= 2 {
                Map(initialPosition: .automatic) {
                    MapPolyline(coordinates: points).stroke(Color.brand, lineWidth: 5)
                    if let first = points.first { Marker("Start", systemImage: "flag", coordinate: first).tint(Color.brand) }
                    if let last = points.last { Marker("End", systemImage: "flag.checkered", coordinate: last).tint(.red) }
                }
                .frame(height: 300)
                .listRowInsets(EdgeInsets())
            }
            Section {
                if let car = trip.car { LabeledContent("Vehicle", value: car.title) }
                LabeledContent("Started", value: trip.start.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Distance", value: Format.distance(km: trip.distanceKm))
                LabeledContent("Time", value: Duration.seconds(trip.duration).formatted(.units(allowed: [.hours, .minutes], width: .wide)))
                LabeledContent("Average speed", value: Format.speed(kmh: trip.averageSpeedKmh))
                LabeledContent("Top speed", value: Format.speed(kmh: trip.maxSpeedKmh))
                LabeledContent("Score", value: "\(trip.score) / 100")
                LabeledContent("Hard braking", value: "\(trip.hardBrakes)")
                LabeledContent("Fast starts", value: "\(trip.rapidAccels)")
                if trip.speedingSeconds >= 1 {
                    LabeledContent("Speeding", value: Duration.seconds(trip.speedingSeconds).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))
                }
                if trip.phoneSeconds >= 1 {
                    LabeledContent("Phone use", value: Duration.seconds(trip.phoneSeconds).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))
                }
                if let fuel = trip.fuelUsedLiters, fuel > 0 {
                    LabeledContent("Fuel used", value: "\(Units.number(Units.displayVolume(liters: fuel), digits: 2)) \(Units.volumeUnit)")
                    if trip.distanceKm > 0 {
                        LabeledContent("Economy", value: Format.economy(lPer100km: fuel / trip.distanceKm * 100))
                    }
                }
                if costOn, let cost = trip.fuelCost {
                    LabeledContent("Fuel cost (about)", value: Units.money(cost))
                }
            }
            if mileageLogOn {
                Section {
                    Picker("Drive type", selection: $trip.purpose) {
                        Text("Not marked").tag("")
                        Text("Business").tag("business")
                        Text("Personal").tag("personal")
                    }
                    LabeledField("Note", prompt: "Optional, like the client or job", text: $trip.note)
                } header: {
                    Text("Mileage log")
                }
                .onChange(of: trip.purpose) { try? context.save() }
                .onChange(of: trip.note) { try? context.save() }
            }
        }
        .navigationTitle("Trip")
        .navigationBarTitleDisplayMode(.inline)
    }
}
