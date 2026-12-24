import MapKit
import SwiftData
import SwiftUI

/// The live map: everyone sharing their location and every vehicle.
struct MapScreen: View {
    @Environment(AppModel.self) private var app
    @State private var camera: MapCameraPosition = .automatic
    @Query(sort: \Car.createdAt) private var cars: [Car]
    @State private var selected: LivePerson?
    @State private var circles: [CircleInfo] = []
    @AppStorage("map.circle") private var circleId = 0
    @State private var showFamily = false
    /// A spot picked by pressing and holding on the map.
    @State private var dropped: DroppedPin?
    @State private var newPlace: Place?

    /// People on the map, narrowed to the chosen circle.
    private var shownPeople: [LivePerson] {
        guard circleId != 0, let circle = circles.first(where: { $0.id == circleId }) else { return app.peopleOnMap }
        let members = Set(circle.members.map(\.userId))
        return app.peopleOnMap.filter { members.contains($0.driver.userId) }
    }

    /// Vehicles on this phone with a parked spot, unless the server already shows them.
    private var parkedCars: [Car] {
        let onServer = Set(app.live.positions.map { $0.vin.uppercased() })
        return cars.filter { $0.parkedLatitude != nil && $0.parkedLongitude != nil && !onServer.contains($0.vin.uppercased()) }
    }
    @AppStorage("map.look") private var look = MapLook.standard.rawValue

    enum MapLook: String, CaseIterable, Identifiable {
        case standard, hybrid, satellite
        var id: String { rawValue }
        var title: String {
            switch self {
            case .standard: return "Map"
            case .hybrid: return "Hybrid"
            case .satellite: return "Satellite"
            }
        }
        var style: MapStyle {
            switch self {
            case .standard: return .standard(elevation: .realistic, pointsOfInterest: .excludingAll)
            case .hybrid: return .hybrid(elevation: .realistic, pointsOfInterest: .excludingAll)
            case .satellite: return .imagery(elevation: .realistic)
            }
        }
    }

