import CoreBluetooth
import CoreLocation
import Foundation
import Observation

/// Cheap Bluetooth key finders ("iTag" style and others that use the standard
/// Immediate Alert service): find them, make them beep, and notice when one
/// goes out of range so the app can say "you may have left your keys".
///
/// AirTag and Tile don't let other apps use them, so they can't work here.
@MainActor
@Observable
final class TagManager {
    static let shared = TagManager()

    struct Found: Identifiable, Hashable {
        let id: UUID
        let name: String
        let rssi: Int
    }

    enum State: Equatable { case idle, off, unauthorized, scanning }

    /// Standard Bluetooth "Immediate Alert" service and its alert level.
    static let alertService = CBUUID(string: "1802")
    static let alertLevel = CBUUID(string: "2A06")
    /// Many iTag-style finders also advertise this one.
    static let iTagService = CBUUID(string: "FFE0")

    private(set) var state: State = .idle
    private(set) var found: [Found] = []
    /// Tags in range right now (by tag id).
    private(set) var inRange: Set<UUID> = []

    /// Called when a linked tag drops out of range: the item's id.
    @ObservationIgnored var onLeftBehind: (@MainActor (Int) -> Void)?

    @ObservationIgnored private var central: CBCentralManager?
    private let proxy = TagProxy()
    @ObservationIgnored private var peripherals: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var pendingRing: [UUID: UInt8] = [:]
    @ObservationIgnored private var wantsScan = false

    private init() {
        proxy.owner = self
    }

    // MARK: Linked tags (item id ↔ tag id), kept on this phone

    private static let key = "tags.linked"

    var links: [Int: UUID] {
        let raw = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: String] ?? [:]
        var out: [Int: UUID] = [:]
        for (item, tag) in raw {
            if let id = Int(item), let uuid = UUID(uuidString: tag) { out[id] = uuid }
        }
        return out
    }

    func tag(for itemId: Int) -> UUID? { links[itemId] }

    func link(itemId: Int, tag: UUID) {
        var raw = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: String] ?? [:]
        raw[String(itemId)] = tag.uuidString
        UserDefaults.standard.set(raw, forKey: Self.key)
        watch(tag)
    }

    func unlink(itemId: Int) {
        var raw = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: String] ?? [:]
        if let tag = raw.removeValue(forKey: String(itemId)).flatMap(UUID.init(uuidString:)), let p = peripherals[tag] {
            central?.cancelPeripheralConnection(p)
        }
        UserDefaults.standard.set(raw, forKey: Self.key)
    }

    // MARK: Start, scan, ring

    /// Starts Bluetooth (asks permission the first time) and reconnects linked tags.
    func start() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: proxy, queue: .main, options: [CBCentralManagerOptionRestoreIdentifierKey: "garagetracker.tags"])
    }

    func startScan() {
        start()
        wantsScan = true
        found = []
        if central?.state == .poweredOn { beginScan() }
    }

    func stopScan() {
        wantsScan = false
        central?.stopScan()
        if state == .scanning { state = .idle }
    }

    /// Make the tag beep (or stop it). It connects first if needed.
    func ring(_ tag: UUID, on: Bool = true) {
        start()
        let level: UInt8 = on ? 2 : 0
        guard let central, let peripheral = peripherals[tag] ?? central.retrievePeripherals(withIdentifiers: [tag]).first else { return }
        peripherals[tag] = peripheral
        peripheral.delegate = proxy
        if peripheral.state == .connected, let char = alertChar(peripheral) {
            peripheral.writeValue(Data([level]), for: char, type: .withoutResponse)
        } else {
            pendingRing[tag] = level
            central.connect(peripheral)
        }
    }

    private func beginScan() {
        state = .scanning
        central?.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    private func watch(_ tag: UUID) {
        guard let central, central.state == .poweredOn,
              let peripheral = peripherals[tag] ?? central.retrievePeripherals(withIdentifiers: [tag]).first else { return }
        peripherals[tag] = peripheral
        peripheral.delegate = proxy
        // A standing request: iOS connects whenever the tag comes back in range.
        central.connect(peripheral)
    }

    private func alertChar(_ peripheral: CBPeripheral) -> CBCharacteristic? {
        peripheral.services?.first { $0.uuid == Self.alertService }?.characteristics?.first { $0.uuid == Self.alertLevel }
    }

    // MARK: Delegate callbacks (from TagProxy)

    fileprivate func centralChanged(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if state == .off || state == .unauthorized { state = .idle }
            for tag in links.values { watch(tag) }
            if wantsScan { beginScan() }
        case .unauthorized: state = .unauthorized
        case .poweredOff: state = .off
        default: break
        }
    }

    fileprivate func restored(_ list: [CBPeripheral]) {
        for p in list {
            peripherals[p.identifier] = p
            p.delegate = proxy
        }
    }

    fileprivate func discovered(_ peripheral: CBPeripheral, name: String?, services: [CBUUID], rssi: Int) {
        // Show things that look like key finders: the alert service, or a finder-ish name.
        let lower = (name ?? peripheral.name ?? "").lowercased()
        let looksLikeTag = services.contains(Self.alertService) || services.contains(Self.iTagService)
            || ["itag", "tag", "finder", "key", "smart", "nut", "anti", "lost"].contains { lower.contains($0) }
        guard looksLikeTag, rssi > -95 else { return }
        peripherals[peripheral.identifier] = peripheral
        let entry = Found(id: peripheral.identifier, name: name ?? peripheral.name ?? "Bluetooth tag", rssi: rssi)
        if let i = found.firstIndex(where: { $0.id == entry.id }) { found[i] = entry } else { found.append(entry) }
        found.sort { $0.rssi > $1.rssi }
    }

    fileprivate func didConnect(_ peripheral: CBPeripheral) {
        inRange.insert(peripheral.identifier)
        peripheral.discoverServices([Self.alertService])
    }

    fileprivate func didDisconnect(_ peripheral: CBPeripheral) {
        let tag = peripheral.identifier
        inRange.remove(tag)
        if let item = links.first(where: { $0.value == tag })?.key {
            onLeftBehind?(item)
            // Keep waiting for it to come back.
            central?.connect(peripheral)
        }
    }

    fileprivate func discoveredServices(_ peripheral: CBPeripheral) {
        for service in peripheral.services ?? [] where service.uuid == Self.alertService {
            peripheral.discoverCharacteristics([Self.alertLevel], for: service)
        }
    }

    fileprivate func discoveredCharacteristics(_ peripheral: CBPeripheral) {
        guard let level = pendingRing.removeValue(forKey: peripheral.identifier), let char = alertChar(peripheral) else { return }
        peripheral.writeValue(Data([level]), for: char, type: .withoutResponse)
    }
}

private final class TagProxy: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    weak var owner: TagManager?

    private func onMain(_ work: @escaping @MainActor (TagManager) -> Void) {
        MainActor.assumeIsolated {
            if let owner { work(owner) }
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        onMain { $0.centralChanged(central) }
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let list = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        onMain { $0.restored(list) }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let rssi = RSSI.intValue
        onMain { $0.discovered(peripheral, name: name, services: services, rssi: rssi) }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        onMain { $0.didConnect(peripheral) }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        onMain { $0.didDisconnect(peripheral) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        onMain { $0.discoveredServices(peripheral) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        onMain { $0.discoveredCharacteristics(peripheral) }
    }
}
