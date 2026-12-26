import CoreLocation
import MapKit
import PhotosUI
import SwiftData
import SwiftUI

// Logging a job (tap what, tap when, save), one job's page with its life
// gauge and receipt-style cost breakdown, and a vehicle's whole history.

struct ServiceEditView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Shop.name) private var shops: [Shop]
    let car: Car
    let entry: ServiceEntry?
    /// Start with this job picked ("Log oil change now").
    var preset: String?

    @State private var kind: ServiceCatalog.Kind = ServiceCatalog.kind("engine_oil_filter")!
    @State private var customName = ""
    @State private var showAll = false
    @State private var search = ""
    @State private var when: When = .today
    @State private var date = Date()
    @State private var odometer = ""
    @State private var cost = ""
    @State private var items: [ServiceEntry.LineItem] = []
    @State private var itemized = false
    @State private var diy = false
    @State private var shop = ""
    @State private var notes = ""
    @State private var receipt: Data?
    @State private var photos: [Data] = []
    @State private var pickedPhotos: [PhotosPickerItem] = []
    @State private var remindNext = true
    @State private var scanning = false
    @State private var scanNote: String?
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var spot: CLLocationCoordinate2D?
    @State private var address = ""
    @State private var locating = false

    enum When: String, CaseIterable { case today = "Today", yesterday = "Yesterday", other = "Other date" }

    private var canSave: Bool { !(needsName && customName.trimmingCharacters(in: .whitespaces).isEmpty) }

    private var needsName: Bool { ["other_service", "general_repair", "modification"].contains(kind.code) }
    /// The job was already picked (on the "What did you do?" page), so it's
    /// just the title here, not a choice again.
    private var jobChosen: Bool { entry != nil || preset != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if jobChosen { chosenHeader } else { whatCard }
                    whenCard
                    detailsCard
                    whoCard
                    receiptCard
                    photosCard
                    if entry == nil && kind.hasSchedule {
                        Toggle(isOn: $remindNext) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Remind me next time").font(.system(size: 16, weight: .semibold))
                                Text(scheduleText).font(.system(size: 13)).foregroundStyle(.secondary)
                            }
                        }
                        .formCard()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .background(Color.hubBackground)
            .saveBar(entry == nil ? "Save Service" : "Save Changes", enabled: canSave, action: save)
            .navigationTitle(entry == nil ? "Log a service" : "Edit service")
            .navigationBarTitleDisplayMode(.inline)
            .fontDesign(.default)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!canSave) }
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 6) {
                        VehicleGlyph(type: car.vehicleType).frame(width: 22, height: 16)
                        Text(car.title).font(.rounded(13, .bold)).lineLimit(1)
                    }
                }
            }
            .onAppear(perform: load)
            .task {
                // Logging it as it happens: remember where.
                if entry == nil { spot = await app.safety.currentLocation()?.coordinate }
            }
            .onChange(of: pickedPhoto) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        receipt = ReceiptScannerView.shrink(image)
                    }
                }
            }
            .sheet(isPresented: $scanning) {
                ReceiptScannerView(onText: { lines in
                    scanning = false
                    apply(ReceiptReader.readService(lines))
                }, onImage: { receipt = $0 })
                .ignoresSafeArea()
            }
        }
    }

    // MARK: Cards

    private var whatCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("WHAT").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
            if showAll {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search, like brakes or wipers", text: $search)
                }
                .padding(10)
                .background(Color.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(ServiceCatalog.search(search)) { option in
                        Button {
                            kind = option
                            withAnimation { showAll = false }
                        } label: {
                            VStack(spacing: 8) {
                                KindIcon(kind: option, size: 40)
                                Text(option.name).font(.rounded(11, .semibold)).multilineTextAlignment(.center).lineLimit(2)
                            }
                            .frame(maxWidth: .infinity, minHeight: 92)
                            .padding(6)
                            .background(kind == option ? option.color.opacity(0.18) : Color.chip, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                WrapLayout(spacing: 8) {
                    ForEach(quickKinds) { option in
                        Button {
                            kind = option
                        } label: {
                            Label(option.name, systemImage: option.symbol)
                                .font(.rounded(12, .semibold))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 10)
                                .foregroundStyle(kind == option ? Color.onStrong : .primary)
                                .background(kind == option ? Color.strong : Color.chip, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        withAnimation { showAll = true }
                    } label: {
                        Label("More", systemImage: "square.grid.2x2")
                            .font(.rounded(12, .semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 10)
                            .background(Color.chip, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            if needsName {
                TextField(kind.code == "modification" ? "What did you add? Like a lift kit" : "What was done?", text: $customName)
                    .font(.rounded(14))
                    .padding(10)
                    .background(Color.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .formCard()
    }

    private var chosenHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                GTIcon(name: "svc-\(kind.code)", symbol: kind.symbol, size: 34)
                    .foregroundStyle(Color.brand)
                Text(needsName && !customName.isEmpty ? customName : kind.name)
                    .font(.system(size: 28, weight: .bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
            }
            if needsName {
                TextField(kind.code == "modification" ? "What did you add? Like a lift kit" : "What was done?", text: $customName)
                    .font(.rounded(14))
                    .padding(11)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .padding(.horizontal, 4)
    }

    private var quickKinds: [ServiceCatalog.Kind] {
        var list = ServiceCatalog.quick.compactMap(ServiceCatalog.kind)
        if !list.contains(kind) { list.insert(kind, at: 0) }
        return list
    }

    private var whenCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("WHEN").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
            if entry != nil {
                // Editing: just the date.
                HStack {
                    Text("Date").font(.system(size: 16))
                    Spacer()
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date).labelsHidden()
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(When.allCases, id: \.self) { option in
                            CheckChip(title: option == .today ? "Today (\(Date().formatted(date: .abbreviated, time: .omitted)))" : option.rawValue,
                                      selected: when == option) {
                                when = option
                                if option == .today { date = Date() }
                                if option == .yesterday { date = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date() }
                            }
                        }
                    }
                }
                if when == .other {
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                        .datePickerStyle(.graphical)
                }
            }
            OdometerField(label: "Odometer", text: $odometer, latest: car.odometerKm > 0 ? Units.displayDistance(km: car.odometerKm) : nil)
        }
        .formCard()
    }

    private var detailsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if itemized {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Parts and labor").font(.rounded(11, .semibold)).foregroundStyle(.secondary)
                    ForEach($items) { $item in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                TextField("Item, like Oil filter", text: $item.name).font(.rounded(13))
                                TextField("Qty", value: $item.quantity, format: .number).keyboardType(.decimalPad).frame(width: 44)
                                TextField("Price", value: $item.unitPrice, format: .number.precision(.fractionLength(2))).keyboardType(.decimalPad).frame(width: 76)
                                Button {
                                    items.removeAll { $0.id == item.id }
                                } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.red) }
                                .buttonStyle(.plain)
                            }
                            TextField("Part number (optional)", text: Binding(get: { $item.wrappedValue.partNumber ?? "" }, set: { $item.wrappedValue.partNumber = $0.isEmpty ? nil : $0 }))
                                .font(.rounded(11)).foregroundStyle(.secondary)
                                .textInputAutocapitalization(.characters).autocorrectionDisabled()
                        }
                        .padding(10)
                        .background(Color.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    Button {
                        items.append(.init(name: ""))
                    } label: { Label("Add a line", systemImage: "plus") }
                    .font(.rounded(12, .bold))
                    HStack {
                        Text("Total").font(.rounded(13, .bold))
                        Spacer()
                        Text(Units.money(items.reduce(0) { $0 + $1.total })).font(.rounded(14, .bold))
                    }
                }
            } else {
                FormLabel("Total cost")
                HStack(spacing: 2) {
                    Text("$")
                    TextField("0.00", text: $cost).keyboardType(.decimalPad)
                }
                .font(.system(size: 17)).formBox()
                Button {
                    itemized = true
                    if items.isEmpty {
                        items = [.init(name: kind.name, quantity: 1, unitPrice: parseNumber(cost) ?? 0)]
                    }
                } label: { Label("Break it down: parts and labor", systemImage: "list.bullet.rectangle") }
                .font(.system(size: 15, weight: .medium))
            }
            FormLabel("Notes")
            TextField("Like 0W-20 full synthetic, premium filter", text: $notes, axis: .vertical)
                .font(.system(size: 16)).formBox()
        }
        .formCard()
    }

    private var whoCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Who Did It").font(.system(size: 14)).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                CheckChip(title: "A shop", symbol: "building.2", selected: !diy) { diy = false }
                CheckChip(title: "I did it", symbol: "person.fill", selected: diy) { diy = true; shop = "" }
            }
            if !diy {
                HStack(spacing: 10) {
                    Image(systemName: "wrench.and.screwdriver.fill").foregroundStyle(.secondary)
                    TextField("Shop name", text: $shop)
                }
                .font(.system(size: 17)).formBox()
                if !shops.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(shops.sorted { $0.favorite && !$1.favorite }) { saved in
                                CheckChip(title: saved.name, symbol: saved.favorite ? "star.fill" : Shop.symbol(saved.kind), selected: shop == saved.name) {
                                    shop = saved.name
                                    if !saved.address.isEmpty { address = saved.address }
                                }
                            }
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                Image(systemName: "mappin").foregroundStyle(.secondary)
                TextField(diy ? "Where (optional)" : "Shop address (optional)", text: $address, axis: .vertical).lineLimit(1...2)
                CurrentLocationPill(busy: locating) { Task { await useCurrent() } }
            }
            .font(.system(size: 15)).formBox()
            if let place = spot ?? entry.flatMap({ e in e.latitude.flatMap { lat in e.longitude.map { CLLocationCoordinate2D(latitude: lat, longitude: $0) } } }) {
                PlaceMapStrip(coordinate: place, name: diy ? "" : shop)
            }
        }
        .formCard()
    }

    private func useCurrent() async {
        locating = true
        defer { locating = false }
        guard let here = await app.safety.currentLocation() else { return }
        spot = here.coordinate
        if let place = try? await CLGeocoder().reverseGeocodeLocation(here).first {
            address = FuelEditView.addressLine(MKPlacemark(placemark: place))
        }
    }

    private var receiptCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Receipt").font(.system(size: 14)).foregroundStyle(.secondary)
            if let receipt, let image = UIImage(data: receipt) {
                HStack(spacing: 10) {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: 52, height: 69).clipShape(RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 8) {
                        if let scanNote { Text(scanNote).font(.rounded(11)).foregroundStyle(Color.brand) }
                        HStack {
                            Button("Scan again") { scanning = true }
                            Button("Remove", role: .destructive) { self.receipt = nil }
                        }
                        .font(.rounded(12, .bold))
                    }
                }
            } else {
                if ReceiptScannerView.isAvailable {
                    Button {
                        scanning = true
                    } label: {
                        Label("Scan the receipt to fill this in", systemImage: "doc.text.viewfinder")
                    }
                    .buttonStyle(.pill(.soft))
                }
                PhotosPicker(selection: $pickedPhoto, matching: .images) {
                    Label("Add a photo instead", systemImage: "photo.badge.plus")
                }
                .font(.rounded(12, .bold))
                Text("Read on your phone: nothing leaves it.").font(.rounded(11)).foregroundStyle(.secondary)
            }
        }
        .formCard()
    }

    private var photosCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Photos").font(.system(size: 14)).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(photos.enumerated()), id: \.offset) { i, data in
                        if let image = UIImage(data: data) {
                            Color.clear.frame(width: 84, height: 84)
                                .overlay { Image(uiImage: image).resizable().scaledToFill() }
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(alignment: .topTrailing) {
                                    Button {
                                        withAnimation { _ = photos.remove(at: i) }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 20))
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.white, .black.opacity(0.6))
                                    }
                                    .padding(4)
                                    .accessibilityLabel("Remove photo")
                                }
                        }
                    }
                    PhotosPicker(selection: $pickedPhotos, maxSelectionCount: 20, matching: .images) {
                        VStack(spacing: 6) {
                            Image(systemName: "photo.badge.plus").font(.system(size: 20))
                            Text(photos.isEmpty ? "Add photos" : "Add more").font(.rounded(11, .semibold))
                        }
                        .foregroundStyle(Color.brand)
                        .frame(width: 84, height: 84)
                        .background(Color.brand.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
            Text("The part, the work, before and after: add as many as you like.").font(.rounded(11)).foregroundStyle(.secondary)
        }
        .formCard()
            .onChange(of: pickedPhotos) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        if let small = ReceiptScannerView.shrink(image) { photos.append(small) }
                    }
                }
                pickedPhotos = []
            }
        }
    }

    private var scheduleText: String {
        var parts: [String] = []
        if kind.everyMonths > 0 { parts.append("\(kind.everyMonths) months") }
        if kind.code == "engine_oil_filter" { parts.append(Format.distance(km: car.oilIntervalKm)) } else if kind.everyMiles > 0 { parts.append(Format.distance(km: kind.everyKm)) }
        return "Next one in " + parts.joined(separator: " or ") + ", whichever comes first. Change it in reminders."
    }

    // MARK: Load and save

    private func load() {
        if let entry {
            kind = entry.catalog
            if needsName || entry.kind != kind.name { customName = entry.kind }
            date = entry.date
            when = Calendar.current.isDateInToday(date) ? .today : Calendar.current.isDateInYesterday(date) ? .yesterday : .other
            odometer = numberText(entry.odometerKm.map { Units.displayDistance(km: $0) })
            cost = numberText(entry.cost, digits: 2)
            items = entry.lineItems
            itemized = !items.isEmpty
            diy = entry.diy
            shop = entry.shop
            notes = entry.notes
            receipt = entry.receipt
            address = entry.address
            photos = entry.photos
        } else {
            if let preset { kind = ServiceCatalog.find(code: preset, name: preset) }
            odometer = car.odometerKm > 0 ? numberText(Units.displayDistance(km: car.odometerKm)) : ""
        }
    }

    private func apply(_ found: ReceiptReader.ServiceFound) {
        if let total = found.total { cost = numberText(total, digits: 2) }
        if let km = found.odometer { odometer = numberText(km) }
        if let day = found.date { date = day; when = .other }
        if let name = found.shop, shop.isEmpty { shop = name; diy = false }
        if let kind = found.kind, entry == nil { self.kind = kind }
        scanNote = found.summary
    }

    private func save() {
        let name = needsName || (!customName.isEmpty && entry != nil) ? customName.trimmingCharacters(in: .whitespaces) : kind.name
        let target = entry ?? ServiceEntry(kind: name)
        if entry == nil {
            context.insert(target)
            target.car = car
        }
        target.kind = name.isEmpty ? kind.name : name
        target.code = kind.code
        target.category = kind.category == "mod" ? "mod" : kind.category == "repair" ? "repair" : "service"
        target.date = date
        target.odometerKm = parseNumber(odometer).map(Units.km(fromDisplay:))
        let cleanItems = items.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        target.lineItems = itemized ? cleanItems : []
        target.cost = itemized ? cleanItems.reduce(0) { $0 + $1.total } : parseNumber(cost)
        target.diy = diy
        target.shop = diy ? "" : shop.trimmingCharacters(in: .whitespaces)
        target.notes = notes
        target.receipt = receipt
        target.address = address
        if let spot, entry != nil || !Calendar.current.isDateInToday(date) {
            // Picked with "Use Current Location".
            target.latitude = spot.latitude
            target.longitude = spot.longitude
        }
        target.photos = photos
        // Only when it was done today: then where you are is where it happened.
        if entry == nil, Calendar.current.isDateInToday(date), let spot {
            target.latitude = spot.latitude
            target.longitude = spot.longitude
        }
        GarageSync.touch(target)
        car.noteOdometer(target.odometerKm)
        // Remember a new shop.
        if !target.shop.isEmpty, !shops.contains(where: { $0.name.caseInsensitiveCompare(target.shop) == .orderedSame }) {
            context.insert(Shop(name: target.shop))
        }
        if entry == nil, remindNext, kind.hasSchedule {
            Notifier.askPermission()
            car.scheduleNext(after: target, in: context)
        }
        try? context.save()
        dismiss()
    }
}

