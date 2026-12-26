import Charts
import CoreLocation
import MapKit
import PhotosUI
import SwiftData
import SwiftUI

// The fuel journal: economy and price charts, totals, and every fill-up
// grouped by month. Plus the fill-up form.

/// MPG (or L/100 km) as a plain number for charts: higher is better in MPG.
private func economyValue(_ lPer100km: Double) -> Double {
    Units.gallons ? 235.214583 / lPer100km : Units.miles ? 282.480936 / lPer100km : lPer100km
}

private var economyUnit: String { Units.miles ? "MPG" : "L/100 km" }

struct FuelLogView: View {
    @Query(sort: \Car.createdAt) private var cars: [Car]
    /// One vehicle, or all of them when nil.
    @State var carID: UUID? = nil
    @State private var range = 6
    @State private var chart = "economy"
    @State private var grow = 0.0
    @State private var filter = "all"
    @State private var search = ""
    @State private var adding: Car?
    @State private var editing: FuelEntry?

    private var shown: [Car] { carID.flatMap { id in cars.filter { $0.id == id } } ?? cars }
    private var since: Date { Calendar.current.date(byAdding: .month, value: -range, to: Date()) ?? .distantPast }

    private var entries: [FuelEntry] {
        shown.flatMap { $0.fuelings ?? [] }
            .filter { filter == "all" || (filter == "full") == $0.fullTank }
            .filter { search.isEmpty || [$0.station, $0.notes, $0.grade, $0.car?.title ?? ""].joined(separator: " ").localizedCaseInsensitiveContains(search) }
            .sorted { $0.date > $1.date }
    }

    private var inRange: [FuelEntry] { shown.flatMap { $0.fuelings ?? [] }.filter { $0.date >= since } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if cars.count > 1 { carPicker }
                chartCard
                statsRow
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search stations or notes", text: $search)
                }
                .padding(10)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Picker("Show", selection: $filter) {
                    Text("All fill-ups").tag("all")
                    Text("Full tank").tag("full")
                    Text("Partial").tag("partial")
                }
                .pickerStyle(.segmented)

                if entries.isEmpty {
                    Text("No fill-ups yet. Tap + after you get gas.").font(.rounded(12)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.top, 30)
                }
                ForEach(months, id: \.self) { month in
                    let list = entries.filter { Calendar.current.isDate($0.date, equalTo: month, toGranularity: .month) }
                    HStack(alignment: .firstTextBaseline) {
                        Text(month.formatted(.dateTime.month(.wide).year())).font(.rounded(16, .bold))
                        Spacer()
                        Text(Units.money(list.compactMap(\.totalCost).reduce(0, +))).font(.rounded(12, .semibold)).foregroundStyle(.secondary)
                    }
                    .padding(.top, 6)
                    ForEach(list) { entry in
                        NavigationLink { FuelDetailView(entry: entry) } label: { FuelCard(entry: entry, showCar: carID == nil && cars.count > 1) }
                            .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
        .background(Color.hubBackground)
        .navigationTitle("Fuel")
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.default)
        .toolbar {
            Button {
                adding = shown.first
            } label: { Image(systemName: "plus") }
            .accessibilityLabel("Add a fill-up")
            .disabled(shown.isEmpty)
        }
        .sheet(item: $adding) { car in FuelEditView(car: car, entry: nil) }
        .sheet(item: $editing) { entry in
            if let car = entry.car { FuelEditView(car: car, entry: entry) }
        }
    }

    private var months: [Date] {
        var seen = Set<String>()
        return entries.compactMap { entry in
            let key = entry.date.formatted(.dateTime.year().month())
            guard seen.insert(key).inserted else { return nil }
            return Calendar.current.dateInterval(of: .month, for: entry.date)?.start
        }
    }

