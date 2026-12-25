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
                GTIcon(name: "shop-\(shop.kind)", symbol: Shop.symbol(shop.kind), size: 18)
                    .foregroundStyle(Color.brand)
                    .frame(width: 38, height: 38)
                    .background(Color.brand.opacity(0.14), in: Circle())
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
    let shop: Shop?
    @State private var name = ""
    @State private var kind = "mechanic"
    @State private var phone = ""
    @State private var address = ""
    @State private var notes = ""
    @State private var favorite = false
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 14) {
                        CardField(label: "Name", prompt: "Like Joe's Auto", text: $name)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Kind").font(.rounded(11, .semibold)).foregroundStyle(.secondary)
                            WrapLayout(spacing: 8) {
                                ForEach(Shop.kinds, id: \.self) { option in
                                    ChipButton(selected: kind == option) { kind = option } label: { Label(Shop.label(option), systemImage: Shop.symbol(option)) }
                                }
                            }
                        }
                        CardField(label: "Phone", prompt: "Optional", text: $phone, keyboard: .phonePad)
                        CardField(label: "Address or area", prompt: "Optional", text: $address)
                        CardField(label: "Notes", prompt: "Like ask for Sam", text: $notes)
                        Toggle("Favorite", isOn: $favorite).font(.rounded(13, .semibold))
                    }
                    .card()
                    Button("Save", action: save).buttonStyle(.pill(.strong)).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    if shop != nil {
                        Button("Delete", role: .destructive) { confirmDelete = true }.font(.rounded(13, .semibold)).frame(maxWidth: .infinity)
                    }
                }
                .padding(16)
            }
            .background(Color.hubBackground)
            .navigationTitle(shop == nil ? "New contact" : "Edit contact")
            .navigationBarTitleDisplayMode(.inline)
            .fontDesign(.default)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear {
                guard let shop else { return }
                name = shop.name; kind = shop.kind; phone = shop.phone; address = shop.address; notes = shop.notes; favorite = shop.favorite
            }
            .confirmationDialog("Delete this contact?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let shop { context.delete(shop); try? context.save() }
                    dismiss()
                }
            }
        }
    }

    private func save() {
        let target = shop ?? Shop()
        if shop == nil { context.insert(target) }
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.kind = kind
        target.phone = phone
        target.address = address
        target.notes = notes
        target.favorite = favorite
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
                        HStack(spacing: 14) {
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
