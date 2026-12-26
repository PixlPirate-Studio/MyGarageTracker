import Foundation

/// Converting between what people type (miles, gallons) and what's stored (km, liters).
enum Units {
    /// "auto" (follow the iPhone's region), or a picked unit.
    static let distanceKey = "units.distance"   // auto, mi, km
    static let volumeKey = "units.volume"       // auto, gal, L
    static let temperatureKey = "units.temperature" // auto, F, C

    private static func choice(_ key: String) -> String { UserDefaults.standard.string(forKey: key) ?? "auto" }

    static var miles: Bool {
        switch choice(distanceKey) {
        case "mi": return true
        case "km": return false
        default: return Locale.current.measurementSystem != .metric
        }
    }

    static var gallons: Bool {
        switch choice(volumeKey) {
        case "gal": return true
        case "L": return false
        default: return Locale.current.measurementSystem == .us
        }
    }

    static var fahrenheit: Bool {
        switch choice(temperatureKey) {
        case "F": return true
        case "C": return false
        default: return Locale.current.measurementSystem != .metric
        }
    }

    static var temperatureUnit: String { fahrenheit ? "°F" : "°C" }
    static func displayTemperature(celsius: Double) -> Double { fahrenheit ? celsius * 9 / 5 + 32 : celsius }

    static let kmPerMile = 1.609344
    static let litersPerGallon = 3.785411784

    static var distanceUnit: String { miles ? "mi" : "km" }
    static var volumeUnit: String { gallons ? "gal" : "L" }
    static var speedUnit: String { miles ? "mph" : "km/h" }

    static func km(fromDisplay value: Double) -> Double { miles ? value * kmPerMile : value }
    static func displayDistance(km: Double) -> Double { miles ? km / kmPerMile : km }

    static func liters(fromDisplay value: Double) -> Double { gallons ? value * litersPerGallon : value }
    static func displayVolume(liters: Double) -> Double { gallons ? liters / litersPerGallon : liters }

    static func displaySpeed(kmh: Double) -> Double { miles ? kmh / kmPerMile : kmh }

    static var currencyCode: String { Locale.current.currency?.identifier ?? "USD" }

    static func money(_ value: Double) -> String {
        value.formatted(.currency(code: currencyCode))
    }

    /// Price per gallon or per liter, from a price per liter.
    static func unitPrice(perLiter: Double) -> String {
        let value = gallons ? perLiter * litersPerGallon : perLiter
        return value.formatted(.currency(code: currencyCode).precision(.fractionLength(3))) + "/" + volumeUnit
    }

    static func number(_ value: Double, digits: Int = 0) -> String {
        value.formatted(.number.precision(.fractionLength(digits)))
    }
}

/// Free VIN lookup from the US government's NHTSA vPIC service (no key).
enum VINDecoder {
    struct Info {
        var year: Int?
        var make = ""
        var model = ""
        var trim = ""
        var bodyClass = ""
        var fuelType = ""
        var engine = ""

        var vehicleType: String {
            let body = bodyClass.lowercased()
            if body.contains("pickup") { return "Truck" }
            if body.contains("sport utility") || body.contains("suv") || body.contains("crossover") { return "SUV" }
            if body.contains("van") { return "Van" }
            if body.contains("motorcycle") { return "Motorcycle" }
            return "Car"
        }
    }

    static func isValid(_ vin: String) -> Bool {
        let clean = vin.uppercased()
        return clean.count == 17 && clean.range(of: "^[A-HJ-NPR-Z0-9]{17}$", options: .regularExpression) != nil
    }

    /// North American VINs carry a check digit (9th character).
    static func checkDigitOK(_ vin: String) -> Bool {
        let chars = Array(vin.uppercased())
        guard chars.count == 17 else { return false }
        let values: [Character: Int] = [
            "A": 1, "B": 2, "C": 3, "D": 4, "E": 5, "F": 6, "G": 7, "H": 8, "J": 1, "K": 2, "L": 3, "M": 4,
            "N": 5, "P": 7, "R": 9, "S": 2, "T": 3, "U": 4, "V": 5, "W": 6, "X": 7, "Y": 8, "Z": 9,
        ]
        let weights = [8, 7, 6, 5, 4, 3, 2, 10, 0, 9, 8, 7, 6, 5, 4, 3, 2]
        var sum = 0
        for (i, c) in chars.enumerated() {
            guard let v = c.wholeNumberValue ?? values[c] else { return false }
            sum += v * weights[i]
        }
        let check = sum % 11
        return chars[8] == (check == 10 ? "X" : Character(String(check)))
    }

    static func decode(_ vin: String) async throws -> Info {
        let clean = vin.uppercased().trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: "https://vpic.nhtsa.dot.gov/api/vehicles/DecodeVinValues/\(clean)?format=json") else {
            throw APIError(status: 0, message: "That VIN doesn't look right.")
        }
        let (data, _) = try await URLSession.shared.data(from: url)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = object["Results"] as? [[String: Any]], let row = results.first
        else { throw APIError(status: 0, message: "Couldn't look up that VIN.") }
        func text(_ key: String) -> String {
            (row[key] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        }
        var info = Info()
        info.year = Int(text("ModelYear"))
        info.make = text("Make").capitalized
        info.model = text("Model")
        info.trim = text("Trim")
        info.bodyClass = text("BodyClass")
        info.fuelType = text("FuelTypePrimary")
        let liters = text("DisplacementL")
        let cylinders = text("EngineCylinders")
        if let l = Double(liters) {
            info.engine = String(format: "%.1fL", l) + (cylinders.isEmpty ? "" : " \(cylinders)-cyl")
        }
        if info.make.isEmpty && info.model.isEmpty {
            throw APIError(status: 0, message: "No vehicle found for that VIN. Check it and try again, or fill it in by hand.")
        }
        return info
    }
}
