import SwiftUI
import CoreLocation
import Foundation
import MapKit

/// One drive in someone's day: from one stop to the next. A new drive starts
/// each time they stay somewhere for a while (5 minutes or more) and then
/// move on.
struct DayDrive: Identifiable, Hashable {
    let id: Date
    let start: Date
    let end: Date
    let points: [HistoryDay.Point]
    let from: CLLocationCoordinate2D
    let to: CLLocationCoordinate2D
    /// Saved place names, when the drive started or ended at one.
    let fromPlace: String?
    let toPlace: String?
    let distanceKm: Double
    let topSpeedKmh: Double?
    /// The server's own record of the same drive, for risky moments.
    var summary: DriveSummary?
    /// Each risky moment on the drive, when known (time, speed, where).
    var events: [DrivingEvent] = []

    var coordinates: [CLLocationCoordinate2D] { points.map(\.coordinate) }
    var minutes: Int { max(1, Int(end.timeIntervalSince(start) / 60)) }
    var risky: Int { summary?.events ?? 0 }

    static func == (a: DayDrive, b: DayDrive) -> Bool { a.id == b.id && a.end == b.end }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// Split a day into drives, using the stops between them.
    static func split(_ day: HistoryDay, summaries: [DriveSummary] = []) -> [DayDrive] {
        let timed = day.points.filter { $0.timestamp != nil }.sorted { $0.timestamp! < $1.timestamp! }
        guard timed.count >= 2 else { return [] }
        let stops = day.stops.sorted { $0.startedAt < $1.startedAt }

        // The gaps between stops are the drives.
        var windows: [(start: Date, end: Date, from: HistoryDay.Stop?, to: HistoryDay.Stop?)] = []
        var cursor = timed.first!.timestamp!
        var previous: HistoryDay.Stop?
        for stop in stops {
            if stop.startedAt > cursor { windows.append((cursor, stop.startedAt, previous, stop)) }
            cursor = max(cursor, stop.endedAt)
            previous = stop
        }
        if let last = timed.last?.timestamp, last > cursor { windows.append((cursor, last, previous, nil)) }

        var drives: [DayDrive] = []
        for window in windows {
            let inside = timed.filter { $0.timestamp! >= window.start && $0.timestamp! <= window.end }
            guard inside.count >= 2 else { continue }
            var meters = 0.0
            for (a, b) in zip(inside, inside.dropFirst()) {
                meters += CLLocation(latitude: a.latitude, longitude: a.longitude)
                    .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
            }
            // Walking around a parking lot isn't a drive.
            guard meters >= 400 else { continue }
            let start = inside.first!.timestamp!, end = inside.last!.timestamp!
            let match = summaries.first { $0.startedAt < end.addingTimeInterval(120) && $0.endedAt > start.addingTimeInterval(-120) }
            drives.append(DayDrive(
                id: start, start: start, end: end, points: inside,
                from: window.from?.coordinate ?? inside.first!.coordinate,
                to: window.to?.coordinate ?? inside.last!.coordinate,
                fromPlace: window.from?.placeName, toPlace: window.to?.placeName,
                distanceKm: meters / 1000,
                topSpeedKmh: inside.compactMap(\.speedKmh).max() ?? match?.maxSpeedKmh,
                summary: match
            ))
        }
        return drives.sorted { $0.start > $1.start }
    }
}

/// Best-guess names for places that aren't saved: the business there if
/// there's one right at the spot, otherwise the street. Remembered, so each
/// spot is looked up once.
@MainActor
enum PlaceNamer {
    private static var cache: [String: String] = [:]

    static func name(for spot: CLLocationCoordinate2D) async -> String {
        let key = String(format: "%.4f,%.4f", spot.latitude, spot.longitude)
        if let known = cache[key] { return known }
        var found: String?
        let request = MKLocalPointsOfInterestRequest(center: spot, radius: 60)
        if let response = try? await MKLocalSearch(request: request).start() {
            let here = CLLocation(latitude: spot.latitude, longitude: spot.longitude)
            found = response.mapItems
                .filter { $0.name != nil }
                .min { a, b in
                    here.distance(from: a.placemark.location ?? here) < here.distance(from: b.placemark.location ?? here)
                }?.name
        }
        if found == nil {
            let place = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: spot.latitude, longitude: spot.longitude)).first
            if let street = place?.thoroughfare {
                found = place?.subThoroughfare.map { "\($0) \(street)" } ?? street
            } else {
                found = place?.name ?? place?.locality
            }
        }
        let name = found ?? "A stop"
        cache[key] = name
        return name
    }
}