// MARK: - One job

struct ServiceDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var entry: ServiceEntry
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var showReceipt = false
    @State private var viewingPhoto: PhotoIndex?

    private var car: Car? { entry.car }

    /// The reminder this job feeds (oil change → next oil change).
    private var reminder: ReminderItem? {
        car?.openReminders.first { $0.code == entry.code && !entry.code.isEmpty }
    }

    /// When no reminder was made for this job, work its life out from the job itself.
    private var fromEntry: ReminderItem? {
        let kind = entry.catalog
        guard kind.hasSchedule else { return nil }
        let months = kind.everyMonths > 0 ? kind.everyMonths : nil
        var everyKm: Double? = kind.everyKm > 0 ? kind.everyKm : nil
        if kind.code == "engine_oil_filter", let car { everyKm = car.oilIntervalKm }
        let item = ReminderItem(
            title: kind.name,
            dueDate: months.flatMap { Calendar.current.date(byAdding: .month, value: $0, to: entry.date) },
            dueOdometerKm: everyKm.flatMap { every in entry.odometerKm.map { $0 + every } },
            repeatMonths: months,
            repeatKm: everyKm
        )
        item.code = kind.code
        return item
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                gauge
                HStack(spacing: 12) {
                    GarageTile(title: "Cost", value: entry.total.map(moneyShort) ?? "-", detail: entry.diy ? "Did it yourself" : "", symbol: "dollarsign.circle.fill", color: Color.brandSky)
                    GarageTile(title: "Date", value: entry.date.formatted(.dateTime.month(.abbreviated).day()), detail: entry.date.formatted(.dateTime.year()), symbol: "calendar", color: .blue)
                }
                if let km = entry.odometerKm {
                    infoRow("Odometer", Format.distance(km: km), "gauge.with.dots.needle.33percent", Color.brandSky)
                }
                if !entry.shop.isEmpty || entry.diy {
                    infoRow("Done by", entry.diy ? "You" : entry.shop, "person.fill", Color.brandDeep)
                }
                if let lat = entry.latitude, let lon = entry.longitude {
                    let spot = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                    Map(initialPosition: .region(MKCoordinateRegion(center: spot, latitudinalMeters: 600, longitudinalMeters: 600))) {
                        Marker(entry.shop.isEmpty ? entry.kind : entry.shop, systemImage: entry.catalog.symbol, coordinate: spot)
                            .tint(entry.catalog.color)
                    }
                    .frame(height: 139)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .allowsHitTesting(false)
                }
                if !entry.lineItems.isEmpty || entry.total != nil {
                    breakdown
                }
                if !entry.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Notes").font(.rounded(12, .semibold)).foregroundStyle(.secondary)
                        Text(entry.notes).font(.rounded(13))
                    }
                    .card()
                }
                if let data = entry.receipt, let image = UIImage(data: data) {
                    Button { showReceipt = true } label: {
                        HStack(spacing: 10) {
                            Image(uiImage: image).resizable().scaledToFill().frame(width: 46, height: 59).clipShape(RoundedRectangle(cornerRadius: 8))
                            Text("Receipt photo").font(.rounded(14, .bold))
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .card(padding: 12)
                    }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $showReceipt) {
                        ScrollView { Image(uiImage: image).resizable().scaledToFit().padding() }
                    }
                }
                if !entry.photos.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Photos").font(.rounded(12, .semibold)).foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            ForEach(Array(entry.photos.enumerated()), id: \.offset) { i, data in
                                if let image = UIImage(data: data) {
                                    Button { viewingPhoto = PhotoIndex(id: i) } label: {
                                        Color.clear.aspectRatio(1, contentMode: .fit)
                                            .overlay { Image(uiImage: image).resizable().scaledToFill() }
                                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .card()
                    .fullScreenCover(item: $viewingPhoto) { start in
                        PhotoPager(photos: entry.photos, start: start.id)
                    }
                }
                Button("Delete this record", role: .destructive) { confirmDelete = true }
                    .font(.rounded(13, .semibold))
                    .padding(.top, 8)
            }
            .padding(16)
        }
        .background(
            LinearGradient(colors: [entry.catalog.color.opacity(0.22), Color.hubBackground], startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
        )
        .navigationTitle(entry.kind)
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.default)
        .toolbar { Button("Edit") { editing = true } }
        .sheet(isPresented: $editing) {
            if let car { ServiceEditView(car: car, entry: entry) }
        }
        .confirmationDialog("Delete this \(entry.kind)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                GarageSync.forget(entry)
                context.delete(entry)
                try? context.save()
                dismiss()
            }
        }
    }

    @ViewBuilder
    private var gauge: some View {
        let kind = entry.catalog
        let odo = car?.odometerKm ?? 0
        let latest = car?.sortedServices.first { $0.catalog.code == kind.code } == entry
        if latest, kind.hasSchedule || reminder != nil, let reminder = reminder ?? fromEntry {
            let life = reminder.lifeLeft(odometerKm: odo)
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .trim(from: 0, to: 0.75)
                        .stroke(Color.chip, style: StrokeStyle(lineWidth: 18, lineCap: .round))
                        .rotationEffect(.degrees(135))
                    Circle()
                        .trim(from: 0, to: 0.75 * max(0.02, life ?? 0))
                        .stroke(
                            AngularGradient(colors: [kind.color.opacity(0.6), kind.color], center: .center, startAngle: .degrees(135), endAngle: .degrees(405)),
                            style: StrokeStyle(lineWidth: 18, lineCap: .round)
                        )
                        .rotationEffect(.degrees(135))
                    VStack(spacing: 2) {
                        Image(systemName: kind.symbol).font(.system(size: 28, weight: .semibold)).foregroundStyle(kind.color)
                        Text(life.map { "\(Int(($0 * 100).rounded()))%" } ?? "-").font(.rounded(30, .bold))
                        Text("life left").font(.rounded(11)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 172, height: 172)
                HStack(spacing: 14) {
                    if let km = reminder.kmLeft(odometerKm: odo) {
                        BigNumber(value: Units.number(Units.displayDistance(km: max(0, km))), unit: Units.distanceUnit, size: 24)
                    }
                    if let days = reminder.daysLeft() {
                        BigNumber(value: ReminderItem.span(days: max(0, days)).components(separatedBy: " ").first ?? "", unit: ReminderItem.span(days: max(0, days)).components(separatedBy: " ").dropFirst().joined(separator: " "), size: 24)
                    }
                }
                Text(reminder.nextText(odometerKm: odo)).font(.rounded(12, .semibold)).foregroundStyle(reminder.status(odometerKm: odo).color)
            }
            .padding(.vertical, 6)
        } else {
            VStack(spacing: 8) {
                KindIcon(kind: kind, size: 76)
                Text(entry.kind).font(.hubTitle)
            }
            .padding(.vertical, 8)
        }
    }

    private func infoRow(_ title: String, _ value: String, _ symbol: String, _ color: Color) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.rounded(12, .semibold)).foregroundStyle(.secondary)
                Text(value).font(.rounded(16, .bold))
            }
            Spacer()
            Image(systemName: symbol).foregroundStyle(color).font(.title3)
        }
        .card(padding: 14, radius: 22)
    }

    /// Looks like a paper receipt.
    private var breakdown: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cost breakdown").font(.rounded(15, .bold))
                    Text(entry.date.formatted(date: .abbreviated, time: .omitted)).font(.rounded(11)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "receipt").foregroundStyle(Color.brandDeep)
            }
            ForEach(entry.lineItems.isEmpty ? [ServiceEntry.LineItem(name: entry.kind, unitPrice: entry.cost ?? 0)] : entry.lineItems) { item in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(.rounded(12, .semibold))
                        if item.quantity != 1 {
                            Text("Qty \(Units.number(item.quantity, digits: item.quantity.rounded() == item.quantity ? 0 : 2)) · \(Units.money(item.unitPrice)) each")
                                .font(.rounded(11)).foregroundStyle(.secondary)
                        }
                        if let number = item.partNumber, !number.isEmpty {
                            Text("Part # \(number)").font(.rounded(10).monospaced()).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Text(Units.money(item.total)).font(.rounded(12, .semibold))
                }
            }
            Line().stroke(style: StrokeStyle(lineWidth: 1, dash: [5, 4])).foregroundStyle(.secondary.opacity(0.5)).frame(height: 1)
            HStack {
                Text("Total").font(.rounded(13)).foregroundStyle(.secondary)
                Spacer()
                Text(Units.money(entry.total ?? 0)).font(.rounded(21, .bold))
            }
        }
        .padding(15)
        .foregroundStyle(Color.black)
        .background(Color(white: 0.93), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .environment(\.colorScheme, .light)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: 0, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.width, y: rect.midY))
            return p
        }
    }
}

