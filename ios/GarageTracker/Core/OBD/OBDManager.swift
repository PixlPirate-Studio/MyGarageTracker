import CoreBluetooth
import Foundation
import Observation

/// Live numbers from the car.
struct OBDLive: Equatable {
    var speedKmh: Double?
    var rpm: Double?
    var coolantC: Double?
    var fuelPct: Double?
    var volts: Double?
    var loadPct: Double?
    var intakeC: Double?
    var throttlePct: Double?
    var fuelRateLph: Double?
    var odometerKm: Double?
    var milOn = false
    var codeCount = 0

    /// Instant economy (L/100 km) while moving.
    var instantLPer100km: Double? {
        guard let rate = fuelRateLph, let speed = speedKmh, speed > 5 else { return nil }
        return rate / speed * 100
    }
}

/// Talks to a Bluetooth LE OBD2 dongle (ELM327 and compatibles: Vgate iCar Pro BLE,
/// OBDLink CX, Veepeak BLE, Vlinker...). iPhones can't use classic-Bluetooth dongles.
///
/// Once a dongle is remembered, iOS keeps a standing connection request open, so the
/// app connects by itself (even in the background) when the car is switched on.
@MainActor
@Observable
final class OBDManager {
    enum State: Equatable {
        case idle, bluetoothOff, unauthorized, scanning, connecting, starting, connected
        case failed(String)

        var text: String {
            switch self {
            case .idle: return "Not connected"
            case .bluetoothOff: return "Bluetooth is off"
            case .unauthorized: return "Bluetooth isn't allowed for GarageTracker (iPhone Settings)"
            case .scanning: return "Looking for dongles…"
            case .connecting: return "Connecting…"
            case .starting: return "Talking to the car…"
            case .connected: return "Connected"
            case let .failed(message): return message
            }
        }
    }

    struct Found: Identifiable, Hashable {
        let id: UUID
        let name: String
        let rssi: Int
        let likely: Bool
    }

    private(set) var state: State = .idle
    private(set) var found: [Found] = []
    private(set) var live = OBDLive()
    private(set) var vin: String?
    private(set) var codes: [String] = []
    private(set) var lastUpdate: Date?
    private(set) var connectedID: UUID?
    private(set) var connectedName: String?
    private(set) var isSimulated = false

    /// Called on every fresh set of numbers, and when the car connects or goes away.
    @ObservationIgnored var onUpdate: (@MainActor (OBDLive) -> Void)?
    @ObservationIgnored var onConnected: (@MainActor (UUID) -> Void)?
    @ObservationIgnored var onDisconnected: (@MainActor () -> Void)?
    @ObservationIgnored var onVIN: (@MainActor (String) -> Void)?
    @ObservationIgnored var onCodes: (@MainActor ([String]) -> Void)?

    @ObservationIgnored private var central: CBCentralManager?
    private let proxy = BLEProxy()
    @ObservationIgnored private var peripheral: CBPeripheral?
    @ObservationIgnored private var writeChar: CBCharacteristic?
    @ObservationIgnored private var notifyChar: CBCharacteristic?
    @ObservationIgnored private var buffer = ""
    @ObservationIgnored private var waiter: CheckedContinuation<String, Never>?
    @ObservationIgnored private var waiterToken = UUID()
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var supported: Set<UInt8> = []
    @ObservationIgnored private var wantScan = false

    private static let rememberedKey = "obd.dongle"
    private static let restoreID = "com.pixlpirate.garagetracker.obd"

    var rememberedID: UUID? {
        UserDefaults.standard.string(forKey: Self.rememberedKey).flatMap(UUID.init(uuidString:))
    }

    init() {
        proxy.owner = self
    }

    /// Start Bluetooth only once it's needed, so people who never use a dongle
    /// aren't asked for Bluetooth access.
    func wakeIfRemembered() {
        if rememberedID != nil { ensureCentral() }
    }

    private func ensureCentral() {
        guard central == nil else { return }
        central = CBCentralManager(
            delegate: proxy,
            queue: nil,
            options: [CBCentralManagerOptionRestoreIdentifierKey: Self.restoreID, CBCentralManagerOptionShowPowerAlertKey: true]
        )
    }

    // MARK: - Finding and connecting

    func startScan() {
        ensureCentral()
        wantScan = true
        found = []
        if central?.state == .poweredOn { beginScan() }
    }

    func stopScan() {
        wantScan = false
        central?.stopScan()
        if state == .scanning { state = .idle }
    }