    private var carPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ChipButton(selected: carID == nil) { carID = nil } label: { Text("All vehicles") }
                ForEach(cars) { car in
                    ChipButton(selected: carID == car.id) { carID = car.id } label: { Text(car.title) }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Chart", selection: $chart) {
                    Text(Units.miles ? "MPG" : "Economy").tag("economy")
                    Text("Price").tag("price")
                    Text("Spend").tag("spend")
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)
                Spacer()
                Menu {
                    Picker("Range", selection: $range) {
                        Text("3 months").tag(3)
                        Text("6 months").tag(6)
                        Text("1 year").tag(12)
                        Text("All time").tag(600)
                    }
                } label: {
                    Label(range >= 600 ? "All" : range == 12 ? "1Y" : "\(range)M", systemImage: "chevron.down")
                        .labelStyle(.titleAndIcon).font(.rounded(11, .bold))
                }
            }
            headline
            Chart {
                switch chart {
                case "price":
                    ForEach(shown) { car in
                        ForEach((car.fuelings ?? []).filter { $0.date >= since && $0.pricePerLiter != nil }.sorted { $0.date < $1.date }) { f in
                            LineMark(x: .value("Date", f.date), y: .value("Price", Units.gallons ? f.pricePerLiter! * Units.litersPerGallon : f.pricePerLiter!))
                                .foregroundStyle(by: .value("Vehicle", car.title))
                                .interpolationMethod(.catmullRom)
                            PointMark(x: .value("Date", f.date), y: .value("Price", Units.gallons ? f.pricePerLiter! * Units.litersPerGallon : f.pricePerLiter!))
                                .foregroundStyle(by: .value("Vehicle", car.title))
                                .symbolSize(20)
                        }
                    }
                case "spend":
                    ForEach(inRange.filter { $0.totalCost != nil }) { f in
                        BarMark(x: .value("Month", f.date, unit: .month), y: .value("Spent", (f.totalCost ?? 0) * grow))
                            .foregroundStyle(Spend.Category.fuel.color.gradient)
                            .cornerRadius(5)
                    }
                default:
                    ForEach(shown) { car in
                        ForEach(car.economyPoints.filter { $0.date >= since }, id: \.date) { point in
                            LineMark(x: .value("Date", point.date), y: .value(economyUnit, economyValue(point.lPer100km)))
                                .foregroundStyle(by: .value("Vehicle", car.title))
                                .interpolationMethod(.catmullRom)
                            PointMark(x: .value("Date", point.date), y: .value(economyUnit, economyValue(point.lPer100km)))
                                .foregroundStyle(by: .value("Vehicle", car.title))
                                .symbolSize(20)
                        }
                    }
                }
            }
            .chartReveal(key: chart)
            .growIn($grow, key: chart)
            .chartLegend(shown.count > 1 && chart != "spend" ? .visible : .hidden)
            .chartYScale(domain: .automatic(includesZero: chart == "spend"))
            .frame(height: 156)
        }
        .card()
    }

    @ViewBuilder
    private var headline: some View {
        switch chart {
        case "price":
            let prices = inRange.compactMap(\.pricePerLiter)
            if !prices.isEmpty {
                let avg = prices.reduce(0, +) / Double(prices.count)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Average price").font(.rounded(11, .semibold)).foregroundStyle(.secondary)
                    Text(Units.unitPrice(perLiter: avg)).font(.rounded(25, .bold))
                    Text("Low \(Units.unitPrice(perLiter: prices.min()!)) · High \(Units.unitPrice(perLiter: prices.max()!))")
                        .font(.rounded(11)).foregroundStyle(.secondary)
                }
            }
        case "spend":
            let total = inRange.compactMap(\.totalCost).reduce(0, +)
            VStack(alignment: .leading, spacing: 2) {
                Text("Fuel spend").font(.rounded(11, .semibold)).foregroundStyle(.secondary)
                Text(Units.money(total)).font(.rounded(25, .bold))
                Text("About \(moneyShort(total / Double(max(1, min(range, monthsOfData))))) a month").font(.rounded(11)).foregroundStyle(.secondary)
            }
        default:
            let points = shown.flatMap(\.economyPoints).filter { $0.date >= since }
            VStack(alignment: .leading, spacing: 2) {
                Text("Average \(economyUnit)").font(.rounded(11, .semibold)).foregroundStyle(.secondary)
                if points.isEmpty {
                    Text("Needs two full-tank fill-ups").font(.rounded(14, .semibold))
                } else {
                    let avg = points.map { economyValue($0.lPer100km) }.reduce(0, +) / Double(points.count)
                    BigNumber(value: Units.number(avg, digits: 1), unit: economyUnit, size: 25)
                    Text("Full tank to full tank").font(.rounded(11)).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var monthsOfData: Int {
        guard let first = inRange.map(\.date).min() else { return 1 }
        return max(1, (Calendar.current.dateComponents([.month], from: first, to: Date()).month ?? 0) + 1)
    }

    private var statsRow: some View {
        let cost = inRange.compactMap(\.totalCost).reduce(0, +)
        let km = shown.reduce(0) { $0 + CostBook.distanceKm($1, from: since, to: Date()) }
        let fills = inRange.count
        let days = fills > 1 ? (inRange.map(\.date).max()!.timeIntervalSince(inRange.map(\.date).min()!) / 86400) / Double(fills - 1) : nil
        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                stat("creditcard", Units.money(cost), "Total cost")
                stat("road.lanes", "\(Units.number(Units.displayDistance(km: km))) \(Units.distanceUnit)", "Distance driven")
                stat("dollarsign.circle", km > 0 ? Units.money(cost / Units.displayDistance(km: km)) : "-", "Cost / \(Units.distanceUnit)")
            }
            HStack(spacing: 10) {
                stat("fuelpump", "\(fills)", "Fill-ups")
                stat("receipt", fills > 0 ? moneyShort(cost / Double(fills)) : "-", "Avg fill-up")
                stat("calendar", days.map { "\(Int($0.rounded())) days" } ?? "-", "Between fills")
            }
        }
    }

    private func stat(_ symbol: String, _ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.brandDeep)
                Text(value).font(.rounded(14, .bold)).lineLimit(1).minimumScaleFactor(0.6)
            }
            Text(label).font(.rounded(10)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
        .shadow(color: .black.opacity(0.04), radius: 5, y: 2)
    }
}

