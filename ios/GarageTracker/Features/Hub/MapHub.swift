import MapKit
import SwiftUI

// The pull-up panel over the map with People, Pets & items and Places, and
// the bar across the top (settings, group switcher, add a person).

enum HubTab: String, CaseIterable, Identifiable {
    case people, pets, items, places
    var id: String { rawValue }
    var title: String {
        switch self {
        case .people: return "People"
        case .pets: return "Pets"
        case .items: return "Items"
        case .places: return "Places"
        }
    }
    var symbol: String {
        switch self {
        case .people: return "person.2.fill"
        case .pets: return "pawprint.fill"
        case .items: return "key.fill"
        case .places: return "mappin.and.ellipse"
        }
    }
}

/// Everything the map can open over itself.
enum HubSheet: Identifiable {
    case person(LivePerson)
    case groupSettings
    case addPerson
    case newGroup
    case mapType
    case newPlace(Place)
    case editPlace(Place)
    case addPet
    case pet(Pet)
    case addItem
    case item(TrackedItem)
    case sosIntro
    case manageGroup(CircleInfo)
    case placeLook(Place)

    var id: String {
        switch self {
        case .person(let p): return "person-\(p.id)"
        case .groupSettings: return "groupSettings"
        case .addPerson: return "addPerson"
        case .newGroup: return "newGroup"
        case .mapType: return "mapType"
        case .newPlace: return "newPlace"
        case .editPlace(let p): return "place-\(p.id)"
        case .addPet: return "addPet"
        case .pet(let p): return "pet-\(p.id)"
        case .addItem: return "addItem"
        case .item(let i): return "item-\(i.id)"
        case .sosIntro: return "sosIntro"
        case .manageGroup(let g): return "group-\(g.id)"
        case .placeLook(let p): return "look-\(p.id)"
        }
    }
}

// MARK: - Top bar

struct HubTopBar: View {
    @Environment(AppModel.self) private var app
    let groupName: String
    let groupAvatars: [Driver]
    /// "3 active • 1 driving"
    var subtitle: String? = nil
    @Binding var switcherOpen: Bool
    var openSettings: () -> Void
    var addPerson: () -> Void
    /// "Show everyone", in the top right (nil hides it).
    var showEveryone: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            FloatingCircleButton(symbol: "gearshape.fill", label: "Settings", custom: "map-settings", action: openSettings)
            Spacer(minLength: 0)
            Button {
                withAnimation(.spring(duration: 0.35)) { switcherOpen.toggle() }
            } label: {
                VStack(spacing: 1) {
                    HStack(spacing: 8) {
                        Circle().fill(Color.green).frame(width: 9, height: 9)
                        Text(groupName)
                            .font(.rounded(14, .bold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .bold))
                            .rotationEffect(.degrees(switcherOpen ? 180 : 0))
                    }
                    if let subtitle {
                        Text(subtitle).font(.rounded(11)).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 18)
                .frame(height: subtitle == nil ? 50 : 58)
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Group: \(groupName)")
            .accessibilityHint("Switch groups or make a new one")
            Spacer(minLength: 0)
            // Same width as the cog, so the group name stays centered.
            Color.clear.frame(width: 52, height: 52)
        }
        .padding(.horizontal)
    }
}

