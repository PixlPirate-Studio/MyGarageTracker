import MapKit
import SwiftData
import SwiftUI

/// The live map: everyone sharing their location, vehicles, pets, items and
/// places, with the pull-up panel, the group switcher and the floating buttons.
struct MapScreen: View {
    @Environment(AppModel.self) private var app
    /// The panel is pulled all the way up: it covers the map, so its buttons hide.
    @State private var panelExpanded = false
    @State private var camera: MapCameraPosition = .automatic
    @Query(sort: \Car.createdAt) private var cars: [Car]
    @State private var circles: [CircleInfo] = []
    @State private var placeLookVersion = 0
    @AppStorage("map.circle") private var circleId = 0
    @State private var switcherOpen = false
    @State private var tab: HubTab = .people
    @State private var sheet: HubSheet?
    /// The person whose card is open, for the street view and zooming back out.
    @State private var lookingAt: LivePerson?
    @State private var streetView: MKLookAroundScene?
    /// When they arrived where they are now, for the "here for" bubble.
    @State private var hereSince: Date?
    @State private var sosOpen = false
    @State private var suggestions: [PlaceSuggestion] = []
    /// A spot picked by pressing and holding on the map.
    @State private var dropped: DroppedPin?

    @AppStorage("map.look") private var look = MapLook.standard.rawValue
    @AppStorage("map.showPlaces") private var showPlaces = true
    @AppStorage("map.showVehicles") private var showVehicles = true
    @AppStorage("map.showItems") private var showItems = true
    @AppStorage("map.businesses") private var businesses = false
    @AppStorage("map.placeSuggestions") private var showSuggestions = true
    @AppStorage("sos.introSeen") private var sosIntroSeen = false

    private var currentLook: MapLook { MapLook(rawValue: look) ?? .standard }
    private var currentGroup: CircleInfo? { circles.first { $0.id == circleId } }

    /// People on the map, narrowed to the chosen group.
    private var shownPeople: [LivePerson] {
        guard let group = currentGroup else { return app.peopleOnMap }
        let members = Set(group.members.map(\.userId))
        return app.peopleOnMap.filter { members.contains($0.driver.userId) }
    }

    /// Vehicles on this phone with a parked spot, unless the server already shows them.
    private var parkedCars: [Car] {
        let onServer = Set(app.live.positions.map { $0.vin.uppercased() })
        return cars.filter { $0.parkedLatitude != nil && $0.parkedLongitude != nil && !onServer.contains($0.vin.uppercased()) }
    }