/// One fill-up: date, cost, price per gallon with a trend arrow, chips.
struct FuelCard: View {
    let entry: FuelEntry
    var showCar = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "fuelpump.fill")
                    .foregroundStyle(Spend.Category.fuel.color)
                    .frame(width: 28, height: 28)
                    .background(Spend.Category.fuel.color.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    if showCar, let car = entry.car { Text(car.title).font(.rounded(11, .bold)).foregroundStyle(Color.brand) }
                    Text(entry.station.isEmpty ? entry.date.formatted(date: .abbreviated, time: .omitted) : entry.station)
                        .font(.rounded(14, .bold)).lineLimit(1)
                    if !entry.station.isEmpty {
                        Text(entry.date.formatted(date: .abbreviated, time: .omitted)).font(.rounded(11)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    if let cost = entry.totalCost { Text(Units.money(cost)).font(.rounded(14, .bold)) }
                    Text(entry.fullTank ? "Full tank" : "Partial").font(.rounded(10)).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 6) {
                if let km = entry.odometerKm { InfoChip(text: Format.distance(km: km)) }
                InfoChip(text: "\(Units.number(Units.displayVolume(liters: entry.liters), digits: 2)) \(Units.volumeUnit)")
                if !entry.grade.isEmpty { InfoChip(text: entry.grade, symbol: "drop.fill") }
                Spacer(minLength: 0)
                if let price = entry.pricePerLiter {
                    HStack(spacing: 2) {
                        if let trend = priceTrend { Image(systemName: trend > 0 ? "arrow.up.right" : "arrow.down.right").foregroundStyle(trend > 0 ? .red : Color.brand) }
                        Text(Units.unitPrice(perLiter: price))
                    }
                    .font(.rounded(10, .semibold)).foregroundStyle(.secondary)
                }
            }
            if let economy = entry.car?.economy(of: entry) {
                HStack(spacing: 4) {
                    if let trend = economyTrend(economy) {
                        Image(systemName: trend ? "arrow.up.right" : "arrow.down.right").foregroundStyle(trend ? Color.brand : .red)
                    }
                    Text("\(Units.number(economyValue(economy), digits: 1)) \(economyUnit)")
                }
                .font(.rounded(11, .bold))
                .foregroundStyle(Color.brand)
            }
        }
        .card(padding: 14, radius: 22)
    }

    /// Up or down from the fill-up before.
    private var priceTrend: Double? {
        guard let car = entry.car, let price = entry.pricePerLiter else { return nil }
        let list = car.sortedFuelings
        guard let i = list.firstIndex(of: entry), i + 1 < list.count, let before = list[i + 1].pricePerLiter, abs(price - before) > 0.001 else { return nil }
        return price - before
    }

    /// Better (true) or worse than this car's average.
    private func economyTrend(_ economy: Double) -> Bool? {
        guard let average = entry.car?.averageLPer100km, abs(average - economy) > 0.05 else { return nil }
        return economy < average
    }
}

// MARK: - The fill-up form

