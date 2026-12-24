import SwiftData
import SwiftUI

@main
struct GarageTrackerApp: App {
    @State private var app = AppModel()
    /// "system", "light" or "dark" (Settings > Appearance).
    @AppStorage("appearance") private var appearance = "system"

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
                .onOpenURL { url in app.open(url) }
                .task { app.start() }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch app.phase {
            case .starting:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color("LaunchBackground"))
            case .welcome:
                WelcomeView()
            case .ready:
                MainTabs()
                    .modelContainer(app.store)
                    .id(app.isDemo)
            }
        }
        // Keep the map and garage fresh while the app is on screen.
        .task(id: refreshKey) {
            guard app.phase == .ready, scenePhase == .active, app.isConnected || app.isDemo else { return }
            while !Task.isCancelled {
                await app.refresh()
                try? await Task.sleep(for: .seconds(app.isDemo ? 3 : 15))
            }
        }
        // Weekly recall check for the phone's own vehicles (not in the demo).
        .task(id: refreshKey) {
            guard app.phase == .ready, scenePhase == .active, !app.isDemo else { return }
            let cars = (try? app.localStore.mainContext.fetch(FetchDescriptor<Car>())) ?? []
            await Recalls.checkDue(cars)
        }
        // "Connected to ..." after connecting to a family server.
        .overlay(alignment: .top) {
            if let message = app.connectedMessage {
                ConnectedBanner(message: message)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task {
                        try? await Task.sleep(for: .seconds(4))
                        withAnimation { app.connectedMessage = nil }
                    }
                    .onTapGesture { withAnimation { app.connectedMessage = nil } }
            }
        }
        .animation(.spring(duration: 0.4), value: app.connectedMessage)
        .sensoryFeedback(.success, trigger: app.connectedMessage) { _, new in new != nil }
        // A possible crash: ask "Are you OK?" over everything.
        .fullScreenCover(isPresented: crashBinding) {
            CrashAlertView()
        }
        // A sign-in QR code scanned with the iPhone camera.
        .sheet(item: pairBinding) { link in
            PairConfirmView(link: link)
        }
    }

    private var crashBinding: Binding<Bool> {
        Binding(get: { app.safety.crashAt != nil }, set: { if !$0 { app.safety.cancelCrash() } })
    }

    private var refreshKey: String { "\(app.phase)-\(scenePhase)-\(app.isDemo)" }

    private var pairBinding: Binding<AppModel.PairLink?> {
        Binding(get: { app.pendingPair }, set: { app.pendingPair = $0 })
    }
}

extension AppModel.PairLink: Identifiable {
    var id: String { server.absoluteString + code }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        TabView {
            MapScreen()
                .tabItem { Label("Map", systemImage: "map.fill") }
            GarageScreen()
                .tabItem { Label("Garage", systemImage: "car.2.fill") }
            DriveScreen()
                .tabItem { Label("Drive", systemImage: "gauge.with.dots.needle.67percent") }
            SafetyScreen()
                .tabItem { Label("Safety", systemImage: "sos") }
            SettingsScreen()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
        }
    }
}

/// A green "Connected" card that drops in at the top for a few seconds.
struct ConnectedBanner: View {
    let message: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 2) {
                Text("Connected")
                    .font(.headline)
                    .foregroundStyle(.white)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(.green.gradient, in: RoundedRectangle(cornerRadius: 18))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        .padding(.horizontal)
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}