    private func beginScan() {
        state = .scanning
        central?.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func connect(_ device: Found) {
        guard let central, let target = central.retrievePeripherals(withIdentifiers: [device.id]).first else { return }
        stopScan()
        UserDefaults.standard.set(device.id.uuidString, forKey: Self.rememberedKey)
        connect(target)
    }

    private func connect(_ target: CBPeripheral) {
        peripheral = target
        target.delegate = proxy
        state = .connecting
        // No timeout: iOS waits for the dongle to power up with the car.
        central?.connect(target, options: nil)
    }

    /// Forget the dongle: no more automatic connecting.
    func forget() {
        stopPolling()
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        UserDefaults.standard.removeObject(forKey: Self.rememberedKey)
        connectedID = nil
        connectedName = nil
        state = .idle
    }

    // MARK: - Demo

    /// Pretend numbers for Demo mode.
    func simulate(_ on: Bool) {
        stopPolling()
        isSimulated = on
        guard on else {
            state = .idle
            live = OBDLive()
            return
        }
        state = .connected
        connectedName = "Demo dongle"
        vin = DemoData.vehicles.first?.vin
        codes = ["P0442"]
        pollTask = Task { [weak self] in
            var t = 0.0
            while !Task.isCancelled {
                guard let self else { return }
                t += 1
                let speed = max(0, 55 + 25 * sin(t / 9))
                self.live = OBDLive(
                    speedKmh: speed, rpm: 900 + speed * 28, coolantC: 91, fuelPct: 58 - t / 60,
                    volts: 14.1, loadPct: 32 + speed / 4, intakeC: 24, throttlePct: 12 + speed / 6,
                    fuelRateLph: 1.2 + speed / 14, odometerKm: 98_412 + t / 60, milOn: true, codeCount: 1
                )
                self.lastUpdate = Date()
                self.onUpdate?(self.live)
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    // MARK: - Bluetooth events (from BLEProxy)

    fileprivate func centralChanged(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if wantScan { beginScan() }
            if peripheral == nil, let id = rememberedID, let known = central.retrievePeripherals(withIdentifiers: [id]).first {
                connect(known)
            }
        case .poweredOff: state = .bluetoothOff
        case .unauthorized: state = .unauthorized
        default: break
        }
    }

    fileprivate func restored(_ peripherals: [CBPeripheral]) {
        if let first = peripherals.first {
            peripheral = first
            first.delegate = proxy
        }
    }

    fileprivate func discovered(_ device: CBPeripheral, name: String?, rssi: Int) {
        guard let name = name ?? device.name, !name.isEmpty else { return }
        let lower = name.lowercased()
        let likely = ["obd", "vgate", "icar", "vlink", "veepeak", "elm", "konnwei", "carista", "obdii", "v-link", "ios"]
            .contains { lower.contains($0) }
        let entry = Found(id: device.identifier, name: name, rssi: rssi, likely: likely)
        if let i = found.firstIndex(where: { $0.id == entry.id }) {
            found[i] = entry
        } else {
            found.append(entry)
        }
        found.sort { ($0.likely ? 1 : 0, $0.rssi) > ($1.likely ? 1 : 0, $1.rssi) }
    }

    fileprivate func didConnect(_ device: CBPeripheral) {
        state = .starting
        writeChar = nil
        notifyChar = nil
        device.discoverServices(nil)
    }

    fileprivate func didFailToConnect(_ message: String) {
        state = .failed("Couldn't connect: \(message)")
    }

    fileprivate func didDisconnect(_ device: CBPeripheral) {
        let wasConnected = state == .connected
        stopPolling()
        writeChar = nil
        notifyChar = nil
        connectedID = nil
        state = .idle
        if wasConnected { onDisconnected?() }
        // Wait for the car to come back.
        if rememberedID == device.identifier { connect(device) }
    }

    fileprivate func discoveredServices(_ device: CBPeripheral) {
        for service in device.services ?? [] {
            device.discoverCharacteristics(nil, for: service)
        }
    }

    fileprivate func discoveredCharacteristics(_ device: CBPeripheral, service: CBService) {
        guard writeChar == nil else { return }
        let chars = service.characteristics ?? []
        let notify = chars.first { $0.properties.contains(.notify) || $0.properties.contains(.indicate) }
        let write = chars.first { $0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse) }
        guard let notify, let write else { return }
        // Skip standard services (battery, device info): they don't speak ELM327.
        let id = service.uuid.uuidString.uppercased()
        if id == "180A" || id == "180F" || id == "1800" || id == "1801" { return }
        notifyChar = notify
        writeChar = write
        device.setNotifyValue(true, for: notify)
        connectedID = device.identifier
        connectedName = device.name
        Task { await startSession() }
    }

    fileprivate func received(_ data: Data) {
        guard let text = String(data: data, encoding: .ascii) else { return }
        buffer += text
        if let prompt = buffer.firstIndex(of: ">") {
            let reply = String(buffer[..<prompt])
            buffer = String(buffer[buffer.index(after: prompt)...])
            if let waiter {
                self.waiter = nil
                waiter.resume(returning: reply)
            }
        }
    }

    // MARK: - ELM327 conversation

    private func send(_ command: String, timeout: Double = 2.5) async -> String {
        guard let peripheral, let writeChar else { return "" }
        if let old = waiter {
            waiter = nil
            old.resume(returning: "")
        }
        buffer = ""
        let token = UUID()
        waiterToken = token
        let type: CBCharacteristicWriteType = writeChar.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        return await withCheckedContinuation { continuation in
            waiter = continuation
            peripheral.writeValue(Data((command + "\r").utf8), for: writeChar, type: type)
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(timeout))
                guard let self, self.waiterToken == token, let waiter = self.waiter else { return }
                self.waiter = nil
                waiter.resume(returning: self.buffer)
            }
        }
    }

