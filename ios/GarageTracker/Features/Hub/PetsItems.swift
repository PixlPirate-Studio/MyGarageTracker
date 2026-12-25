import MapKit
import PhotosUI
import UserNotifications
import SwiftUI

// Adding and looking after pets (details, daily routines with reminders,
// missing / found) and items (keys, bags, bikes) with a GPS tracker, a
// Bluetooth key finder, or a spot marked by hand.

// MARK: - Add a pet

struct AddPetFlow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var pet = Pet(id: 0, name: "", kind: "")
    @State private var photoItem: PhotosPickerItem?
    @State private var photo: Data?
    @State private var weight = ""
    @State private var hasBirthday = false
    @State private var birthday = Date()
    @State private var routines: [Suggested] = []
    @State private var working = false
    @State private var error: String?

    struct Suggested: Identifiable, Hashable {
        let id = UUID()
        var title: String
        var minute: Int
        var on: Bool
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Add a pet") { dismiss() }
            ProgressView(value: Double(step + 1), total: 5)
                .tint(Color.brand)
                .padding(.horizontal, 20)
                .padding(.top, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch step {
                    case 0: kindStep
                    case 1: nameStep
                    case 2: photoStep
                    case 3: detailsStep
                    default: routinesStep
                    }
                    if let error { Text(error).foregroundStyle(.red).font(.footnote) }
                }
                .padding(20)
            }
            if step > 0 {
                HStack(spacing: 12) {
                    Button("Back") { withAnimation { step -= 1 } }
                        .buttonStyle(.pill(.soft))
                        .frame(width: 110)
                    Button(action: next) {
                        if working { ProgressView().tint(Color.onStrong) } else { Text(step == 4 ? "Save" : "Next") }
                    }
                    .buttonStyle(.pill(.strong))
                    .disabled((step == 1 && pet.name.trimmingCharacters(in: .whitespaces).isEmpty) || working)
                }
                .padding(20)
            }
        }
        .background(Color.hubBackground)
        .onChange(of: photoItem) { _, item in
            Task { photo = try? await item?.loadTransferable(type: Data.self) }
        }
    }

    private var kindStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("What kind of pet?").font(.hubTitle)
            ForEach([("dog", "Dog", "🐶"), ("cat", "Cat", "🐱"), ("other", "Something else", "🐾")], id: \.0) { kind, title, emoji in
                Button {
                    pet.kind = kind
                    routines = Self.suggestions(for: kind)
                    withAnimation { step = 1 }
                } label: {
                    HStack(spacing: 14) {
                        Text(emoji).font(.system(size: 34))
                            .frame(width: 56, height: 56)
                            .background(Color.chip, in: Circle())
                        Text(title).font(.rounded(19, .bold))
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .card(padding: 12, radius: 22)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var nameStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("What's their name?").font(.hubTitle)
            TextField("Name", text: $pet.name)
                .font(.rounded(22, .semibold))
                .padding(16)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .submitLabel(.next)
                .onSubmit(next)
        }
    }

    private var photoStep: some View {
        VStack(spacing: 18) {
            Text("Add a photo of \(pet.name)").font(.hubTitle).frame(maxWidth: .infinity, alignment: .leading)
            Text("It helps if they ever go missing.").font(.rounded(16)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            PhotosPicker(selection: $photoItem, matching: .images) {
                Group {
                    if let photo, let image = UIImage(data: photo) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        ZStack {
                            Circle().fill(Color.chip)
                            VStack(spacing: 8) {
                                Image(systemName: "camera.fill").font(.system(size: 34))
                                Text("Choose a photo").font(.rounded(15, .semibold))
                            }
                            .foregroundStyle(Color.brand)
                        }
                    }
                }
                .frame(width: 200, height: 200)
                .clipShape(Circle())
            }
            if !(app.isConnected || app.isDemo) {
                Text("Photos are kept on your family server, so this one is skipped until you connect one.")
                    .font(.rounded(13)).foregroundStyle(.secondary)
            }
        }
    }

    private var detailsStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("A few details").font(.hubTitle)
            Text("All optional.").font(.rounded(16)).foregroundStyle(.secondary)
            field("Breed", text: $pet.breed, prompt: pet.kind == "cat" ? "Like Tabby" : "Like Golden Retriever")
            field("Color and markings", text: $pet.color, prompt: "Like brown with a white chest")
            field("Collar or tag", text: $pet.description, prompt: "Like red collar, bone-shaped tag")
            field(Format.usesMiles ? "Weight (lb)" : "Weight (kg)", text: $weight, prompt: "", keyboard: .decimalPad)
            VStack(alignment: .leading, spacing: 6) {
                Text("Boy or girl").font(.rounded(14, .semibold)).foregroundStyle(.secondary)
                Picker("Boy or girl", selection: $pet.sex) {
                    Text("Not set").tag("")
                    Text("Boy").tag("male")
                    Text("Girl").tag("female")
                }
                .pickerStyle(.segmented)
            }
            Toggle("Birthday", isOn: $hasBirthday.animation())
                .font(.rounded(16, .semibold))
            if hasBirthday {
                DatePicker("Birthday", selection: $birthday, in: ...Date(), displayedComponents: .date)
                    .datePickerStyle(.compact)
            }
        }
    }

    private var routinesStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Daily routines").font(.hubTitle)
            Text("Get a reminder for walks and meals. Turn off any you don't want, and change times later.")
                .font(.rounded(16)).foregroundStyle(.secondary)
            ForEach($routines) { $routine in
                HStack(spacing: 12) {
                    Toggle(isOn: $routine.on) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(routine.title).font(.rounded(17, .bold))
                            DatePicker("Time", selection: Binding(
                                get: { Weekdays.date(routine.minute) },
                                set: { routine.minute = Weekdays.minute($0) }
                            ), displayedComponents: .hourAndMinute)
                            .labelsHidden()
                        }
                    }
                }
                .card(padding: 14, radius: 22)
            }
        }
    }

    private func field(_ label: String, text: Binding<String>, prompt: String, keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.rounded(14, .semibold)).foregroundStyle(.secondary)
            TextField(prompt, text: text)
                .font(.rounded(17))
                .keyboardType(keyboard)
                .padding(14)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    static func suggestions(for kind: String) -> [Suggested] {
        switch kind {
        case "dog":
            return [
                Suggested(title: "Morning walk", minute: 7 * 60, on: true),
                Suggested(title: "Breakfast", minute: 8 * 60, on: true),
                Suggested(title: "Evening walk", minute: 18 * 60, on: true),
                Suggested(title: "Dinner", minute: 18 * 60 + 30, on: true),
            ]
        case "cat":
            return [
                Suggested(title: "Breakfast", minute: 7 * 60 + 30, on: true),
                Suggested(title: "Dinner", minute: 18 * 60, on: true),
                Suggested(title: "Clean the litter box", minute: 20 * 60, on: false),
            ]
        default:
            return [
                Suggested(title: "Feeding", minute: 8 * 60, on: true),
                Suggested(title: "Fresh water", minute: 18 * 60, on: false),
            ]
        }
    }

    private func next() {
        error = nil
        if step < 4 {
            if step == 1 && pet.name.trimmingCharacters(in: .whitespaces).isEmpty { return }
            withAnimation { step += 1 }
            return
        }
        working = true
        Task {
            defer { working = false }
            do {
                var draft = pet
                draft.name = draft.name.trimmingCharacters(in: .whitespaces)
                if let number = Double(weight.replacingOccurrences(of: ",", with: ".")) {
                    draft.weightKg = Format.usesMiles ? number * 0.453592 : number
                }
                if hasBirthday {
                    let f = DateFormatter()
                    f.dateFormat = "yyyy-MM-dd"
                    draft.birthday = f.string(from: birthday)
                }
                let saved = try await app.savePet(draft, isNew: true, photo: photo)
                for routine in routines where routine.on {
                    try await app.saveRoutine(
                        PetRoutine(id: 0, petId: saved.id, title: routine.title, minute: routine.minute, days: "1111111", notes: "", enabled: true),
                        isNew: true
                    )
                }
                PetReminders.schedule(app: app)
                dismiss()
            } catch {
                self.error = errorText(error)
            }
        }
    }
}