extension DayDrive {
    /// A recorded trip as a drive, so it can be replayed on the map. Points
    /// without their own time are spread evenly across the trip.
    static func from(trip: Trip) -> DayDrive {
        let raw = trip.route.filter { $0.count >= 2 }
        let end = trip.end ?? trip.start.addingTimeInterval(max(60, trip.duration))
        let span = end.timeIntervalSince(trip.start)
        let points: [HistoryDay.Point] = raw.enumerated().map { i, p in
            let time: Date = p.count >= 3 && p[2] >= 0
                ? trip.start.addingTimeInterval(p[2])
                : trip.start.addingTimeInterval(raw.count > 1 ? span * Double(i) / Double(raw.count - 1) : 0)
            return HistoryDay.Point(latitude: p[0], longitude: p[1], timestamp: time, speedKmh: p.count >= 4 ? p[3] : nil)
        }
        let from = points.first?.coordinate ?? CLLocationCoordinate2D(latitude: 0, longitude: 0)
        return DayDrive(id: trip.start, start: trip.start, end: end, points: points,
                        from: from, to: points.last?.coordinate ?? from,
                        fromPlace: trip.startName, toPlace: trip.endName,
                        distanceKm: trip.distanceKm, topSpeedKmh: trip.maxSpeedKmh, summary: nil)
    }
}


extension DayDrive {
    /// The kind of risky moment going on at a time on the drive, if any.
    func event(at time: Date) -> DrivingEvent? {
        let order: [DriveEventKind] = [.speeding, .phone, .braking, .accel]
        let active = events.filter { e in
            let lead: TimeInterval = e.seconds > 0 ? 0 : 25
            let tail: TimeInterval = e.seconds > 0 ? TimeInterval(e.seconds) : 25
            return time >= e.time.addingTimeInterval(-lead) && time <= e.time.addingTimeInterval(tail)
        }
        return active.min { (order.firstIndex(of: $0.kind) ?? 9) < (order.firstIndex(of: $1.kind) ?? 9) }
    }

    /// The route cut into short pieces, each colored by what was happening:
    /// red for speeding, yellow for phone use, orange for hard braking,
    /// purple for rapid acceleration, and the normal blue otherwise.
    var coloredSegments: [(coordinates: [CLLocationCoordinate2D], kind: DriveEventKind?)] {
        let pts = points.filter { $0.timestamp != nil }
        guard pts.count > 1, !events.isEmpty else { return [(coordinates, nil)] }
        var out: [(coordinates: [CLLocationCoordinate2D], kind: DriveEventKind?)] = []
        for (a, b) in zip(pts, pts.dropFirst()) {
            let ta = a.timestamp!, tb = b.timestamp!
            let steps = 12
            for i in 0..<steps {
                let f0 = Double(i) / Double(steps), f1 = Double(i + 1) / Double(steps)
                func at(_ f: Double) -> CLLocationCoordinate2D {
                    CLLocationCoordinate2D(latitude: a.latitude + (b.latitude - a.latitude) * f, longitude: a.longitude + (b.longitude - a.longitude) * f)
                }
                let mid = ta.addingTimeInterval(tb.timeIntervalSince(ta) * (f0 + f1) / 2)
                let kind = event(at: mid)?.kind
                if let last = out.last, last.kind == kind {
                    out[out.count - 1].coordinates.append(at(f1))
                } else {
                    out.append(([at(f0), at(f1)], kind))
                }
            }
        }
        return out
    }
}

extension DriveEventKind {
    /// The route color for this kind of moment.
    var routeColor: Color {
        switch self {
        case .speeding: return .red
        case .phone: return Color(red: 0.98, green: 0.78, blue: 0.1)
        case .braking: return .orange
        case .accel: return .purple
        }
    }
}