    private func startSession() async {
        for command in ["ATZ", "ATE0", "ATL0", "ATS0", "ATH0", "ATAT1", "ATSP0"] {
            _ = await send(command, timeout: command == "ATZ" ? 4 : 2)
        }
        // The first real question makes the dongle find the car's protocol.
        let first = await send("0100", timeout: 10)
        guard let mask = OBDParser.data(forPID: 0x00, in: first) else {
            state = .failed("The dongle answered, but the car didn't. Is the ignition on?")
            return
        }
        supported = OBDParser.supported(base: 0x00, mask)
        var base: UInt8 = 0x20
        while supported.contains(base), base < 0xC0 {
            let reply = await send(String(format: "01%02X", Int(base)))
            guard let more = OBDParser.data(forPID: base, in: reply) else { break }
            supported.formUnion(OBDParser.supported(base: base, more))
            base &+= 0x20
        }
        state = .connected
        lastUpdate = Date()
        if let id = connectedID { onConnected?(id) }

        if let found = OBDParser.vin(await send("0902", timeout: 5)) {
            vin = found
            onVIN?(found)
        }
        await readCodes()
        startPolling()
    }

    func readCodes() async {
        if isSimulated { return }
        guard state == .connected else { return }
        let status = OBDParser.data(forPID: 0x01, in: await send("0101")).flatMap(OBDParser.monitorStatus)
        live.milOn = status?.milOn ?? false
        live.codeCount = status?.codes ?? 0
        let stored = OBDParser.troubleCodes(await send("03", timeout: 4), mode: 0x43)
        let pending = OBDParser.troubleCodes(await send("07", timeout: 4), mode: 0x47)
        codes = stored + pending.filter { !stored.contains($0) }
        onCodes?(codes)
    }

    /// Clear trouble codes and turn off the check-engine light.
    func clearCodes() async {
        if isSimulated {
            codes = []
            live.milOn = false
            return
        }
        _ = await send("04", timeout: 5)
        await readCodes()
    }

    private func startPolling() {
        stopPolling()
        pollTask = Task { [weak self] in
            var round = 0
            while !Task.isCancelled {
                guard let self, self.state == .connected else { return }
                await self.pollOnce(slow: round % 10 == 0)
                round += 1
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
    }

    private func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    private func value(_ pid: UInt8, _ read: ([UInt8]) -> Double?) async -> Double? {
        guard supported.isEmpty || supported.contains(pid) else { return nil }
        let reply = await send(String(format: "01%02X", Int(pid)))
        guard let data = OBDParser.data(forPID: pid, in: reply) else { return nil }
        return read(data)
    }

    private func pollOnce(slow: Bool) async {
        var next = live
        next.speedKmh = await value(0x0D, OBDParser.speedKmh)
        next.rpm = await value(0x0C, OBDParser.rpm)
        if supported.contains(0x5E) {
            next.fuelRateLph = await value(0x5E, OBDParser.fuelRateLph)
        } else if let maf = await value(0x10, OBDParser.maf) {
            // Petrol: grams of air per second to liters of fuel per hour.
            next.fuelRateLph = maf * 3600 / (14.7 * 740)
        }
        next.loadPct = await value(0x04, OBDParser.percent)
        if slow {
            next.coolantC = await value(0x05, OBDParser.temperatureC)
            next.fuelPct = await value(0x2F, OBDParser.percent) ?? next.fuelPct
            next.volts = await value(0x42, OBDParser.volts) ?? next.volts
            next.intakeC = await value(0x0F, OBDParser.temperatureC)
            next.throttlePct = await value(0x11, OBDParser.percent)
            next.odometerKm = await value(0xA6, OBDParser.odometerKm) ?? next.odometerKm
        }
        guard state == .connected else { return }
        live = next
        lastUpdate = Date()
        onUpdate?(next)
    }
}

/// CoreBluetooth wants NSObject delegates; this hands everything to OBDManager on the main thread.
private final class BLEProxy: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    weak var owner: OBDManager?

    private func onMain(_ work: @escaping @MainActor (OBDManager) -> Void) {
        MainActor.assumeIsolated {
            if let owner { work(owner) }
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        onMain { $0.centralChanged(central) }
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let peripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        onMain { $0.restored(peripherals) }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let rssi = RSSI.intValue
        onMain { $0.discovered(peripheral, name: name, rssi: rssi) }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        onMain { $0.didConnect(peripheral) }
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let message = error?.localizedDescription ?? "unknown error"
        onMain { $0.didFailToConnect(message) }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        onMain { $0.didDisconnect(peripheral) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        onMain { $0.discoveredServices(peripheral) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        onMain { $0.discoveredCharacteristics(peripheral, service: service) }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        onMain { $0.received(data) }
    }
}