/// Without a server, routine reminders are local notifications on this phone.
enum PetReminders {
    @MainActor
    static func schedule(app: AppModel) {
        guard !app.isConnected, !app.isDemo else { return }
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("pet-") }
            center.removePendingNotificationRequests(withIdentifiers: old)
            for pet in app.pets {
                for routine in await app.routines(for: pet) where routine.enabled {
                    for (i, on) in routine.days.enumerated() where on == "1" {
                        var when = DateComponents()
                        when.hour = routine.minute / 60
                        when.minute = routine.minute % 60
                        when.weekday = (i + 1) % 7 + 1 // Monday first → Calendar weekday
                        let content = UNMutableNotificationContent()
                        content.title = "\(pet.name): \(routine.title)"
                        content.body = routine.notes.isEmpty ? "Time for \(pet.name)'s \(routine.title.lowercased())." : routine.notes
                        content.sound = .default
                        let request = UNNotificationRequest(
                            identifier: "pet-\(routine.id)-\(i)",
                            content: content,
                            trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: true)
                        )
                        try? await center.add(request)
                    }
                }
            }
        }
    }
}

// MARK: - A pet

struct PetDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var pet: Pet
    @State private var routines: [PetRoutine] = []
    @State private var editing: PetRoutine?
    @State private var newRoutine = false
    @State private var confirmDelete = false
    @State private var confirmLost = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 10) {
                        PetAvatar(pet: pet, size: 120)
                        Text(pet.name).font(.hubTitle)
                        Text([pet.breed, pet.color].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.rounded(16)).foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)

                    if let since = pet.lostSince {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Missing since \(since.formatted(date: .abbreviated, time: .shortened))", systemImage: "exclamationmark.triangle.fill")
                                .font(.rounded(17, .bold))
                                .foregroundStyle(.red)
                            Text("Your family was told. Check the spots \(pet.name) likes, and ask neighbors.")
                                .font(.rounded(15)).foregroundStyle(.secondary)
                            Button("\(pet.name) is home safe") { setLost(false) }
                                .buttonStyle(.pill(.brand))
                        }
                        .card()
                    } else {
                        Button {
                            confirmLost = true
                        } label: {
                            Label("\(pet.name) is missing", systemImage: "exclamationmark.triangle.fill")
                        }
                        .buttonStyle(.pill(.danger))
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Details").font(.rounded(20, .heavy))
                        detail("Kind", pet.kind.capitalized)
                        if !pet.description.isEmpty { detail("Collar or tag", pet.description) }
                        if let kg = pet.weightKg {
                            detail("Weight", Format.usesMiles ? "\(Int((kg / 0.453592).rounded())) lb" : String(format: "%.1f kg", kg))
                        }
                        if !pet.sex.isEmpty { detail("Boy or girl", pet.sex == "male" ? "Boy" : "Girl") }
                        if let birthday = pet.birthday { detail("Birthday", birthday) }
                    }
                    .card()

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Routines").font(.rounded(20, .heavy))
                            Spacer()
                            Button {
                                newRoutine = true
                            } label: {
                                Label("Add", systemImage: "plus").font(.rounded(15, .bold))
                            }
                        }
                        if routines.isEmpty {
                            Text("No routines yet. Add walks or meals to get a reminder.")
                                .font(.rounded(15)).foregroundStyle(.secondary)
                        }
                        ForEach(routines) { routine in
                            Button {
                                editing = routine
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(routine.title).font(.rounded(17, .bold))
                                        Text("\(Weekdays.clock(routine.minute)) · \(Weekdays.describe(routine.days))")
                                            .font(.rounded(14)).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: routine.enabled ? "bell.fill" : "bell.slash")
                                        .foregroundStyle(routine.enabled ? Color.brand : .secondary)
                                }
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .card()

                    if let error { Text(error).foregroundStyle(.red).font(.footnote) }
                    Button("Remove \(pet.name)", role: .destructive) { confirmDelete = true }
                        .font(.rounded(16, .semibold))
                        .padding(.top, 6)
                }
                .padding(20)
            }
            .background(Color.hubBackground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task { routines = await app.routines(for: pet) }
            .sheet(item: $editing, onDismiss: reload) { routine in
                RoutineEditView(routine: routine, isNew: false)
            }
            .sheet(isPresented: $newRoutine, onDismiss: reload) {
                RoutineEditView(routine: PetRoutine(id: 0, petId: pet.id, title: "", minute: 12 * 60, days: "1111111", notes: "", enabled: true), isNew: true)
            }
            .confirmationDialog("Is \(pet.name) missing?", isPresented: $confirmLost, titleVisibility: .visible) {
                Button("Yes, tell my family", role: .destructive) { setLost(true) }
            } message: {
                Text("Everyone in your family gets an alert with where you are now, so they can help look.")
            }
            .confirmationDialog("Remove \(pet.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    Task {
                        do {
                            try await app.deletePet(pet)
                            dismiss()
                        } catch { self.error = errorText(error) }
                    }
                }
            }
        }
    }

    private func detail(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.rounded(15)).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.rounded(15, .semibold))
        }
    }

    private func reload() {
        Task {
            routines = await app.routines(for: pet)
            PetReminders.schedule(app: app)
        }
    }

    private func setLost(_ lost: Bool) {
        Task {
            do {
                try await app.setPetLost(pet, lost: lost)
                if let fresh = app.pets.first(where: { $0.id == pet.id }) { pet = fresh }
            } catch { self.error = errorText(error) }
        }
    }
}

