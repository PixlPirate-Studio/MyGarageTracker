import CoreLocation
import PhotosUI
import SwiftUI

/// Settings, laid out like other family-locator apps: the group you're in at
/// the top, then settings for that group, then settings for everything.
struct SettingsScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// The group you're looking at on the map, if any.
    var group: CircleInfo? = nil
    var changed: () async -> Void = {}
    @State private var groups: [CircleInfo] = []
    @State private var picked: CircleInfo?
    @State private var members: [FamilyMember] = []
    @State private var addingPerson = false
    @State private var confirmSignOut = false

    static let privacyURL = URL(string: "https://github.com/PixlPirate-Studio/MyGarageTracker/blob/main/docs/app-store/privacy-policy.md")!
    static let sourceURL = URL(string: "https://github.com/PixlPirate-Studio/MyGarageTracker")!

    private var current: CircleInfo? { picked ?? group ?? groups.first }

    var body: some View {
        NavigationStack {
            List {
                groupHeader

                Section {
                    if let current {
                        row("person.3.fill", "Members & permissions", "Who's in \(current.name), who sees what, remove people", tint: .blue) {
                            GroupManageView(group: current) { await reload() }
                        }
                    }
                    row("mappin.and.ellipse", "Saved places", "Home, work, school and your own spots", tint: .indigo) { FamilyScreen() }
                    row("bell.badge.fill", "Notifications", "Arrivals, departures, driving and who gets yours", tint: .orange) { MyNotificationsView(group: current) }
                } header: {
                    sectionTitle("Your group")
                }

                Section {
                    row("person.crop.circle.fill", "Account & profile", "Your name, photo and map marker", tint: Color.brand) { AccountSettingsView() }
                    row("location.fill", "Location sharing", "Pause, battery saver, guest links", tint: .cyan) { LocationSharingView() }
                    row("map.fill", "Map style & appearance", "Light and dark map, app look, suggestions", tint: .green) { MapAppearanceView() }
                } header: {
                    sectionTitle("You")
                }

                Section {
                    row("sos", "SOS & crash detection", "Who gets your SOS, crash alerts, emergency contacts", tint: .red) { SafetySettingsView() }
                    row("lock.shield.fill", "Privacy & data", "Our promise, who looked, erase this phone", tint: .teal) { PrivacySecurityView() }
                } header: {
                    sectionTitle("Safety & privacy")
                }

                Section {
                    row("car.fill", "Driving & vehicles", "Your usual vehicle, garage features, units", tint: Color.navy) { DrivingSettingsView() }
                } header: {
                    sectionTitle("Garage & driving")
                }

                Section {
                    row("server.rack", "Your own server", "Website and smart home (optional)", tint: .gray) { OwnServerView() }
                    row("info.circle.fill", "About", "Version, source code, credits", tint: .gray) { AboutSettingsView() }
                } header: {
                    sectionTitle("More")
                }

                Section {
                    VStack(spacing: 12) {
                        Text("Version \(Self.version) • Private family sharing • Free & open")
                            .font(.rounded(11)).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button(app.isDemo ? "Leave the demo" : "Sign out") { confirmSignOut = true }
                            .font(.rounded(12, .semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 15).frame(height: 30)
                            .background(Color.chip, in: Capsule())
                            .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
            }
            .settingsLook()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $addingPerson) { AddPersonFlow() }
            .task { await reload() }
            .confirmationDialog(
                app.isDemo ? "Leave the demo?" : "Sign out?",
                isPresented: $confirmSignOut,
                titleVisibility: .visible
            ) {
                Button(app.isDemo ? "Leave the demo" : "Sign out", role: .destructive) {
                    dismiss()
                    Task { await app.signOut() }
                }
            } message: {
                Text(app.isDemo ? "You can set up your own family next." : "This phone stops sharing its location with your groups. Your garage on this phone stays.")
            }
        }
    }

    /// The group at the top: who's in it, an invite button, and a switcher.
    @ViewBuilder private var groupHeader: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    AvatarStack(drivers: shownMembers.map(\.asDriver), size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        if groups.count > 1 {
                            Menu {
                                ForEach(groups) { g in Button(g.name) { picked = g } }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(current?.name ?? "Your family").font(.system(size: 18, weight: .semibold))
                                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                                }
                                .foregroundStyle(.primary)
                            }
                        } else {
                            Text(current?.name ?? "Your family").font(.system(size: 18, weight: .semibold))
                        }
                        Text("\(shownMembers.count) \(shownMembers.count == 1 ? "member" : "members") • Active now")
                            .font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Button { addingPerson = true } label: {
                        Label("Invite", systemImage: "plus")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14).frame(height: 36)
                            .background(Color.brand, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Toggle(isOn: Binding(
                    get: { sharingOn },
                    set: { on in
                        if !app.isDemo { app.tracking.setEnabled(on) }
                        Task { try? await app.setSharing(on) }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(sharingOn ? "Sharing my location" : "Location sharing is paused")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(sharingOn ? Color.primary : Color.red)
                        Text(sharingOn ? "Your group can see where you are" : "Your group sees where you were last")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                .tint(Color.brand)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background((sharingOn ? Color.brand : Color.red).opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .padding(.vertical, 8)
            .listRowBackground(
                LinearGradient(colors: [Color.brand.opacity(0.1), Color.card], startPoint: .topLeading, endPoint: .bottomTrailing)
            )
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased()).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
    }

    /// The same switch as in Location sharing.
    private var sharingOn: Bool {
        app.isDemo ? (app.profile?.shareLocation ?? true) : (app.tracking.isEnabled && (app.profile?.shareLocation ?? true))
    }

    private var shownMembers: [FamilyMember] {
        guard let current else { return members }
        let ids = Set(current.members.map(\.userId))
        return members.filter { ids.contains($0.userId) }
    }

    private func row<Destination: View>(_ symbol: String, _ title: String, _ subtitle: String, tint: Color = Color.brand,
                                        @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            SettingsRow(symbol: symbol, title: title, subtitle: subtitle, tint: tint, chevron: false)
        }
    }

    private func reload() async {
        groups = await app.circles()
        if let p = picked { picked = groups.first { $0.id == p.id } }
        members = (try? await app.members()) ?? []
        await changed()
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}

/// One settings row: an icon on a soft tile, a title and a short description.
struct SettingsRow: View {
    let symbol: String
    let title: String
    var subtitle: String? = nil
    var tint: Color = Color.brand
    var chevron = true

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16)).foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
                }
            }
            Spacer(minLength: 0)
            if chevron {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Account

struct AccountSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var name = ""
    @State private var saving = false
    @State private var saved = false
    @State private var error: String?
    @FocusState private var editing: Bool

    private var changed: Bool {
        let clean = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return !clean.isEmpty && clean != app.profile?.name
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    if let profile = app.profile {
                        PersonAvatar(
                            driver: Driver(userId: profile.userId, name: profile.name, avatarUrl: profile.avatarUrl, markerColor: nil, seenAt: nil),
                            size: 84
                        )
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("YOUR NAME").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            Image(systemName: "pencil").foregroundStyle(.secondary)
                            TextField("Your name", text: $name)
                                .font(.system(size: 18, weight: .semibold))
                                .textContentType(.name)
                                .submitLabel(.done)
                                .focused($editing)
                                .onSubmit { Task { await save() } }
                            if saving { ProgressView() }
                            else if saved { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                        }
                        .formBox()
                        Text("This is the name your family sees on the map and in alerts.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                        if changed {
                            Button { Task { await save() } } label: {
                                Text("Save name").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity).frame(height: 44)
                                    .background(Color.navy, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        if let error { Text(error).font(.system(size: 13)).foregroundStyle(.red) }
                    }
                    if app.isDemo {
                        Text("Demo: made-up people and places").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            MyLookSection()
        }
        .settingsLook()
        .navigationTitle("Account & profile")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { name = app.profile?.name ?? "" }
    }

    private func save() async {
        guard changed else { editing = false; return }
        saving = true
        error = nil
        defer { saving = false }
        do {
            try await app.setName(name)
            editing = false
            withAnimation { saved = true }
            try? await Task.sleep(for: .seconds(2))
            withAnimation { saved = false }
        } catch {
            self.error = errorText(error)
        }
    }
}

// MARK: - Location sharing

struct LocationSharingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var error: String?

    var body: some View {
        let tracking = app.tracking
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { app.isDemo ? (app.profile?.shareLocation ?? true) : (tracking.isEnabled && (app.profile?.shareLocation ?? true)) },
                    set: { on in
                        if !app.isDemo { tracking.setEnabled(on) }
                        Task { do { try await app.setSharing(on) } catch { self.error = errorText(error) } }
                    }
                )) {
                    Label("Share my location", systemImage: "location.fill")
                }
                .tint(Color.brand)
                if tracking.isEnabled {
                    Toggle(isOn: Binding(get: { tracking.batterySaver }, set: { tracking.setBatterySaver($0) })) {
                        Label("Battery saver", systemImage: "battery.75percent")
                    }
                    .tint(Color.brand)
                    if let sent = tracking.lastSent {
                        LabeledContent("Last updated", value: Format.ago(sent))
                    }
                    if tracking.authorization == .denied || tracking.authorization == .restricted
                        || tracking.authorization == .authorizedWhenInUse {
                        Button("Allow \"Always\" in iPhone Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    }
                }
            } footer: {
                Text("The people in your groups see where you are. Nobody else does: no company, no ads, no data brokers. Battery saver updates about every 500 m and uses very little battery.")
            }

            Section {
                NavigationLink {
                    PrivacyScreen()
                } label: {
                    Label("Pause, show area only, guest links", systemImage: "hand.raised.fill")
                }
            } footer: {
                Text("Take a break from sharing, show only your town, or send a guest a link that stops working on its own.")
            }
            if let error {
                Section { Text(error).foregroundStyle(.red) }
            }
        }
        .settingsLook()
        .navigationTitle("Location sharing")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Driving and vehicles

struct DrivingSettingsView: View {
    @Environment(AppModel.self) private var app
    @AppStorage(AppMode.garageKey) private var garageOn = true
    @AppStorage("drive.speedingKmh") private var speedingKmh = 128.75
    private var speedingChoices: [Double] {
        let values: [Double] = Units.miles ? [55, 60, 65, 70, 75, 80, 85, 90].map { $0 * Units.kmPerMile } : [90, 100, 110, 120, 130, 140]
        // Use the saved value itself for its row, so the picker shows it picked.
        let snapped = values.map { abs($0 - speedingKmh) < 0.5 ? speedingKmh : $0 }
        return snapped.contains(speedingKmh) ? snapped : (snapped + [speedingKmh]).sorted()
    }
    @AppStorage(Units.distanceKey) private var distanceUnit = "auto"
    @AppStorage(Units.volumeKey) private var volumeUnit = "auto"
    @AppStorage(Units.temperatureKey) private var temperatureUnit = "auto"
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Picker("Use it for", selection: $garageOn) {
                    Text("Family and vehicles").tag(true)
                    Text("Family only").tag(false)
                }
                .pickerStyle(.segmented)
            } header: {
                Text("What you use GarageTracker for")
            } footer: {
                Text(garageOn
                    ? "The family map and safety, plus your garage, fill-ups, service and drives."
                    : "Just the family map, driving and safety. The Garage tab and vehicles on the map are hidden. Nothing is deleted.")
            }
            if !app.vehicles.isEmpty {
                Section {
                    Picker("This phone also moves", selection: Binding(
                        get: { app.trackerVin ?? "" },
                        set: { vin in Task { do { try await app.setTrackerVehicle(vin.isEmpty ? nil : vin) } catch { self.error = errorText(error) } } }
                    )) {
                        Text("No vehicle").tag("")
                        ForEach(app.vehicles) { vehicle in
                            Text(vehicle.title).tag(vehicle.vin)
                        }
                    }
                } footer: {
                    Text("The vehicle you usually drive follows your phone only while you're driving, so it stays parked where you left it.")
                }
            }
            Section {
                NavigationLink {
                    SafetySettingsView()
                } label: {
                    Label("Crash detection", systemImage: "car.side.rear.and.collision.and.car.side.front")
                }
            }
            Section {
                ForEach(FeatureFlag.allCases.filter { garageOn || ![.mileageLog, .driveCost, .recalls].contains($0) }) { flag in
                    FeatureToggle(flag: flag)
                }
            } header: {
                Text("Features")
            } footer: {
                Text("Turn off anything you don't use.")
            }
            Section {
                Picker("Speeding alert", selection: $speedingKmh) {
                    ForEach(speedingChoices, id: \.self) { kmh in
                        Text(Format.speed(kmh: kmh)).tag(kmh)
                    }
                }
            } header: {
                Text("Speeding")
            } footer: {
                Text("Driving over the posted speed limit always counts. Going faster than this anywhere counts as speeding too, and shows in Driving Insights and alerts.")
            }
            Section {
                Picker("Distance & speed", selection: $distanceUnit) {
                    Text("Automatic (\(Locale.current.measurementSystem != .metric ? "miles" : "km"))").tag("auto")
                    Text("Miles, mph").tag("mi")
                    Text("Kilometers, km/h").tag("km")
                }
                Picker("Fuel", selection: $volumeUnit) {
                    Text("Automatic (\(Locale.current.measurementSystem == .us ? "gallons" : "liters"))").tag("auto")
                    Text("Gallons").tag("gal")
                    Text("Liters").tag("L")
                }
                Picker("Temperature", selection: $temperatureUnit) {
                    Text("Automatic (\(Locale.current.measurementSystem != .metric ? "°F" : "°C"))").tag("auto")
                    Text("Fahrenheit (°F)").tag("F")
                    Text("Celsius (°C)").tag("C")
                }
            } header: {
                Text("Units")
            } footer: {
                Text("Fuel economy shows as \(Units.miles && Units.gallons ? "MPG" : Units.miles ? "MPG (UK)" : "L/100 km"). Automatic follows your iPhone's region.")
            }
            if let error {
                Section { Text(error).foregroundStyle(.red) }
            }
        }
        .settingsLook()
        .navigationTitle("Driving and vehicles")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Map and appearance

struct MapAppearanceView: View {
    @AppStorage("appearance") private var appearance = "light"
    @AppStorage(MapDayNight.modeKey) private var mapMode = "sun"
    @AppStorage(MapDayNight.lightFromKey) private var lightFrom = 7 * 60
    @AppStorage(MapDayNight.darkFromKey) private var darkFrom = 19 * 60
    @AppStorage("map.placeSuggestions") private var placeSuggestions = true

    var body: some View {
        Form {
            Section {
                Picker("Map", selection: $mapMode) {
                    ForEach(MapDayNight.options) { Text($0.title).tag($0.id) }
                }
                if mapMode == "times" {
                    DatePicker("Light from", selection: minutes($lightFrom), displayedComponents: .hourAndMinute)
                    DatePicker("Dark from", selection: minutes($darkFrom), displayedComponents: .hourAndMinute)
                }
            } header: {
                Text("Light and dark map")
            } footer: {
                Text(mapMode == "sun"
                    ? "The map is light during the day and dark after sunset where you are."
                    : "Choose when the map turns light and dark.")
            }
            Section {
                Picker("App", selection: $appearance) {
                    Text("Match iPhone").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .pickerStyle(.segmented)
            } header: {
                Text("App")
            }
            Section {
                Toggle("Place suggestions", isOn: $placeSuggestions).tint(Color.brand)
            } footer: {
                Text("Stars on spots your family visits often, so you can save them as places.")
            }
        }
        .settingsLook()
        .navigationTitle("Map and appearance")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func minutes(_ value: Binding<Int>) -> Binding<Date> {
        Binding(
            get: { Calendar.current.startOfDay(for: .now).addingTimeInterval(TimeInterval(value.wrappedValue * 60)) },
            set: {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                value.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }
}

// MARK: - Privacy and security

struct PrivacySecurityView: View {
    @Environment(AppModel.self) private var app
    @State private var confirmErase = false

    var body: some View {
        Form {
            Section {
                NavigationLink { PrivacyPromiseView() } label: { Label("Our privacy promise", systemImage: "lock.shield.fill") }
                NavigationLink { WhoLookedView() } label: { Label("Who looked at my location", systemImage: "eye.fill") }
                Link(destination: SettingsScreen.privacyURL) { Label("Privacy policy", systemImage: "doc.text.fill") }
            }
            Section {
                Button("Erase everything on this phone", role: .destructive) { confirmErase = true }
            } footer: {
                Text("Deletes all GarageTracker data on this phone and signs you out.")
            }
        }
        .settingsLook()
        .navigationTitle("Privacy and security")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Erase everything on this phone?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Erase everything", role: .destructive) { Task { await app.eraseEverything() } }
        } message: {
            Text("Your vehicles, service and fuel records, trips, emergency contacts, map icon and settings are deleted from this phone. This can't be undone.")
        }
    }
}

// MARK: - Your own server (optional)

struct OwnServerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var confirmForget = false
    @State private var forgetting = false

    static let installURL = URL(string: "https://github.com/PixlPirate-Studio/MyGarageTracker#1-run-the-server")!
    static let unraidURL = URL(string: "https://github.com/PixlPirate-Studio/MyGarageTracker#unraid")!

    private struct Benefit: Identifiable {
        let symbol: String
        let title: String
        let detail: String
        var id: String { title }
    }

    private let benefits: [Benefit] = [
        Benefit(symbol: "clock.arrow.circlepath", title: "Your full history, forever",
                detail: "Your phone keeps the last 30 days of driving. A server keeps every drive, stop and timeline for as long as you like, so you can look back months or years."),
        Benefit(symbol: "desktopcomputer", title: "A website for the whole family",
                detail: "See the live map, timelines, garage, service history, receipts and documents in any web browser, on a computer, tablet or a phone without the app."),
        Benefit(symbol: "externaldrive.fill.badge.checkmark", title: "Your own backup",
                detail: "A copy of your vehicles, service records, photos, receipts and documents lives on your own hardware, not just on your phone or in iCloud."),
        Benefit(symbol: "house.fill", title: "Smart home and alerts",
                detail: "Send arrivals, departures, SOS and low-battery alerts to Home Assistant, Homebridge, ntfy, Pushover, Gotify and more."),
        Benefit(symbol: "sensor.tag.radiowaves.forward.fill", title: "GPS trackers, too",
                detail: "Add vehicles or people without an iPhone using a GPS tracker or the free Traccar Client app."),
        Benefit(symbol: "exclamationmark.triangle.fill", title: "SOS on the web",
                detail: "When someone sends an SOS, it shows on the website as well as on everyone's phones."),
        Benefit(symbol: "lock.shield.fill", title: "Private by design",
                detail: "It runs on your computer, NAS or home server. Nothing goes to us, there's no account with us, and it's free and open source."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(spacing: 8) {
                    Image(systemName: "server.rack")
                        .font(.system(size: 30, weight: .semibold)).foregroundStyle(Color.brand)
                        .frame(width: 70, height: 70)
                        .background(Color.brand.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    Text(app.isConnected ? "Your server is connected" : "Run your own GarageTracker server")
                        .font(.system(size: 24, weight: .bold)).multilineTextAlignment(.center)
                    Text("Optional. The app works fully without one: your family shares through iCloud. A server adds more on top.")
                        .font(.system(size: 15)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)

                if let host = app.serverURL?.host, app.isConnected {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Connected to").font(.system(size: 12)).foregroundStyle(.secondary)
                            Text(host).font(.system(size: 16, weight: .semibold))
                        }
                        Spacer()
                        if let url = app.serverURL {
                            Button("Open website") { openURL(url) }.font(.system(size: 14, weight: .semibold))
                        }
                    }
                    .formCard()
                    Button { confirmForget = true } label: {
                        Label(forgetting ? "Disconnecting…" : "Disconnect this server", systemImage: "xmark.circle")
                            .font(.system(size: 16, weight: .semibold)).foregroundStyle(.red)
                            .frame(maxWidth: .infinity).frame(height: 48)
                            .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(forgetting)
                    .confirmationDialog("Disconnect from \(host)?", isPresented: $confirmForget, titleVisibility: .visible) {
                        Button("Disconnect", role: .destructive) {
                            Task {
                                forgetting = true
                                await app.forgetServer()
                                forgetting = false
                            }
                        }
                    } message: {
                        Text("This phone stops using your server and goes back to sharing with your family through iCloud. You stay signed in to the app, and your server keeps its own copy of everything.")
                    }
                } else {
                    VStack(spacing: 10) {
                        NavigationLink { ConnectView() } label: {
                            HStack {
                                Text("Connect my server").font(.system(size: 17, weight: .semibold))
                                Spacer()
                                Image(systemName: "chevron.right")
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18).frame(height: 52)
                            .background(Color.navy, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        Text("Type its address or scan the QR code on its website.").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    .formCard()
                }

                VStack(alignment: .leading, spacing: 14) {
                    Label("WHAT A SERVER ADDS", systemImage: "bolt.fill")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                    ForEach(benefits) { b in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: b.symbol)
                                .font(.system(size: 17)).foregroundStyle(Color.brand)
                                .frame(width: 34, height: 34)
                                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(b.title).font(.system(size: 16, weight: .semibold))
                                Text(b.detail).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .formCard()

                VStack(alignment: .leading, spacing: 10) {
                    Label("GET THE SERVER", systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                    Text("It runs in Docker on almost anything: a home server, a NAS like Unraid or Synology, a Raspberry Pi or a spare computer. Setup takes about 10 minutes.")
                        .font(.system(size: 14))
                    linkRow("Download GarageTracker Server", "Install guide (Docker Compose or Docker run)", "shippingbox.fill", Self.installURL)
                    linkRow("Unraid", "Install from the Unraid template", "square.stack.3d.up.fill", Self.unraidURL)
                    linkRow("Source code", "Free and open source on GitHub", "chevron.left.forwardslash.chevron.right", SettingsScreen.sourceURL)
                }
                .formCard()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(Color.hubBackground)
        .navigationTitle("Your own server")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func linkRow(_ title: String, _ detail: String, _ symbol: String, _ url: URL) -> some View {
        Button { openURL(url) } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(Color.brand).frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.primary)
                    Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            }
            .padding(12)
            .background(Color.brand.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - About

struct AboutSettingsView: View {
    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: SettingsScreen.version)
                Link(destination: SettingsScreen.sourceURL) {
                    Label("Source code", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                NavigationLink { CreditsView() } label: { Label("Open-source credits", systemImage: "heart.fill") }
            }
        }
        .settingsLook()
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CreditsView: View {
    var body: some View {
        List {
            Section {
                Text("GarageTracker's server is built on MyGarage by homelabforge (MIT License), with live tracking ideas from Traccar (Apache License 2.0). Thank you to both projects.")
            }
            Section("Vehicle lookups") {
                Text("VIN details come from the U.S. National Highway Traffic Safety Administration's free vPIC service.")
            }
            Section("Maps") {
                Text("Maps in this app are Apple Maps. The website uses OpenFreeMap and OpenStreetMap data (© OpenStreetMap contributors).")
            }
        }
        .navigationTitle("Credits")
    }
}

/// The plain-English promise shown in Settings > About.
struct PrivacyPromiseView: View {
    private let promises: [(String, String)] = [
        ("nosign", "No ads, ever."),
        ("eye.slash", "No tracking, analytics or data collection of any kind."),
        ("hand.raised", "Your locations, drives and records are never sold, shared or looked at. Only you and the people you share with can see them."),
        ("person.crop.circle.badge.xmark", "No account with us and no subscription. Every feature is free."),
        ("chevron.left.forwardslash.chevron.right", "Open source, so anyone can check that these promises are kept."),
    ]

    var body: some View {
        List {
            Section {
                ForEach(promises, id: \.1) { symbol, text in
                    Label {
                        Text(text)
                    } icon: {
                        Image(systemName: symbol).foregroundStyle(.tint)
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("GarageTracker is a safe alternative to family-locator apps that make money from your location.")
                    .textCase(nil)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 6)
            }
        }
        .navigationTitle("Privacy promise")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct FeatureToggle: View {
    let flag: FeatureFlag
    @AppStorage private var on: Bool

    init(flag: FeatureFlag) {
        self.flag = flag
        _on = AppStorage(wrappedValue: true, flag.key)
    }

    var body: some View {
        Toggle(isOn: $on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(flag.title)
                Text(flag.detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
