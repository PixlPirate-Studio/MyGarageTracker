import SwiftUI
import UIKit

/// Vehicle types, brands and models for the add-a-vehicle setup. Everything
/// is inside the app: the model list is built from NHTSA's public database
/// when the app is built (Resources/VehicleModels.json), with a short list
/// below as a fallback. No server and no internet needed.
enum VehicleCatalog {
    struct VehicleType: Identifiable, Hashable {
        let id: String // stored as Car.vehicleType
        let title: String
        let detail: String
        let colors: [Color]
        /// Which brand list it uses.
        let group: String
        /// Your own picture "type-<id>" in Assets, else the built-in icon.
        var asset: String { "type-\(id.lowercased())" }
    }

    static let types: [VehicleType] = [
        .init(id: "Car", title: "Car", detail: "Sedans, coupes, hatchbacks and wagons", colors: [Color(hex: 0x4A6FA5), Color(hex: 0x1E2B45)], group: "auto"),
        .init(id: "SUV", title: "SUV", detail: "Crossovers and SUVs", colors: [Color(hex: 0x3D7EA6), Color(hex: 0x163247)], group: "auto"),
        .init(id: "Truck", title: "Truck", detail: "Pickups and work trucks", colors: [Color(hex: 0x5B6170), Color(hex: 0x23262E)], group: "auto"),
        .init(id: "Van", title: "Van", detail: "Minivans and cargo vans", colors: [Color(hex: 0x3F8F8C), Color(hex: 0x173B3A)], group: "auto"),
        .init(id: "Motorcycle", title: "Motorcycle", detail: "Street, cruiser and sport bikes", colors: [Color(hex: 0xA34A55), Color(hex: 0x3E151B)], group: "moto"),
        .init(id: "ATV", title: "ATV", detail: "Quads, UTVs and off-road", colors: [Color(hex: 0x6A8F4E), Color(hex: 0x24361A)], group: "moto"),
        .init(id: "Scooter", title: "Scooter", detail: "Mopeds and scooters", colors: [Color(hex: 0x7A5BA8), Color(hex: 0x2A1E40)], group: "moto"),
        .init(id: "RV", title: "RV or bus", detail: "Motorhomes, campers and buses", colors: [Color(hex: 0xA8743A), Color(hex: 0x3D2610)], group: "rv"),
        .init(id: "Other", title: "Something else", detail: "Boats, trailers, mowers, anything", colors: [Color(hex: 0x6B6F7A), Color(hex: 0x24262B)], group: "auto"),
    ]

    struct Brand: Identifiable, Hashable {
        let name: String
        /// The badge colour (our own badge, not the maker's logo).
        let color: Color
        var id: String { name }
        /// The brand's logo, "brand-<name>" (like brand-land-rover). The build
        /// puts real logos in the app; you can add your own in Assets too.
        var asset: String {
            "brand-" + name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: "-")
        }

