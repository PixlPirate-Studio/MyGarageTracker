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
                    Text("Your family's vehicles and locations, on your own server. Free, private, no subscriptions.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                VStack(alignment: .leading, spacing: 14) {
                    Feature(symbol: "map.fill", text: "Live map of everyone and every vehicle")
                    Feature(symbol: "wrench.and.screwdriver.fill", text: "Service, fuel and reminders for each vehicle")
                    Feature(symbol: "bell.badge.fill", text: "Arrive and leave alerts for places like Home")
                    Feature(symbol: "lock.shield.fill", text: "Everything stays on a server you run")
                }
                .padding(.horizontal, 32)
                Spacer()
                VStack(spacing: 12) {
                    Button {
                        showConnect = true
                    } label: {
                        Text("Connect to my server")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button("Try the demo") { app.startDemo() }
                        .font(.headline)
                        .controlSize(.large)

                    Link("How to set up your own server", destination: URL(string: "https://github.com/PixlPirate-Studio/MyGarageTracker#readme")!)
                        .font(.footnote)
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
