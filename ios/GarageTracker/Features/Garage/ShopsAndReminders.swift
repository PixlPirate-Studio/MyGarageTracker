import CoreLocation
import PhotosUI
import SwiftData
import SwiftUI

// MARK: - Shops and contacts

/// Your mechanics, tire shop, dealer and tow service, one tap to call.
struct ShopsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Shop.name) private var shops: [Shop]
    @Query private var services: [ServiceEntry]
    @State private var editing: Shop?
    @State private var adding = false

    private var sorted: [Shop] { shops.sorted { ($0.favorite ? 0 : 1, $0.name) < ($1.favorite ? 0 : 1, $1.name) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if shops.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "wrench.and.screwdriver.fill").font(.system(size: 25)).foregroundStyle(Color.brand)
                        Text("Keep your mechanic and tow number handy").font(.rounded(15, .bold)).multilineTextAlignment(.center)
                        Text("Shops you type when logging a service show up here too.").font(.rounded(12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .card()
                }
                ForEach(sorted) { shop in
                    Button { editing = shop } label: { row(shop) }.buttonStyle(.plain)
                }
                HubAddRow(title: "Add a shop or contact", symbol: "plus") { adding = true }
            }
            .padding(16)
        }
        .background(Color.hubBackground)
        .navigationTitle("Shops & contacts")
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.default)
        .sheet(item: $editing) { ShopEditView(shop: $0) }
        .sheet(isPresented: $adding) { ShopEditView(shop: nil) }
    }

    private func row(_ shop: Shop) -> some View {
        let visits = services.filter { $0.shop.caseInsensitiveCompare(shop.name) == .orderedSame }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if let data = shop.photo, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: 38, height: 38).clipShape(Circle())
                } else {
                    GTIcon(name: "shop-\(shop.kind)", symbol: Shop.symbol(shop.kind), size: 18)
                        .foregroundStyle(Color.brand)
                        .frame(width: 38, height: 38)
                        .background(Color.brand.opacity(0.14), in: Circle())
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(shop.name).font(.rounded(14, .bold)).lineLimit(1)
                    Text([Shop.label(shop.kind), shop.address].filter { !$0.isEmpty }.joined(separator: " · ")).font(.rounded(11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button {
                    shop.favorite.toggle()
                    try? context.save()
                } label: {
                    Image(systemName: shop.favorite ? "star.fill" : "star").foregroundStyle(shop.favorite ? Color.brandSky : .secondary).font(.title3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(shop.favorite ? "Unfavorite" : "Favorite")
            }
            if !shop.phone.isEmpty || !visits.isEmpty {
                Divider()
                HStack {
                    if !shop.phone.isEmpty, let url = URL(string: "tel:" + shop.phone.filter { $0.isNumber || $0 == "+" }) {
                        Link(destination: url) { Label(shop.phone, systemImage: "phone.fill").font(.rounded(12, .semibold)) }
                    }
                    Spacer()
                    if !visits.isEmpty {
                        Text("\(visits.count) \(visits.count == 1 ? "visit" : "visits") · \(moneyShort(visits.compactMap(\.total).reduce(0, +)))")
                            .font(.rounded(11)).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .card(padding: 14, radius: 22)
    }
}

struct ShopEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    let shop: Shop?
    @State private var name = ""
    @State private var kind = "mechanic"
    @State private var phone = ""
    @State private var address = ""
    @State private var notes = ""
    @State private var favorite = false
    @State private var photo: Data?
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var locating = false
    @State private var confirmDelete = false

    private var canSave: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    photoPicker
                    // Name
                    HStack(spacing: 14) {
                        Image(systemName: "building.2").font(.system(size: 20)).foregroundStyle(.secondary).frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Name").font(.system(size: 13)).foregroundStyle(.secondary)
                            TextField("Like Joe's Auto or Main St Dealer", text: $name).font(.system(size: 17))
                        }
                    }
                    .padding(14)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Category
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Service Category").font(.system(size: 15, weight: .semibold))
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            ForEach(Shop.kinds, id: \.self) { option in
                                let on = kind == option
                                Button { withAnimation(.snappy) { kind = option } } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: Shop.symbol(option)).frame(width: 20)
                                        Text(Shop.label(option)).lineLimit(1).minimumScaleFactor(0.8)
                                        Spacer(minLength: 0)
                                        if on { Image(systemName: "checkmark.circle.fill") }
                                    }
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(on ? Color.white : .primary)
                                    .padding(.horizontal, 12).frame(height: 42)
                                    .background(on ? Color.navy : Color.chip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(14)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Phone, address, notes
                    VStack(spacing: 0) {
                        row("phone.fill", "Phone") {
                            TextField("(317) 555-0194", text: $phone).keyboardType(.phonePad)
                        } trailing: {
                            if phone.isEmpty { pill("Optional") }
                        }
                        Divider().padding(.leading, 54)
                        row("mappin", "Address") {
                            TextField("Street, city or area", text: $address, axis: .vertical).lineLimit(1...3)
                        } trailing: {
                            Button { Task { await useCurrent() } } label: {
                                if locating { ProgressView().controlSize(.small) } else {
                                    Label("Current", systemImage: "location.fill")
                                        .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.navy)
                                        .padding(.horizontal, 9).frame(height: 28)
                                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        Divider().padding(.leading, 54)
                        row("note.text", "Notes") {
                            TextField("Like ask for Sam, closes at 5 on Saturdays", text: $notes, axis: .vertical).lineLimit(1...4)
                        } trailing: { EmptyView() }
                    }
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Favorite
                    HStack(spacing: 14) {
                        Image(systemName: "star.fill").font(.system(size: 20)).foregroundStyle(.yellow).frame(width: 26)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Add to Favorites").font(.system(size: 16))
                            Text("Shows first when you log a service").font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("Favorite", isOn: $favorite).labelsHidden()
                    }
                    .padding(14)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    Button(action: save) {
                        Text(shop == nil ? "Save Contact" : "Save Changes")
                            .font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 54)
                            .background(canSave ? Color.navy : Color.navy.opacity(0.4), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave)
                    .padding(.top, 4)
                    if shop != nil {
                        Button("Delete Contact", role: .destructive) { confirmDelete = true }
                            .font(.system(size: 15, weight: .semibold)).padding(.top, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
            }
            .background(Color.hubBackground)
            .navigationTitle(shop == nil ? "New Contact" : "Edit Contact")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!canSave) }
            }
            .onAppear {
                guard let shop else { return }
                name = shop.name; kind = shop.kind; phone = shop.phone; address = shop.address; notes = shop.notes; favorite = shop.favorite; photo = shop.photo
            }
            .onChange(of: pickedPhoto) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        photo = image.preparingThumbnail(of: CGSize(width: 400, height: 400))?.jpegData(compressionQuality: 0.85)
                    }
                }
            }
            .confirmationDialog("Delete this contact?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let shop { context.delete(shop); try? context.save() }
                    dismiss()
                }
            }
        }
    }

    private var photoPicker: some View {
        PhotosPicker(selection: $pickedPhoto, matching: .images) {
            HStack(spacing: 10) {
                ZStack(alignment: .bottomTrailing) {
                    Group {
                        if let photo, let image = UIImage(data: photo) {
                            Image(uiImage: image).resizable().scaledToFill()
                        } else {
                            LinearGradient(colors: [Color(white: 0.62), Color(white: 0.45)], startPoint: .top, endPoint: .bottom)
                                .overlay(Image(systemName: Shop.symbol(kind)).font(.system(size: 30, weight: .semibold)).foregroundStyle(.white))
                        }
                    }
                    .frame(width: 84, height: 84)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(.white, lineWidth: 3))
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                    Image(systemName: "camera.fill").font(.system(size: 11)).foregroundStyle(.white)
                        .frame(width: 26, height: 26).background(Color.navy, in: Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                }
                Text(photo == nil ? "Add Photo\nor Logo" : "Change\nPhoto").font(.system(size: 13, weight: .medium)).foregroundStyle(.primary)
            }
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
    }

    private func row<Field: View, Trailing: View>(_ symbol: String, _ label: String, @ViewBuilder field: () -> Field, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(.secondary).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.system(size: 13)).foregroundStyle(.secondary)
                field().font(.system(size: 16))
            }
            Spacer(minLength: 4)
            trailing()
        }
        .padding(14)
    }

    private func pill(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(.secondary)
            .padding(.horizontal, 8).frame(height: 24)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func useCurrent() async {
        locating = true
        defer { locating = false }
        guard let spot = await app.safety.currentLocation(),
              let place = try? await CLGeocoder().reverseGeocodeLocation(spot).first else { return }
        address = [place.subThoroughfare.map { "\($0) \(place.thoroughfare ?? "")" } ?? place.thoroughfare,
                   place.locality, place.administrativeArea].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func save() {
        guard canSave else { return }
        let target = shop ?? Shop()
        if shop == nil { context.insert(target) }
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.kind = kind
        target.phone = phone
        target.address = address
        target.notes = notes
        target.favorite = favorite
        target.photo = photo
        try? context.save()
        dismiss()
    }
}

// MARK: - All reminders

/// Every reminder across your vehicles: overdue, coming up, and turned off.
struct RemindersHubView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Car.createdAt) private var cars: [Car]
    @State var carID: UUID? = nil
    @State private var tab = "all"
    @State private var editing: ReminderItem?
    @State private var adding: Car?
    @State private var logging: (car: Car, code: String)?

    private var shown: [Car] { carID.flatMap { id in cars.filter { $0.id == id } } ?? cars }

    struct Pair: Identifiable {
        let car: Car
        let reminder: ReminderItem
        var id: UUID { reminder.id }
    }

    private var items: [Pair] {
        shown.flatMap { car in car.remindersByUrgency.map { Pair(car: car, reminder: $0) } }
            .sorted { a, b in
                let sa = a.reminder.status(odometerKm: a.car.odometerKm), sb = b.reminder.status(odometerKm: b.car.odometerKm)
                if sa != sb { return sa < sb }
                return (a.reminder.lifeLeft(odometerKm: a.car.odometerKm) ?? 1) < (b.reminder.lifeLeft(odometerKm: b.car.odometerKm) ?? 1)
            }
            .filter { pair in
                switch tab {
                case "soon": return pair.reminder.status(odometerKm: pair.car.odometerKm) <= .soon
                case "custom": return pair.reminder.code.isEmpty || ServiceCatalog.kind(pair.reminder.code) == nil
                default: return true
                }
            }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if cars.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ChipButton(selected: carID == nil) { carID = nil } label: { Text("All") }
                            ForEach(cars) { car in ChipButton(selected: carID == car.id) { carID = car.id } label: { Text(car.title) } }
                        }
                        .padding(.vertical, 4)
                    }
                }
                Picker("Show", selection: $tab) {
                    Text("All").tag("all")
                    Text("Due soon").tag("soon")
                    Text("Custom").tag("custom")
                }
                .pickerStyle(.segmented)

                let overdue = items.filter { $0.reminder.status(odometerKm: $0.car.odometerKm) == .overdue }
                let upcoming = items.filter { [DueStatus.soon, DueStatus.good].contains($0.reminder.status(odometerKm: $0.car.odometerKm)) }
                let off = items.filter { !$0.reminder.enabled }
                if items.isEmpty {
                    Text("Nothing here. Reminders start by themselves when you log an oil change or other regular job.")
                        .font(.rounded(12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity).padding(.top, 30)
                }
                group("Overdue", overdue, .red)
                group("Coming up", upcoming, Color.brandDeep)
                group("Turned off", off, .secondary)
                if let first = shown.first {
                    Button { adding = first } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "bell.badge")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Color.brand)
                                .frame(width: 41, height: 41)
                                .background(Color.brand.opacity(0.13), in: Circle())
                            Text("Add a reminder").font(.rounded(15, .semibold)).foregroundStyle(Color.brandDeep)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .padding(11)
                        .background(Color.card.opacity(0.6), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])).foregroundStyle(Color.secondary.opacity(0.4)))
                    }
                    .buttonStyle(.plain)
                }
                Text("Starred reminders show on the vehicle's page.").font(.rounded(11)).foregroundStyle(.secondary)
            }
            .padding(16)
        }
        .background(Color.hubBackground)
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.default)
        .toolbar {
            Button { adding = shown.first } label: { Image(systemName: "plus") }
                .accessibilityLabel("Add a reminder")
                .disabled(shown.isEmpty)
        }
        .sheet(item: $editing) { item in
            if let car = item.car { ReminderEditView(car: car, item: item) }
        }
        .sheet(item: $adding) { car in ReminderEditView(car: car, item: nil) }
        .sheet(isPresented: Binding(get: { logging != nil }, set: { if !$0 { logging = nil } })) {
            if let logging { ServiceEditView(car: logging.car, entry: nil, preset: logging.code) }
        }
    }

    @ViewBuilder
    private func group(_ title: String, _ list: [Pair], _ color: Color) -> some View {
        if !list.isEmpty {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    if color == .red { Image(systemName: "bell.badge.fill").font(.system(size: 11, weight: .semibold)) }
                    Text(color == .red ? title.uppercased() : title).font(.rounded(13, .bold)).tracking(color == .red ? 0.8 : 0)
                    Spacer()
                    Text("\(list.count) \(list.count == 1 ? "item" : "items")").font(.rounded(12)).opacity(0.85)
                }
                .foregroundStyle(color == .secondary ? Color.primary : color == .red ? Color.red : .white)
                .padding(.horizontal, 13).padding(.vertical, 11)
                .background(color == .secondary ? Color.chip : color == .red ? Color.red.opacity(0.18) : Color(hex: 0x3A4658))
                ForEach(list) { pair in
                    ReminderRow(car: pair.car, reminder: pair.reminder, showCar: carID == nil && cars.count > 1,
                                edit: { editing = pair.reminder },
                                log: { logging = (pair.car, pair.reminder.code.isEmpty ? pair.reminder.title : pair.reminder.code) })
                    if pair.reminder.id != list.last?.reminder.id { Divider().padding(.leading, 74) }
                }
            }
            .background(Color.card)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
        }
    }
}