        var initials: String {
            let words = name.replacingOccurrences(of: "-", with: " ").split(separator: " ")
            if words.count > 1 { return String(words.prefix(2).compactMap(\.first)) }
            return name.count <= 4 ? name.uppercased() : String(name.prefix(1))
        }
    }

    private static func b(_ name: String, _ hex: UInt32) -> Brand { Brand(name: name, color: Color(hex: hex)) }

    /// Most popular first; the rest are under "More brands".
    static let autoBrands: [Brand] = [
        b("Toyota", 0xD71920), b("Ford", 0x1A3A8F), b("Chevrolet", 0xC9A227), b("Honda", 0x2E5BBA), b("Nissan", 0x8A8D91),
        b("Jeep", 0x3E5A3A), b("Hyundai", 0x2B4F7E), b("Kia", 0x111111), b("Subaru", 0x1C3F94), b("Ram", 0x6B6B6B),
        b("GMC", 0xB0172A), b("Volkswagen", 0x1E3F8A), b("Tesla", 0xC8102E), b("BMW", 0x1C69D4), b("Mercedes-Benz", 0x5B5F66),
        b("Mazda", 0x7A1F2B), b("Dodge", 0xB41E23), b("Lexus", 0x3B3F45), b("Audi", 0x9B9EA3), b("Buick", 0x5E6B7A),
        b("Acura", 0x4A4D52), b("Cadillac", 0x8C6D3F), b("Chrysler", 0x2F4C6E), b("Genesis", 0x3A3A3A), b("Infiniti", 0x6E7177),
        b("Lincoln", 0x3C4652), b("Mitsubishi", 0xC8102E), b("Volvo", 0x2D4A7A), b("Porsche", 0x9E7B39), b("Land Rover", 0x1F4D2E),
        b("Mini", 0x222222), b("Fiat", 0x9C1C2B), b("Alfa Romeo", 0x8E1B24), b("Jaguar", 0x2E2E2E), b("Rivian", 0xE2A93B),
        b("Lucid", 0x6D6A63), b("Polestar", 0xB0874C), b("Maserati", 0x1E3A5F), b("Pontiac", 0xB32025), b("Saturn", 0xA42A2F),
        b("Mercury", 0x6B7178), b("Oldsmobile", 0x5A6B85), b("Scion", 0x555555), b("Hummer", 0xC9A227), b("Suzuki", 0xC8102E),
        b("Saab", 0x2E4B7A), b("Bentley", 0x1D4A3A), b("Rolls-Royce", 0x3D3D3D), b("Ferrari", 0xD7261E), b("Lamborghini", 0xB8962E),
        b("McLaren", 0xE77B1F), b("Aston Martin", 0x1D5C4A), b("Freightliner", 0x2E4B7A), b("International", 0xB0172A),
        b("Isuzu", 0xC8102E), b("Kenworth", 0x8E1B24), b("Mack", 0x6B6B6B), b("Peterbilt", 0xB0172A), b("Western Star", 0x2E3D52),
    ]

    static let motoBrands: [Brand] = [
        b("Harley-Davidson", 0xE36F1E), b("Honda", 0xC8102E), b("Yamaha", 0x1E3F8A), b("Kawasaki", 0x3B8C2A), b("Suzuki", 0x1C3F94),
        b("Polaris", 0x2759A5), b("Can-Am", 0xD4A62A), b("Ducati", 0xC8102E), b("BMW", 0x1C69D4), b("Triumph", 0x222222),
        b("KTM", 0xEE6B12), b("Indian", 0x7A1F2B), b("Arctic Cat", 0x2F7D3B), b("Vespa", 0x4F9BA6), b("Royal Enfield", 0x8C6D3F),
        b("Aprilia", 0x111111), b("Husqvarna", 0x1E2F5A), b("Moto Guzzi", 0x2E4B2E), b("Piaggio", 0x2E5BBA), b("Zero", 0x3A3A3A),
    ]

    static let rvBrands: [Brand] = [
        b("Winnebago", 0x2E4B7A), b("Thor", 0x6B6B6B), b("Jayco", 0x1F5C99), b("Forest River", 0x2F6B3A), b("Airstream", 0x9EA3A8),
        b("Newmar", 0x3C4652), b("Tiffin", 0x5A3A2A), b("Fleetwood", 0x7A1F2B), b("Coachmen", 0x2E3D52), b("Blue Bird", 0xD9A520),
        b("Prevost", 0x3A3A3A),
    ]

    static func brands(for type: VehicleType) -> [Brand] {
        switch type.group {
        case "moto": return motoBrands
        case "rv": return rvBrands
        default: return autoBrands
        }
    }

    /// Models for a brand, A to Z.
    static func models(make: String, group: String) -> [String] {
        if let list = bundled?[group]?[make], !list.isEmpty { return list }
        if let list = bundled?.values.compactMap({ $0[make] }).first(where: { !$0.isEmpty }) { return list }
        return fallback[make] ?? []
    }

    nonisolated(unsafe) private static var cached: [String: [String: [String]]]??

    private static var bundled: [String: [String: [String]]]? {
        if let cached { return cached }
        let loaded = Bundle.main.url(forResource: "VehicleModels", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([String: [String: [String]]].self, from: $0) }
        cached = .some(loaded)
        return loaded
    }

    /// A short list for when the full one isn't in the build.
    private static let fallback: [String: [String]] = [
        "Toyota": ["4Runner", "Avalon", "bZ4X", "Camry", "Corolla", "Corolla Cross", "Crown", "Grand Highlander", "Highlander", "Land Cruiser", "Prius", "RAV4", "Sequoia", "Sienna", "Tacoma", "Tundra", "Venza"],
        "Ford": ["Bronco", "Bronco Sport", "Edge", "Escape", "Expedition", "Explorer", "F-150", "F-250 Super Duty", "F-350 Super Duty", "Focus", "Fusion", "Maverick", "Mustang", "Mustang Mach-E", "Ranger", "Transit", "Transit Connect"],
        "Chevrolet": ["Blazer", "Bolt EV", "Camaro", "Colorado", "Corvette", "Equinox", "Express", "Impala", "Malibu", "Silverado 1500", "Silverado 2500HD", "Suburban", "Tahoe", "Trailblazer", "Traverse", "Trax"],
        "Honda": ["Accord", "Civic", "CR-V", "HR-V", "Odyssey", "Passport", "Pilot", "Prologue", "Ridgeline"],
        "Nissan": ["Altima", "Armada", "Frontier", "Kicks", "Leaf", "Maxima", "Murano", "Pathfinder", "Rogue", "Sentra", "Titan", "Versa"],
        "Jeep": ["Cherokee", "Compass", "Gladiator", "Grand Cherokee", "Grand Wagoneer", "Renegade", "Wagoneer", "Wrangler"],
        "Hyundai": ["Elantra", "Ioniq 5", "Ioniq 6", "Kona", "Palisade", "Santa Cruz", "Santa Fe", "Sonata", "Tucson", "Venue"],
        "Kia": ["Carnival", "EV6", "EV9", "Forte", "K5", "Niro", "Seltos", "Sorento", "Soul", "Sportage", "Telluride"],
        "Subaru": ["Ascent", "BRZ", "Crosstrek", "Forester", "Impreza", "Legacy", "Outback", "Solterra", "WRX"],
        "Ram": ["1500", "2500", "3500", "ProMaster", "ProMaster City"],
        "GMC": ["Acadia", "Canyon", "Hummer EV", "Savana", "Sierra 1500", "Sierra 2500HD", "Terrain", "Yukon"],
        "Volkswagen": ["Atlas", "Atlas Cross Sport", "Golf GTI", "ID.4", "Jetta", "Passat", "Taos", "Tiguan"],
        "Tesla": ["Cybertruck", "Model 3", "Model S", "Model X", "Model Y"],
        "Dodge": ["Challenger", "Charger", "Durango", "Grand Caravan", "Hornet", "Journey"],
        "Mazda": ["CX-30", "CX-5", "CX-50", "CX-70", "CX-90", "Mazda3", "MX-5 Miata"],
        "Harley-Davidson": ["Fat Bob", "Fat Boy", "Heritage Classic", "Low Rider", "Road Glide", "Road King", "Sportster", "Street Glide"],
        "Polaris": ["General", "Ranger", "RZR", "Sportsman"],
    ]
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// A brand's logo on a light tile. Brands without a logo get our own badge:
/// their initials on their colour.
struct BrandBadge: View {
    let brand: VehicleCatalog.Brand
    var size: CGFloat = 56