    private var currentLook: MapLook { MapLook(rawValue: look) ?? .standard }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                MapReader { proxy in
                Map(position: $camera) {
                    if let dropped {
                        Annotation("", coordinate: dropped.coordinate, anchor: .bottom) {
                            Image(systemName: "mappin.circle.fill")
                                .font(.system(size: 40))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.brand)
                                .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
                        }
                    }
                    UserAnnotation { _ in
                        if let icon = app.myMapIcon {
                            Image(uiImage: icon)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 46, height: 46)
                                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                        } else {
                            ZStack {
                                Circle().fill(.white).frame(width: 22, height: 22)
                                Circle().fill(Color.brand).frame(width: 16, height: 16)
                            }
                            .shadow(color: .black.opacity(0.3), radius: 2)
                        }
                    }
                    ForEach(app.places) { place in
                        MapCircle(center: place.coordinate, radius: CLLocationDistance(place.radiusM))
                            .foregroundStyle(Color.brand.opacity(0.12))
                            .stroke(Color.brand.opacity(0.6), lineWidth: 1.5)
                        Annotation(place.name, coordinate: place.coordinate, anchor: .center) {
                            Image(systemName: placeSymbol(place.name))
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(Color.brand.opacity(0.85)))
                        }
                    }
                    ForEach(app.live.positions) { position in
                        Annotation(position.nickname, coordinate: position.coordinate, anchor: .leading) {
                            Button {
                                focus(on: position.coordinate)
                            } label: {
                                VehicleMarker(position: position, driver: app.driver(for: position.vin))
                            }
                            .buttonStyle(.plain)
                        }
                        .annotationTitles(.hidden)
                    }
                    ForEach(parkedCars) { car in
                        let spot = CLLocationCoordinate2D(latitude: car.parkedLatitude ?? 0, longitude: car.parkedLongitude ?? 0)
                        Annotation(car.title, coordinate: spot, anchor: .leading) {
                            Button {
                                focus(on: spot)
                            } label: {
                                ParkedCarMarker(car: car)
                            }
                            .buttonStyle(.plain)
                        }
                        .annotationTitles(.hidden)
                    }
                    ForEach(shownPeople) { person in
                        Annotation(person.driver.name, coordinate: person.coordinate, anchor: .leading) {
                            Button {
                                focus(on: person.coordinate)
                                selected = person
                            } label: {
                                PersonMarker(person: person)
                            }
                            .buttonStyle(.plain)
                        }
                        .annotationTitles(.hidden)
                    }
                }
                .mapStyle(currentLook.style)
                .mapControls {
                    MapUserLocationButton()
                    MapCompass()
                    MapScaleView()
                }
                // Press and hold anywhere to drop a pin there.
                .gesture(
                    LongPressGesture(minimumDuration: 0.45)
                        .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
                        .onEnded { value in
                            guard case let .second(true, drag?) = value,
                                  let spot = proxy.convert(drag.location, from: .local) else { return }
                            withAnimation { dropped = DroppedPin(coordinate: spot) }
                        }
                )
                }

                VStack(spacing: 10) {
                    if !allSpots.isEmpty {
                        HStack {
                            Button {
                                fitAll()
                            } label: {
                                Label("Show all", systemImage: "arrow.up.left.and.arrow.down.right")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(.regularMaterial, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Zooms the map to show everyone and every vehicle")
                            Spacer()
                        }
                        .padding(.top, 8)
                    }
                    ForEach(app.safety.urgent) { event in
                        Button {
                            if let spot = event.coordinate { focus(on: spot) }
                        } label: {
                            Label(event.title + " · " + Format.ago(event.createdAt), systemImage: "exclamationmark.triangle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.red, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    if let error = app.refreshError {
                        Label(error, systemImage: "wifi.exclamationmark")
                            .font(.footnote)
                            .padding(10)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    } else if app.live.positions.isEmpty && app.live.people.isEmpty && parkedCars.isEmpty {
                        Text(app.isConnected
                            ? "Nobody is on the map yet. Turn on location sharing in Settings, and ask your family to do the same."
                            : "Your vehicles show up here where you parked them after a drive. Tap Family to share with your family.")
                            .font(.footnote)
                            .multilineTextAlignment(.center)
                            .padding(12)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                    PeopleStrip(focus: focus(on:), select: { selected = $0 }, people: shownPeople)
                }
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
            .navigationTitle(app.isDemo ? "Map (demo)" : "Map")
            .sheet(item: $dropped) { pin in
                DroppedPinCard(pin: pin) {
                    dropped = nil
                    let place = Place(id: 0, name: pin.suggestedName ?? "", latitude: pin.coordinate.latitude, longitude: pin.coordinate.longitude, radiusM: 150, notify: true)
                    // Let this card finish closing before the next one opens.
                    Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        newPlace = place
                    }
                }
                .presentationDetents([.height(260)])
                .presentationBackgroundInteraction(.enabled(upThrough: .height(260)))
            }
            .sheet(item: $newPlace, onDismiss: { Task { await app.loadPlaces() } }) { place in
                PlaceEditView(place: place, isNew: true)
            }
            .sheet(isPresented: $showFamily, onDismiss: {
                Task { circles = await app.circles(); await app.loadPlaces() }
            }) {
                FamilyScreen()
            }
            .sheet(item: $selected) { person in
                PersonDetailView(person: person)
                    .presentationDetents([.medium, .large])
            }
            .task(id: app.isConnected || app.isDemo) { circles = await app.circles() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showFamily = true
                    } label: {
                        Label("Family", systemImage: "person.3.fill")
                            .labelStyle(.titleAndIcon)
                            .font(.subheadline.weight(.semibold))
                    }
                    .accessibilityHint("People, places, groups and family alerts")
                }
                if circles.count > 0 {
                    ToolbarItem(placement: .principal) {
                        Menu {
                            Picker("Group", selection: $circleId) {
                                Text("Everyone").tag(0)
                                ForEach(circles) { circle in Text(circle.name).tag(circle.id) }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(circles.first { $0.id == circleId }?.name ?? "Everyone").font(.headline)
                                Image(systemName: "chevron.down").font(.caption.bold())
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Map look", selection: $look) {
                            ForEach(MapLook.allCases) { option in
                                Text(option.title).tag(option.rawValue)
                            }
                        }
                    } label: {
                        Image(systemName: "map")
                    }
                    .accessibilityLabel("Map look")
                }
            }
        }
    }

    /// Everyone and every vehicle on the map (not counting you).
    private var allSpots: [CLLocationCoordinate2D] {
        shownPeople.map(\.coordinate)
            + app.live.positions.map(\.coordinate)
            + parkedCars.compactMap { car in
                guard let lat = car.parkedLatitude, let lon = car.parkedLongitude else { return nil }
                return CLLocationCoordinate2D(latitude: lat, longitude: lon)
            }
    }

    /// Zoom out to fit everyone and every vehicle, plus you.
    private func fitAll() {
        var spots = allSpots
        if let me = CLLocationManager().location?.coordinate { spots.append(me) }
        guard let first = spots.first else { return }
        var rect = MKMapRect(origin: MKMapPoint(first), size: MKMapSize(width: 0, height: 0))
        for spot in spots.dropFirst() {
            rect = rect.union(MKMapRect(origin: MKMapPoint(spot), size: MKMapSize(width: 0, height: 0)))
        }
        // Leave room around the edges, and don't zoom in closer than a few streets.
        let minSide = 2_000.0 * MKMapPointsPerMeterAtLatitude(first.latitude)
        let width = max(rect.size.width * 1.4, minSide)
        let height = max(rect.size.height * 1.6, minSide)
        let padded = MKMapRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
        withAnimation(.easeInOut) { camera = .rect(padded) }
    }

    private func focus(on coordinate: CLLocationCoordinate2D) {
        withAnimation(.easeInOut) {
            camera = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 900, longitudinalMeters: 900))
        }
    }
}

