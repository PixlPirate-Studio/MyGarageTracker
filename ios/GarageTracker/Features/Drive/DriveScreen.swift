import MapKit
import SwiftData
import SwiftUI

/// The Drive tab: the family driving report (everyone, you too). Your trips
/// and mileage log are one tap away.
struct DriveScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            FamilyDrivingView()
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

/// One trip: route with replay, drive score, events, fuel and the mileage log.
struct TripDetailView: View {
    @Bindable var trip: Trip
    @Environment(\.modelContext) private var context
    @AppStorage(FeatureFlag.driveCost.key) private var costOn = true
    @AppStorage(FeatureFlag.mileageLog.key) private var mileageLogOn = true
    @State private var replaying = false
    @State private var explaining: DriveEventKind?

    private var points: [CLLocationCoordinate2D] {
        trip.route.compactMap { $0.count >= 2 ? CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) : nil }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                mapCard
                scoreCard
                HStack(spacing: 8) {
                    eventTile(.braking, "Hard braking", "\(trip.hardBrakes)", "", trip.hardBrakes > 0 ? .orange : nil)
                    eventTile(.accel, "Fast starts", "\(trip.rapidAccels)", "", trip.rapidAccels > 0 ? .orange : nil)
                    eventTile(.speeding, "Speeding", trip.speedingSeconds < 1 ? "0" : Duration.seconds(trip.speedingSeconds).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)),
                              trip.speedingSeconds < 1 ? "" : "Over limit", trip.speedingSeconds >= 1 ? .red : nil)
                }
                if trip.phoneSeconds >= 1 {
                    Label("Phone used for \(Duration.seconds(trip.phoneSeconds).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated))) while moving", systemImage: "iphone.gen3")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(.red)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                fuelCard
                if mileageLogOn { mileageCard }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(Color.hubBackground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text("Trip Details").font(.system(size: 17, weight: .semibold))
                    Text([trip.car?.title, trip.start.formatted(date: .abbreviated, time: .omitted)].compactMap { $0 }.joined(separator: " • "))
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: shareText) { Image(systemName: "square.and.arrow.up") }
            }
        }
        .sheet(item: $explaining) { kind in
            DriveEventExplainer(kind: kind, count: kind.count(hardBrakes: trip.hardBrakes, rapidAccels: trip.rapidAccels, speedingSeconds: Int(trip.speedingSeconds), phoneSeconds: Int(trip.phoneSeconds)), period: "on this trip")
        }
        .fullScreenCover(isPresented: $replaying) {
            if let driver = replayDriver { DrivePlaybackView(drive: replayDrive, driver: driver) }
        }
    }

    // MARK: - Map

    private var mapCard: some View {
        Map(initialPosition: points.count > 1 ? .rect(DriveCard.fit(points)) : .automatic) {
            if points.count > 1 {
                MapPolyline(coordinates: points).stroke(Color.brand, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            if let first = points.first {
                Annotation("Start", coordinate: first) {
                    Circle().fill(Color.brand).frame(width: 16, height: 16).overlay(Circle().stroke(.white, lineWidth: 3))
                }
            }
            if let last = points.last, points.count > 1 {
                Annotation("End", coordinate: last) {
                    Image(systemName: "flag.checkered").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 30, height: 30).background(Color.red, in: Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .frame(height: 240)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(alignment: .topLeading) {
            Text("\(trip.start.formatted(date: .omitted, time: .shortened)) – \((trip.end ?? trip.start).formatted(date: .omitted, time: .shortened)) • \(Int(trip.duration / 60)) min")
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 10).frame(height: 30)
                .background(.regularMaterial, in: Capsule())
                .padding(10)
        }
        .overlay(alignment: .bottomLeading) {
            Text("\(trip.startName ?? "Start") • \(Format.distance(km: trip.distanceKm))")
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 10).frame(height: 30)
                .background(.regularMaterial, in: Capsule())
                .padding(10)
        }
        .overlay(alignment: .bottomTrailing) {
            if points.count > 1 {
                Button { replaying = true } label: {
                    Label("Play Replay", systemImage: "play.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12).frame(height: 34)
                        .background(.regularMaterial, in: Capsule())
                }
                .padding(10)
            }
        }
    }

    // MARK: - Score

    private var scoreCard: some View {
        let score = trip.score
        let tint: Color = score >= 90 ? .green : score >= 75 ? .orange : .red
        return HStack(spacing: 0) {
            VStack(spacing: 6) {
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.1), lineWidth: 7)
                    Circle().trim(from: 0, to: Double(score) / 100)
                        .stroke(tint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(score)").font(.system(size: 30, weight: .bold))
                        Text("/ 100").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 92, height: 92)
                Text("Drive Score").font(.system(size: 16, weight: .semibold))
                Text(score >= 90 ? "Excellent • Safe" : score >= 80 ? "Good" : score >= 70 ? "Fair" : "Needs work")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(tint)
                    .padding(.horizontal, 8).frame(height: 22)
                    .background(tint.opacity(0.14), in: Capsule())
            }
            .frame(maxWidth: .infinity)
            Divider().frame(height: 120)
            VStack(alignment: .leading, spacing: 10) {
                stat(Format.distance(km: trip.distanceKm), "Distance")
                stat(Duration.seconds(trip.duration).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)), "Duration")
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    stat(Format.speed(kmh: trip.averageSpeedKmh), "Average speed")
                    Text("Top \(Format.speed(kmh: trip.maxSpeedKmh))").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 14)
        }
        .padding(14)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(size: 17, weight: .semibold))
            Text(label).font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    private func eventTile(_ kind: DriveEventKind, _ title: String, _ value: String, _ note: String, _ alert: Color?) -> some View {
        Button { explaining = kind } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(title).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 2)
                    if let alert {
                        Image(systemName: alert == .red ? "exclamationmark.triangle.fill" : "circle.fill")
                            .font(.system(size: alert == .red ? 12 : 8)).foregroundStyle(alert)
                    } else {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(.green)
                    }
                }
                Text(value).font(.system(size: 20, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                if !note.isEmpty { Text(note).font(.system(size: 11)).foregroundStyle(.secondary) }
            }
            .foregroundStyle(.primary)
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Fuel

    @ViewBuilder private var fuelCard: some View {
        let used = trip.fuelUsedLiters ?? (trip.car?.averageLPer100km).map { trip.distanceKm * $0 / 100 }
        if used != nil || (costOn && trip.fuelCost != nil) {
            HStack(spacing: 0) {
                if let used {
                    fuelStat("fuelpump", "\(Units.number(Units.displayVolume(liters: used), digits: 2)) \(Units.volumeUnit)", "Fuel used")
                    if trip.distanceKm > 0 {
                        Divider().frame(height: 36)
                        fuelStat("gauge.with.dots.needle.33percent", Format.economy(lPer100km: used / trip.distanceKm * 100), "Economy")
                    }
                }
                if costOn, let cost = trip.fuelCost {
                    Divider().frame(height: 36)
                    fuelStat("dollarsign.circle", Units.money(cost), "Estimated cost")
                }
            }
            .padding(.vertical, 12)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
        }
    }

    private func fuelStat(_ symbol: String, _ value: String, _ label: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(value).font(.system(size: 16, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Mileage log

    private var mileageCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Mileage Log").font(.system(size: 17, weight: .semibold))
            VStack(spacing: 0) {
                HStack {
                    Text("Drive type").font(.system(size: 15))
                    Spacer()
                    Menu {
                        Button("Not marked") { trip.purpose = "" }
                        Button("Business") { trip.purpose = "business" }
                        Button("Personal") { trip.purpose = "personal" }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: trip.purpose == "business" ? "briefcase.fill" : trip.purpose == "personal" ? "house.fill" : "questionmark.circle")
                            Text(trip.purpose.isEmpty ? "Not marked" : trip.purpose.capitalized)
                            Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                        }
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.brand)
                        .padding(.horizontal, 10).frame(height: 32)
                        .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                Divider().padding(.leading, 14)
                HStack {
                    Text("Trip notes").font(.system(size: 15))
                    Spacer()
                    TextField("Add client, job or notes…", text: $trip.note)
                        .multilineTextAlignment(.trailing)
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                    Image(systemName: "square.and.pencil").foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                if let car = trip.car {
                    Divider().padding(.leading, 14)
                    HStack {
                        Text("Vehicle").font(.system(size: 15))
                        Spacer()
                        Text([car.title, car.subtitle.map { "(\($0))" }].compactMap { $0 }.joined(separator: " "))
                            .font(.system(size: 15)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                }
            }
            .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
        }
        .onChange(of: trip.purpose) { try? context.save() }
        .onChange(of: trip.note) { try? context.save() }
    }

    // MARK: - Share and replay

    private var shareText: String {
        "Trip \(trip.start.formatted(date: .abbreviated, time: .shortened)): \(trip.startName ?? "Start") to \(trip.endName ?? "End"), \(Format.distance(km: trip.distanceKm)), \(Int(trip.duration / 60)) min, score \(trip.score)."
    }

    @Environment(AppModel.self) private var app

    private var replayDriver: Driver? {
        guard let profile = app.profile else { return Driver(userId: 0, name: "Me", avatarUrl: nil, markerColor: nil, seenAt: nil) }
        return Driver(userId: profile.userId, name: profile.name, avatarUrl: profile.avatarUrl, markerColor: profile.markerColor, seenAt: nil)
    }

    /// The trip as a map drive, for the replay.
    private var replayDrive: DayDrive {
        DayDrive.from(trip: trip)
    }
}

