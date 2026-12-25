import SwiftData
import UIKit
import SwiftUI

@main
struct GarageTrackerApp: App {
    @State private var app = AppModel()
    /// "system", "light" or "dark" (Settings > Appearance).
    @AppStorage("appearance") private var appearance = "system"
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() { AppFonts.register() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
                .onOpenURL { url in app.open(url) }
                .task { app.start() }
                // Long-press menu on the app icon.
                .onReceive(NotificationCenter.default.publisher(for: QuickActions.picked)) { _ in
                    if app.phase == .ready, let url = QuickActions.take() { app.open(url) }
                }
                .onChange(of: app.phase, initial: true) { _, phase in
                    if phase == .ready, let url = QuickActions.take() { app.open(url) }
                    if phase != .starting, let invite = CloudInvites.pending {
                        CloudInvites.pending = nil
                        app.acceptInvite(invite)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: CloudInvites.accepted)) { _ in
                    if app.phase != .starting, let invite = CloudInvites.pending {
                        CloudInvites.pending = nil
                        app.acceptInvite(invite)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: CloudInvites.familyChanged)) { _ in
                    guard app.phase == .ready else { return }
                    Task {
                        await app.refresh()
                        await ActivityNotifier.check(app)
                    }
                }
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
            guard app.phase == .ready, scenePhase == .active, app.hasFamily else { return }
            while !Task.isCancelled {
                await app.refresh()
                await ActivityNotifier.check(app)
                WidgetWriter.update(app)
                try? await Task.sleep(for: .seconds(app.isDemo ? 3 : 15))
            }
        }
        // Keep the widgets current, with or without a server.
        .onChange(of: scenePhase) { _, phase in
            if app.phase == .ready, phase != .active { WidgetWriter.update(app) }
        }
        .task(id: refreshKey) {
            if app.phase == .ready { WidgetWriter.update(app) }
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
        // Someone in the family sent an SOS: full screen, over everything.
        .fullScreenCover(item: Binding(get: { app.safety.incomingSOS }, set: { if $0 == nil { app.safety.closeIncoming() } })) { event in
            SOSIncomingView(event: event).environment(app)
        }
        // "Jared is safe": their SOS was cancelled.
        .overlay(alignment: .top) {
            if let who = app.safety.safeNow {
                Label("\(who) is safe. Their SOS was cancelled.", systemImage: "checkmark.shield.fill")
                    .font(.rounded(16, .bold))
                    .foregroundStyle(.white)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.brand.gradient, in: RoundedRectangle(cornerRadius: 20))
                    .padding(.horizontal)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task {
                        try? await Task.sleep(for: .seconds(6))
                        withAnimation { app.safety.safeNow = nil }
                    }
                    .onTapGesture { withAnimation { app.safety.safeNow = nil } }
            }
        }
        .animation(.spring(duration: 0.4), value: app.safety.safeNow)
        // Someone is ringing this phone to find it.
        .overlay(alignment: .top) {
            if let who = app.safety.ringingFrom {
                Button {
                    PhoneRinger.shared.stop()
                    app.safety.ringingFrom = nil
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "speaker.wave.3.fill").font(.title2).symbolEffect(.variableColor.iterative)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(who) is ringing your phone").font(.rounded(17, .bold))
                            Text("Tap to stop").font(.rounded(14))
                        }
                        Spacer()
                    }
                    .foregroundStyle(.white)
                    .padding(16)
                    .background(Color.brand.gradient, in: RoundedRectangle(cornerRadius: 20))
                    .padding(.horizontal)
                }
                .buttonStyle(.plain)
            }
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
    /// Off: "family locations only" (like Life360), no Garage or Drive.
    @AppStorage(AppMode.garageKey) private var garageOn = true

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.selectedTab) {
            MapScreen()
                .tabItem { Label { Text("Map") } icon: { TabIcon(name: "tab-map", symbol: "map.fill") } }
                .tag(AppModel.Tab.map)
            if garageOn {
                GarageScreen()
                    .tabItem { Label { Text("Garage") } icon: { TabIcon(name: "tab-garage", symbol: "car.2.fill") } }
                    .tag(AppModel.Tab.garage)
            }
            DriveScreen()
                .tabItem { Label { Text("Drive") } icon: { TabIcon(name: "tab-drive", symbol: "gauge.with.dots.needle.67percent") } }
                .tag(AppModel.Tab.drive)
        }
        .fontDesign(.rounded)
        .onChange(of: garageOn, initial: true) { _, on in
            if !on, app.selectedTab == .garage { app.selectedTab = .map }
        }
        .task {
            // Bluetooth key finders: "left behind" alerts.
            TagManager.shared.onLeftBehind = { itemId in
                guard let item = app.items.first(where: { $0.id == itemId }) else { return }
                Notifier.now(id: "left-\(itemId)-\(Int(Date().timeIntervalSince1970))", title: "Left something behind?", body: "\(item.name) is out of range. We saved where you were.")
                Task {
                    if let spot = await app.safety.currentLocation() {
                        try? await app.markItem(item, at: spot.coordinate)
                    }
                }
            }
            // Only switch Bluetooth on at launch if a tag is linked.
            guard !TagManager.shared.links.isEmpty else { return }
            await app.loadPetsAndItems()
            TagManager.shared.start()
        }
    }
}

/// What the app is used for: family locations and vehicles, or only
/// family locations (like Life360). Settings > What you use it for.
enum AppMode {
    static let garageKey = "mode.garage"
    static var garageOn: Bool { UserDefaults.standard.object(forKey: garageKey) as? Bool ?? true }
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
        .background(Color.brand.gradient, in: RoundedRectangle(cornerRadius: 18))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        .padding(.horizontal)
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}


/// A tab bar icon: your own picture if you've added one, otherwise the symbol.
struct TabIcon: View {
    let name: String
    let symbol: String

    var body: some View {
        if let image = UIImage(named: name) {
            Image(uiImage: image.resized(to: CGSize(width: 28, height: 28)))
        } else {
            Image(systemName: symbol)
        }
    }
}

extension UIImage {
    func resized(to size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { _ in draw(in: CGRect(origin: .zero, size: size)) }
            .withRenderingMode(.alwaysTemplate)
    }
}
