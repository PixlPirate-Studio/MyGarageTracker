import SwiftUI
import Vision
import VisionKit

/// Type your server's address and sign in, or scan the QR code from the website.
struct ConnectView: View {
    @Environment(\.dismiss) private var dismissConnect
    @Environment(AppModel.self) private var app

    private enum Step { case address, signIn }

    @State private var step: Step = .address
    @State private var address = UserDefaults.standard.string(forKey: "server.lastTyped") ?? ""
    @State private var server: URL?
    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @State private var scanning = false
    @State private var useCode = false
    @State private var code = ""
    @FocusState private var focus: Field?

    private enum Field { case address, username, password }

    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            if step == .address { addressPage } else { signInForm }
        }
        .navigationTitle("Connect Server")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { focus = step == .address ? .address : .username }
        .sheet(isPresented: $scanning) {
            QRScannerView { text in
                scanning = false
                if let url = URL(string: text), let link = AppModel.parsePairLink(url) {
                    Task { await pair(link) }
                } else {
                    error = "That QR code isn't a GarageTracker sign-in code."
                }
            }
            .ignoresSafeArea()
        }
    }

    private var addressPage: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 8) {
                    Image(systemName: "server.rack")
                        .font(.system(size: 28, weight: .semibold)).foregroundStyle(Color.brand)
                        .frame(width: 66, height: 66)
                        .background(Color.brand.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    Text("Connect Your Server").font(.system(size: 26, weight: .bold))
                    Text("Keep your full history and get the family website.")
                        .font(.system(size: 15)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(.top, 6)

                VStack(alignment: .leading, spacing: 10) {
                    Text("SERVER ADDRESS").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Image(systemName: "globe").foregroundStyle(.secondary)
                        TextField("garage.example.com", text: $address)
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .address)
                            .submitLabel(.go)
                            .onSubmit { Task { await checkAddress() } }
                        if !address.isEmpty {
                            Button { address = "" } label: { Image(systemName: "xmark").foregroundStyle(.secondary) }
                                .buttonStyle(.plain)
                        }
                    }
                    .font(.system(size: 17))
                    .padding(.horizontal, 14).frame(height: 50)
                    .overlay(Capsule().stroke(Color.primary.opacity(0.15), lineWidth: 1))
                    Text("The address you open GarageTracker at in a web browser. It needs to be reachable from this phone at home and away, for example through a Cloudflare tunnel or Tailscale.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    Button { Task { await checkAddress() } } label: {
                        HStack {
                            Spacer()
                            if busy { ProgressView().tint(.white) } else { Text("Connect").font(.system(size: 17, weight: .semibold)) }
                            Spacer()
                        }
                        .foregroundStyle(.white)
                        .frame(height: 50)
                        .background(Color.navy.opacity(address.trimmingCharacters(in: .whitespaces).isEmpty ? 0.4 : 1), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(busy || address.trimmingCharacters(in: .whitespaces).isEmpty)
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill").font(.system(size: 13)).foregroundStyle(.red)
                    }
                    HStack {
                        Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1)
                        Text("OR").font(.system(size: 12)).foregroundStyle(.secondary)
                        Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1)
                    }
                    Button { scanning = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "qrcode.viewfinder").font(.system(size: 20)).foregroundStyle(Color.brand)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Scan the QR code from the website").font(.system(size: 15, weight: .semibold)).foregroundStyle(.primary)
                                Text("On the website, open My driver profile and tap Connect the app.").font(.system(size: 12)).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(12)
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.15), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(!QRScannerView.isAvailable)
                }
                .formCard()

                VStack(alignment: .leading, spacing: 12) {
                    Label("WHY RUN A SERVER?", systemImage: "bolt.fill").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                    reason("clock.arrow.circlepath", "Full driving & trip history", "Keep every drive beyond the 30 days on your phone.")
                    reason("desktopcomputer", "Family website", "Live map, timelines, garage and documents in any browser.")
                    reason("externaldrive.fill.badge.checkmark", "Your own backup", "Service records, receipts and documents on your own hardware.")
                    reason("house.fill", "Smart home alerts", "Home Assistant, Homebridge, ntfy, Pushover and more.")
                    NavigationLink { OwnServerView() } label: {
                        Text("More about running a server").font(.system(size: 14, weight: .semibold))
                    }
                }
                .formCard()

                Button { openURL(OwnServerView.installURL) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle")
                        Text("Don't have a server yet? Download GarageTracker Server").multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(Color.brand)
                    .padding(14)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(Color.hubBackground)
    }

    private func reason(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(Color.brand).frame(width: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 15, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
    }

    private var signInForm: some View {
        Form {
            switch step {
            case .address:
                EmptyView()
            case .signIn:
                Section {
                    Picker("Sign in with", selection: $useCode.animation()) {
                        Text("Username & password").tag(false)
                        Text("Code from website").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                if useCode {
                    Section {
                        LabeledContent("Server", value: server?.host ?? "")
                        TextField("Code", text: $code)
                            .font(.system(size: 22, weight: .semibold, design: .monospaced))
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .submitLabel(.go)
                            .onSubmit { Task { await signInWithCode() } }
                    } header: {
                        Text("Code from the website")
                    } footer: {
                        Text("On the website, open My driver profile and tap Connect the app. Type the code shown under the QR code. It works once, for a few minutes.")
                    }
                    Section {
                        Button {
                            Task { await signInWithCode() }
                        } label: {
                            HStack {
                                Text("Connect")
                                Spacer()
                                if busy { ProgressView() }
                            }
                        }
                        .disabled(busy || code.trimmingCharacters(in: .whitespaces).isEmpty)
                        Button("Scan the QR code instead") { scanning = true }
                            .disabled(!QRScannerView.isAvailable)
                        Button("Use a different server") {
                            step = .address
                            error = nil
                        }
                    }
                } else {
                Section {
                    LabeledContent("Server", value: server?.host ?? "")
                    TextField("Username", text: $username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .username)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .focused($focus, equals: .password)
                        .submitLabel(.go)
                        .onSubmit { Task { await signIn() } }
                } header: {
                    Text("Sign in")
                } footer: {
                    Text("The same username and password as the website. Your password isn't kept on this phone.")
                }

                Section {
                    Button {
                        Task { await signIn() }
                    } label: {
                        HStack {
                            Text("Sign in")
                            Spacer()
                            if busy { ProgressView() }
                        }
                    }
                    .disabled(busy || username.isEmpty || password.isEmpty)

                    Button("Use a different server") {
                        step = .address
                        error = nil
                    }
                }
                }
            }

            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.brandDeep)
                }
            }
        }
    }

    private func checkAddress() async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            let url = try await app.check(serverText: address)
            UserDefaults.standard.set(address, forKey: "server.lastTyped")
            server = url
            step = .signIn
            focus = .username
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func pair(_ link: AppModel.PairLink) async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await app.pair(link)
            dismissConnect()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func signInWithCode() async {
        guard let server else { return }
        let clean = code.filter { !$0.isWhitespace && $0 != "-" }
        guard !clean.isEmpty else { return }
        await pair(AppModel.PairLink(server: server, code: clean))
    }

    private func signIn() async {
        guard let server else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await app.signIn(server: server, username: username, password: password)
            password = ""
            dismissConnect()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

/// Asked when a sign-in QR code or link opens the app.
struct PairConfirmView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let link: AppModel.PairLink
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 15) {
                Image(systemName: "qrcode")
                    .font(.system(size: 46))
                    .foregroundStyle(Color.brand)
                    .padding(.top, 32)
                Text("Sign in to your server?")
                    .font(.title2.bold())
                Text(link.server.host ?? link.server.absoluteString)
                    .font(.headline)
                    .foregroundStyle(.secondary)
                if app.isConnected {
                    Text("This phone will switch from the server it's signed in to now.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.brandDeep)
                        .multilineTextAlignment(.center)
                }
                Spacer()
                Button {
                    Task { await pair() }
                } label: {
                    HStack {
                        if busy { ProgressView().tint(.white) }
                        Text("Sign in").font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(busy)
                Button("Cancel") { dismiss() }
                    .padding(.bottom)
            }
            .padding(.horizontal, 20)
        }
        .presentationDetents([.medium])
    }

    private func pair() async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            if app.isConnected || app.isDemo { await app.signOut() }
            try await app.pair(link)
            app.pendingPair = nil
            dismiss()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

/// The camera, looking for a QR code (VisionKit's scanner).
struct QRScannerView: UIViewControllerRepresentable {
    let onFound: (String) -> Void

    @MainActor static var isAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {
        if !controller.isScanning { try? controller.startScanning() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onFound: onFound) }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onFound: (String) -> Void
        private var done = false

        init(onFound: @escaping (String) -> Void) { self.onFound = onFound }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in addedItems {
                if case let .barcode(code) = item, let text = code.payloadStringValue {
                    done = true
                    dataScanner.stopScanning()
                    onFound(text)
                    return
                }
            }
        }
    }
}