struct FuelEditView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let car: Car
    let entry: FuelEntry?
    /// From the fill-up widget: open the receipt camera straight away.
    var scanFirst = false

    @State private var date = Date()
    @State private var amount = ""
    @State private var total = ""
    @State private var unitPrice = ""
    @State private var odometer = ""
    @State private var fullTank = true
    @State private var station = ""
    @State private var grade = ""
    @State private var notes = ""
    @State private var scanning = false
    @State private var scanNote: String?
    @State private var confirmDelete = false
    @State private var spot: CLLocationCoordinate2D?
    @State private var address = ""
    @State private var receipt: Data?
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var nearby: MKMapItem?
    @State private var locating = false

    private static let grades = ["Regular", "Midgrade", "Premium", "Diesel", "E85"]

    /// Stations used before, most-used first.
    private var knownStations: [String] {
        var counts: [String: Int] = [:]
        for f in car.fuelings ?? [] where !f.station.isEmpty { counts[f.station, default: 0] += 1 }
        return counts.sorted { $0.value > $1.value }.map(\.key).prefix(6).map { $0 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if ReceiptScannerView.isAvailable && entry == nil {
                        Button { scanning = true } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "doc.viewfinder").font(.system(size: 20))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Scan the receipt or pump").font(.system(size: 16, weight: .semibold))
                                    Text(scanNote ?? "The numbers fill in for you").font(.system(size: 12)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(.tertiary)
                            }
                            .foregroundStyle(.primary)
                            .padding(12)
                            .background(Color.brand.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    // When and the odometer
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Date & Time").font(.system(size: 16, weight: .semibold))
                            Spacer()
                            DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date).labelsHidden()
                            DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute).labelsHidden()
                        }
                        OdometerField(label: "Odometer", text: $odometer, latest: car.odometerKm > 0 ? Units.displayDistance(km: car.odometerKm) : nil)
                    }
                    .formCard()

                    // Money and fuel
                    VStack(alignment: .leading, spacing: 10) {
                        FormLabel("Total paid")
                        HStack(spacing: 2) {
                            Text("$").font(.system(size: 22, weight: .semibold))
                            TextField("0.00", text: $total).keyboardType(.decimalPad).font(.system(size: 22, weight: .semibold))
                        }
                        .formBox(minHeight: 52)
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                FormLabel(Units.gallons ? "Gallons" : "Liters")
                                HStack(spacing: 4) {
                                    TextField("0.000", text: $amount).keyboardType(.decimalPad).fixedSize()
                                    Text(Units.volumeUnit).foregroundStyle(.secondary)
                                    Spacer(minLength: 0)
                                }
                                .font(.system(size: 17)).formBox()
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                FormLabel("Price per \(Units.volumeUnit)")
                                HStack(spacing: 2) {
                                    Text("$")
                                    TextField("0.000", text: $unitPrice).keyboardType(.decimalPad).fixedSize()
                                    Text("/ \(Units.volumeUnit)").foregroundStyle(.secondary)
                                    Spacer(minLength: 0)
                                }
                                .font(.system(size: 17)).formBox()
                            }
                        }
                        Text("Fill any two, and the third is worked out.").font(.system(size: 13)).foregroundStyle(.secondary)
                        Divider().padding(.vertical, 2)
                        FormLabel("Fuel type")
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Self.grades, id: \.self) { option in
                                    CheckChip(title: option, selected: grade == option) { grade = grade == option ? "" : option }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        Toggle(isOn: $fullTank) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Filled the tank").font(.system(size: 16, weight: .semibold))
                                Text(estimateLine).font(.system(size: 13)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .formCard()

                    // Where
                    VStack(alignment: .leading, spacing: 10) {
                        FormLabel("Station & Location")
                        HStack(spacing: 10) {
                            Image(systemName: "fuelpump.fill").foregroundStyle(.secondary)
                            TextField("Like Speedway or Costco", text: $station)
                        }
                        .font(.system(size: 17)).formBox()
                        if !knownStations.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(knownStations, id: \.self) { name in
                                        CheckChip(title: name, symbol: "fuelpump", selected: station == name) { station = name }
                                    }
                                }
                            }
                        }
                        locationRow
                        HStack(spacing: 10) {
                            Image(systemName: "mappin").foregroundStyle(.secondary)
                            TextField("Address", text: $address, axis: .vertical).lineLimit(1...2)
                            CurrentLocationPill(busy: locating) { Task { await locate(force: true) } }
                        }
                        .font(.system(size: 15)).formBox()
                        if let place = spot ?? entry.flatMap({ e in e.latitude.flatMap { lat in e.longitude.map { CLLocationCoordinate2D(latitude: lat, longitude: $0) } } }) {
                            PlaceMapStrip(coordinate: place, name: station)
                        }
                    }
                    .formCard()

                    // Notes and receipt
                    VStack(alignment: .leading, spacing: 10) {
                        FormLabel("Notes")
                        TextField("Optional notes, pump #, etc.", text: $notes, axis: .vertical)
                            .font(.system(size: 16)).formBox()
                        FormLabel("Receipt photo")
                        if let receipt, let image = UIImage(data: receipt) {
                            HStack(spacing: 12) {
                                Image(uiImage: image).resizable().scaledToFill().frame(width: 49, height: 66).clipShape(RoundedRectangle(cornerRadius: 8))
                                Button("Remove", role: .destructive) { self.receipt = nil }.font(.system(size: 15, weight: .semibold))
                                Spacer()
                            }
                        } else {
                            PhotosPicker(selection: $pickedPhoto, matching: .images) {
                                HStack(spacing: 10) {
                                    Image(systemName: "camera.fill")
                                    Text("Add receipt photo")
                                    Spacer()
                                }
                                .font(.system(size: 16, weight: .medium)).foregroundStyle(.primary)
                                .formBox()
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .formCard()

                    if entry != nil {
                        Button("Delete this fill-up", role: .destructive) { confirmDelete = true }
                            .font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .background(Color.hubBackground)
            .saveBar(entry == nil ? "Save Fuel Up" : "Save Changes", enabled: resolvedAmount != nil, action: save)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(car.subtitle ?? car.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                        Text(entry == nil ? "New Fuel Up" : "Edit Fuel Up").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(resolvedAmount == nil) }
            }
            .onAppear(perform: load)
            .task {
                // Save where the fill-up happened, and offer the gas station there.
                guard entry == nil else { return }
                await locate()
            }
            .onChange(of: pickedPhoto) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        receipt = ReceiptScannerView.shrink(image)
                    }
                }
            }
            .onChange(of: total) { _, _ in fillThird() }
            .onChange(of: amount) { _, _ in fillThird() }
            .task {
                // Opened from the fill-up widget: straight to the receipt camera.
                guard scanFirst, entry == nil, ReceiptScannerView.isAvailable else { return }
                try? await Task.sleep(for: .milliseconds(450))
                scanning = true
            }
            .sheet(isPresented: $scanning) {
                ReceiptScannerView(onText: { lines in
                    scanning = false
                    apply(ReceiptReader.read(lines))
                }, onImage: { receipt = $0 })
                .ignoresSafeArea()
            }
            .confirmationDialog("Delete this fill-up?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let entry {
                        GarageSync.forget(entry)
                        context.delete(entry)
                        try? context.save()
                    }
                    dismiss()
                }
            }
        }
    }

    @ViewBuilder
    private var locationRow: some View {
        if locating {
            HStack(spacing: 8) {
                ProgressView()
                Text("Finding where you are…").font(.rounded(11)).foregroundStyle(.secondary)
            }
        } else if let nearby, let name = nearby.name, station != name {
            Button {
                station = name
                address = Self.addressLine(nearby.placemark)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "fuelpump.circle.fill").font(.title2).foregroundStyle(Spend.Category.fuel.color)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("At \(name)?").font(.rounded(13, .bold))
                        Text(Self.addressLine(nearby.placemark)).font(.rounded(11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text("Use").font(.rounded(11, .bold)).foregroundStyle(Color.brand)
                }
                .padding(10)
                .background(Color.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
        } else if spot != nil || entry?.latitude != nil {
            Label(address.isEmpty ? "Location saved" : address, systemImage: "location.fill")
                .font(.rounded(11, .semibold)).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    /// Where you are now, and the nearest gas station (within a few hundred feet).
    private func locate(force: Bool = false) async {
        if force { address = "" ; nearby = nil }
        locating = true
        defer { locating = false }
        guard let here = await app.safety.currentLocation() else { return }
        spot = here.coordinate
        let request = MKLocalPointsOfInterestRequest(center: here.coordinate, radius: 250)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.gasStation, .evCharger])
        let found = (try? await MKLocalSearch(request: request).start())?.mapItems ?? []
        nearby = found.min { a, b in
            here.distance(from: CLLocation(latitude: a.placemark.coordinate.latitude, longitude: a.placemark.coordinate.longitude))
                < here.distance(from: CLLocation(latitude: b.placemark.coordinate.latitude, longitude: b.placemark.coordinate.longitude))
        }
        if let nearby, station.isEmpty, let name = nearby.name {
            station = name
            address = Self.addressLine(nearby.placemark)
        } else if address.isEmpty, let place = try? await CLGeocoder().reverseGeocodeLocation(here).first {
            address = Self.addressLine(MKPlacemark(placemark: place))
        }
    }

    static func addressLine(_ place: MKPlacemark) -> String {
        let street = [place.subThoroughfare, place.thoroughfare].compactMap { $0 }.joined(separator: " ")
        return [street, place.locality, place.administrativeArea].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// "Full tanks give your MPG (~29.8 MPG estimated)".
    private var estimateLine: String {
        let base = "Full tanks give your \(economyUnit)"
        guard fullTank, let shown = resolvedAmount, let odo = parseNumber(odometer).map(Units.km(fromDisplay:)) else { return base + "." }
        let previous = car.sortedFuelings.first { $0 !== entry && $0.fullTank && $0.date < date && ($0.odometerKm ?? 0) > 0 }
        guard let from = previous?.odometerKm, odo > from else { return base + "." }
        let liters = Units.liters(fromDisplay: shown)
        guard liters > 0 else { return base + "." }
        return base + " (~\(Format.economy(lPer100km: liters / (odo - from) * 100)) estimated)."
    }

    /// Price per unit, from the total and amount when both are there.
    private func fillThird() {
        if let t = parseNumber(total), let a = parseNumber(amount), a > 0, unitPrice.isEmpty || autoPrice {
            unitPrice = numberText(t / a, digits: 3)
            autoPrice = true
        }
    }

    @State private var autoPrice = false

    private var resolvedAmount: Double? {
        if let a = parseNumber(amount), a > 0 { return a }
        if let t = parseNumber(total), let p = parseNumber(unitPrice), p > 0 { return t / p }
        return nil
    }

    private func load() {
        odometer = ""
        grade = car.sortedFuelings.first?.grade ?? ""
        guard let entry else { return }
        date = entry.date
        amount = numberText(Units.displayVolume(liters: entry.liters), digits: 3)
        total = numberText(entry.totalCost, digits: 2)
        if let perL = entry.pricePerLiter {
            unitPrice = numberText(Units.gallons ? perL * Units.litersPerGallon : perL, digits: 3)
        }
        odometer = numberText(entry.odometerKm.map { Units.displayDistance(km: $0) })
        fullTank = entry.fullTank
        station = entry.station
        grade = entry.grade
        notes = entry.notes
        address = entry.address
        receipt = entry.receipt
    }

    private func apply(_ found: ReceiptReader.Found) {
        var parts: [String] = []
        if let a = found.amount { amount = numberText(a, digits: 3); parts.append("amount") }
        if let p = found.unitPrice { unitPrice = numberText(p, digits: 3); parts.append("price") }
        if let t = found.total { total = numberText(t, digits: 2); parts.append("total") }
        if let s = found.station, station.isEmpty { station = s }
        scanNote = parts.isEmpty ? "Couldn't read the numbers. Type them in instead." : "Read the " + parts.joined(separator: ", ") + ". Check them."
    }

    private func save() {
        guard let shown = resolvedAmount else { return }
        let liters = Units.liters(fromDisplay: shown)
        var cost = parseNumber(total)
        if cost == nil, let p = parseNumber(unitPrice) { cost = p * shown }
        let target = entry ?? FuelEntry(liters: liters)
        if entry == nil {
            context.insert(target)
            target.car = car
        }
        if let spot {
            target.latitude = spot.latitude
            target.longitude = spot.longitude
        }
        target.date = date
        target.liters = liters
        target.totalCost = cost
        target.odometerKm = parseNumber(odometer).map(Units.km(fromDisplay:))
        target.fullTank = fullTank
        target.station = station.trimmingCharacters(in: .whitespaces)
        target.grade = grade
        target.notes = notes
        target.address = address
        target.receipt = receipt
        GarageSync.touch(target)
        car.noteOdometer(target.odometerKm)
        if fullTank {
            car.fuelLevelPct = 100
            car.fuelUpdated = date
        }
        try? context.save()
        dismiss()
    }
}


// MARK: - One fill-up

struct FuelDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var entry: FuelEntry
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var showReceipt = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                FuelReceipt(entry: entry)
                    .padding(.top, 4)
                if let tank = TankRange(entry: entry) { TankRangeCard(range: tank) }
                if let mpg = entry.car?.economy(of: entry) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Units.miles ? "Fuel economy" : "Fuel use").font(.rounded(12, .semibold)).foregroundStyle(.secondary)
                            Text(Units.number(Units.gallons ? 235.214583 / mpg : Units.miles ? 282.480936 / mpg : mpg, digits: 1))
                                .font(.figure(34))
                            + Text(Units.gallons ? " mpg" : Units.miles ? " mpg" : " L/100km").font(.rounded(14)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        GTIcon(name: "tile-mpg", symbol: "leaf.fill", size: 28).foregroundStyle(Color.brand)
                    }
                    .card()
                }
                if !entry.notes.isEmpty { Text(entry.notes).font(.rounded(13)).card() }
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
                    .sheet(isPresented: $showReceipt) { ScrollView { Image(uiImage: image).resizable().scaledToFit().padding() } }
                }
                Button("Delete this fill-up", role: .destructive) { confirmDelete = true }
                    .font(.rounded(13, .semibold)).frame(maxWidth: .infinity).padding(.top, 6)
            }
            .padding(16)
        }
        .background(
            LinearGradient(colors: [Spend.Category.fuel.color.opacity(0.22), Color.hubBackground], startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
        )
        .navigationTitle("Fuel")
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.default)
        .toolbar { Button("Edit") { editing = true } }
        .sheet(isPresented: $editing) {
            if let car = entry.car { FuelEditView(car: car, entry: entry) }
        }
        .confirmationDialog("Delete this fill-up?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                GarageSync.forget(entry)
                context.delete(entry)
                try? context.save()
                dismiss()
            }
        }
    }
}


