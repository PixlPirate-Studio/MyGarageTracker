import CoreLocation
import SwiftUI

struct SettingsScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var error: String?
    @State private var confirmSignOut = false

    static let privacyURL = URL(string: "https://github.com/PixlPirate-Studio/MyGarageTracker/blob/main/docs/app-store/privacy-policy.md")!
    static let sourceURL = URL(string: "https://github.com/PixlPirate-Studio/MyGarageTracker")!

    var body: some View {
        NavigationStack {
            Form {
                if app.isConnected || app.isDemo {
                    accountSection
                    locationSection
                } else {
                    serverSection
                }
                phoneSection
                aboutSection

                if app.isConnected || app.isDemo {
                    Section {
                        Button(app.isDemo ? "Leave the demo" : "Disconnect from the family server", role: .destructive) {
                            confirmSignOut = true
                        }
                    }
                }
            }
            .navigationTitle("Settings")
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

    // MARK: - This phone

    @ViewBuilder private var phoneSection: some View {
        Section {
            Button {
                Notifier.askPermission()
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            } label: {
                Label("Notifications", systemImage: "bell.badge")
            }
            LabeledContent("Units", value: Units.miles ? (Units.gallons ? "Miles, gallons" : "Miles, litres") : "Kilometres, litres")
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
