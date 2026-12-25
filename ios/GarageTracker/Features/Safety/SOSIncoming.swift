import CoreLocation
import MapKit
import SwiftUI

/// What family sees when someone sends an SOS (or may have crashed): the whole
/// screen, an alarm sound, where they are on a map with the address, their
/// note (battery, etc.), and big buttons: directions, "I'm on my way" and
/// call 911. Closing it keeps the red banner on the map until they're safe.
struct SOSIncomingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    let event: SafetyEvent
    /// A practice look at this screen: nothing is sent.
    var preview = false
    @State private var address: String?
    @State private var onMyWaySent = false
    @State private var problem: String?

    private var first: String { event.name.split(separator: " ").first.map(String.init) ?? event.name }
    private var isCrash: Bool { event.kind == "crash" }
    private var spot: CLLocationCoordinate2D? {
        guard let lat = event.latitude, let lon = event.longitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 10) {
                    if preview {
                        Text("PREVIEW · this is what your family would see")
                            .font(.rounded(12, .heavy)).tracking(0.5)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(.white.opacity(0.25), in: Capsule())
                            .padding(.top, 20)
                    }
                    PersonAvatar(driver: Driver(userId: event.userId, name: event.name, avatarUrl: event.avatarUrl, markerColor: nil, seenAt: nil), size: 96, ring: .white)
                    Text(isCrash ? "\(first) may have been in a crash" : "\(first) needs help")
                        .font(.sentient(32, .bold))
                        .multilineTextAlignment(.center)
                    TimelineView(.periodic(from: .now, by: 30)) { _ in
                        Text("\(isCrash ? "Possible crash" : "SOS") sent \(Format.ago(event.createdAt))")
                            .font(.rounded(16, .semibold)).opacity(0.85)
                    }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.top, 30)
                .padding(.bottom, 26)
                .background(Color.red.gradient)

                VStack(alignment: .leading, spacing: 14) {
                    if let spot {
                        Map(initialPosition: .region(MKCoordinateRegion(center: spot, latitudinalMeters: 700, longitudinalMeters: 700))) {
                            Annotation(first, coordinate: spot) {
                                ZStack {
                                    Circle().fill(Color.red.opacity(0.25)).frame(width: 60, height: 60)
                                    PersonAvatar(driver: Driver(userId: event.userId, name: event.name, avatarUrl: event.avatarUrl, markerColor: nil, seenAt: nil), size: 40, ring: .red)
                                }
                                .environment(app)
                            }
                        }
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .allowsHitTesting(false)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        if let address {
                            Label(address, systemImage: "mappin.and.ellipse").font(.rounded(17, .bold))
                        } else if spot == nil {
                            Label("Their location didn't come through", systemImage: "location.slash").font(.rounded(16, .bold)).foregroundStyle(Color.important)
                        }
                        if !event.message.isEmpty {
                            Text(event.message).font(.rounded(15)).foregroundStyle(.secondary)
                        }
                    }

                    if let spot {
                        DirectionsButton(spot: spot, name: event.name) {
                            bigButton("Get directions", "arrow.triangle.turn.up.right.diamond.fill", fill: Color.brand, text: .white)
                        }
                    }
                    Button {
                        if preview { onMyWaySent = true; return }
                        Task {
                            do {
                                try await app.sendNudge("on_my_way", to: event.userId)
                                onMyWaySent = true
                            } catch { problem = errorText(error) }
                        }
                    } label: {
                        bigButton(onMyWaySent ? "\(first) can see you're coming" : "I'm on my way",
                                  onMyWaySent ? "checkmark.circle.fill" : "car.fill",
                                  fill: Color.brandDeep, text: .white)
                    }
                    .disabled(onMyWaySent)
                    Button {
                        if preview { problem = "Preview: this would call 911."; return }
                        if let url = URL(string: "tel://911") { openURL(url) }
                    } label: {
                        bigButton("Call 911", "phone.fill", fill: Color.red, text: .white)
                    }
                    Text("Can't reach \(first)? Call 911 and tell them the address above.")
                        .font(.rounded(13)).foregroundStyle(.secondary)
                    if let problem {
                        Text(problem).font(.rounded(14, .semibold)).foregroundStyle(Color.important)
                    }
                    Button {
                        if preview { dismiss() } else { app.safety.closeIncoming() }
                    } label: {
                        Text("Close").font(.rounded(17, .bold)).foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(Color.chip, in: Capsule())
                    }
                    Text("The red alert stays on the map until \(first) says they're safe.")
                        .font(.rounded(13)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Color.hubBackground)
        .fontDesign(.rounded)
        .interactiveDismissDisabled()
        .task {
            if preview {
                // A short buzz, like the real alarm would start.
                PhoneRinger.shared.start(seconds: 3)
            }
            guard let lat = event.latitude, let lon = event.longitude else { return }
            address = await SafetyCenter.addressLine(for: CLLocation(latitude: lat, longitude: lon))
        }
    }

    private func bigButton(_ title: String, _ symbol: String, fill: Color, text: Color) -> some View {
        Label(title, systemImage: symbol)
            .font(.rounded(18, .bold))
            .foregroundStyle(text)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(fill, in: Capsule())
    }
}
