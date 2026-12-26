import MapKit
import QRCodeGenerator
import SwiftUI
import WatchKit

@main
struct GarageTrackerWatchApp: App {
    @State private var family = WatchFamily()

    var body: some Scene {
        WindowGroup {
            WatchRoot()
                .environment(family)
                .tint(Color.gtBlue)
        }
    }
}

extension Color {
    static let gtBlue = Color(red: 0.30, green: 0.52, blue: 0.90)
    static let gtNavy = Color(red: 0.11, green: 0.17, blue: 0.27)
}

struct WatchRoot: View {
    @Environment(WatchFamily.self) private var family

    var body: some View {
        switch family.phase {
        case .joined: WatchHome()
        default: WatchJoinView()
        }
    }
}

// MARK: - Joining

struct WatchJoinView: View {
    @Environment(WatchFamily.self) private var family

    var body: some View {
        switch family.phase {
        case .showingCode:
            ScrollView {
                VStack(spacing: 8) {
                    QRView(text: family.pairCode)
                        .frame(width: 120, height: 120)
                        .padding(6)
                        .background(.white, in: RoundedRectangle(cornerRadius: 12))
                    Text("On the family iPhone: Add a person › Use an Apple Watch, then scan this.")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    Button("Cancel") { family.phase = .start }
                        .font(.footnote)
                }
            }
            .task { await family.waitForInvite() }
        case .joining:
            VStack(spacing: 10) {
                ProgressView()
                Text("Joining your family…").font(.footnote)
            }
        default:
            ScrollView {
                VStack(spacing: 10) {
                    Image(systemName: "person.3.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(Color.gtBlue)
                        .frame(width: 56, height: 56)
                        .background(Color.gtBlue.opacity(0.18), in: Circle())
                    Text("GarageTracker").font(.headline)
                    Text("Share where you are with your family, right from your wrist.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    if let problem = family.problem {
                        Text(problem).font(.footnote.weight(.semibold)).foregroundStyle(.red).multilineTextAlignment(.center)
                    }
                    Button("Join a family") { family.phase = .showingCode }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }
}

/// A QR code drawn square by square.
struct QRView: View {
    let text: String

    var body: some View {
        Canvas { context, size in
            guard let qr = try? QRCode.encode(text: text, ecl: .medium) else { return }
            let cell = min(size.width, size.height) / CGFloat(qr.size)
            for y in 0..<qr.size {
                for x in 0..<qr.size where qr.getModule(x: x, y: y) {
                    context.fill(Path(CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: cell + 0.3, height: cell + 0.3)), with: .color(.black))
                }
            }
        }
        .accessibilityLabel("Code for the family iPhone to scan")
    }
}

// MARK: - Joined

struct WatchHome: View {
    @Environment(WatchFamily.self) private var family

    var body: some View {
        NavigationStack {
            TabView {
                WatchMapPage()
                WatchPeoplePage()
                WatchSOSPage()
                WatchSettingsPage()
            }
            .tabViewStyle(.verticalPage)
        }
        .task {
            while !Task.isCancelled {
                await family.refresh()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }
}

struct WatchMapPage: View {
    @Environment(WatchFamily.self) private var family
    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $camera) {
            ForEach(family.people) { person in
                Annotation(person.firstName, coordinate: person.coordinate) {
                    WatchAvatar(person: person, size: 26)
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .navigationTitle("Map")
    }
}

struct WatchAvatar: View {
    let person: WatchPerson
    var size: CGFloat = 30

    var body: some View {
        Text(person.initials)
            .font(.system(size: size * 0.38, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(person.isMe ? Color.gtBlue : Color.gtNavy, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .opacity(person.paused ? 0.5 : 1)
    }
}

struct WatchPeoplePage: View {
    @Environment(WatchFamily.self) private var family

    var body: some View {
        List {
            if family.people.isEmpty {
                Text("Your family shows up here once they share where they are.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(family.people) { person in
                NavigationLink {
                    WatchPersonPage(person: person)
                } label: {
                    HStack(spacing: 8) {
                        WatchAvatar(person: person, size: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(person.isMe ? "\(person.firstName) (you)" : person.firstName).font(.headline)
                            Text(person.whereText).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }
            }
        }
        .navigationTitle("People")
    }
}

struct WatchPersonPage: View {
    let person: WatchPerson

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Map(initialPosition: .region(MKCoordinateRegion(center: person.coordinate, latitudinalMeters: 600, longitudinalMeters: 600))) {
                    Annotation(person.firstName, coordinate: person.coordinate) { WatchAvatar(person: person, size: 26) }
                }
                .frame(height: 110)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                Text(person.name).font(.headline)
                Text(person.whereText).font(.footnote).foregroundStyle(.secondary)
                if let battery = person.battery {
                    Label("\(Int(battery))% battery", systemImage: battery < 20 ? "battery.25" : "battery.75")
                        .font(.footnote)
                        .foregroundStyle(battery < 20 ? .red : .secondary)
                }
                Button {
                    let item = MKMapItem(placemark: MKPlacemark(coordinate: person.coordinate))
                    item.name = person.firstName
                    item.openInMaps()
                } label: {
                    Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                }
            }
        }
        .navigationTitle(person.firstName)
    }
}

struct WatchSOSPage: View {
    @Environment(WatchFamily.self) private var family
    @State private var holding = false
    @State private var sending = false
    @State private var result: String?

    var body: some View {
        VStack(spacing: 8) {
            Text("SOS").font(.headline).foregroundStyle(.red)
            Circle()
                .fill(Color.red.gradient)
                .overlay(
                    Text(sending ? "Sending…" : holding ? "Keep holding" : "Hold")
                        .font(.headline)
                        .foregroundStyle(.white)
                )
                .frame(width: 96, height: 96)
                .scaleEffect(holding ? 0.92 : 1)
                .onLongPressGesture(minimumDuration: 2) {
                    send()
                } onPressingChanged: { pressing in
                    withAnimation(.easeInOut(duration: 0.2)) { holding = pressing }
                    if pressing { WKInterfaceDevice.current().play(.start) }
                }
            Text(result ?? "Hold for 2 seconds to alert your family with where you are.")
                .font(.caption2)
                .foregroundStyle(result == nil ? .secondary : .primary)
                .multilineTextAlignment(.center)
        }
        .navigationTitle("SOS")
    }

    private func send() {
        guard !sending else { return }
        sending = true
        Task {
            let ok = await family.sendSOS()
            WKInterfaceDevice.current().play(ok ? .notification : .failure)
            result = ok ? "Your family was alerted." : "Couldn't send. Call 911 if it's an emergency."
            sending = false
        }
    }
}

struct WatchSettingsPage: View {
    @Environment(WatchFamily.self) private var family
    @State private var confirmLeave = false

    var body: some View {
        List {
            Toggle("Share my location", isOn: Binding(
                get: { family.sharing },
                set: { on in
                    family.sharing = on
                    Task { if let spot = await family.location.current() { await family.publish(spot, force: true) } }
                }
            ))
            HStack {
                Text("Name")
                Spacer()
                Text(family.myName).foregroundStyle(.secondary)
            }
            Button("Leave family", role: .destructive) { confirmLeave = true }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Leave your family on this watch?", isPresented: $confirmLeave) {
            Button("Leave", role: .destructive) { Task { await family.leave() } }
        }
    }
}