struct RoutineEditView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var routine: PetRoutine
    let isNew: Bool
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledField("What", prompt: "Like Evening walk", text: $routine.title)
                    DatePicker("Time", selection: Binding(
                        get: { Weekdays.date(routine.minute) },
                        set: { routine.minute = Weekdays.minute($0) }
                    ), displayedComponents: .hourAndMinute)
                    DaysPicker(days: $routine.days)
                    LabeledField("Notes", prompt: "Optional, like 1 cup of food", text: $routine.notes)
                    Toggle("Remind me", isOn: $routine.enabled)
                }
                if let error { Section { Text(error).foregroundStyle(.red) } }
                if !isNew {
                    Section {
                        Button("Delete this routine", role: .destructive) {
                            Task {
                                do {
                                    try await app.deleteRoutine(routine)
                                    dismiss()
                                } catch { self.error = errorText(error) }
                            }
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "New routine" : routine.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            do {
                                try await app.saveRoutine(routine, isNew: isNew)
                                dismiss()
                            } catch { self.error = errorText(error) }
                        }
                    }
                    .disabled(routine.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

// MARK: - Add an item

struct AddItemFlow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon = "keys"
    @State private var working = false
    @State private var error: String?
    @State private var saved: TrackedItem?

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Add an item") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let saved {
                        TrackItemChooser(item: saved) { dismiss() }
                    } else {
                        Text("What is it?").font(.hubTitle)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                            ForEach(TrackedItem.icons, id: \.self) { option in
                                Button {
                                    icon = option
                                    if name.isEmpty || TrackedItem.icons.map(TrackedItem.label(for:)).contains(name) {
                                        name = option == "other" ? "" : TrackedItem.label(for: option)
                                    }
                                } label: {
                                    VStack(spacing: 6) {
                                        Image(systemName: TrackedItem.symbol(for: option))
                                            .font(.system(size: 24, weight: .semibold))
                                            .frame(width: 58, height: 58)
                                            .foregroundStyle(icon == option ? .white : Color.brandDeep)
                                            .background(icon == option ? Color.brandDeep : Color.brandDeep.opacity(0.14), in: Circle())
                                        Text(TrackedItem.label(for: option)).font(.rounded(13, .semibold))
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Name").font(.rounded(14, .semibold)).foregroundStyle(.secondary)
                            TextField("Like Truck keys", text: $name)
                                .font(.rounded(20, .semibold))
                                .padding(16)
                                .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        if let error { Text(error).foregroundStyle(.red).font(.footnote) }
                        Button(action: save) {
                            if working { ProgressView().tint(Color.onStrong) } else { Text("Next") }
                        }
                        .buttonStyle(.pill(.strong))
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || working)
                        AirTagNote()
                    }
                }
                .padding(20)
            }
        }
        .background(Color.hubBackground)
    }

    private func save() {
        working = true
        Task {
            defer { working = false }
            do {
                saved = try await app.saveItem(TrackedItem(id: 0, name: name.trimmingCharacters(in: .whitespaces), icon: icon), isNew: true)
            } catch { self.error = errorText(error) }
        }
    }
}