// MARK: - Labels

enum MapLabel {
    static let liveWindow: TimeInterval = 5 * 60

    /// "Alex · 32 mph", "Alex at Home", "The Truck · Parked", "Sam · 2 hr. ago"
    static func vehicle(_ position: LivePosition, driver: Driver?, now: Date = Date()) -> String {
        let who = driver?.firstName ?? position.nickname
        let s = status(at: position.timestamp, speedKmh: position.speedKmh, place: position.atPlace, now: now, parked: true)
        return who + (s.isPlace ? " at " : " · ") + s.text
    }

    static func person(_ person: LivePerson, now: Date = Date()) -> String {
        if let note = person.privacyNote { return person.driver.firstName + " · " + note }
        let s = status(at: person.timestamp, speedKmh: person.speedKmh, place: person.atPlace, now: now, parked: false)
        return person.driver.firstName + (s.isPlace ? " at " : " · ") + s.text
    }

    /// "32 mph", "At Home", "Parked" or "2 hr. ago", on its own.
    static func vehicleStatus(_ position: LivePosition, now: Date = Date()) -> String {
        let s = status(at: position.timestamp, speedKmh: position.speedKmh, place: position.atPlace, now: now, parked: true)
        return s.isPlace ? "At \(s.text)" : s.text
    }

    private static func status(
        at time: Date, speedKmh: Double?, place: String?, now: Date, parked: Bool
    ) -> (text: String, isPlace: Bool) {
        let live = now.timeIntervalSince(time) < liveWindow
        if live, let speed = speedKmh, speed >= 5 { return (Format.speed(kmh: speed), false) }
        if let place, !place.isEmpty { return (place, true) }
        if live && parked { return ("Parked", false) }
        return (Format.ago(time, now: now), false)
    }
}

// MARK: - Markers

private struct MarkerLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
    }
}

struct VehicleMarker: View {
    let position: LivePosition
    let driver: Driver?

    var body: some View {
        HStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                ServerImage(path: position.vehiclePhotoUrl) {
                    ZStack {
                        Circle().fill(Color(hex: driver?.markerColor) ?? Color.brand)
                        VehicleGlyph(type: position.vehicleType)
                            .frame(width: 26, height: 26)
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 42, height: 42)
                .clipShape(Circle())
                .overlay(Circle().stroke(.white, lineWidth: 3))
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)

                if let driver {
                    DriverMapIcon(driver: driver, size: 20)
                        .offset(x: 6, y: 4)
                }
            }
            MarkerLabel(text: MapLabel.vehicle(position, driver: driver))
        }
        .accessibilityElement(children: .combine)
    }
}

struct ParkedCarMarker: View {
    let car: Car

