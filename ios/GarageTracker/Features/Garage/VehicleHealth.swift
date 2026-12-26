import SwiftData
import SwiftUI

/// Everything about the vehicle's health in one place: a health score, check
/// engine codes, the battery, live numbers from the OBD2 dongle, and the
/// dongle itself (connect, pick the vehicle, forget it).
struct VehicleHealthView: View {
    @Environment(AppModel.self) private var app
    let car: Car
    @Query(sort: \Car.createdAt) private var cars: [Car]
    @State private var pairing = false
    @Environment(\.modelContext) private var context
    @State private var confirmClear = false
    @State private var scanning = false
    @State private var lastScan: Date?

    private var drive: DriveService { app.drive }
    private var obd: OBDManager { app.drive.obd }
    private var live: Bool { drive.activeCarID == car.id && obd.state == .connected }

    private var codes: [String] {
        live ? obd.codes : car.troubleCodes.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    private var volts: Double? { live ? (obd.live.volts ?? car.batteryVolts) : car.batteryVolts }
    private var fuel: Double? { live ? (obd.live.fuelPct ?? car.fuelLevelPct) : car.fuelLevelPct }

    /// 100, minus points for each trouble code, a weak battery and an empty tank.
    private var score: Int {
        var s = 100 - codes.count * 16
        if let v = volts, v < 12.2 { s -= 12 }
        if let f = fuel, f < 10 { s -= 4 }
        return max(0, min(100, s))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Spacer()
                    Label(live ? "OBD2 connected • Live" : obd.rememberedID != nil ? "Dongle not connected" : "No dongle yet",
                          systemImage: live ? "dot.radiowaves.left.and.right" : "cable.connector")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(live ? Color.brand : .secondary)
                        .padding(.horizontal, 10).frame(height: 26)
                        .background((live ? Color.brand : Color.primary).opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                scoreCard
                codesSection
                batterySection
                if live { telemetrySection }
                dongleSection
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .background(Color.hubBackground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text("Vehicle Health").font(.system(size: 17, weight: .semibold))
                    Text([car.title, car.subtitle].compactMap { $0 }.joined(separator: " • ")).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if live { Button { Task { await rescan() } } label: { Label("Check for codes again", systemImage: "arrow.clockwise") } }
                    if obd.rememberedID == nil && !obd.isSimulated {
                        Button { pairing = true } label: { Label("Connect a dongle", systemImage: "plus.circle") }
                    }
                    if obd.rememberedID != nil && !obd.isSimulated {
                        Button(role: .destructive) { obd.forget() } label: { Label("Forget this dongle", systemImage: "xmark.circle") }
                    }
                } label: { Image(systemName: "ellipsis") }
            }
        }
        .sheet(isPresented: $pairing) { DonglePairingView() }
        .confirmationDialog("Clear the trouble codes?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear codes and turn off the light", role: .destructive) {
                Task { await obd.clearCodes(); lastScan = Date(); keepCodes() }
            }
        } message: {
            Text("Only do this after the problem is fixed. The light comes back if it isn't. Clearing also resets the car's emissions readiness checks.")
        }
    }

    // MARK: - Score

    private var scoreCard: some View {
        let bad = !codes.isEmpty
        let tint: Color = bad ? .orange : Color.brand
        return HStack(spacing: 16) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.1), lineWidth: 7)
                Circle().trim(from: 0, to: Double(score) / 100)
                    .stroke(AngularGradient(colors: bad ? [.orange, .red, .orange] : [Color.brand, Color.brandDeep, Color.brand], center: .center),
                            style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text("\(score)").font(.system(size: 28, weight: .bold))
                    Text("of 100").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 88, height: 88)
            VStack(alignment: .leading, spacing: 5) {
                Text(bad ? "Check Engine Light is ON" : "No problems found").font(.system(size: 18, weight: .bold))
                Text(bad ? "\(codes.count) active trouble \(codes.count == 1 ? "code" : "codes")" : "No trouble codes from the car")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
                Text("Last checked: \((lastScan ?? car.odometerUpdated ?? Date()).formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .padding(.horizontal, 8).frame(height: 22)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(
            LinearGradient(colors: [tint.opacity(0.18), tint.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(tint.opacity(0.45), lineWidth: 1.5))
    }

    // MARK: - Codes

    @ViewBuilder private var codesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Check engine codes").font(.system(size: 17, weight: .semibold))
            if codes.isEmpty {
                Label("No trouble codes", systemImage: "checkmark.seal.fill")
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(Color.brand)
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            ForEach(codes, id: \.self) { code in
                VStack(alignment: .leading, spacing: 8) {
                    Text(code).font(.system(size: 14, weight: .bold).monospaced()).foregroundStyle(.red)
                        .padding(.horizontal, 8).frame(height: 26)
                        .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    Text(TroubleCodeInfo.describe(code)).font(.system(size: 15, weight: .semibold))
                    if live {
                        HStack(spacing: 10) {
                            Button { confirmClear = true } label: {
                                Label("Clear codes", systemImage: "trash")
                                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(.red)
                                    .frame(maxWidth: .infinity).frame(height: 42)
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.red.opacity(0.6), lineWidth: 1))
                                    .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            Button { Task { await rescan() } } label: {
                                Label(scanning ? "Checking…" : "Check again", systemImage: "arrow.clockwise")
                                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity).frame(height: 42)
                                    .background(Color.brand, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .disabled(scanning)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 2)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
            }
        }
    }

    // MARK: - Battery

    private var batterySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Battery & fuel").font(.system(size: 17, weight: .semibold))
            HStack(spacing: 8) {
                tile(volts.map { String(format: "%.1f V", $0) } ?? "–", "Voltage", voltsNote, good: (volts ?? 12.6) >= 12.2)
                tile(volts.map { $0 >= 13.2 ? "Charging" : $0 >= 12.2 ? "Resting" : "Low" } ?? "–", "Battery", (volts ?? 12.6) >= 12.2 ? "Good condition" : "Have it tested", good: (volts ?? 12.6) >= 12.2)
                tile(fuel.map { "\(Int($0))%" } ?? "–", "Fuel", (fuel ?? 50) < 15 ? "Fill up soon" : "", good: (fuel ?? 50) >= 15, bar: fuel.map { $0 / 100 })
            }
        }
    }

    private var voltsNote: String {
        guard let v = volts else { return "" }
        return v >= 13.2 ? "Healthy (charging)" : v >= 12.4 ? "Normal" : v >= 12.2 ? "A little low" : "Low"
    }

    // MARK: - Live numbers

    private var telemetrySection: some View {
        let l = obd.live
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Live from the car").font(.system(size: 17, weight: .semibold))
                Spacer()
                Label("Live", systemImage: "circle.fill").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.brand)
                    .labelStyle(.titleAndIcon)
                    .padding(.horizontal, 8).frame(height: 22)
                    .background(Color.brand.opacity(0.14), in: Capsule())
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                liveTile("speedometer", l.speedKmh.map { "\(Units.number(Units.displaySpeed(kmh: $0))) \(Units.speedUnit)" }, "Speed")
                liveTile("gauge.with.needle", l.rpm.map { Units.number($0) }, "RPM")
                liveTile("fuelpump", l.instantLPer100km.map { Units.gallons ? Units.number(min(99, 235.214583 / max($0, 0.1)), digits: 1) : Units.number($0, digits: 1) }, Units.gallons ? "MPG now" : "L/100 now")
                liveTile("fuelpump.fill", l.fuelPct.map { "\(Int($0))%" }, "Fuel", bar: l.fuelPct.map { $0 / 100 })
                liveTile("thermometer.medium", l.coolantC.map { temperature($0) }, "Coolant temp")
                liveTile("engine.combustion", l.loadPct.map { "\(Int($0))%" }, "Engine load", bar: l.loadPct.map { $0 / 100 })
                liveTile("pedal.accelerator", l.throttlePct.map { "\(Int($0))%" }, "Throttle")
                liveTile("wind", l.intakeC.map { temperature($0) }, "Intake air")
                liveTile("minus.plus.batteryblock", l.volts.map { String(format: "%.1f V", $0) }, "Battery")
            }
            if drive.isRecording {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    HStack {
                        Label("Recording a trip", systemImage: "record.circle").foregroundStyle(.red)
                        Spacer()
                        Text(Format.distance(km: drive.tripDistanceKm)).monospacedDigit()
                    }
                    .font(.system(size: 14, weight: .medium))
                    .padding(12)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
    }

    private func temperature(_ c: Double) -> String {
        "\(Units.number(Units.miles ? c * 9 / 5 + 32 : c)) \(Units.miles ? "°F" : "°C")"
    }

    // MARK: - Dongle

    private var dongleSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            if let odo = obd.live.odometerKm, live {
                HStack {
                    Text("Odometer (from the car)").font(.system(size: 14)).foregroundStyle(.secondary)
                    Spacer()
                    Text(Format.distance(km: odo)).font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 8).frame(height: 24)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
            }
            Text(dongleLine).font(.system(size: 14)).foregroundStyle(.secondary)
            if obd.rememberedID == nil && !obd.isSimulated {
                Button { pairing = true } label: {
                    Label("Connect an OBD2 dongle", systemImage: "plus.circle")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .background(Color.brand, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                Text("Plug a Bluetooth LE OBD2 dongle (like Vgate iCar Pro BLE, OBDLink CX or Veepeak BLE) into the port under the dashboard, turn the car on, then connect. After that it connects by itself every time you start the car.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            if obd.state == .connected, cars.count > 1, let dongle = obd.connectedID {
                HStack {
                    Text("In which vehicle").font(.system(size: 14))
                    Spacer()
                    Picker("In which vehicle", selection: Binding(
                        get: { drive.activeCarID ?? UUID() },
                        set: { id in if let c = cars.first(where: { $0.id == id }) { drive.assign(dongle: dongle, to: c) } }
                    )) {
                        ForEach(cars) { c in Text(c.title).tag(c.id) }
                    }
                    .labelsHidden()
                }
            }
        }
    }

    private var dongleLine: String {
        let name = obd.connectedName ?? (obd.rememberedID != nil ? "OBD2 dongle" : "No dongle yet")
        if obd.state == .connected, let active = drive.activeCar { return "Dongle: \(name) • Connected to \(active.title)" }
        if obd.rememberedID != nil && obd.state == .connecting { return "Dongle: \(name) • Waiting for the car to start" }
        return "Dongle: \(name) • \(obd.state.text)"
    }

    // MARK: - Pieces

    private func tile(_ value: String, _ label: String, _ note: String, good: Bool, bar: Double? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(value).font(.system(size: 18, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Circle().fill(good ? Color.green : Color.red).frame(width: 8, height: 8)
            }
            Text(label).font(.system(size: 12)).foregroundStyle(.secondary)
            if let bar {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.1))
                        Capsule().fill(good ? Color.green : Color.red).frame(width: max(4, g.size.width * bar))
                    }
                }
                .frame(height: 4)
            }
            if !note.isEmpty { Text(note).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func liveTile(_ symbol: String, _ value: String?, _ label: String, bar: Double? = nil) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(Color.brand).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(value ?? "–").font(.system(size: 16, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(label).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                if let bar {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.1))
                            Capsule().fill(Color.brand).frame(width: max(4, g.size.width * min(1, bar)))
                        }
                    }
                    .frame(height: 4)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 70, alignment: .topLeading)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func rescan() async {
        scanning = true
        await obd.readCodes()
        lastScan = Date()
        scanning = false
        keepCodes()
    }

    /// Save what the car reported, so the vehicle page shows the same.
    private func keepCodes() {
        guard live else { return }
        car.troubleCodes = obd.codes.joined(separator: ",")
        try? context.save()
    }
}