/// Why AirTag and Tile aren't in the list.
struct AirTagNote: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("What about AirTag or Tile?", systemImage: "questionmark.circle.fill").font(.rounded(16, .bold))
            Text("Apple and Tile keep those to their own apps, so no other app can see them. GarageTracker works with GPS trackers (any that speak the Traccar/OsmAnd format) and with cheap Bluetooth key finders, often sold as \"iTag\".")
                .font(.rounded(14))
                .foregroundStyle(.secondary)
        }
        .card()
    }
}

/// How to keep track of an item: GPS tracker, Bluetooth tag, or mark it by hand.
struct TrackItemChooser: View {
    @Environment(AppModel.self) private var app
    let item: TrackedItem
    var done: () -> Void
    @State private var mode: Mode?
    @State private var setup: ItemTrackerSetup?
    @State private var error: String?
    @State private var marked = false
    @AppStorage(FeatureFlag.bluetoothTags.key) private var tagsOn = true

    enum Mode { case gps, tag }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch mode {
            case .gps?: gps
            case .tag?: TagPairing(item: item) { done() }
            case nil: choices
            }
            if let error { Text(error).foregroundStyle(.red).font(.footnote) }
        }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("How will you keep track of it?").font(.hubTitle)
            if app.isConnected || app.isDemo {
                option("GPS tracker", "A small tracker with its own SIM. Its spot updates by itself, anywhere.", "antenna.radiowaves.left.and.right") {
                    mode = .gps
                    Task {
                        do { setup = try await app.itemTracker(item) } catch { self.error = errorText(error) }
                    }
                }
            }
            if tagsOn {
                option("Bluetooth key finder", "Ring it to find it nearby, and get a \"left behind\" alert when you walk away.", "dot.radiowaves.left.and.right") {
                    mode = .tag
                }
            }
            option(marked ? "Marked here" : "Just mark where it is", "Save this spot now. Handy for where you parked the bike.", marked ? "checkmark.circle.fill" : "mappin.and.ellipse") {
                Task {
                    guard let spot = await app.safety.currentLocation() else {
                        error = "Couldn't get your location."
                        return
                    }
                    do {
                        try await app.markItem(item, at: spot.coordinate)
                        marked = true
                    } catch { self.error = errorText(error) }
                }
            }
            Button("Done", action: done).buttonStyle(.pill(.strong)).padding(.top, 6)
        }
    }

    private var gps: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Set up the tracker").font(.hubTitle)
            if let setup {
                Text("In the tracker's app or setup text messages, set it to send to this server, with this ID:")
                    .font(.rounded(16)).foregroundStyle(.secondary)
                copyRow("Server", setup.serverUrl)
                copyRow("Device ID", setup.identifier)
                Text("Most trackers call this \"OsmAnd\" or \"Traccar\" mode. Once it reports, \(item.name) shows on the map.")
                    .font(.rounded(14)).foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
            Button("Done", action: done).buttonStyle(.pill(.strong))
        }
    }

    private func copyRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.rounded(13, .semibold)).foregroundStyle(.secondary)
            HStack {
                Text(value).font(.system(.body, design: .monospaced)).textSelection(.enabled).lineLimit(2)
                Spacer()
                Button {
                    UIPasteboard.general.string = value
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .accessibilityLabel("Copy \(label)")
            }
        }
        .card(padding: 14, radius: 18)
    }

    private func option(_ title: String, _ detail: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.brand)
                    .frame(width: 50, height: 50)
                    .background(Color.brand.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.rounded(17, .bold))
                    Text(detail).font(.rounded(14)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .card(padding: 14, radius: 22)
        }
        .buttonStyle(.plain)
    }
}