    var body: some View {
        HStack(spacing: 6) {
            Group {
                if let data = car.photo, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    ZStack {
                        Circle().fill(Color.brand)
                        VehicleGlyph(type: car.vehicleType)
                            .frame(width: 26, height: 26)
                            .foregroundStyle(.white)
                    }
                }
            }
            .frame(width: 42, height: 42)
            .clipShape(Circle())
            .overlay(Circle().stroke(.white, lineWidth: 3))
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            Text(car.title + (car.parkedAt.map { " · parked " + Format.ago($0) } ?? ""))
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

struct PersonMarker: View {
    let person: LivePerson

    var body: some View {
        HStack(spacing: 6) {
            DriverMapIcon(driver: person.driver, size: 40)
            MarkerLabel(text: MapLabel.person(person))
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Everyone, along the bottom

private struct PeopleStrip: View {
    @Environment(AppModel.self) private var app
    let focus: (CLLocationCoordinate2D) -> Void
    let select: (LivePerson) -> Void
    let people: [LivePerson]

    var body: some View {
        let vehicles = app.live.positions
        if !people.isEmpty || !vehicles.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(people) { person in
                        Button {
                            focus(person.coordinate)
                            select(person)
                        } label: {
                            Card(title: person.driver.firstName, detail: detail(person)) {
                                PersonAvatar(driver: person.driver, size: 34)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(vehicles) { vehicle in
                        Button {
                            focus(vehicle.coordinate)
                        } label: {
                            Card(title: vehicle.nickname, detail: vehicle.atPlace.map { "At \($0)" } ?? Format.ago(vehicle.timestamp)) {
                                ZStack {
                                    Circle().fill(Color.brand.opacity(0.15))
                                    VehicleGlyph(type: vehicle.vehicleType).frame(width: 22, height: 22).foregroundStyle(Color.brand)
                                }
                                .frame(width: 34, height: 34)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
            }
        }
    }

    private func detail(_ person: LivePerson) -> String {
        var parts: [String] = []
        if let note = person.privacyNote {
            parts.append(note)
        } else if let place = person.atPlace {
            parts.append("At \(place)")
        } else {
            parts.append(Format.ago(person.timestamp))
        }
        if let battery = person.batteryPct { parts.append("\(Int(battery))%") }
        return parts.joined(separator: " · ")
    }

    private struct Card<Icon: View>: View {
        let title: String
        let detail: String
        @ViewBuilder var icon: () -> Icon

        var body: some View {
            HStack(spacing: 10) {
                icon()
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
        }
    }
}


// MARK: - Dropped pin

/// A spot chosen by pressing and holding on the map.
struct DroppedPin: Identifiable, Equatable {
    let id = UUID()
    let coordinate: CLLocationCoordinate2D
    var suggestedName: String?

    static func == (a: DroppedPin, b: DroppedPin) -> Bool { a.id == b.id }
}

/// What's at a dropped pin: the address, how far away it is, and buttons to
/// save it as a place or get directions.
struct DroppedPinCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let pin: DroppedPin
    let save: () -> Void
    @State private var title: String?
    @State private var area: String?
    @State private var distance: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title ?? "Dropped pin")
                        .font(.title3.bold())
                        .lineLimit(2)
                    if let distance {
                        Label(distance, systemImage: "arrow.triangle.turn.up.right.circle")
                            .foregroundStyle(.secondary)
                    }
                    if let area {
                        Label(area, systemImage: "mappin.circle")
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .padding(10)
                        .background(Circle().fill(.quaternary))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            HStack(spacing: 12) {
                if app.isConnected || app.isDemo {
                    Button {
                        save()
                    } label: {
                        Label("Save place", systemImage: "mappin.and.ellipse")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button {
                    let item = MKMapItem(placemark: MKPlacemark(coordinate: pin.coordinate))
                    item.name = title
                    item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
                } label: {
                    Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            if !(app.isConnected || app.isDemo) {
                Text("Connect a family server in Settings to save places and get arrive and leave alerts.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .task(id: pin.id) {
            let spot = CLLocation(latitude: pin.coordinate.latitude, longitude: pin.coordinate.longitude)
            if let me = CLLocationManager().location {
                distance = "\(Format.distance(km: me.distance(from: spot) / 1000)) away"
            }
            if let place = try? await CLGeocoder().reverseGeocodeLocation(spot).first {
                let street = [place.subThoroughfare, place.thoroughfare].compactMap { $0 }.joined(separator: " ")
                title = street.isEmpty ? (place.name ?? place.postalCode) : street
                area = [place.locality, place.administrativeArea].compactMap { $0 }.joined(separator: ", ")
            }
        }
    }
}
