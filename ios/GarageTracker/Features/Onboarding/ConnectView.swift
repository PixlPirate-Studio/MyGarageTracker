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
    @FocusState private var focus: Field?

    private enum Field { case address, username, password }

    var body: some View {
        Form {
            switch step {
            case .address:
                Section {
                    TextField("garage.example.com", text: $address)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .address)
                        .submitLabel(.go)
                        .onSubmit { Task { await checkAddress() } }
                } header: {
                    Text("Your server's address")
                } footer: {
                    Text("The address you open GarageTracker at in a web browser. It needs to be reachable from this phone, at home and away (for example through a Cloudflare tunnel).")
                }

                Section {
                    Button {
                        Task { await checkAddress() }
                    } label: {
                        HStack {
                            Text("Next")
                            Spacer()
                            if busy { ProgressView() }
                        }
                    }
                    .disabled(busy || address.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                Section {
                    Button {
                        scanning = true
                    } label: {
                        Label("Scan the code from the website", systemImage: "qrcode.viewfinder")
                    }
                    .disabled(!QRScannerView.isAvailable)
                } footer: {
                    Text("On the website, open My driver profile and tap Connect the app.")
                }

            case .signIn:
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

            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.brandDeep)
                }
            }
        }
        .navigationTitle("Connect")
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
            VStack(spacing: 20) {
                Image(systemName: "qrcode")
                    .font(.system(size: 56))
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
            .padding(.horizontal, 24)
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