// MARK: - The receipt

/// A fill-up drawn like a paper receipt: where, the numbers, a torn edge and
/// the total. The map is a still picture of where you filled up.
struct FuelReceipt: View {
    let entry: FuelEntry
    @State private var mapImage: UIImage?
    @State private var appeared = false

    private let paper = Color(red: 0.93, green: 0.93, blue: 0.91)
    private let ink = Color(red: 0.12, green: 0.12, blue: 0.13)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if entry.latitude != nil {
                ZStack(alignment: .bottomTrailing) {
                    Group {
                        if let mapImage {
                            Image(uiImage: mapImage).resizable().scaledToFill()
                        } else {
                            Rectangle().fill(.gray.opacity(0.25)).overlay(ProgressView())
                        }
                    }
                    .frame(height: 123)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .overlay {
                        Image(systemName: "fuelpump.circle.fill")
                            .font(.system(size: 28))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Spend.Category.fuel.color)
                            .shadow(radius: 3)
                    }
                    Button(action: openInMaps) {
                        Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.rounded(11, .bold))
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    .padding(10)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.station.isEmpty ? "Fill-up" : entry.station).font(.sentient(21, .bold))
                        Text(entry.date.formatted(.dateTime.month(.abbreviated).day().year().hour().minute()))
                            .font(.rounded(12)).opacity(0.6)
                        if !entry.address.isEmpty {
                            Text(entry.address).font(.rounded(11)).opacity(0.6).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer()
                    GTIcon(name: "svc-fuel", symbol: "fuelpump.fill", size: 26)
                }
                .padding(.bottom, 18)
                row("Odometer", entry.odometerKm.map { "\(Units.number(Units.displayDistance(km: $0))) \(Units.distanceUnit)" })
                row("Grade", entry.grade.isEmpty ? nil : entry.grade)
                row("Volume", "\(Units.number(Units.displayVolume(liters: entry.liters), digits: 3)) \(Units.volumeUnit)")
                row("Price per \(Units.volumeUnit)", entry.pricePerLiter.map(Units.unitPrice(perLiter:)))
                row("Fill", entry.fullTank ? "Full tank" : "Partial")
                TearLine()
                    .padding(.vertical, 15)
                    .padding(.horizontal, -22)
                HStack(alignment: .firstTextBaseline) {
                    Text("Total").font(.rounded(16)).opacity(0.6)
                    Spacer()
                    Text(entry.totalCost.map(Units.money) ?? "—")
                        .font(.sentient(34, .bold))
                        .contentTransition(.numericText())
                }
                .padding(.bottom, 8)
            }
            .padding(18)
        }
        .foregroundStyle(ink)
        .background(paper)
        .clipShape(ReceiptShape())
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        .scaleEffect(appeared ? 1 : 0.96, anchor: .top)
        .opacity(appeared ? 1 : 0)
        .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { appeared = true } }
        .task { await loadMap() }
    }

    @ViewBuilder private func row(_ label: String, _ value: String?) -> some View {
        if let value {
            HStack {
                Text(label).opacity(0.6)
                Spacer()
                Text(value).fontWeight(.semibold)
            }
            .font(.rounded(14))
            .padding(.vertical, 7)
        }
    }

    private func openInMaps() {
        guard let lat = entry.latitude, let lon = entry.longitude else { return }
        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)))
        item.name = entry.station.isEmpty ? "Fill-up" : entry.station
        item.openInMaps()
    }

    private func loadMap() async {
        guard mapImage == nil, let lat = entry.latitude, let lon = entry.longitude else { return }
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: lat, longitude: lon), latitudinalMeters: 500, longitudinalMeters: 500)
        options.size = CGSize(width: 400, height: 160)
        options.pointOfInterestFilter = .includingAll
        options.traitCollection = UITraitCollection(userInterfaceStyle: .light)
        if let shot = try? await MKMapSnapshotter(options: options).start() {
            withAnimation(.easeIn(duration: 0.25)) { mapImage = shot.image }
        }
    }
}

