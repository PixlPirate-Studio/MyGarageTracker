import Foundation

/// Turns ELM327 text replies into numbers. Kept free of Bluetooth so it can be tested.
enum OBDParser {
    /// Hex bytes from a reply, with line numbers ("0:"), spaces and prompts removed.
    static func bytes(_ reply: String) -> [UInt8] {
        var out: [UInt8] = []
        for rawLine in reply.uppercased().split(whereSeparator: { $0 == "\r" || $0 == "\n" }) {
            var line = String(rawLine).replacingOccurrences(of: " ", with: "")
            if let colon = line.firstIndex(of: ":") { line = String(line[line.index(after: colon)...]) }
            guard line.allSatisfy(\.isHexDigit) else { continue }
            var index = line.startIndex
            while let next = line.index(index, offsetBy: 2, limitedBy: line.endIndex), next <= line.endIndex, index < line.endIndex {
                if let b = UInt8(line[index..<next], radix: 16) { out.append(b) }
                index = next
            }
        }
        return out
    }

    /// The data bytes answering mode 01 `pid`: what follows "41 <pid>" in the first answer.
    static func data(forPID pid: UInt8, in reply: String) -> [UInt8]? {
        let all = bytes(reply)
        guard all.count >= 2 else { return nil }
        for i in 0..<(all.count - 1) where all[i] == 0x41 && all[i + 1] == pid {
            return Array(all[(i + 2)...])
        }
        return nil
    }

    static func isNoData(_ reply: String) -> Bool {
        let text = reply.uppercased()
        return text.contains("NO DATA") || text.contains("UNABLE") || text.contains("ERROR")
            || text.contains("STOPPED") || text.contains("?") || text.contains("CAN ERROR")
    }

    // MARK: - Values

    static func speedKmh(_ d: [UInt8]) -> Double? { d.count >= 1 ? Double(d[0]) : nil }
    static func rpm(_ d: [UInt8]) -> Double? { d.count >= 2 ? (Double(d[0]) * 256 + Double(d[1])) / 4 : nil }
    static func temperatureC(_ d: [UInt8]) -> Double? { d.count >= 1 ? Double(d[0]) - 40 : nil }
    static func percent(_ d: [UInt8]) -> Double? { d.count >= 1 ? Double(d[0]) * 100 / 255 : nil }
    static func volts(_ d: [UInt8]) -> Double? { d.count >= 2 ? (Double(d[0]) * 256 + Double(d[1])) / 1000 : nil }
    static func maf(_ d: [UInt8]) -> Double? { d.count >= 2 ? (Double(d[0]) * 256 + Double(d[1])) / 100 : nil }
    static func fuelRateLph(_ d: [UInt8]) -> Double? { d.count >= 2 ? (Double(d[0]) * 256 + Double(d[1])) / 20 : nil }
    static func distanceKm(_ d: [UInt8]) -> Double? { d.count >= 2 ? Double(d[0]) * 256 + Double(d[1]) : nil }

    /// PID A6: odometer in tenths of a km.
    static func odometerKm(_ d: [UInt8]) -> Double? {
        guard d.count >= 4 else { return nil }
        let raw = (UInt32(d[0]) << 24) | (UInt32(d[1]) << 16) | (UInt32(d[2]) << 8) | UInt32(d[3])
        return Double(raw) / 10
    }

    /// PID 01: is the check-engine light on, and how many codes are stored.
    static func monitorStatus(_ d: [UInt8]) -> (milOn: Bool, codes: Int)? {
        guard d.count >= 1 else { return nil }
        return (d[0] & 0x80 != 0, Int(d[0] & 0x7F))
    }

    /// The supported-PIDs bitmask (PID 00, 20, 40...): which PIDs after `base` work.
    static func supported(base: UInt8, _ d: [UInt8]) -> Set<UInt8> {
        guard d.count >= 4 else { return [] }
        var out = Set<UInt8>()
        for byteIndex in 0..<4 {
            for bit in 0..<8 where d[byteIndex] & (0x80 >> UInt8(bit)) != 0 {
                out.insert(base &+ UInt8(byteIndex * 8 + bit + 1))
            }
        }
        return out
    }

