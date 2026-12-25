import ContactsUI
import MapKit
import MessageUI
import SwiftUI

/// SOS, check-in, crash detection, emergency contacts and the family's alerts.
struct SafetyScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @AppStorage("safety.crashDetection") private var crashDetection = true
    @State private var sentSheet = false
    @State private var sending = false
    @State private var note: String?
    @State private var checkInMessage = ""
    @State private var pickingContact = false
    @State private var texting: String?
    @AppStorage(FeatureFlag.onMyWay.key) private var onMyWayOn = true
    @AppStorage("onMyWay.auto") private var onMyWayAuto = false
    @State private var sendingWay = false
    @State private var sosOpen = false
    @State private var practiceOpen = false
    @State private var previewEvent: SafetyEvent?
    @State private var previewCountdown: Int?

    private var safety: SafetyCenter { app.safety }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    SOSButton(sending: sending) { sosOpen = true }
                    .listRowBackground(Color.clear)
                    .frame(maxWidth: .infinity)
                    if let note {
                        Text(note).font(.footnote).foregroundStyle(.secondary)
                    }
                } footer: {
                    Text(app.isConnected
                        ? "Tap to start a 10-second countdown you can slide away. Then your family gets an alert with your location, and you can text your emergency contacts or call 911."
                        : "Tap to start a 10-second countdown, then text your emergency contacts your location or call 911. With a family server, your family gets an alert too.")
                }

                // Try it out safely: nothing here is sent to anyone.
                Section {
                    Button { practiceOpen = true } label: {
                        Label("Practice an SOS (nothing is sent)", systemImage: "figure.run")
                    }
                    Button {
                        Task { await showPreview() }
                    } label: {
                        HStack {
                            Label("See what your family would see", systemImage: "eye")
                            Spacer()
                            if let previewCountdown { Text("in \(previewCountdown)…").foregroundStyle(.secondary) }
                        }
                    }
                    .disabled(previewCountdown != nil)
                } header: {
                    Text("Test it")
                } footer: {
                    Text("The preview opens after a few seconds, like it would pop up on their phone. Lock your screen or switch apps to see the notification too.")
                }

                if let mine = safety.lastSent, mine.resolvedAt == nil {
                    Section {
                        Button("I'm OK: cancel my alert") { Task { await safety.imOK() } }
                            .foregroundStyle(Color.brand)
                    }
                }

                Section {
                    LabeledField("Message", prompt: "Optional, like Home safe", text: $checkInMessage)
                    Button {
                        Task {
                            note = await safety.checkIn(message: checkInMessage) ?? "Checked in."
                            checkInMessage = ""
                        }
                    } label: {
                        Label("Check in", systemImage: "mappin.and.ellipse")
                    }
                    .disabled(!app.isConnected && !app.isDemo)
                } header: {
                    Text("Check in")
                } footer: {
                    Text("Lets your family know you're here, with your location.")
                }

                if onMyWayOn && (app.isConnected || app.isDemo) {
                    Section {
                        Menu {
                            ForEach(app.places) { place in
                                Button(place.name) {
                                    sendingWay = true
                                    Task {
                                        note = await safety.onMyWay(to: place) ?? "Sent: on your way to \(place.name)."
                                        sendingWay = false
                                    }
                                }
                            }
                        } label: {
                            if sendingWay {
                                ProgressView()
                            } else {
                                Label("On my way to...", systemImage: "car.fill")
                            }
                        }
                        .disabled(app.places.isEmpty || sendingWay)
                        Toggle("Tell family when I head home", isOn: $onMyWayAuto)
                    } header: {
                        Text("On my way")
                    } footer: {
                        Text(app.places.isEmpty
                            ? "Add places like Home first (Map > Family)."
                            : "Sends where you're going and when you'll get there. When you start a drive from a saved place like Work, the switch sends \"Left Work, heading to Home, there about 5:42\" by itself.")
                    }
                }

                Section {
                    Toggle("Crash detection", isOn: $crashDetection)
                    Button("Try the crash alert") { app.drive.testCrashAlert() }
                } header: {
                    Text("While driving")
                } footer: {
                    Text("If your phone feels a hard impact while you're driving and the car stops, GarageTracker asks if you're OK. If you don't answer within a minute, your family is alerted with your location. It can't detect every crash and doesn't call 911 for you.")
                }

                Section {
                    ForEach(safety.contacts) { contact in
                        LabeledContent(contact.name, value: contact.phone)
                    }
                    .onDelete { offsets in
                        for i in offsets { safety.removeContact(safety.contacts[i]) }
                    }
                    Button {
                        pickingContact = true
                    } label: {
                        Label("Add an emergency contact", systemImage: "person.crop.circle.badge.plus")
                    }
                } header: {
                    Text("Emergency contacts")
                } footer: {
                    Text("People you can text your location to from an SOS, even without a family server.")
                }

                if !safety.events.isEmpty {
                    Section("Family alerts") {
                        ForEach(safety.events) { event in
                            HStack(spacing: 12) {
                                Image(systemName: event.symbol)
                                    .foregroundStyle(event.isUrgent ? .red : .secondary)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(event.title).font(.subheadline.weight(.semibold))
                                    Text([event.message, Format.ago(event.createdAt)].filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let spot = event.coordinate {
                                    Button {
                                        let item = MKMapItem(placemark: MKPlacemark(coordinate: spot))
                                        item.name = event.name
                                        item.openInMaps()
                                    } label: {
                                        Image(systemName: "map")
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(app.isDemo ? "Safety (demo)" : "Safety")
            .refreshable { await safety.refresh() }
            .sheet(isPresented: $sentSheet) { afterSOS }
            .fullScreenCover(isPresented: $sosOpen) { SOSFlowView().environment(app) }
            .fullScreenCover(isPresented: $practiceOpen) { SOSFlowView(practice: true).environment(app) }
            .fullScreenCover(item: $previewEvent) { event in SOSIncomingView(event: event, preview: true).environment(app) }
            .sheet(isPresented: $pickingContact) {
                ContactPicker { name, phone in safety.addContact(EmergencyContact(name: name, phone: phone)) }
                    .ignoresSafeArea()
            }
            .sheet(item: textingBinding) { text in
                MessageComposer(recipients: safety.contacts.map(\.phone), text: text.value)
                    .ignoresSafeArea()
            }
        }
    }

    private struct TextItem: Identifiable {
        let value: String
        var id: String { value }
    }

    private var textingBinding: Binding<TextItem?> {
        Binding(get: { texting.map(TextItem.init) }, set: { texting = $0?.value })
    }

    /// After a few seconds, show the family's SOS screen about you, with a
    /// notification too (if you've left the app, it shows like the real one).
    private func showPreview() async {
        let spot = await safety.currentLocation()
        let note = await safety.sosNote(at: spot)
        let me = app.profile
        let name = me?.name ?? "You"
        Notifier.now(id: "sos-preview-\(Date().timeIntervalSince1970)", title: "SOS from \(name) (preview)",
                     body: "\(name) needs help now.\(note.isEmpty ? "" : "\n" + note)", after: 4)
        for n in stride(from: 4, through: 1, by: -1) {
            previewCountdown = n
            try? await Task.sleep(for: .seconds(1))
        }
        previewCountdown = nil
        previewEvent = SafetyEvent(
            id: -1, userId: me?.userId ?? 0, name: name, avatarUrl: me?.avatarUrl, kind: "sos",
            latitude: spot?.coordinate.latitude, longitude: spot?.coordinate.longitude,
            message: note, createdAt: Date(), resolvedAt: nil
        )
    }

    private func sendSOS() async {
        sending = true
        defer { sending = false }
        note = await safety.sendSOS()
        sentSheet = true
    }

    @ViewBuilder private var afterSOS: some View {
        NavigationStack {
            List {
                Section {
                    if app.isConnected || app.isDemo {
                        Label(note == nil ? "Your family has been alerted" : "Family alert not sent", systemImage: note == nil ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(note == nil ? Color.brand : Color.brandDeep)
                    }
                    if let note { Text(note).font(.footnote) }
                }
                Section {
                    Button {
                        if let url = URL(string: "tel://911") { openURL(url) }
                    } label: {
                        Label("Call 911", systemImage: "phone.fill").foregroundStyle(.red)
                    }
                    Button {
                        Task {
                            let spot = await safety.currentLocation()
                            texting = await safety.emergencyText(kind: "sos", at: spot)
                        }
                    } label: {
                        Label("Text my emergency contacts", systemImage: "message.fill")
                    }
                    .disabled(safety.contacts.isEmpty || !MFMessageComposeViewController.canSendText())
                }
                if safety.lastSent != nil {
                    Section {
                        Button("I'm OK: cancel the alert") {
                            Task {
                                await safety.imOK()
                                sentSheet = false
                            }
                        }
                    }
                }
            }
            .navigationTitle("SOS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { sentSheet = false } }
        }
    }
}

/// The big red button that opens SOS.
struct SOSButton: View {
    let sending: Bool
    let action: () -> Void
    @State private var holding = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.red.gradient)
                .frame(width: 150, height: 150)
                .shadow(color: .red.opacity(0.4), radius: holding ? 24 : 8)
            Circle()
                .trim(from: 0, to: holding ? 1 : 0)
                .stroke(.white, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 138, height: 138)
                .animation(holding ? .linear(duration: 3) : .easeOut(duration: 0.2), value: holding)
            if sending {
                ProgressView().tint(.white).controlSize(.large)
            } else {
                VStack(spacing: 2) {
                    Text("SOS").font(.system(size: 40, weight: .heavy, design: .rounded))
                    Text("Tap").font(.caption.weight(.semibold))
                }
                .foregroundStyle(.white)
            }
        }
        .padding(.vertical, 12)
        .onTapGesture { action() }
        .accessibilityElement()
        .accessibilityLabel("SOS")
        .accessibilityHint("Opens SOS, with a countdown you can cancel")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}

/// The countdown after a possible crash.
struct CrashAlertView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let started = app.safety.crashAt ?? context.date
            let left = max(0, Int(SafetyCenter.crashWait - context.date.timeIntervalSince(started)))
            VStack(spacing: 24) {
                Spacer()
                Image(systemName: "car.side.rear.and.collision.and.car.side.front")
                    .font(.system(size: 64))
                    .foregroundStyle(.white)
                Text("Were you in a crash?")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
                Text("Your family will be alerted in \(left) seconds.")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Button {
                    app.safety.cancelCrash()
                } label: {
                    Text("I'm OK")
                        .font(.title2.bold())
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))
                        .foregroundStyle(.red)
                }
                Button {
                    Task { await app.safety.crashNeedHelp() }
                } label: {
                    Text("I need help")
                        .font(.title3.bold())
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 16))
                        .foregroundStyle(.white)
                }
                .padding(.bottom, 24)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.red.gradient)
        }
    }
}

/// Pick a person's phone number from Contacts.
struct ContactPicker: UIViewControllerRepresentable {
    let onPick: (String, String) -> Void

    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
        return picker
    }

    func updateUIViewController(_ controller: CNContactPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    @MainActor
    final class Coordinator: NSObject, CNContactPickerDelegate {
        let onPick: (String, String) -> Void
        init(onPick: @escaping (String, String) -> Void) { self.onPick = onPick }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect property: CNContactProperty) {
            guard let number = property.value as? CNPhoneNumber else { return }
            let name = CNContactFormatter.string(from: property.contact, style: .fullName) ?? "Contact"
            onPick(name, number.stringValue)
        }
    }
}

/// The Messages composer, filled in.
struct MessageComposer: UIViewControllerRepresentable {
    let recipients: [String]
    let text: String
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let composer = MFMessageComposeViewController()
        composer.recipients = recipients
        composer.body = text
        composer.messageComposeDelegate = context.coordinator
        return composer
    }

    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: { dismiss() }) }

    @MainActor
    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let dismiss: () -> Void
        init(dismiss: @escaping () -> Void) { self.dismiss = dismiss }

        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            dismiss()
        }
    }
}