/// Find a nearby Bluetooth key finder and link it to an item.
struct TagPairing: View {
    let item: TrackedItem
    var done: () -> Void
    private var tags: TagManager { TagManager.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Find your key finder").font(.hubTitle)
            Text("Press the button on the tag so it wakes up, and hold it near your phone. The closest ones are at the top.")
                .font(.rounded(16)).foregroundStyle(.secondary)
            switch tags.state {
            case .off: Label("Bluetooth is off. Turn it on in Control Center.", systemImage: "exclamationmark.triangle").foregroundStyle(Color.brandDeep)
            case .unauthorized: Label("Bluetooth isn't allowed for GarageTracker. Turn it on in iPhone Settings.", systemImage: "exclamationmark.triangle").foregroundStyle(Color.brandDeep)
            default: EmptyView()
            }
            if tags.found.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Looking…").font(.rounded(15)).foregroundStyle(.secondary)
                }
            }
            ForEach(tags.found) { tag in
                HStack(spacing: 12) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .foregroundStyle(Color.brand)
                        .frame(width: 40, height: 40)
                        .background(Color.brand.opacity(0.14), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tag.name).font(.rounded(16, .bold))
                        Text(tag.rssi > -60 ? "Very close" : tag.rssi > -75 ? "Close" : "Further away")
                            .font(.rounded(13)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Beep") { tags.ring(tag.id) }
                        .buttonStyle(.bordered)
                    Button("Use") {
                        tags.link(itemId: item.id, tag: tag.id)
                        tags.ring(tag.id, on: false)
                        tags.stopScan()
                        done()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .card(padding: 12, radius: 18)
            }
        }
        .onAppear { tags.startScan() }
        .onDisappear { tags.stopScan() }
    }
}

