import CoreLocation
import PhotosUI
import SwiftUI

/// Every setting in one place, opened from the cog on the map: you, your
/// family and group, safety, and the app.
struct SettingsScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// The group you're looking at on the map, if any.
    var group: CircleInfo? = nil
    var changed: () async -> Void = {}
    @Environment(\.openURL) private var openURL
    @State private var error: String?
    @State private var confirmSignOut = false
    @State private var confirmErase = false
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage(AppMode.garageKey) private var garageOn = true

    static let privacyURL = URL(string: "https://github.com/PixlPirate-Studio/MyGarageTracker/blob/main/docs/app-store/privacy-policy.md")!
    static let sourceURL = URL(string: "https://github.com/PixlPirate-Studio/MyGarageTracker")!

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Appearance", selection: $appearance) {
                        Label("Match iPhone", systemImage: "iphone").tag("system")
                        Label("Light", systemImage: "sun.max.fill").tag("light")
                        Label("Dark", systemImage: "moon.fill").tag("dark")
                    }
                    .pickerStyle(.segmented)
                    .labelStyle(.titleOnly)
                } header: {
                    Text("Appearance")
                }
                Section {
                    Picker("Use it for", selection: $garageOn) {
                        Text("Family and vehicles").tag(true)
                        Text("Family locations only").tag(false)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("What you use GarageTracker for")
                } footer: {
                    Text(garageOn
                        ? "Everything: the family map and safety, plus your garage, fill-ups, service and drives."
                        : "Just the family map, driving and safety, like Life360. The Garage tab and vehicles on the map are hidden. Nothing is deleted; switch back any time.")
                }
                if app.isConnected || app.isDemo {
                    accountSection
                    locationSection
                } else {
                    serverSection
                }
                MyLookSection()
                if app.isConnected || app.isDemo {
                    FamilySettingsSections(group: group, changed: changed)
                }
                Section {
                    NavigationLink {
                        SafetySettingsView()
                    } label: {
                        Label("SOS and crash detection", systemImage: "sos")
                    }
                } footer: {
                    Text("Practice an SOS, crash detection while driving, and the emergency contacts you can text from an SOS. The SOS button is on the map.")
                }
                featuresSection
                phoneSection
                aboutSection
                eraseSection

                if app.isConnected || app.isDemo {
                    Section {
                        Button(app.isDemo ? "Leave the demo" : "Disconnect from the family server", role: .destructive) {
                            confirmSignOut = true
                        }
                    }
                }
            }
            .settingsLook()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .alert("Something went wrong", isPresented: errorShown) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
            .confirmationDialog(
                app.isDemo ? "Leave the demo?" : "Disconnect from your family server?",
                isPresented: $confirmSignOut,
                titleVisibility: .visible
            ) {
                Button(app.isDemo ? "Leave the demo" : "Disconnect", role: .destructive) {
                    Task { await app.signOut() }
                }
            } message: {
                Text(app.isDemo ? "You can set up your own garage next." : "This phone stops sharing its location with your family. Your garage on this phone stays.")
            }
            .confirmationDialog(
                "Erase everything on this phone?",
                isPresented: $confirmErase,
                titleVisibility: .visible
            ) {
                Button("Erase everything", role: .destructive) {
                    Task { await app.eraseEverything() }
                }
            } message: {
                Text("Your vehicles, service and fuel records, trips, emergency contacts, map icon and settings are deleted from this phone. This can't be undone.")
            }
        }
    }

    private var errorShown: Binding<Bool> {
        Binding(get: { error != nil }, set: { if !$0 { error = nil } })
    }

    // MARK: - Not connected

    @ViewBuilder private var serverSection: some View {
        Section {
            NavigationLink {
                ConnectView()
            } label: {
                Label("Connect a family server", systemImage: "server.rack")
            }
        } header: {
            Text("Family")
        } footer: {
            Text("Everything else works without one. A GarageTracker server (free, runs at home) lets your family see each other on the map, get arrive and leave alerts, and use the website. iCloud family sharing, with no server, is coming in a later version.")
        }
    }

    // MARK: - Features

    @ViewBuilder private var featuresSection: some View {
        Section {
            ForEach(FeatureFlag.allCases.filter { garageOn || ![.mileageLog, .driveCost, .recalls].contains($0) }) { flag in
                FeatureToggle(flag: flag)
            }
        } header: {
            Text("Features")
        } footer: {
            Text("Turn off anything you don't use. These are for this phone only; family-wide options are under Map > Family.")
        }
    }

    // MARK: - Erase

    @ViewBuilder private var eraseSection: some View {
        Section {
            Button("Erase everything on this phone", role: .destructive) {
                confirmErase = true
            }
        } footer: {
            Text("Deletes all GarageTracker data on this phone and disconnects from a family server. To delete your account on a family server, ask whoever runs it, or use its website.")
        }
    }

    // MARK: - This phone

    @ViewBuilder private var phoneSection: some View {
        Section {
            Button {
                Notifier.askPermission()
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            } label: {
                Label("Notifications", systemImage: "bell.badge")
            }
            LabeledContent("Units", value: Units.miles ? (Units.gallons ? "Miles, gallons" : "Miles, liters") : "Kilometers, liters")
        } header: {
            Text("This phone")
        } footer: {
            Text("Reminders, low fuel and check-engine alerts come as notifications. Units follow your iPhone's region.")
        }
    }

    // MARK: - Account

    @ViewBuilder private var accountSection: some View {
        Section {
            HStack(spacing: 14) {
                if let profile = app.profile {
                    PersonAvatar(
                        driver: Driver(userId: profile.userId, name: profile.name, avatarUrl: profile.avatarUrl, markerColor: nil, seenAt: nil),
                        size: 54
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.name).font(.headline)
                        Text(app.isDemo ? "Demo mode: made-up data" : (app.serverURL?.host ?? ""))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ProgressView()
                }
            }
            .padding(.vertical, 4)

            if let url = app.webURL("/profile") {
                Button {
                    openURL(url)
                } label: {
                    Label("Change photo, name and map marker", systemImage: "person.crop.circle")
                }
            }
        } footer: {
            if app.isDemo {
                Text("Nothing in the demo is real or sent anywhere.")
            }
        }
    }

    // MARK: - Location

    @ViewBuilder private var locationSection: some View {
        let tracking = app.tracking
        Section {
            NavigationLink {
                PrivacyScreen()
            } label: {
                Label("Pause, area only, guest links", systemImage: "hand.raised")
            }
            Toggle("Show my location to family", isOn: Binding(
                get: { app.profile?.shareLocation ?? true },
                set: { on in Task { do { try await app.setSharing(on) } catch { self.error = message(error) } } }
            ))

            Toggle("Send this phone's location", isOn: Binding(
                get: { tracking.isEnabled },
                set: { tracking.setEnabled($0) }
            ))
            .disabled(app.isDemo || !tracking.isConfigured)

            if tracking.isEnabled {
                LabeledContent("Status") {
                    Text(tracking.statusText).multilineTextAlignment(.trailing)
                }
                if let sent = tracking.lastSent {
                    LabeledContent("Last sent", value: Format.ago(sent))
                }
                if tracking.queued > 0 {
                    LabeledContent("Waiting to send", value: "\(tracking.queued)")
                }
                if tracking.authorization == .denied || tracking.authorization == .restricted
                    || tracking.authorization == .authorizedWhenInUse {
                    Button("Open iPhone Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
                Toggle("Battery saver", isOn: Binding(
                    get: { tracking.batterySaver },
                    set: { tracking.setBatterySaver($0) }
                ))
            }
        } header: {
            Text("Location")
        } footer: {
            Text("Your location only ever goes to your own server. Battery saver sends fewer updates (about every 500 m), which uses very little battery.")
        }

        if !app.vehicles.isEmpty {
            Section {
                Picker("This phone also moves", selection: Binding(
                    get: { app.trackerVin ?? "" },
                    set: { vin in Task { do { try await app.setTrackerVehicle(vin.isEmpty ? nil : vin) } catch { self.error = message(error) } } }
                )) {
                    Text("No vehicle").tag("")
                    ForEach(app.vehicles) { vehicle in
                        Text(vehicle.title).tag(vehicle.vin)
                    }
                }
                .disabled(!app.isDemo && !tracking.isConfigured)
            } footer: {
                Text("Pick the vehicle you usually drive. It follows this phone only while you're driving (above about 10 mph), so it stays parked where you left it when you walk away.")
            }
        }
    }

    // MARK: - About

    @ViewBuilder private var aboutSection: some View {
        Section("About") {
            LabeledContent("Version", value: Self.version)
            NavigationLink {
                PrivacyPromiseView()
            } label: {
                Label("Our privacy promise", systemImage: "lock.shield")
            }
            Link(destination: Self.privacyURL) {
                Label("Privacy policy", systemImage: "hand.raised")
            }
            Link(destination: Self.sourceURL) {
                Label("Source code and server setup", systemImage: "chevron.left.forwardslash.chevron.right")
            }
            NavigationLink {
                CreditsView()
            } label: {
                Label("Open-source credits", systemImage: "heart")
            }
        }
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    private func message(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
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
        ("hand.raised", "Your locations, drives and records are never sold, shared or looked at. They stay on your phone and your own family server, so nobody else can see them."),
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