    var body: some View {
        if let image = UIImage(named: brand.asset) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .padding(size * 0.14)
                .frame(width: size, height: size)
                .background(Color(white: 0.96), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        } else {
            ZStack {
                Circle().fill(LinearGradient(colors: [brand.color.opacity(0.85), brand.color], startPoint: .top, endPoint: .bottom))
                Circle().strokeBorder(.white.opacity(0.35), lineWidth: 2).padding(3)
                Text(brand.initials)
                    .font(.sentient(brand.initials.count > 2 ? size * 0.26 : size * 0.4, .bold))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.5)
                    .padding(6)
            }
            .frame(width: size, height: size)
        }
    }
}

/// The big picture on a vehicle type card: your own "type-<id>" picture if
/// you add one, otherwise the built-in vehicle icon.
struct VehicleTypeArt: View {
    let type: VehicleCatalog.VehicleType
    var height: CGFloat = 86

    var body: some View {
        if let image = UIImage(named: type.asset) {
            Image(uiImage: image).resizable().scaledToFit().frame(height: height)
        } else {
            Image(vehicleAsset(type.id == "ATV" ? "pickup" : type.id == "Scooter" ? "motorcycle" : type.id))
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: height * 0.8)
                .foregroundStyle(.white.opacity(0.92))
                .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
        }
    }
}