// MARK: - A vehicle's history

struct ServiceTimelineView: View {
    @Bindable var car: Car
    @State private var filter = "all"
    @State private var search = ""
    @State private var newest = true
    @State private var adding = false
    /// A day picked on the calendar (nil: every service).
    @State private var pickedDay: Date?
    @State private var month = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? Date()
    @State private var shareURL: URL?

    private var entries: [ServiceEntry] {
        let list = car.sortedServices.filter { entry in
            guard let pickedDay else { return true }
            return Calendar.current.isDate(entry.date, inSameDayAs: pickedDay)
        }.filter { entry in
            switch filter {
            case "service": return entry.category == "service"
            case "repair": return entry.category == "repair"
            case "mod": return entry.category == "mod"
            default: return true
            }
        }.filter { entry in
            search.isEmpty || [entry.kind, entry.shop, entry.notes].joined(separator: " ").localizedCaseInsensitiveContains(search)
                || entry.lineItems.contains { $0.name.localizedCaseInsensitiveContains(search) }
        }
        return newest ? list : list.reversed()
    }

    private var spent: Double { car.sortedServices.compactMap(\.total).reduce(0, +) }
    private var spentThisYear: Double {
        let year = Calendar.current.component(.year, from: Date())
        return car.sortedServices.filter { Calendar.current.component(.year, from: $0.date) == year }.compactMap(\.total).reduce(0, +)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ServiceCalendar(car: car, month: $month, picked: $pickedDay)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Spent on upkeep").font(.rounded(12, .semibold)).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline) {
                        Text(Units.money(spent)).font(.rounded(26, .bold))
                        Spacer()
                        if car.odometerKm > 0 {
                            Label(Format.distance(km: car.odometerKm), systemImage: "gauge.with.dots.needle.33percent")
                                .font(.rounded(12, .semibold)).foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                    HStack {
                        Text("This year ").foregroundStyle(.secondary) + Text(Units.money(spentThisYear)).bold()
                        Spacer()
                        Text("\(car.sortedServices.count) records").foregroundStyle(.secondary)
                    }
                    .font(.rounded(12))
                }
                .card()

                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search jobs, parts, shops or notes", text: $search)
                }
                .padding(10)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach([("all", "All"), ("service", "Upkeep"), ("repair", "Repairs"), ("mod", "Mods")], id: \.0) { id, label in
                                ChipButton(selected: filter == id) { filter = id } label: {
                                    Text(label).font(.system(size: 15, weight: .medium)).lineLimit(1).fixedSize()
                                }
                            }
                        }
                    }
                    Button {
                        newest.toggle()
                    } label: { Image(systemName: "arrow.up.arrow.down").padding(10).background(Color.card, in: Circle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(newest ? "Oldest first" : "Newest first")
                }

                if entries.isEmpty {
                    Text(car.sortedServices.isEmpty ? "Nothing logged yet. Tap + to log your first job." : "Nothing matches.")
                        .font(.rounded(12)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.top, 30)
                }
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    NavigationLink {
                        ServiceDetailView(entry: entry)
                    } label: {
                        TimelineCard(entry: entry, car: car, isLast: index == entries.count - 1)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .background(Color.hubBackground)
        .navigationTitle("Service History")
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.default)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if let shareURL {
                    ShareLink(item: shareURL) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Share, save or print all services")
                }
                Button { adding = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Log a service")
            }
        }
        .task(id: car.sortedServices.count) {
            shareURL = ResalePDF.make(car: car, receipts: false)
        }
        .onAppear {
            // Open on the month of the latest service.
            let cal = Calendar.current
            if let last = car.sortedServices.first?.date,
               let start = cal.date(from: cal.dateComponents([.year, .month], from: last)) { month = start }
        }
        .sheet(isPresented: $adding) { LogServiceSheet(car: car) }
    }
}

