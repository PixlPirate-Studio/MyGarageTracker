import Charts
import CoreLocation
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
            VStack(alignment: .leading, spacing: 14) {
                if cars.count > 1 { carPicker }
                chartCard
                statsRow
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search stations or notes", text: $search)
                }
                .padding(12)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Picker("Show", selection: $filter) {
                    Text("All fill-ups").tag("all")
                    Text("Full tank").tag("full")
                    Text("Partial").tag("partial")
                }
                .pickerStyle(.segmented)

                if entries.isEmpty {
                    Text("No fill-ups yet. Tap + after you get gas.").font(.rounded(15)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.top, 30)
                }
                ForEach(months, id: \.self) { month in
                    let list = entries.filter { Calendar.current.isDate($0.date, equalTo: month, toGranularity: .month) }
                    HStack(alignment: .firstTextBaseline) {
                        Text(month.formatted(.dateTime.month(.wide).year())).font(.rounded(20, .heavy))
                        Spacer()
                        Text(Units.money(list.compactMap(\.totalCost).reduce(0, +))).font(.rounded(15, .semibold)).foregroundStyle(.secondary)
                    }
                    .padding(.top, 6)
                    ForEach(list) { entry in
                        Button { editing = entry } label: { FuelCard(entry: entry, showCar: carID == nil && cars.count > 1) }
                            .buttonStyle(.plain)
                    }
                }
            }
            .padding(20)
        }
        .background(Color.hubBackground)
        .navigationTitle("Fuel")
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.rounded)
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
                        .labelStyle(.titleAndIcon).font(.rounded(14, .bold))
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
                        BarMark(x: .value("Month", f.date, unit: .month), y: .value("Spent", f.totalCost ?? 0))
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
            .chartLegend(shown.count > 1 && chart != "spend" ? .visible : .hidden)
            .chartYScale(domain: .automatic(includesZero: chart == "spend"))
            .frame(height: 190)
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
                    Text("Average price").font(.rounded(14, .semibold)).foregroundStyle(.secondary)
                    Text(Units.unitPrice(perLiter: avg)).font(.rounded(30, .heavy))
                    Text("Low \(Units.unitPrice(perLiter: prices.min()!)) · High \(Units.unitPrice(perLiter: prices.max()!))")
                        .font(.rounded(13)).foregroundStyle(.secondary)
                }
            }
        case "spend":
            let total = inRange.compactMap(\.totalCost).reduce(0, +)
            VStack(alignment: .leading, spacing: 2) {
                Text("Fuel spend").font(.rounded(14, .semibold)).foregroundStyle(.secondary)
                Text(Units.money(total)).font(.rounded(30, .heavy))
                Text("About \(moneyShort(total / Double(max(1, min(range, monthsOfData))))) a month").font(.rounded(13)).foregroundStyle(.secondary)
            }
        default:
            let points = shown.flatMap(\.economyPoints).filter { $0.date >= since }
            VStack(alignment: .leading, spacing: 2) {
                Text("Average \(economyUnit)").font(.rounded(14, .semibold)).foregroundStyle(.secondary)
                if points.isEmpty {
                    Text("Needs two full-tank fill-ups").font(.rounded(17, .semibold))
                } else {
                    let avg = points.map { economyValue($0.lPer100km) }.reduce(0, +) / Double(points.count)
                    BigNumber(value: Units.number(avg, digits: 1), unit: economyUnit, size: 30)
                    Text("Full tank to full tank").font(.rounded(13)).foregroundStyle(.secondary)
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
                stat(Units.money(cost), "Total cost")
                stat(Units.number(Units.displayDistance(km: km)), "\(Units.distanceUnit) driven")
                stat(km > 0 ? Units.money(cost / Units.displayDistance(km: km)) : "-", "Per \(Units.distanceUnit)")
            }
            HStack(spacing: 10) {
                stat("\(fills)", "Fill-ups")
                stat(fills > 0 ? moneyShort(cost / Double(fills)) : "-", "Avg fill-up")
                stat(days.map { "\(Int($0.rounded())) days" } ?? "-", "Between fills")
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.rounded(17, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.rounded(12)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                    .frame(width: 34, height: 34)
                    .background(Spend.Category.fuel.color.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    if showCar, let car = entry.car { Text(car.title).font(.rounded(13, .bold)).foregroundStyle(Color.brand) }
                    Text(entry.station.isEmpty ? entry.date.formatted(date: .abbreviated, time: .omitted) : entry.station)
                        .font(.rounded(17, .bold)).lineLimit(1)
                    if !entry.station.isEmpty {
                        Text(entry.date.formatted(date: .abbreviated, time: .omitted)).font(.rounded(13)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    if let cost = entry.totalCost { Text(Units.money(cost)).font(.rounded(17, .heavy)) }
                    Text(entry.fullTank ? "Full tank" : "Partial").font(.rounded(12)).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 6) {
                if let km = entry.odometerKm { InfoChip(text: Format.distance(km: km)) }
                InfoChip(text: "\(Units.number(Units.displayVolume(liters: entry.liters), digits: 2)) \(Units.volumeUnit)")
                if !entry.grade.isEmpty { InfoChip(text: entry.grade, symbol: "drop.fill") }
                Spacer(minLength: 0)
                if let price = entry.pricePerLiter {
                    HStack(spacing: 2) {
                        if let trend = priceTrend { Image(systemName: trend > 0 ? "arrow.up.right" : "arrow.down.right").foregroundStyle(trend > 0 ? .red : .green) }
                        Text(Units.unitPrice(perLiter: price))
                    }
                    .font(.rounded(12, .semibold)).foregroundStyle(.secondary)
                }
            }
            if let economy = entry.car?.economy(of: entry) {
                HStack(spacing: 4) {
                    if let trend = economyTrend(economy) {
                        Image(systemName: trend ? "arrow.up.right" : "arrow.down.right").foregroundStyle(trend ? .green : .red)
                    }
                    Text("\(Units.number(economyValue(economy), digits: 1)) \(economyUnit)")
                }
                .font(.rounded(13, .bold))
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
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let car: Car
    let entry: FuelEntry?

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
                VStack(alignment: .leading, spacing: 16) {
                    if ReceiptScannerView.isAvailable && entry == nil {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Less typing", systemImage: "viewfinder").font(.rounded(18, .bold))
                            Text("Scan the receipt or the pump and the numbers fill in.").font(.rounded(14)).foregroundStyle(.secondary)
                            Button { scanning = true } label: { Label("Scan receipt", systemImage: "camera.fill") }
                                .buttonStyle(.pill(.brand))
                            if let scanNote { Text(scanNote).font(.rounded(13)).foregroundStyle(.green) }
                        }
                        .card()
                        .background(Color.brand.opacity(0.08).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)))
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        DatePicker("Date", selection: $date).font(.rounded(16, .semibold))
                        OdometerField(label: "Odometer", text: $odometer, latest: car.odometerKm > 0 ? Units.displayDistance(km: car.odometerKm) : nil)
                    }
                    .card()

                    VStack(alignment: .leading, spacing: 14) {
                        CardField(label: "Total paid", prompt: "0.00", text: $total, keyboard: .decimalPad)
                        HStack(spacing: 10) {
                            CardField(label: Units.gallons ? "Gallons" : "Litres", prompt: "0.000", text: $amount, keyboard: .decimalPad)
                            CardField(label: "Price per \(Units.volumeUnit)", prompt: "0.000", text: $unitPrice, keyboard: .decimalPad)
                        }
                        Text("Fill any two and the third is worked out.").font(.rounded(13)).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Fuel type").font(.rounded(14, .semibold)).foregroundStyle(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Self.grades, id: \.self) { option in
                                        ChipButton(selected: grade == option) { grade = grade == option ? "" : option } label: { Text(option) }
                                    }
                                }
                                .padding(.vertical, 3)
                            }
                        }
                        Toggle(isOn: $fullTank) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Filled the tank").font(.rounded(16, .semibold))
                                Text("Full tanks give your \(economyUnit).").font(.rounded(13)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .card()

                    VStack(alignment: .leading, spacing: 10) {
                        CardField(label: "Station", prompt: "Like Costco", text: $station)
                        if !knownStations.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(knownStations, id: \.self) { name in
                                        Button(name) { station = name }
                                            .font(.rounded(14, .semibold))
                                            .padding(.horizontal, 12).padding(.vertical, 8)
                                            .background(station == name ? Color.brand.opacity(0.2) : Color.chip, in: Capsule())
                                            .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        CardField(label: "Notes", prompt: "Optional", text: $notes)
                    }
                    .card()

                    Button("Save", action: save)
                        .buttonStyle(.pill(.strong))
                        .disabled(resolvedAmount == nil)
                    if entry != nil {
                        Button("Delete this fill-up", role: .destructive) { confirmDelete = true }
                            .font(.rounded(16, .semibold))
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(20)
            }
            .background(Color.hubBackground)
            .navigationTitle(entry == nil ? "New fill-up" : "Edit fill-up")
            .navigationBarTitleDisplayMode(.inline)
            .fontDesign(.rounded)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .principal) {
                    Text(car.title).font(.rounded(16, .bold))
                }
            }
            .onAppear(perform: load)
            .task {
                // Remember where the fill-up happened (for the station list on the website).
                if entry == nil { spot = CLLocationManager().location?.coordinate }
            }
            .onChange(of: total) { _, _ in fillThird() }
            .onChange(of: amount) { _, _ in fillThird() }
            .sheet(isPresented: $scanning) {
                ReceiptScannerView(onText: { lines in
                    scanning = false
                    apply(ReceiptReader.read(lines))
                })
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
            target.latitude = spot?.latitude
            target.longitude = spot?.longitude
        }
        target.date = date
        target.liters = liters
        target.totalCost = cost
        target.odometerKm = parseNumber(odometer).map(Units.km(fromDisplay:))
        target.fullTank = fullTank
        target.station = station.trimmingCharacters(in: .whitespaces)
        target.grade = grade
        target.notes = notes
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