/// The drop-down list of groups under the top bar.
struct GroupSwitcher: View {
    @Environment(AppModel.self) private var app
    let groups: [CircleInfo]
    @Binding var selected: Int
    var newGroup: () -> Void
    var addPerson: () -> Void
    /// Add or remove people, rename, or leave.
    var manage: (CircleInfo) -> Void = { _ in }
    var close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            row(id: 0, name: "Everyone", subtitle: "Everyone in your groups", members: app.peopleOnMap.map(\.driver))
            ForEach(groups) { group in
                Divider().padding(.leading, 20)
                HStack(spacing: 0) {
                    row(id: group.id, name: group.name, subtitle: subtitle(group), members: drivers(group))
                    Button {
                        close()
                        manage(group)
                    } label: {
                        Image(systemName: "person.2.badge.gearshape.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.brand)
                            .frame(width: 36, height: 36)
                            .background(Color.chip, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Manage \(group.name): add or remove people")
                    .padding(.trailing, 14)
                }
            }
            Divider()
            HStack(spacing: 10) {
                Button {
                    close()
                    newGroup()
                } label: {
                    Label("New group", systemImage: "plus")
                }
                .buttonStyle(.pill(.strong))
                Button {
                    close()
                    addPerson()
                } label: {
                    Label("Invite", systemImage: "person.badge.plus")
                }
                .buttonStyle(.pill(.soft))
            }
            .padding(11)
        }
        .background(Color.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 16, y: 6)
        .padding(.horizontal)
    }

    private func subtitle(_ group: CircleInfo) -> String {
        var parts = ["\(group.members.count) \(group.members.count == 1 ? "person" : "people")"]
        if group.isLight { parts.append("Live location only") }
        if let ends = group.endsAt { parts.append("Ends \(ends.formatted(date: .abbreviated, time: .shortened))") }
        return parts.joined(separator: " · ")
    }

    private func drivers(_ group: CircleInfo) -> [Driver] {
        group.members.map { member in
            app.live.people.first { $0.driver.userId == member.userId }?.driver
                ?? Driver(userId: member.userId, name: member.name, avatarUrl: nil, markerColor: nil, seenAt: nil)
        }
    }

    private func row(id: Int, name: String, subtitle: String, members: [Driver]) -> some View {
        Button {
            selected = id
            close()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.rounded(14, .bold))
                    Text(subtitle).font(.rounded(11)).foregroundStyle(.secondary)
                }
                Spacer()
                AvatarStack(drivers: members)
                if selected == id {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.brand).font(.title3)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Up to four overlapping faces, then "+3".
struct AvatarStack: View {
    let drivers: [Driver]
    var size: CGFloat = 30

    var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(drivers.prefix(4), id: \.userId) { driver in
                PersonAvatar(driver: driver, size: size)
                    .overlay(Circle().stroke(Color.card, lineWidth: 2))
            }
            if drivers.count > 4 {
                Text("+\(drivers.count - 4)")
                    .font(.rounded(10, .bold))
                    .frame(width: size, height: size)
                    .background(Color.chip, in: Circle())
                    .overlay(Circle().stroke(Color.card, lineWidth: 2))
            }
        }
    }
}

// MARK: - Pull-up panel

struct HubPanel<Accessory: View>: View {
    @Environment(AppModel.self) private var app
    @Binding var tab: HubTab
    let title: String
    let people: [LivePerson]
    let suggestions: [PlaceSuggestion]
    var present: (HubSheet) -> Void
    var focus: (CLLocationCoordinate2D) -> Void
    /// Someone whose card is open in the panel (instead of the tabs).
    var selected: LivePerson?
    var selectedContent: AnyView?
    /// Swiping their card all the way down closes it.
    var closeSelected: () -> Void
    /// Buttons that float just above the panel (SOS, map type, add).
    @ViewBuilder var accessory: () -> Accessory

    enum Height { case low, middle, high }
    @State private var height: Height = .middle
    @GestureState private var handleDrag: CGFloat = 0
    /// How far the list is being pulled to move the panel (not scroll it).
    @State private var listDrag: CGFloat = 0
    /// Whether this touch on the list moves the panel (decided when it starts).
    @State private var listMovesPanel: Bool?
    /// The list is scrolled to its very top.
    @State private var atTop = true
    @State private var drivingFor: Driver?
    private var drag: CGFloat { handleDrag + listDrag }