/// Rounded top, zig-zag bottom edge.
struct ReceiptShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let radius: CGFloat = 26
        let tooth: CGFloat = 9
        path.move(to: CGPoint(x: 0, y: rect.maxY - tooth))
        path.addLine(to: CGPoint(x: 0, y: radius))
        path.addQuadCurve(to: CGPoint(x: radius, y: 0), control: .zero)
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: 0))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: radius), control: CGPoint(x: rect.maxX, y: 0))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - tooth))
        let count = max(1, Int(rect.width / (tooth * 1.4)))
        let step = rect.width / CGFloat(count)
        var x = rect.maxX
        for _ in 0..<count {
            path.addLine(to: CGPoint(x: x - step / 2, y: rect.maxY))
            path.addLine(to: CGPoint(x: x - step, y: rect.maxY - tooth))
            x -= step
        }
        path.closeSubpath()
        return path
    }
}

/// The dashed line with punched holes at each end.
private struct TearLine: View {
    var body: some View {
        HStack(spacing: 0) {
            Circle().fill(Color.hubBackground).frame(width: 22, height: 22).offset(x: -11)
            Line()
                .stroke(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .frame(height: 1.5)
                .opacity(0.3)
            Circle().fill(Color.hubBackground).frame(width: 22, height: 22).offset(x: 11)
        }
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: 0, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
        }
    }
}

