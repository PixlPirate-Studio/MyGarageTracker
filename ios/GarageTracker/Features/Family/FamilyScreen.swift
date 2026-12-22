import CoreImage.CIFilterBuiltins
import MapKit
import SwiftUI

/// Everything about the family in one place: who's in it, inviting people,
/// places with arrive and leave alerts, circles, and family alert settings.
struct FamilyScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var members: [FamilyMember] = []
    @State private var circles: [CircleInfo] = []
    @State private var alerts: FamilyAlertSettings?
    @State private var error: String?
    @State private var showInvite = false
    @State private var invite: Invite?
    @State private var newPlace: Place?
    @State private var newCircle = false
    @State private var newCircleName = ""

    private var hasFamily: Bool { app.isConnected || app.isDemo }

    var body: some View {
        NavigationStack {
            Form {
                if hasFamily {
                    peopleSection
                    placesSection
                    circlesSection
                    if app.isFamilyAdmin, alerts != nil { alertsSection }
                } else {
                    noServerSection
                }
            }
            .navigationTitle("Family")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await load() }
            .refreshable { await load() }
            .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
            .sheet(isPresented: $showInvite) {
                InviteNewView { made in
                    showInvite = false
                    invite = made
                    Task { await load() }
                }
            }
            .sheet(item: $invite) { made in
                InviteCodeView(invite: made)
            }
            .sheet(item: $newPlace) { place in
                PlaceEditView(place: place, isNew: true)
            }
            .alert("New circle", isPresented: $newCircle) {
                TextField("Name", text: $newCircleName)
                Button("Cancel", role: .cancel) { newCircleName = "" }
                Button("Make it") {
                    let name = newCircleName.trimmingCharacters(in: .whitespaces)
                    newCircleName = ""
                    guard !name.isEmpty else { return }
                    Task {
                        do {
                            _ = try await app.saveCircle(id: nil, name: name)
                            await load()
                        } catch { self.error = errorText(error) }
                    }
                }
            } message: {
                Text("Like Family, Friends or Kids. People only see the others in their circles.")
            }
        }
    }

    // MARK: - Sections

    private var noServerSection: some View {
        Section {
            NavigationLink {
                ConnectView()
            } label: {
                Label("Connect a family server", systemImage: "server.rack")
            }
        } header: {
            Text("Share with your family")
        } footer: {
            Text("Right now, family sharing goes through a GarageTracker server (free, runs at home). Sharing through iCloud, with no server, is coming in an update.")
        }
    }

    private var peopleSection: some View {
        Section {
            ForEach(members) { member in
                MemberRow(member: member, canInvite: app.isFamilyAdmin) {
                    Task {
                        do { invite = try await app.invite(userId: member.userId) } catch { self.error = errorText(error) }
                    }
                }
            }
            if app.isFamilyAdmin {
                Button {
                    showInvite = true
                } label: {
                    Label("Invite someone", systemImage: "person.badge.plus")
                }
            }
        } header: {
            Text("People")
        } footer: {
            Text(app.isFamilyAdmin
                ? "They install GarageTracker, then scan the invite's QR code or open its link. No password needed."
                : "Ask whoever runs your family server to invite someone.")
        }
    }

    private var placesSection: some View {
        Section {
            ForEach(app.places) { place in
                NavigationLink {
                    PlaceEditView(place: place, isNew: false)
                } label: {
                    HStack {
                        Image(systemName: placeSymbol(place.name))
                            .foregroundStyle(.tint)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name)
                            Text(place.notify ? "Arrive and leave alerts" : "No alerts")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Button {
                newPlace = Place(id: 0, name: "", latitude: 0, longitude: 0, radiusM: 150, notify: true)
            } label: {
                Label("Add a place", systemImage: "mappin.and.ellipse")
            }
        } header: {
            Text("Places")
        } footer: {
            Text("Home, Work, School... You get an alert when someone arrives or leaves, and the map says \"Sam at Home\".")
        }
    }

    private var circlesSection: some View {
        Section {
            ForEach(circles) { circle in
                NavigationLink {
                    CircleEditView(circle: circle, members: members) { await load() }
                } label: {
                    LabeledContent(circle.name, value: circle.members.count == 1 ? "1 person" : "\(circle.members.count) people")
                }
            }
            Button {
                newCircle = true
            } label: {
                Label("New circle", systemImage: "circle.grid.2x1")
            }
        } header: {
            Text("Circles")
        } footer: {
            Text("Optional. Groups like Family and Friends. Once there's a circle, people only see the others in their circles. Switch between them at the top of the map.")
        }
    }

    @ViewBuilder private var alertsSection: some View {
        if let current = alerts {
            Section {
                Picker("Speed alert", selection: Binding(
                    get: { Int((Units.displaySpeed(kmh: current.speedAlertKmh) / 5).rounded() * 5) },
                    set: { value in
                        var next = current
                        next.speedAlertKmh = value == 0 ? 0 : Units.miles ? Double(value) * Units.kmPerMile : Double(value)
                        saveAlerts(next)
                    }
                )) {
                    Text("Off").tag(0)
                    ForEach(Array(stride(from: Units.miles ? 60 : 100, through: Units.miles ? 100 : 160, by: 5)), id: \.self) { value in
                        Text("Over \(value) \(Units.speedUnit)").tag(value)
                    }
                }
                Toggle("SOS, crash and check-in alerts", isOn: Binding(
                    get: { current.notifySafetyAlerts },
                    set: { var next = current; next.notifySafetyAlerts = $0; saveAlerts(next) }
                ))
                Toggle("Low battery alerts", isOn: Binding(
                    get: { current.notifyLowBattery },
                    set: { var next = current; next.notifyLowBattery = $0; saveAlerts(next) }
                ))
            } header: {
                Text("Family alerts")
            } footer: {
                Text("For everyone in the family. Alerts go to the phones set up in your server's notification settings (ntfy and others).")
            }
        }
    }

    // MARK: - Work

    private func load() async {
        guard hasFamily else { return }
        await app.loadPlaces()
        do {
            members = try await app.members()
        } catch {
            self.error = errorText(error)
        }
        circles = await app.circles()
        if app.isFamilyAdmin { alerts = try? await app.alertSettings() }
    }

    private func saveAlerts(_ next: FamilyAlertSettings) {
        let before = alerts
        alerts = next
        Task {
            do { try await app.saveAlertSettings(next) } catch {
                alerts = before
                self.error = errorText(error)
            }
        }
    }
}

func errorText(_ error: Error) -> String {
    (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
}

func placeSymbol(_ name: String) -> String {
    let lower = name.lowercased()
    if lower.contains("home") || lower.contains("house") { return "house.fill" }
    if lower.contains("work") || lower.contains("office") || lower.contains("job") { return "briefcase.fill" }
    if lower.contains("school") || lower.contains("college") { return "graduationcap.fill" }
    if lower.contains("gym") { return "dumbbell.fill" }
    if lower.contains("church") { return "building.columns.fill" }
    if lower.contains("grandma") || lower.contains("grandpa") || lower.contains("mom") || lower.contains("dad") { return "heart.fill" }
    return "mappin.circle.fill"
}

// MARK: - People

private struct MemberRow: View {
    let member: FamilyMember
    let canInvite: Bool
    let newCode: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            PersonAvatar(driver: member.asDriver, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(member.isYou ? "\(member.name) (you)" : member.name)
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if canInvite && !member.isYou {
                Menu {
                    Button {
                        newCode()
                    } label: {
                        Label(member.phones == 0 ? "Send their invite again" : "Invite another phone", systemImage: "qrcode")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .imageScale(.large)
                }
                .accessibilityLabel("Options for \(member.name)")
            }
        }
    }

    private var status: String {
        var parts: [String] = []
        if member.isAdmin { parts.append("Admin") }
        if member.phones == 0 {
            parts.append("Hasn't joined yet")
        } else {
            parts.append(member.shareLocation ? "Sharing location" : "Location off")
        }
        return parts.joined(separator: " · ")
    }
}

/// Type a name, get an invite.
private struct InviteNewView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let made: (Invite) -> Void
    @State private var name = ""
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledField("Their name", prompt: "Like Sam Rivera", text: $name)
                        .textContentType(.name)
                } footer: {
                    Text("This makes their account on your family server. Next you'll get a QR code and a link for them.")
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Invite someone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Next") {
                        working = true
                        Task {
                            do {
                                made(try await app.invite(name: name.trimmingCharacters(in: .whitespaces)))
                            } catch {
                                self.error = errorText(error)
                            }
                            working = false
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || working)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// The QR code and link that let someone's phone join.
struct InviteCodeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let invite: Invite

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Text("Invite \(invite.name)")
                        .font(.title2.bold())
                    if let link = app.inviteLink(invite), let qr = QRCode.image(for: link.absoluteString) {
                        Image(uiImage: qr)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 240, height: 240)
                            .padding(14)
                            .background(.white, in: RoundedRectangle(cornerRadius: 18))
                            .accessibilityLabel("QR code to join")
                        VStack(alignment: .leading, spacing: 10) {
                            step(1, "On their iPhone, install GarageTracker.")
                            step(2, "Open it and tap \"I have a family server\", then \"Scan QR code\". Point it at this code.")
                            step(3, "Or send them the link, and they tap it on their iPhone.")
                        }
                        .padding(.horizontal)
                        ShareLink(item: link, message: Text("Join our family on GarageTracker: install the app, then tap this link.")) {
                            Label("Send the link", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .padding(.horizontal)
                        Text("Code: \(invite.code)")
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
                        Text("Works once, for the next \(invite.expiresIn / 3600) hours.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)")
                .font(.footnote.bold())
                .frame(width: 22, height: 22)
                .background(Circle().fill(.tint.opacity(0.2)))
            Text(text).font(.subheadline)
        }
    }
}

enum QRCode {
    static func image(for text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - Places

/// Add or change a place: move the map so the pin is on it, pick its size.
struct PlaceEditView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let isNew: Bool
    @State private var place: Place
    @State private var camera: MapCameraPosition
    @State private var center: CLLocationCoordinate2D?
    @State private var working = false
    @State private var error: String?
    @State private var confirmDelete = false

    init(place: Place, isNew: Bool) {
        self.isNew = isNew
        _place = State(initialValue: place)
        if isNew {
            _camera = State(initialValue: .userLocation(fallback: .automatic))
        } else {
            _camera = State(initialValue: .region(MKCoordinateRegion(
                center: place.coordinate,
                latitudinalMeters: Double(place.radiusM) * 5,
                longitudinalMeters: Double(place.radiusM) * 5
            )))
            _center = State(initialValue: place.coordinate)
        }
    }

    private static let sizes: [Int] = [75, 100, 150, 200, 300, 500, 800, 1200]

    var body: some View {
        let form = Form {
            Section {
                LabeledField("Name", prompt: "Like Home, Work or School", text: $place.name)
                Toggle("Arrive and leave alerts", isOn: $place.notify)
            }
            Section {
                ZStack {
                    Map(position: $camera) {
                        UserAnnotation()
                        if let center {
                            MapCircle(center: center, radius: CLLocationDistance(place.radiusM))
                                .foregroundStyle(.tint.opacity(0.18))
                                .stroke(.tint, lineWidth: 2)
                        }
                    }
                    .onMapCameraChange(frequency: .continuous) { context in
                        center = context.region.center
                    }
                    Image(systemName: "mappin")
                        .font(.title.bold())
                        .foregroundStyle(.red)
                        .offset(y: -14)
                        .allowsHitTesting(false)
                }
                .frame(height: 300)
                .listRowInsets(EdgeInsets())
                Picker("Size", selection: $place.radiusM) {
                    ForEach(Self.sizes, id: \.self) { meters in
                        Text(sizeLabel(meters)).tag(meters)
                    }
                }
                Button {
                    withAnimation { camera = .userLocation(fallback: .automatic) }
                } label: {
                    Label("Use where I am", systemImage: "location.fill")
                }
            } header: {
                Text("Where")
            } footer: {
                Text("Move the map so the pin is on the place. The shaded circle is where someone counts as there.")
            }
            if !isNew {
                Section {
                    Button("Delete this place", role: .destructive) { confirmDelete = true }
                }
            }
            if let error {
                Section { Text(error).foregroundStyle(.red) }
            }
        }
        .navigationTitle(isNew ? "Add a place" : place.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .disabled(place.name.trimmingCharacters(in: .whitespaces).isEmpty || center == nil || working)
            }
            if isNew {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .confirmationDialog("Delete \(place.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    do {
                        try await app.deletePlace(place)
                        dismiss()
                    } catch { self.error = errorText(error) }
                }
            }
        }

        if isNew {
            NavigationStack { form }
        } else {
            form
        }
    }

    private func sizeLabel(_ meters: Int) -> String {
        if Units.miles {
            let feet = Double(meters) * 3.28084
            return feet >= 2_640 ? String(format: "%.1f mi across", feet * 2 / 5_280) : "\(Int((feet * 2 / 50).rounded() * 50)) ft across"
        }
        return meters * 2 >= 1_000 ? String(format: "%.1f km across", Double(meters * 2) / 1_000) : "\(meters * 2) m across"
    }

    private func save() {
        guard let center else { return }
        var next = place
        next.name = place.name.trimmingCharacters(in: .whitespaces)
        next.latitude = center.latitude
        next.longitude = center.longitude
        working = true
        Task {
            do {
                try await app.savePlace(next, isNew: isNew)
                dismiss()
            } catch {
                self.error = errorText(error)
            }
            working = false
        }
    }
}