    var body: some View {
        GeometryReader { geo in
            let full = geo.size.height
            let target = panelHeight(height, full: full)
            let shown = min(full * 0.9, max(200, target - drag))
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    if let person = selected {
                        // Their photo sits in a bump at the top of the card.
                        Color.clear.frame(height: 36)
                        VStack(spacing: 8) {
                            Text(person.driver.name)
                                .font(.rounded(23, .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            HStack(spacing: 8) {
                                if let battery = person.batteryPct {
                                    Label("\(Int(battery))% battery", systemImage: battery < 20 ? "battery.25percent" : "battery.75percent")
                                    Text("•")
                                }
                                Label(personState(person), systemImage: "location.fill")
                            }
                            .font(.rounded(11, .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10).frame(height: 26)
                            .background(Color.card, in: Capsule())
                            .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 18)
                    } else {
                        Capsule()
                            .fill(Color.secondary.opacity(0.4))
                            .frame(width: 33, height: 4)
                            .padding(.top, 8)
                            .frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tab == .people ? title : tab.title)
                                .font(.rounded(23, .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .contentTransition(.opacity)
                            if tab == .people {
                                Text("\(people.count) \(people.count == 1 ? "member" : "members") • Live location")
                                    .font(.rounded(12)).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 16)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(HubTab.allCases) { option in
                                    Button {
                                        withAnimation(.snappy) {
                                            tab = option
                                            if height == .low { height = .middle }
                                        }
                                    } label: {
                                        HStack(spacing: 7) {
                                            GTIcon(name: "hub-\(option.rawValue)", symbol: option.symbol, size: 15, template: true)
                                            Text(option.title).font(.rounded(13, .semibold))
                                        }
                                        .padding(.horizontal, 13)
                                        .frame(height: 34)
                                        .foregroundStyle(tab == option ? Color.white : .primary)
                                        .background(tab == option ? Color.navy : Color.chip, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(tab == option ? .isSelected : [])
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 10)
                .contentShape(Rectangle())
                .gesture(panelDrag(target: target, full: full))

                ScrollViewReader { proxy in
                ScrollView {
                    Color.clear.frame(height: 0).id("panelTop")
                        .background(GeometryReader { g in
                            Color.clear.preference(key: PanelScrollTop.self, value: g.frame(in: .named("panelScroll")).minY)
                        })
                    VStack(spacing: 10) {
                        if let selectedContent {
                            selectedContent
                        } else {
                        switch tab {
                        case .people: PeopleTab(people: people, present: present, focus: focus)
                        case .pets: PetsTab(present: present)
                        case .items: ItemsTab(present: present, focus: focus)
                        case .places: PlacesTab(suggestions: suggestions, present: present, focus: focus)
                        }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.top, 4)
                    .padding(.bottom, 120)
                }
                .coordinateSpace(name: "panelScroll")
                .onPreferenceChange(PanelScrollTop.self) { atTop = $0 >= -2 }
                // Until it's fully open, dragging anywhere on the panel moves
                // it (like pulling up a sheet). Fully open, the list scrolls,
                // and pulling down from the top of the list lowers the panel.
                .scrollDisabled(height != .high || listMovesPanel == true)
                .simultaneousGesture(listGesture(full: full))
                .onChange(of: height) { _, new in
                    // Lowered: go back to the top so nothing is left half-scrolled.
                    if new != .high { withAnimation(.snappy) { proxy.scrollTo("panelTop", anchor: .top) } }
                }
                }
            }
            .frame(height: shown, alignment: .top)
            .frame(maxWidth: .infinity)
            .background(
                Color.hubBackground
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 14, y: -2)
                    .ignoresSafeArea(edges: .bottom)
            )
            .overlay(alignment: .top) {
                if let person = selected {
                    ZStack(alignment: .bottomTrailing) {
                        Circle().fill(Color.hubBackground).frame(width: 85, height: 85)
                        PersonAvatar(driver: person.driver, size: 78, ring: .clear)
                            .padding(4)
                            .overlay(Circle().stroke(AngularGradient(colors: [Color.brand, Color.brandDeep, Color.brand], center: .center), lineWidth: 4))
                            .frame(width: 85, height: 85)
                        if Date().timeIntervalSince(person.timestamp) < 15 * 60 {
                            Circle().fill(Color.green).frame(width: 18, height: 18)
                                .overlay(Circle().stroke(Color.hubBackground, lineWidth: 3))
                                .offset(x: -10, y: -10)
                        }
                    }
                    .offset(y: -48)
                    .transition(.scale.combined(with: .opacity))
                    .onTapGesture { drivingFor = person.driver }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("\(person.driver.name)'s driving")
                }
            }
            .sheet(item: $drivingFor) { driver in
                NavigationStack { PersonDrivingView(driver: driver) }
            }
            .overlay(alignment: .top) {
                // Sits just above the panel and rides up and down with it.
                accessory()
                    .padding(.horizontal)
                    .alignmentGuide(.top) { $0[.bottom] + 12 }
                    .opacity(shown > full * 0.7 ? 0 : 1)
                    .offset(y: selected == nil ? 0 : -6)
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .animation(.interactiveSpring, value: drag)
        }
        .onChange(of: selected?.id) { _, _ in
            withAnimation(.spring(duration: 0.4)) { height = .middle }
        }
    }

    /// "Active now • Driving", "Active now", "Seen 2 hr ago".
    private func personState(_ person: LivePerson) -> String {
        let age = Date().timeIntervalSince(person.timestamp)
        let driving = age < MapLabel.liveWindow && (person.speedKmh ?? 0) >= 5
        if age < 15 * 60 { return driving ? "Active now • Driving" : "Active now" }
        return "Seen \(Format.ago(person.timestamp))"
    }

    /// Dragging the top of the panel always moves it.
    private func panelDrag(target: CGFloat, full: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .updating($handleDrag) { value, state, _ in state = value.translation.height }
            .onEnded { value in settle(translation: value.translation.height, velocity: value.velocity.height, full: full) }
    }

    /// Dragging the list moves the panel unless it's fully open and the list
    /// is scrolled down (then it scrolls).
    private func listGesture(full: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                if listMovesPanel == nil {
                    let down = value.translation.height > 0
                    listMovesPanel = height != .high || (atTop && down)
                }
                if listMovesPanel == true { listDrag = value.translation.height }
            }
            .onEnded { value in
                if listMovesPanel == true {
                    settle(translation: value.translation.height, velocity: value.velocity.height, full: full)
                }
                listDrag = 0
                listMovesPanel = nil
            }
    }

    /// Where the panel ends up: a quick flick goes to the next stop in that
    /// direction; a slow drag goes to the nearest stop.
    private func settle(translation: CGFloat, velocity: CGFloat, full: CGFloat) {
        let end = panelHeight(height, full: full) - translation
        let projected = end - velocity * 0.18
        // Swiping someone's card down past the bottom closes it.
        if selected != nil, projected < panelHeight(.low, full: full) - 60 {
            withAnimation(.spring(duration: 0.3, bounce: 0.1)) { height = .middle; listDrag = 0 }
            closeSelected()
            return
        }
        let options: [Height] = [.low, .middle, .high]
        var best = options.min { abs(panelHeight($0, full: full) - projected) < abs(panelHeight($1, full: full) - projected) } ?? .middle
        if best == height, abs(velocity) > 300, let i = options.firstIndex(of: height) {
            best = options[max(0, min(2, i + (velocity < 0 ? 1 : -1)))]
        }
        withAnimation(.spring(duration: 0.3, bounce: 0.1)) {
            height = best
            listDrag = 0
        }
    }

    private func panelHeight(_ height: Height, full: CGFloat) -> CGFloat {
        switch height {
        case .low: return 200
        case .middle: return max(340, full * 0.44)
        case .high: return full * 0.88
        }
    }
}

/// A plain list row on the panel: icon, two lines, optional chevron.
struct HubRow<Icon: View>: View {
    let title: String
    let subtitle: String?
    var badge: String? = nil
    var badgeColor: Color = .red
    @ViewBuilder var icon: () -> Icon

    var body: some View {
        HStack(spacing: 10) {
            icon()
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title).font(.rounded(14, .bold)).lineLimit(1)
                    if let badge {
                        Text(badge)
                            .font(.rounded(9, .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(badgeColor, in: Capsule())
                    }
                }
                if let subtitle {
                    Text(subtitle).font(.rounded(11)).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
        }
        .card(padding: 14, radius: 22)
        .contentShape(Rectangle())
    }
}

/// "Add a person" style rows: a round + and a label.
struct HubAddRow: View {
    let title: String
    var symbol: String = "plus"
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.brand)
                    .frame(width: 39, height: 39)
                    .background(Color.brand.opacity(0.14), in: Circle())
                Text(title).font(.rounded(14, .bold))
                Spacer()
            }
            .card(padding: 14, radius: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Tabs

private struct PeopleTab: View {
    @Environment(AppModel.self) private var app
    let people: [LivePerson]
    var present: (HubSheet) -> Void
    var focus: (CLLocationCoordinate2D) -> Void

    var body: some View {
        if !app.hasFamily {
            VStack(alignment: .leading, spacing: 8) {
                Label("See your family here", systemImage: "person.2.fill").font(.rounded(14, .bold))
                Text("Your vehicles, drives, pets, items and places work on this phone by itself. Invite your family to see each other on the map.")
                    .font(.rounded(12))
                    .foregroundStyle(.secondary)
                Button("Open Settings") { present(.groupSettings) }
                    .buttonStyle(.pill(.brand))
                    .padding(.top, 4)
            }
            .card()
        }
        ForEach(people) { person in
            Button {
                focus(person.coordinate)
                present(.person(person))
            } label: {
                PersonListRow(person: person, inTrouble: app.safety.urgent.contains { $0.userId == person.id })
            }
            .buttonStyle(.plain)
        }
        if app.hasFamily {
            HubAddRow(title: "Add a person", symbol: "person.badge.plus") { present(.addPerson) }
        }
    }

    private func statusLine(_ person: LivePerson) -> String {
        if let note = person.privacyNote { return note }
        let live = Date().timeIntervalSince(person.timestamp) < MapLabel.liveWindow
        if live, let speed = person.speedKmh, speed >= 5 { return "Driving · \(Format.speed(kmh: speed))" }
        if let place = person.atPlace { return "At \(place) · updated \(Format.ago(person.timestamp))" }
        return "Updated \(Format.ago(person.timestamp))"
    }
}

private struct PetsTab: View {
    @Environment(AppModel.self) private var app
    var present: (HubSheet) -> Void

    var body: some View {
        ForEach(app.pets) { pet in
            Button { present(.pet(pet)) } label: {
                HubRow(title: pet.name, subtitle: petLine(pet), badge: pet.isLost ? "LOST" : nil) {
                    PetAvatar(pet: pet, size: 43)
                }
            }
            .buttonStyle(.plain)
        }
        HubAddRow(title: "Add a pet", symbol: "pawprint.fill") { present(.addPet) }
        Text("Keep their details, daily walks and meals with reminders, and tell your family fast if they get out.")
            .font(.rounded(11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
    }

    private func petLine(_ pet: Pet) -> String {
        if let since = pet.lostSince { return "Missing since \(since.formatted(date: .omitted, time: .shortened))" }
        let parts = [pet.breed, pet.color].filter { !$0.isEmpty }
        return parts.isEmpty ? pet.kind.capitalized : parts.joined(separator: " · ")
    }
}

private struct ItemsTab: View {
    @Environment(AppModel.self) private var app
    var present: (HubSheet) -> Void
    var focus: (CLLocationCoordinate2D) -> Void

    var body: some View {
        ForEach(app.items) { item in
            Button {
                if let spot = item.coordinate { focus(spot) }
                present(.item(item))
            } label: {
                HubRow(title: item.name, subtitle: itemLine(item)) {
                    GTIcon(name: "item-\(item.icon)", symbol: item.symbol, size: 22)
                        .foregroundStyle(.white)
                        .frame(width: 43, height: 43)
                        .background(Color.brandDeep.gradient, in: Circle())
                }
            }
            .buttonStyle(.plain)
        }
        HubAddRow(title: "Add an item", symbol: "key.fill") { present(.addItem) }
        Text("Keys, bags and bikes: use a GPS tracker or a Bluetooth key finder, or just mark where you left them.")
            .font(.rounded(11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
    }

    private func itemLine(_ item: TrackedItem) -> String {
        guard let seen = item.seenAt else { return "No location yet" }
        var line = "Seen \(Format.ago(seen))"
        if let battery = item.batteryPct { line += " · \(Int(battery))% battery" }
        return line
    }
}

private struct PlacesTab: View {
    @Environment(AppModel.self) private var app
    let suggestions: [PlaceSuggestion]
    var present: (HubSheet) -> Void
    var focus: (CLLocationCoordinate2D) -> Void
    @AppStorage("map.placeSuggestions") private var showSuggestions = true

    var body: some View {
        if app.hasFamily {
            ForEach(app.places) { place in
                Button {
                    focus(place.coordinate)
                    present(.editPlace(place))
                } label: {
                    HubRow(title: place.name, subtitle: line(place)) {
                        Image(systemName: placeSymbol(place.name))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 43, height: 43)
                            .background(Color.brand.gradient, in: Circle())
                    }
                }
                .buttonStyle(.plain)
            }
            HubAddRow(title: "Add a place", symbol: "mappin.and.ellipse") {
                let here = CLLocationManager().location?.coordinate
                present(.newPlace(Place(id: 0, name: "", latitude: here?.latitude ?? 0, longitude: here?.longitude ?? 0, radiusM: 150, notify: true)))
            }
            Text("Tip: press and hold anywhere on the map to drop a pin and save it.")
                .font(.rounded(11))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
            if showSuggestions && !suggestions.isEmpty {
                Text("Suggested places")
                    .font(.rounded(16, .bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                ForEach(suggestions) { suggestion in
                    Button {
                        focus(suggestion.coordinate)
                        present(.newPlace(Place(id: 0, name: "", latitude: suggestion.latitude, longitude: suggestion.longitude, radiusM: 150, notify: true)))
                    } label: {
                        HubRow(title: "A spot your family visits", subtitle: "\(suggestion.names.joined(separator: ", ")) · \(suggestion.days) days lately. Tap to save it.") {
                            Image(systemName: "star.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 43, height: 43)
                                .background(Color.brandSky.gradient, in: Circle())
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Label("Save your first place", systemImage: "mappin.and.ellipse").font(.rounded(14, .bold))
                Text("Places send alerts when someone arrives or leaves. Tap + on the map to add one.")
                    .font(.rounded(12))
                    .foregroundStyle(.secondary)
            }
            .card()
        }
    }

    private func line(_ place: Place) -> String {
        var parts = ["\(Format.distance(km: Double(place.radiusM) / 1000)) around"]
        if !place.notify { parts.append("No alerts") } else if let schedule = place.scheduleText { parts.append(schedule) } else { parts.append("Arrive and leave alerts") }
        return parts.joined(separator: " · ")
    }
}

/// A pet's photo, or its animal symbol on a soft circle.
struct PetAvatar: View {
    let pet: Pet
    var size: CGFloat = 44

    var body: some View {
        ServerImage(path: pet.photoUrl) {
            ZStack {
                Circle().fill(Color.brand.opacity(0.85).gradient)
                GTIcon(name: "pet-\(pet.kind)", symbol: pet.symbol, size: size * 0.45, template: true)
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(pet.isLost ? Color.red : .white, lineWidth: pet.isLost ? 3 : 2))
    }
}


/// One person in the list: their photo in a ring, what they're doing, where,
/// battery, and a status tag.
struct PersonListRow: View {
    let person: LivePerson
    var inTrouble = false

    private var live: Bool { Date().timeIntervalSince(person.timestamp) < MapLabel.liveWindow }
    private var driving: Bool { live && (person.speedKmh ?? 0) >= 5 }

    var body: some View {
        HStack(spacing: 10) {
            PersonAvatar(driver: person.driver, size: 41)
                .padding(4)
                .overlay(Circle().stroke(ringColor, lineWidth: 3))
            VStack(alignment: .leading, spacing: 3) {
                Text(person.driver.name).font(.rounded(15, .bold)).lineLimit(1)
                HStack(spacing: 5) {
                    Image(systemName: driving ? "car.fill" : person.atPlace != nil ? "mappin" : "location.fill")
                        .font(.system(size: 10, weight: .bold))
                    Text(statusLine).font(.rounded(12, .semibold)).lineLimit(1)
                }
                .foregroundStyle(inTrouble ? Color.red : driving ? Color.brand : Color.brandDeep)
                Text(detailLine).font(.rounded(11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 6) {
                if let battery = person.batteryPct {
                    HStack(spacing: 4) {
                        Image(systemName: battery < 20 ? "battery.25percent" : battery < 60 ? "battery.50percent" : "battery.75percent")
                            .foregroundStyle(battery < 20 ? Color.red : .secondary)
                        Text("\(Int(battery))%").font(.rounded(11, .semibold))
                    }
                }
                Text(tag)
                    .font(.rounded(10, .semibold))
                    .foregroundStyle(inTrouble ? Color.red : Color.brandDeep)
                    .padding(.horizontal, 9).frame(height: 24)
                    .background((inTrouble ? Color.red : Color.brand).opacity(0.13), in: Capsule())
            }
            Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
        }
        .padding(11)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
        .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
        .contentShape(Rectangle())
    }

    private var ringColor: Color {
        if inTrouble { return .red }
        return Color(hex: person.driver.markerColor) ?? (driving ? Color.brand : Color.brandDeep)
    }

    private var statusLine: String {
        if inTrouble { return "Needs help" }
        if let note = person.privacyNote { return note }
        if driving { return "Driving • \(Format.speed(kmh: person.speedKmh ?? 0))" }
        if let place = person.atPlace { return "At \(place)" }
        return live ? "Here now" : "Last seen"
    }

    private var detailLine: String {
        if driving { return "Updated just now" }
        return "Updated \(Format.ago(person.timestamp))"
    }

    private var tag: String {
        if inTrouble { return "SOS" }
        if driving { return "Driving" }
        return "Safe"
    }
}


/// Where the top of the panel's list is, to tell when it's scrolled to the top.
private struct PanelScrollTop: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
