import SwiftUI

/// First screen: connect to your own server, or try the demo.
struct WelcomeView: View {
    @Environment(AppModel.self) private var app
    @State private var showConnect = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                Spacer()
                Image("AppIconImage")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 112, height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
                    .accessibilityHidden(true)
                VStack(spacing: 10) {
                    Text("GarageTracker")
                        .font(.largeTitle.bold())
                    Text("Every vehicle's care, your drives, and your family on one map. Free, private, no subscriptions.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                VStack(alignment: .leading, spacing: 14) {
                    Feature(symbol: "wrench.and.screwdriver.fill", text: "Service, fuel and reminders for each vehicle")
                    Feature(symbol: "gauge.with.dots.needle.67percent", text: "Live engine data and check-engine codes with an OBD2 dongle")
                    Feature(symbol: "point.topleft.down.to.point.bottomright.curvepath.fill", text: "Every drive recorded, and where you parked")
                    Feature(symbol: "person.3.fill", text: "Optional: share locations with family through your own server")
                    Feature(symbol: "lock.shield.fill", text: "No ads, no tracking. Your data is never sold or shared.")
                }
                .padding(.horizontal, 32)
                Spacer()
                VStack(spacing: 12) {
                    Button {
                        app.startOnPhone()
                    } label: {
                        Text("Get started")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    HStack(spacing: 24) {
                        Button("Try the demo") { app.startDemo() }
                        Button("I have a family server") { showConnect = true }
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.top, 4)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
            }
            .navigationDestination(isPresented: $showConnect) { ConnectView() }
        }
    }
}

private struct Feature: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Color.brand)
                .frame(width: 30)
            Text(text).font(.subheadline)
        }
    }
}