// MARK: - How far a tank goes

/// How far this tank went, against your shortest, average and longest.
struct TankRange {
    let distanceKm: Double
    let minKm: Double
    let maxKm: Double
    let averageKm: Double

    /// Distances between full fill-ups, by the fill-up that ended each one.
    static func all(_ car: Car) -> [UUID: Double] {
        let fills = (car.fuelings ?? []).filter { $0.odometerKm != nil }.sorted { ($0.odometerKm ?? 0) < ($1.odometerKm ?? 0) }
        var out: [UUID: Double] = [:]
        var lastFull: Double?
        for fill in fills {
            guard let km = fill.odometerKm else { continue }
            if let lastFull, fill.fullTank, km > lastFull { out[fill.id] = km - lastFull }
            if fill.fullTank { lastFull = km }
        }
        return out
    }

    init?(entry: FuelEntry) {
        guard let car = entry.car else { return nil }
        let ranges = Self.all(car)
        guard let this = ranges[entry.id], ranges.count >= 2 else { return nil }
        let values = Array(ranges.values)
        distanceKm = this
        minKm = values.min() ?? this
        maxKm = values.max() ?? this
        averageKm = values.reduce(0, +) / Double(values.count)
    }
}

struct TankRangeCard: View {
    let range: TankRange
    @State private var shown = false

