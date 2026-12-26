import SwiftUI

/// First screen: start your family, or try the demo.
struct WelcomeView: View {
    @Environment(AppModel.self) private var app
    @State private var showConnect = false
    @State private var showStart = false
    @State private var showCode = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 21) {
                Spacer()
                Image("AppIconImage")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 92, height: 92)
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
                VStack(alignment: .leading, spacing: 10) {
                    Feature(symbol: "wrench.and.screwdriver.fill", text: "Service, fuel and reminders for each vehicle")
                    Feature(symbol: "gauge.with.dots.needle.67percent", text: "Live engine data and check-engine codes with an OBD2 dongle")
                    Feature(symbol: "point.topleft.down.to.point.bottomright.curvepath.fill", text: "Every drive recorded, and where you parked")
                    Feature(symbol: "person.3.fill", text: "See your family on one map, with arrival alerts and SOS")
                    Feature(symbol: "lock.shield.fill", text: "No ads, no tracking. Your data is never sold or shared.")
                }
                .padding(.horizontal, 26)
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
                    Button {
                        showCode = true
                    } label: {
                        Label("Have an invite code?", systemImage: "person.badge.plus")
                            .font(.subheadline.weight(.semibold))
                    }
                    Text("Got an invite link? Just tap it.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Use my own server") { showConnect = true }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
            .navigationDestination(isPresented: $showConnect) { ConnectView() }
            .sheet(isPresented: $showStart) { StartFamilyView().presentationDetents([.medium, .large]) }
            .sheet(isPresented: $showCode) { JoinCodeView().presentationDetents([.medium]) }
        }
    }
}

private struct Feature: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(spacing: 10) {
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

/// Join with the 8-character code someone sent (no server needed).
struct JoinCodeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var working = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 16) {
            Text("Enter your invite code").font(.title2.bold()).padding(.top, 24)
            Text("It's the 8 letters and numbers in the invite you were sent, like ABCD-2345.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            TextField("ABCD-2345", text: $code)
                .font(.system(size: 28, weight: .bold, design: .monospaced))
                .multilineTextAlignment(.center)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused($focused)
                .padding(14)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .onChange(of: code) { _, new in
                    let clean = String(new.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(8))
                    let shown = clean.count > 4 ? clean.prefix(4) + "-" + clean.dropFirst(4) : Substring(clean)
                    if String(shown) != new { code = String(shown) }
                }
            if let error {
                Text(error).font(.footnote.weight(.semibold)).foregroundStyle(.red).multilineTextAlignment(.center)
            }
            Button {
                join()
            } label: {
                Group {
                    if working { ProgressView().tint(.white) } else { Text("Join").font(.headline) }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(code.filter { $0 != "-" }.count != 8 || working)
            Spacer()
        }
        .padding(.horizontal, 22)
        .onAppear { focused = true }
    }

    private func join() {
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                try await app.joinWithCode(code)
                dismiss()
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