    /// Mode 03/07 trouble codes, like "P0301".
    static func troubleCodes(_ reply: String, mode: UInt8 = 0x43) -> [String] {
        let all = bytes(reply)
        var codes: [String] = []
        var i = 0
        while i < all.count {
            guard all[i] == mode else {
                i += 1
                continue
            }
            // CAN replies put a count byte after 43; older ones don't. Pairs follow.
            var j = i + 1
            if (all.count - j) % 2 == 1 { j += 1 }
            while j + 1 < all.count, all[j] != mode {
                let a = all[j], b = all[j + 1]
                j += 2
                if a == 0 && b == 0 { continue }
                codes.append(code(a, b))
            }
            i = j
        }
        return Array(NSOrderedSet(array: codes)) as? [String] ?? codes
    }

    static func code(_ a: UInt8, _ b: UInt8) -> String {
        let letters = ["P", "C", "B", "U"]
        let letter = letters[Int(a >> 6)]
        let first = (a >> 4) & 0x3
        return letter + String(format: "%d%X%02X", Int(first), Int(a & 0x0F), Int(b))
    }

    /// Mode 09 PID 02: the VIN, as 17 letters and numbers.
    static func vin(_ reply: String) -> String? {
        let all = bytes(reply)
        guard let start = (0..<max(0, all.count - 1)).first(where: { all[$0] == 0x49 && all[$0 + 1] == 0x02 }) else { return nil }
        let text = all[(start + 2)...].compactMap { byte -> Character? in
            let scalar = UnicodeScalar(byte)
            return (scalar.properties.isAlphabetic || ("0"..."9").contains(Character(scalar))) ? Character(scalar) : nil
        }
        let vin = String(text.suffix(17)).uppercased()
        return VINDecoder.isValid(vin) ? vin : nil
    }
}

/// What common trouble codes mean. Anything else gets a general description by its group.
enum TroubleCodeInfo {
    static func describe(_ code: String) -> String {
        if let known = known[code] { return known }
        guard code.count == 5 else { return "Unknown code" }
        let system: String
        switch code.first {
        case "P": system = "Engine or transmission"
        case "C": system = "Chassis (brakes, steering, suspension)"
        case "B": system = "Body (airbags, seats, lights)"
        default: system = "Network or computer"
        }
        let chars = Array(code)
        let generic = chars[1] == "0" || chars[1] == "2"
        if chars[0] == "P" {
            switch chars[2] {
            case "1", "2": return "\(system): fuel and air mixture"
            case "3": return "\(system): ignition or misfire"
            case "4": return "\(system): emissions control"
            case "5": return "\(system): speed or idle control"
            case "6": return "\(system): engine computer or outputs"
            case "7", "8", "9": return "\(system): transmission"
            default: break
            }
        }
        return generic ? system : "\(system) (manufacturer-specific code)"
    }

    private static let known: [String: String] = [
        "P0101": "Mass air flow sensor reading out of range",
        "P0113": "Intake air temperature sensor reading high",
        "P0128": "Engine not warming up (thermostat may be stuck open)",
        "P0171": "Engine running lean (bank 1): often a vacuum leak or dirty MAF sensor",
        "P0172": "Engine running rich (bank 1)",
        "P0174": "Engine running lean (bank 2)",
        "P0175": "Engine running rich (bank 2)",
        "P0300": "Random misfires",
        "P0301": "Cylinder 1 misfire", "P0302": "Cylinder 2 misfire", "P0303": "Cylinder 3 misfire",
        "P0304": "Cylinder 4 misfire", "P0305": "Cylinder 5 misfire", "P0306": "Cylinder 6 misfire",
        "P0307": "Cylinder 7 misfire", "P0308": "Cylinder 8 misfire",
        "P0401": "Not enough EGR flow",
        "P0420": "Catalytic converter not working well (bank 1)",
        "P0430": "Catalytic converter not working well (bank 2)",
        "P0440": "Evaporative emissions system problem",
        "P0442": "Small evaporative leak (check the gas cap)",
        "P0455": "Large evaporative leak (check the gas cap)",
        "P0456": "Very small evaporative leak (check the gas cap)",
        "P0457": "Evaporative leak: gas cap loose or missing",
        "P0500": "Vehicle speed sensor problem",
        "P0505": "Idle control problem",
        "P0562": "System voltage low (battery or alternator)",
        "P0700": "Transmission computer has a fault stored",
        "P0715": "Transmission input speed sensor problem",
    ]
}
