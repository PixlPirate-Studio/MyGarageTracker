import SwiftUI

/// First screen: start your family, or try the demo.
struct WelcomeView: View {
    @Environment(AppModel.self) private var app
    @State private var showConnect = false
    @State private var showStart = false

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
                    Feature(symbol: "person.3.fill", text: "See your family on one map, with arrival alerts and SOS")
                    Feature(symbol: "lock.shield.fill", text: "No ads, no tracking. Your data is never sold or shared.")
                }
                .padding(.horizontal, 32)
                Spacer()
                VStack(spacing: 12) {
                    Button {
                        showStart = true
                    } label: {
                        Text("Get started")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button("Try the demo") { app.startDemo() }
                        .font(.subheadline.weight(.semibold))
                        .padding(.top, 4)
                    Text("Got an invite? Just tap the link you were sent.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Use my own server") { showConnect = true }
                        .font(.footnote)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
            }
            .navigationDestination(isPresented: $showConnect) { ConnectView() }
            .sheet(isPresented: $showStart) { StartFamilyView().presentationDetents([.medium, .large]) }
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

/// "Get started": your name and your family's group.
struct StartFamilyView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var group = "Family"
    @State private var working = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Your name", text: $name)
                        .textContentType(.name)
                        .focused($focused)
                } header: {
                    Text("What's your name?")
                } footer: {
                    Text("This is what your family sees next to you on the map.")
                }
                Section {
                    TextField("Group name", text: $group)
                } header: {
                    Text("Name your group")
                } footer: {
                    Text("You can invite people next, or later from the map. Make more groups any time, like Work or Friends.")
                }
            }
            .navigationTitle("Get started")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Next") {
                        working = true
                        app.cloud.myName = name.trimmingCharacters(in: .whitespaces)
                        app.startOnPhone()
                        let groupName = group
                        let yourName = name
                        Task { try? await app.startFamily(named: groupName, yourName: yourName) }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || working)
                }
            }
            .onAppear { focused = true }
        }
    }
}