/// A dated card on the history line, with a "life left" bar for the latest of each job.
private struct TimelineCard: View {
    let entry: ServiceEntry
    let car: Car
    let isLast: Bool

    var body: some View {
        let kind = entry.catalog
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Circle().fill(kind.color).frame(width: 10, height: 10).padding(.top, 6)
                if !isLast { Rectangle().fill(kind.color.opacity(0.35)).frame(width: 2).frame(maxHeight: .infinity) }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(([entry.date.formatted(date: .abbreviated, time: .omitted)] + (entry.odometerKm.map { [Format.distance(km: $0)] } ?? [])).joined(separator: " · ").uppercased())
                    .font(.rounded(10, .bold)).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        KindIcon(kind: kind, size: 34)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(entry.kind).font(.rounded(14, .bold)).lineLimit(1)
                            if !entry.shop.isEmpty || entry.diy {
                                Text(entry.diy ? "Did it yourself" : entry.shop).font(.rounded(11)).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer()
                        if let total = entry.total { Text(Units.money(total)).font(.rounded(13, .bold)) }
                    }
                    if !entry.lineItems.isEmpty {
                        Text(entry.lineItems.map(\.name).joined(separator: " · ")).font(.rounded(11)).foregroundStyle(.secondary).lineLimit(2)
                    }
                    if let reminder = currentReminder {
                        let life = reminder.lifeLeft(odometerKm: car.odometerKm) ?? 0
                        HStack {
                            Text(reminder.nextText(odometerKm: car.odometerKm).replacingOccurrences(of: "Next in about ", with: "")).font(.rounded(11)).foregroundStyle(.secondary)
                            Spacer()
                            if let due = reminder.dueDate { Text("~" + due.formatted(.dateTime.month(.abbreviated).year())).font(.rounded(11)).foregroundStyle(.secondary) }
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.chip)
                                Capsule().fill(reminder.status(odometerKm: car.odometerKm) == .good ? kind.color : reminder.status(odometerKm: car.odometerKm).color)
                                    .frame(width: max(6, geo.size.width * life))
                            }
                        }
                        .frame(height: 7)
                    }
                }
                .card(padding: 14, radius: 20)
            }
            .padding(.bottom, 4)
        }
    }

    /// Only the latest record of a job shows the bar.
    private var currentReminder: ReminderItem? {
        guard !entry.code.isEmpty, car.sortedServices.first(where: { $0.code == entry.code }) == entry else { return nil }
        return car.openReminders.first { $0.code == entry.code }
    }
}