    var body: some View {
        ZStack(alignment: .top) {
            MapReader { proxy in
                map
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
            .ignoresSafeArea(edges: .top)

            // Bottom panel, with the floating buttons just above it.
            HubPanel(
                tab: $tab,
                title: currentGroup?.name ?? (app.isDemo ? "Rivera family" : "Everyone"),
                people: shownPeople,
                suggestions: showSuggestions ? suggestions : [],
                present: present,
                focus: focus(on:),
                selected: selectedPerson,
                selectedContent: selectedPerson.map { person in
                    AnyView(PersonPanelContent(person: person) { since in hereSince = since }.id(person.id))
                },
                closeSelected: closeSelected,
                expanded: $panelExpanded
            ) {
                if let person = selectedPerson {
                    // Street view (where there is one) rides just above their card.
                    VStack(alignment: .leading, spacing: 10) {
                        if let streetView {
                            LookAroundPreview(initialScene: streetView, allowsNavigation: false, badgePosition: .bottomTrailing)
                                .frame(width: 108, height: 75)
                                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white, lineWidth: 3))
                                .shadow(color: .black.opacity(0.3), radius: 8, y: 3)
                                .transition(.scale(scale: 0.6, anchor: .bottomLeading).combined(with: .opacity))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                HStack(alignment: .bottom) {
                    if app.safety.lastSent.map({ $0.resolvedAt == nil }) == true { sosPill }
                    Spacer()
                }
                }
            }

            // Directions, ring and place alert along the bottom of their card.
            if let person = selectedPerson {
                PersonActionBar(person: person)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if selectedPerson != nil {
                HStack {
                    Button(action: closeSelected) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.primary)
                            .frame(width: 48, height: 43)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                    }
                    .accessibilityLabel("Back to everyone")
                    Spacer()
                }
                .padding(.horizontal, 13)
                .padding(.top, 4)
                .transition(.opacity)
            } else {
            VStack(spacing: 10) {
                HubTopBar(
                    groupName: currentGroup?.name ?? (app.isDemo ? "Rivera family" : "Everyone"),
                    groupAvatars: shownPeople.map(\.driver),
                    subtitle: groupSubtitle,
                    switcherOpen: $switcherOpen,
                    openSettings: { present(.groupSettings) },
                    addPerson: { present(app.hasFamily ? .addPerson : .groupSettings) }
                )
                .overlay(alignment: .topTrailing) {
                    // The map buttons sit at the top right, level with the cog.
                    if !switcherOpen && !panelExpanded {
                        mapTools.padding(.trailing)
                            .transition(.opacity)
                    }
                }
                .zIndex(1)
                if switcherOpen {
                    GroupSwitcher(
                        groups: circles,
                        selected: $circleId,
                        newGroup: { present(.newGroup) },
                        addPerson: { present(.addPerson) },
                        manage: { present(.manageGroup($0)) },
                        close: { withAnimation(.spring(duration: 0.3)) { switcherOpen = false } }
                    )
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
                alerts
                if let error = app.refreshError {
                    Label(error, systemImage: "wifi.exclamationmark")
                        .font(.rounded(11))
                        .padding(10)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
                        .padding(.horizontal)
                }
                Spacer()
            }
            .padding(.top, 4)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: selectedPerson?.id)
        .fontDesign(.default)
        .sheet(item: $dropped) { pin in
            DroppedPinCard(pin: pin) {
                dropped = nil
                let place = Place(id: 0, name: pin.suggestedName ?? "", latitude: pin.coordinate.latitude, longitude: pin.coordinate.longitude, radiusM: 150, notify: true)
                // Let this card finish closing before the next one opens.
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    sheet = .newPlace(place)
                }
            }
            .presentationDetents([.height(260)])
            .presentationBackgroundInteraction(.enabled(upThrough: .height(260)))
        }
        .task(id: lookingAt?.driver.userId) {
            streetView = nil
            guard let person = lookingAt, !person.isApproximate, !person.isPaused else { return }
            let scene = try? await MKLookAroundSceneRequest(coordinate: person.coordinate).scene
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { streetView = scene }
        }
        .fullScreenCover(isPresented: $sosOpen) { SOSFlowView(groupName: currentGroup?.name ?? (app.isDemo ? "Rivera family" : nil)) }
        .sheet(item: $sheet, onDismiss: reload) { which in
            sheetView(which)
        }
        .task(id: app.hasFamily) { await reloadAsync() }
        // A widget asked to open someone.
        .onChange(of: app.route, initial: true) { _, _ in openRoutedPerson() }
        .onChange(of: app.live.people.count) { _, _ in openRoutedPerson() }
    }

    // MARK: Map

    private var map: some View {
        Map(position: $camera) {
            if let dropped {
                Annotation("", coordinate: dropped.coordinate, anchor: .bottom) {
                    Image(systemName: "mappin.circle.fill")
                        .font(.system(size: 27))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.brand)
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
                }
            }
            UserAnnotation { _ in
                if UserDefaults.standard.string(forKey: MyLook.styleKey) != nil || app.myMapIcon != nil {
                    MyMapMarker(app: app, cars: cars, size: 34)
                } else {
                    ZStack {
                        Circle().fill(.white).frame(width: 22, height: 22)
                        Circle().fill(Color.brand).frame(width: 16, height: 16)
                    }
                    .shadow(color: .black.opacity(0.3), radius: 2)
                }
            }
            if showPlaces {
                ForEach(app.places) { place in
                    MapCircle(center: place.coordinate, radius: CLLocationDistance(place.radiusM))
                        .foregroundStyle(Color.brand.opacity(0.12))
                        .stroke(Color.brand.opacity(0.6), lineWidth: 1.5)
                    Annotation(place.name, coordinate: place.coordinate, anchor: .center) {
                        // Tap to choose how this place looks.
                        Button { present(.placeLook(place)) } label: {
                            PlaceMarkerView(place: place, version: placeLookVersion)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(place.name): change how it looks")
                    }
                }
                if showSuggestions {
                    ForEach(suggestions) { suggestion in
                        Annotation("", coordinate: suggestion.coordinate) {
                            Button {
                                present(.newPlace(Place(id: 0, name: "", latitude: suggestion.latitude, longitude: suggestion.longitude, radiusM: 150, notify: true)))
                            } label: {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 23, height: 23)
                                    .background(Circle().fill(Color.brandSky))
                                    .overlay(Circle().stroke(.white, lineWidth: 2))
                                    .shadow(radius: 2)
                            }
                            .accessibilityLabel("Suggested place")
                        }
                    }
                }
            }
            if showVehicles && AppMode.garageOn {
                ForEach(app.vehiclesOnMap) { position in
                    Annotation(position.nickname, coordinate: position.coordinate, anchor: .leading) {
                        Button {
                            focus(on: position.coordinate)
                        } label: {
                            // Just the vehicle: its person has their own icon.
                            VehicleMarker(position: position, driver: nil)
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
            }
            if showItems {
                ForEach(app.items.filter { $0.coordinate != nil }) { item in
                    Annotation(item.name, coordinate: item.coordinate!) {
                        Button {
                            present(.item(item))
                        } label: {
                            Image(systemName: item.symbol)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 26, height: 26)
                                .background(Circle().fill(Color.brandDeep))
                                .overlay(Circle().stroke(.white, lineWidth: 2.5))
                                .shadow(radius: 2)
                        }
                        .buttonStyle(.plain)
                    }
                }
                ForEach(app.pets.filter { $0.lostLatitude != nil && $0.isLost }) { pet in
                    Annotation("\(pet.name) went missing here", coordinate: CLLocationCoordinate2D(latitude: pet.lostLatitude ?? 0, longitude: pet.lostLongitude ?? 0)) {
                        Button { present(.pet(pet)) } label: { PetAvatar(pet: pet, size: 33) }
                            .buttonStyle(.plain)
                    }
                }
            }
            ForEach(shownPeople) { person in
                Annotation(person.driver.name, coordinate: person.coordinate, anchor: .bottom) {
                    Button {
                        focus(on: person.coordinate)
                        present(.person(person))
                    } label: {
                        PersonMarker(person: person, isSelected: person.id == lookingAt?.id, hereSince: person.id == lookingAt?.id ? hereSince : nil,
                                     inTrouble: app.safety.urgent.contains { $0.userId == person.id })
                    }
                    .buttonStyle(.plain)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(currentLook.style(details: businesses))
        .mapControls {
            MapCompass()
            MapScaleView()
        }
        .mapDayNight()
    }

    // MARK: Pieces

    @ViewBuilder
    private var alerts: some View {
        ForEach(app.safety.urgent) { event in
            Button {
                if let spot = event.coordinate { focus(on: spot) }
            } label: {
                Label(event.title + " · " + Format.ago(event.createdAt), systemImage: "exclamationmark.triangle.fill")
                    .font(.rounded(12, .bold))
                    .foregroundStyle(.white)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.red, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .padding(.horizontal)
        }
        ForEach(app.pets.filter(\.isLost)) { pet in
            Button { present(.pet(pet)) } label: {
                Label("\(pet.name) is missing", systemImage: "pawprint.fill")
                    .font(.rounded(12, .bold))
                    .foregroundStyle(.white)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.brandDeep, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .padding(.horizontal)
        }
    }

    /// Like a road sign: a warning triangle and "SOS", in a white pill.
    /// "3 active • 1 driving" under the group's name.
    private var groupSubtitle: String {
        let now = Date()
        let active = shownPeople.filter { now.timeIntervalSince($0.timestamp) < 15 * 60 }.count
        let driving = shownPeople.filter { now.timeIntervalSince($0.timestamp) < MapLabel.liveWindow && ($0.speedKmh ?? 0) >= 5 }.count
        return driving > 0 ? "\(active) active • \(driving) driving" : "\(active) active"
    }

    /// The column of map buttons on the right: you, map type, everyone, SOS.
    private var mapTools: some View {
        VStack(spacing: 0) {
            toolButton("location.fill", "Show me") { showMe() }
            Divider().frame(width: 34)
            toolButton("square.3.layers.3d", "Map type and details") { present(.mapType) }
            Divider().frame(width: 34)
            toolButton("viewfinder", "Show everyone") { fitAll() }
            Divider().frame(width: 34)
            Button {
                if sosIntroSeen { sosOpen = true } else { present(.sosIntro) }
            } label: {
                Text("SOS")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.red, in: Circle())
                    .frame(width: 52, height: 52)
            }
            .accessibilityLabel("SOS")
            .accessibilityHint("Opens SOS, where you hold the button to alert your family")
        }
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
    }

    private func toolButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 52, height: 52)
        }
        .accessibilityLabel(label)
    }

    @ViewBuilder private var sosPill: some View {
        if let mine = app.safety.lastSent, mine.resolvedAt == nil {
            // Your own alert is still open: end it from here.
            Button {
                Task { await app.safety.imOK() }
            } label: {
                Label("I'm safe", systemImage: "checkmark.shield.fill")
                    .font(.rounded(15, .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15)
                    .frame(height: 41)
                    .background(Color.brand, in: Capsule())
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
        } else {
            sosButton
        }
    }

    private var sosButton: some View {
        Button {
            if sosIntroSeen { sosOpen = true } else { present(.sosIntro) }
        } label: {
            HStack(spacing: 8) {
                GTIcon(name: "sos", symbol: "exclamationmark.triangle", size: 20, template: true)
                    .foregroundStyle(.red)
                Text("SOS").font(.rounded(16, .bold))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 15)
            .frame(height: 41)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("SOS")
        .accessibilityHint("Opens SOS, where you hold the button to alert your family")
    }

    @ViewBuilder
    private func sheetView(_ which: HubSheet) -> some View {
        switch which {
        case .person(let person):
            PersonDetailView(person: person)
                .presentationDetents([.medium, .large])
        case .groupSettings:
            SettingsScreen(group: currentGroup) { await reloadAsync() }
        case .addPerson:
            AddPersonFlow()
        case .newGroup:
            NewGroupFlow { group in circleId = group.id }
        case .placeLook(let place):
            PlaceLookPicker(place: place) { placeLookVersion += 1 }
                .presentationDetents([.large])
        case .manageGroup(let group):
            NavigationStack {
                GroupManageView(group: group) { await reloadAsync() }
            }
        case .mapType:
            MapTypeSheet(center: CLLocationManager().location?.coordinate)
                .presentationDetents([.medium, .large])
        case .newPlace(let place):
            PlaceEditView(place: place, isNew: true)
        case .editPlace(let place):
            PlaceEditView(place: place, isNew: false)
        case .addPet:
            AddPetFlow()
        case .pet(let pet):
            PetDetailView(pet: pet)
        case .addItem:
            AddItemFlow()
        case .item(let item):
            ItemDetailView(item: item)
                .presentationDetents([.medium, .large])
        case .sosIntro:
            SOSIntroView()
        }
    }

    private func present(_ which: HubSheet) {
        withAnimation { switcherOpen = false }
        // Someone's card opens in the panel, not over the map.
        if case let .person(person) = which {
            select(person)
            return
        }
        if sheet == nil {
            sheet = which
        } else {
            sheet = nil
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                sheet = which
            }
        }
    }

    /// The selected person, kept up to date as they move.
    private var selectedPerson: LivePerson? {
        guard let lookingAt else { return nil }
        return app.peopleOnMap.first { $0.id == lookingAt.id } ?? lookingAt
    }

    private func select(_ person: LivePerson) {
        sheet = nil
        hereSince = nil
        lookingAt = person
        focus(on: person.coordinate)
    }

    /// Back to everyone: close their card and zoom out to the whole group.
    private func closeSelected() {
        lookingAt = nil
        hereSince = nil
        streetView = nil
        fitAll()
    }

    private func openRoutedPerson() {
        guard case let .person(id)? = app.route, let person = app.live.people.first(where: { $0.driver.userId == id }) else { return }
        app.route = nil
        focus(on: person.coordinate)
        present(.person(person))
    }

    private func reload() {
        Task { await reloadAsync() }
    }

    private func reloadAsync() async {
        circles = await app.circles()
        if circleId != 0 && !circles.contains(where: { $0.id == circleId }) { circleId = 0 }
        await app.loadPlaces()
        await app.loadPetsAndItems()
        suggestions = await app.placeSuggestions()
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

    private func showMe() {
        withAnimation(.easeInOut) { camera = .userLocation(fallback: .automatic) }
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
        // Leave room around the edges (and for the panel), not closer than a few streets.
        let minSide = 2_000.0 * MKMapPointsPerMeterAtLatitude(first.latitude)
        let width = max(rect.size.width * 1.4, minSide)
        let height = max(rect.size.height * 2.2, minSide)
        let padded = MKMapRect(x: rect.midX - width / 2, y: rect.midY - height * 0.7, width: width, height: height)
        withAnimation(.easeInOut) { camera = .rect(padded) }
    }

    private func focus(on coordinate: CLLocationCoordinate2D) {
        // Aim a little below the spot so it sits above the panel.
        let shifted = CLLocationCoordinate2D(latitude: coordinate.latitude - 0.0025, longitude: coordinate.longitude)
        withAnimation(.easeInOut) {
            camera = .region(MKCoordinateRegion(center: shifted, latitudinalMeters: 1200, longitudinalMeters: 1200))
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
                .frame(width: 34, height: 34)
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
            .frame(width: 34, height: 34)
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
    var isSelected = false
    var hereSince: Date?
    /// They sent an SOS (or may have crashed): a pulsing red ring.
    var inTrouble = false
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 6) {
            if !isSelected && !inTrouble { callout }
            row
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: isSelected)
        .accessibilityElement(children: .combine)
    }

    /// The name and what they're doing, in a bubble above them.
    private var callout: some View {
        let live = Date().timeIntervalSince(person.timestamp) < MapLabel.liveWindow
        let driving = live && (person.speedKmh ?? 0) >= 5
        let status: String = person.privacyNote
            ?? (driving ? "Driving \(Format.speed(kmh: person.speedKmh ?? 0))"
                : person.atPlace.map { "At \($0)" } ?? "Updated \(Format.ago(person.timestamp))")
        return VStack(spacing: 1) {
            Text(person.driver.firstName).font(.rounded(12, .bold)).foregroundStyle(.primary)
            Text(status).font(.rounded(11, .medium))
                .foregroundStyle(driving ? Color.brand : person.atPlace != nil ? Color.brandDeep : Color.secondary)
        }
        .lineLimit(1)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
    }

    private var row: some View {
        HStack(spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                if inTrouble {
                    Circle().fill(Color.red.opacity(0.3))
                        .frame(width: (isSelected ? 58 : 40) + 22, height: (isSelected ? 58 : 40) + 22)
                        .scaleEffect(pulse ? 1.15 : 0.85)
                        .offset(x: -11, y: 11)
                        .onAppear { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { pulse = true } }
                }
                DriverMapIcon(driver: person.driver, size: isSelected ? 58 : 40, vin: person.inVin ?? person.carVin)
                    .overlay(Circle().stroke(Color.red, lineWidth: inTrouble ? 3 : 0))
                if isSelected, let battery = person.batteryPct {
                    BatteryChip(percent: battery)
                        .scaleEffect(0.85)
                        .offset(x: -14, y: 8)
                }
            }
            if isSelected, let hereSince {
                // "Here for 3 hr, 31 min"
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    HStack(spacing: 8) {
                        Image(systemName: person.atPlace?.lowercased().contains("home") == true ? "house.fill" : "mappin.circle.fill")
                            .font(.system(size: 15)).foregroundStyle(Color.brand)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("here for").font(.rounded(10)).foregroundStyle(.secondary)
                            Text(Self.length(from: hereSince, to: context.date)).font(.rounded(12, .bold))
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.2), radius: 5, y: 2)
                }
            } else if inTrouble {
                Label("SOS", systemImage: "exclamationmark.triangle.fill")
                    .font(.rounded(11, .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color.red, in: Capsule())
            }
        }
    }

    static func length(from start: Date, to end: Date) -> String {
        let minutes = max(1, Int(end.timeIntervalSince(start) / 60))
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) hr, \(minutes % 60) min"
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
        VStack(alignment: .leading, spacing: 10) {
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
                if app.hasFamily {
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
            if !app.hasFamily {
                Text("Save places to get arrive and leave alerts.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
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