// MARK: - Circles

private struct CircleEditView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var circle: CircleInfo
    let members: [FamilyMember]
    let changed: () async -> Void
    @State private var name: String = ""
    @State private var error: String?
    @State private var confirmDelete = false

    init(circle: CircleInfo, members: [FamilyMember], changed: @escaping () async -> Void) {
        _circle = State(initialValue: circle)
        _name = State(initialValue: circle.name)
        self.members = members
        self.changed = changed
    }

    var body: some View {
        Form {
            Section("Name") {
                TextField("Name", text: $name)
                    .onSubmit { rename() }
                    .submitLabel(.done)
            }
            Section {
                ForEach(members) { member in
                    Toggle(isOn: Binding(
                        get: { circle.members.contains { $0.userId == member.userId } },
                        set: { inCircle in
                            Task {
                                do {
                                    circle = try await app.setCircleMember(circle, member: member, inCircle: inCircle)
                                    await changed()
                                } catch { self.error = errorText(error) }
                            }
                        }
                    )) {
                        HStack(spacing: 10) {
                            PersonAvatar(driver: member.asDriver, size: 30)
                            Text(member.isYou ? "\(member.name) (you)" : member.name)
                        }
                    }
                }
            } header: {
                Text("Who's in it")
            }
            if let error {
                Section { Text(error).foregroundStyle(.red) }
            }
            Section {
                Button("Delete this circle", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle(circle.name)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { rename() }
        .confirmationDialog("Delete \(circle.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    do {
                        try await app.deleteCircle(circle)
                        await changed()
                        dismiss()
                    } catch { self.error = errorText(error) }
                }
            }
        } message: {
            Text("Nobody is removed from the family, only from this group.")
        }
    }

    private func rename() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed != circle.name else { return }
        Task {
            do {
                circle = try await app.saveCircle(id: circle.id, name: trimmed)
                await changed()
            } catch { self.error = errorText(error) }
        }
    }
}