struct PhotoIndex: Identifiable { let id: Int }

/// Full-screen photos you swipe through.
struct PhotoPager: View {
    let photos: [Data]
    @State var start: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        TabView(selection: $start) {
            ForEach(Array(photos.enumerated()), id: \.offset) { i, data in
                if let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFit().tag(i)
                }
            }
        }
        .tabViewStyle(.page(indexDisplayMode: photos.count > 1 ? .always : .never))
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 40, height: 40).background(.ultraThinMaterial, in: Circle())
            }
            .padding()
            .accessibilityLabel("Close")
        }
    }
}


/// A strip of days for one month, with a dot on each day a service was done.
/// Tap a day to see just that day; arrows (or swiping) change the month.
struct ServiceCalendar: View {
    let car: Car
    @Binding var month: Date
    @Binding var picked: Date?

    private var cal: Calendar { Calendar.current }

    private var days: [Date] {
        guard let range = cal.range(of: .day, in: .month, for: month) else { return [] }
        return range.compactMap { cal.date(byAdding: .day, value: $0 - 1, to: month) }
    }

    private var serviceDays: Set<Date> {
        Set(car.sortedServices.map { cal.startOfDay(for: $0.date) })
    }

    var body: some View {
        let marked = serviceDays
        VStack(spacing: 10) {
            HStack {
                Button { step(-1) } label: { Image(systemName: "chevron.left").frame(width: 32, height: 32) }
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year())).font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { step(1) } label: { Image(systemName: "chevron.right").frame(width: 32, height: 32) }
            }
            .foregroundStyle(.secondary)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(days, id: \.self) { day in
                            let has = marked.contains(day)
                            let on = picked.map { cal.isDate($0, inSameDayAs: day) } ?? false
                            let today = cal.isDateInToday(day)
                            Button {
                                withAnimation(.snappy) { picked = on ? nil : day }
                            } label: {
                                VStack(spacing: 4) {
                                    Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.system(size: 12))
                                        .foregroundStyle(on ? Color.white.opacity(0.85) : .secondary)
                                    Text(day.formatted(.dateTime.day())).font(.system(size: 19, weight: on || today ? .bold : .regular))
                                    Circle().fill(has ? (on ? Color.white : Color.brand) : .clear).frame(width: 6, height: 6)
                                }
                                .foregroundStyle(on ? Color.white : .primary)
                                .frame(width: 40, height: 66)
                                .background(on ? Color.brand : today ? Color.chip : .clear, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .id(day)
                        }
                    }
                }
                .onAppear { scroll(proxy, animated: false) }
                .onChange(of: month) { scroll(proxy, animated: true) }
            }
            Button {
                withAnimation(.snappy) { picked = nil }
            } label: {
                Label(picked == nil ? "Viewing All Services (\(car.sortedServices.count))" : "View All Services (\(car.sortedServices.count))", systemImage: "list.bullet")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .overlay(Capsule().stroke(Color.primary.opacity(picked == nil ? 0.1 : 0.25), lineWidth: 1.5))
            }
            .buttonStyle(.plain)
            .disabled(picked == nil)
        }
        .card()
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in
            if abs(v.translation.width) > 80, abs(v.translation.height) < 40, v.startLocation.y < 50 { step(v.translation.width < 0 ? 1 : -1) }
        })
    }

    private func step(_ by: Int) {
        if let next = cal.date(byAdding: .month, value: by, to: month) { withAnimation(.snappy) { month = next } }
    }

    /// Show the picked day, today, or the latest service in this month.
    private func scroll(_ proxy: ScrollViewProxy, animated: Bool) {
        let inMonth = days
        let target = picked.flatMap { p in inMonth.first { cal.isDate($0, inSameDayAs: p) } }
            ?? inMonth.first { cal.isDateInToday($0) }
            ?? inMonth.last { serviceDays.contains($0) }
            ?? inMonth.first
        guard let target else { return }
        if animated { withAnimation { proxy.scrollTo(target, anchor: .center) } } else { proxy.scrollTo(target, anchor: .center) }
    }
}