// MARK: - An item

struct ItemDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let item: TrackedItem
    @State private var ringing = false
    @State private var confirmDelete = false
    @State private var showTracking = false
    @State private var error: String?
    private var tags: TagManager { TagManager.shared }

    private var current: TrackedItem { app.items.first { $0.id == item.id } ?? item }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let spot = current.coordinate {
                        Map(initialPosition: .region(MKCoordinateRegion(center: spot, latitudinalMeters: 500, longitudinalMeters: 500))) {
                            Annotation(current.name, coordinate: spot) {
                                Image(systemName: current.symbol)
                                    .foregroundStyle(.white)
                                    .frame(width: 40, height: 40)
                                    .background(Color.brandDeep, in: Circle())
                                    .overlay(Circle().stroke(.white, lineWidth: 3))
                            }
                        }
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(current.name).font(.hubTitle)
                        Text(current.seenAt.map { "Last seen \(Format.ago($0))" } ?? "No location yet")
                            .font(.rounded(16)).foregroundStyle(.secondary)
                        if let battery = current.batteryPct {
                            Label("Tracker battery \(Int(battery))%", systemImage: "battery.50percent")
                                .font(.rounded(15)).foregroundStyle(.secondary)
                        }
                        if current.hasTracker {
                            Label("GPS tracker", systemImage: "antenna.radiowaves.left.and.right")
                                .font(.rounded(15)).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if let tag = tags.tag(for: item.id) {
                        HStack(spacing: 10) {
                            Button {
                                ringing.toggle()
                                tags.ring(tag, on: ringing)
                            } label: {
                                Label(ringing ? "Stop" : "Ring", systemImage: ringing ? "speaker.slash.fill" : "speaker.wave.3.fill")
                            }
                            .buttonStyle(.pill(.brand))
                            Text(tags.inRange.contains(tag) ? "In range" : "Out of range")
                                .font(.rounded(14, .semibold))
                                .foregroundStyle(tags.inRange.contains(tag) ? Color.brand : .secondary)
                                .frame(width: 110)
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            Task {
                                guard let spot = await app.safety.currentLocation() else { return }
                                do { try await app.markItem(item, at: spot.coordinate) } catch { self.error = errorText(error) }
                            }
                        } label: {
                            Label("It's here", systemImage: "mappin.and.ellipse")
                        }
                        .buttonStyle(.pill(.soft))
                        if let spot = current.coordinate {
                            Button {
                                let mapItem = MKMapItem(placemark: MKPlacemark(coordinate: spot))
                                mapItem.name = current.name
                                mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                            } label: {
                                Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                            }
                            .buttonStyle(.pill(.soft))
                        }
                    }

                    Button("Change how it's tracked") { showTracking = true }
                        .font(.rounded(16, .semibold))
                    if tags.tag(for: item.id) != nil {
                        Button("Unlink the Bluetooth tag") { tags.unlink(itemId: item.id) }
                            .font(.rounded(15))
                    }
                    if let error { Text(error).foregroundStyle(.red).font(.footnote) }
                    Button("Remove \(current.name)", role: .destructive) { confirmDelete = true }
                        .font(.rounded(16, .semibold))
                        .padding(.top, 8)
                }
                .padding(20)
            }
            .background(Color.hubBackground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $showTracking) {
                ScrollView {
                    TrackItemChooser(item: current) { showTracking = false }.padding(20)
                }
                .background(Color.hubBackground)
            }
            .confirmationDialog("Remove \(current.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    Task {
                        do {
                            tags.unlink(itemId: item.id)
                            try await app.deleteItem(item)
                            dismiss()
                        } catch { self.error = errorText(error) }
                    }
                }
            }
        }
    }
}