    private func d(_ km: Double) -> String { Units.number(Units.displayDistance(km: km)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("This tank").font(.rounded(14, .semibold)).foregroundStyle(.secondary)
                Spacer()
                GTIcon(name: "tile-trips", symbol: "point.topleft.down.to.point.bottomright.curvepath.fill", size: 22).foregroundStyle(.blue)
            }
            (Text(d(range.distanceKm)).font(.figure(46)) + Text(" \(Units.distanceUnit)").font(.rounded(18)).foregroundStyle(.secondary))
            GeometryReader { geo in
                let span = max(range.maxKm - range.minKm, 1)
                let lo = geo.size.width * 0.1, hi = geo.size.width * 0.9
                let x: (Double) -> CGFloat = { km in lo + (hi - lo) * CGFloat((km - range.minKm) / span) }
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.chip).frame(height: 8)
                    Capsule().fill(Color.blue.opacity(0.7))
                        .frame(width: shown ? hi - lo : 0, height: 8)
                        .offset(x: lo)
                    Rectangle().fill(.secondary).frame(width: 2, height: 16).offset(x: x(range.averageKm) - 1)
                    VStack(spacing: 4) {
                        Text(d(range.distanceKm)).font(.rounded(11, .bold))
                        Capsule().fill(Color.primary).frame(width: 4, height: 22)
                    }
                    .offset(x: (shown ? x(range.distanceKm) : lo) - 14, y: -14)
                    .frame(width: 28)
                }
                .frame(height: 33)
            }
            .frame(height: 33)
            HStack {
                Text(d(range.minKm)); Spacer(); Text("avg \(d(range.averageKm))"); Spacer(); Text(d(range.maxKm))
            }
            .font(.rounded(11)).foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            (Text("Your average tank goes ") + Text("\(d(range.averageKm)) \(Units.distanceUnit)").bold() + Text("."))
                .font(.rounded(13)).foregroundStyle(.secondary)
        }
        .card()
        .onAppear { withAnimation(.spring(response: 0.9, dampingFraction: 0.8).delay(0.2)) { shown = true } }
    }
}
