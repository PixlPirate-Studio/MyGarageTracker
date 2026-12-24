import SwiftData
import SwiftUI

@main
struct GarageTrackerApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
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
