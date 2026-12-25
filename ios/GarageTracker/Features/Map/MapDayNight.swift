import CoreLocation
import SwiftUI

/// Whether the map is light or dark. By default it's light from sunrise to
/// sunset where you are, and dark at night, whatever the rest of the app does.
enum MapDayNight {
    static let modeKey = "map.dayNight"      // "sun", "times", "app", "light", "dark"
    static let lightFromKey = "map.lightFrom" // minutes after midnight
    static let darkFromKey = "map.darkFrom"

    struct Option: Identifiable {
        let id: String
        let title: String
    }

    static let options: [Option] = [
        Option(id: "sun", title: "Sunrise to sunset"),
        Option(id: "times", title: "My own times"),
        Option(id: "app", title: "Match the app"),
        Option(id: "light", title: "Always light"),
        Option(id: "dark", title: "Always dark"),
    ]

    /// The scheme the map should use right now, or nil to follow the app.
    static func scheme(at now: Date = .now) -> ColorScheme? {
        let defaults = UserDefaults.standard
        switch defaults.string(forKey: modeKey) ?? "sun" {
        case "light": return .light
        case "dark": return .dark
        case "app": return nil
        case "times":
            let light = defaults.object(forKey: lightFromKey) as? Int ?? 7 * 60
            let dark = defaults.object(forKey: darkFromKey) as? Int ?? 19 * 60
            let parts = Calendar.current.dateComponents([.hour, .minute], from: now)
            let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            let day = light <= dark ? (minute >= light && minute < dark) : (minute >= light || minute < dark)
            return day ? .light : .dark
        default:
            let place = CLLocationManager().location?.coordinate
                ?? CLLocationCoordinate2D(latitude: 39.77, longitude: -86.16)
            guard let (rise, set) = Sun.riseAndSet(on: now, at: place) else {
                let hour = Calendar.current.component(.hour, from: now)
                return (7..<19).contains(hour) ? .light : .dark
            }
            return now >= rise && now < set ? .light : .dark
        }
    }
}

/// Sunrise and sunset, from NOAA's simple formula (good to a minute or two).
enum Sun {
    static func riseAndSet(on date: Date, at place: CLLocationCoordinate2D) -> (Date, Date)? {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let dayOfYear = Double(Calendar.current.ordinality(of: .day, in: .year, for: date) ?? 1)
        let gamma = 2 * Double.pi / 365 * (dayOfYear - 1)
        let eqTime = 229.18 * (0.000075 + 0.001868 * cos(gamma) - 0.032077 * sin(gamma)
            - 0.014615 * cos(2 * gamma) - 0.040849 * sin(2 * gamma))
        let decl = 0.006918 - 0.399912 * cos(gamma) + 0.070257 * sin(gamma)
            - 0.006758 * cos(2 * gamma) + 0.000907 * sin(2 * gamma)
            - 0.002697 * cos(3 * gamma) + 0.00148 * sin(3 * gamma)
        let lat = place.latitude * .pi / 180
        let zenith = 90.833 * Double.pi / 180
        let cosHA = cos(zenith) / (cos(lat) * cos(decl)) - tan(lat) * tan(decl)
        guard cosHA >= -1, cosHA <= 1 else { return nil } // midnight sun or polar night
        let ha = acos(cosHA) * 180 / .pi
        let riseMin = 720 - 4 * (place.longitude + ha) - eqTime
        let setMin = 720 - 4 * (place.longitude - ha) - eqTime
        // Midnight UTC on the local calendar day.
        let local = Calendar.current.dateComponents([.year, .month, .day], from: date)
        guard let midnight = utc.date(from: local) else { return nil }
        return (midnight.addingTimeInterval(riseMin * 60), midnight.addingTimeInterval(setMin * 60))
    }
}

/// Keeps a map light or dark as the day goes on.
struct MapDayNightModifier: ViewModifier {
    @AppStorage(MapDayNight.modeKey) private var mode = "sun"
    @AppStorage(MapDayNight.lightFromKey) private var lightFrom = 7 * 60
    @AppStorage(MapDayNight.darkFromKey) private var darkFrom = 19 * 60
    @Environment(\.colorScheme) private var appScheme
    @State private var now = Date.now
    private let tick = Timer.publish(every: 300, on: .main, in: .common).autoconnect()

    func body(content: Content) -> some View {
        // mode, lightFrom and darkFrom are read so a change redraws the map.
        let _ = (mode, lightFrom, darkFrom)
        content
            .environment(\.colorScheme, MapDayNight.scheme(at: now) ?? appScheme)
            .onReceive(tick) { now = $0 }
            .onAppear { now = .now }
    }
}

extension View {
    /// Light by day, dark by night (see Settings > Map and appearance).
    func mapDayNight() -> some View { modifier(MapDayNightModifier()) }
}