/// One reminder: life ring, what and when, a star and an on/off switch.
struct ReminderRow: View {
    @Environment(\.modelContext) private var context
    let car: Car
    @Bindable var reminder: ReminderItem
    var showCar = false
    var edit: () -> Void
    var log: () -> Void

    var body: some View {
        let status = reminder.status(odometerKm: car.odometerKm)
        HStack(spacing: 12) {
            Button(action: edit) {
                HStack(spacing: 12) {
                    LifeRing(life: reminder.lifeLeft(odometerKm: car.odometerKm), kind: reminder.catalog, status: status, size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        if showCar { Text(car.title).font(.rounded(10, .bold)).foregroundStyle(.secondary) }
                        Text(reminder.title).font(.rounded(14, .bold)).lineLimit(1)
                        Text(reminder.nextText(odometerKm: car.odometerKm)).font(.rounded(11, .semibold)).foregroundStyle(status == .good ? Color.secondary : status.color).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if status == .overdue || status == .soon {
                Button("Log", action: log)
                    .font(.rounded(11, .bold))
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(status.color.opacity(0.15), in: Capsule())
                    .foregroundStyle(status.color)
                    .buttonStyle(.plain)
            }
            Button {
                reminder.starred.toggle()
                try? context.save()
            } label: {
                Image(systemName: reminder.starred ? "star.fill" : "star").foregroundStyle(reminder.starred ? Color.brandSky : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(reminder.starred ? "Unstar" : "Star")
            Toggle("", isOn: Binding(get: { reminder.enabled }, set: { on in
                reminder.enabled = on
                if on { Notifier.schedule(reminder) } else { Notifier.cancel(reminder) }
                try? context.save()
            }))
            .labelsHidden()
            .fixedSize()
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
    }
}
