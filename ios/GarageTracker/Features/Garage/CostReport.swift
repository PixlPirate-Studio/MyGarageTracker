import Charts
import SwiftData
import SwiftUI

/// What your vehicles cost: by month, by kind, per mile, ranked, and what's
/// coming in the next year.
struct CostReportView: View {
    @Query(sort: \Car.createdAt) private var cars: [Car]
    @State var carID: UUID? = nil
    /// A year, or 0 for the last 12 months.
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var csv: URL?
    @State private var grow = 0.0

    private var shown: [Car] { carID.flatMap { id in cars.filter { $0.id == id } } ?? cars }
    private var allSpends: [Spend] { CostBook.spends(shown) }

    private var period: DateInterval {
        if year == 0 {
            let start = Calendar.current.date(byAdding: .month, value: -12, to: Date()) ?? Date()
            return DateInterval(start: start, end: Date())
        }
        let start = Calendar.current.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
        let end = Calendar.current.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? Date()
        return DateInterval(start: start, end: min(end, Date()))
    }

    private var spends: [Spend] { allSpends.filter { period.contains($0.date) } }
    private var total: Double { spends.reduce(0) { $0 + $1.amount } }
    private var distanceKm: Double { shown.reduce(0) { $0 + CostBook.distanceKm($1, from: period.start, to: period.end) } }
    private var months: Double { max(1, period.duration / (30.44 * 86400)) }

    private var years: [Int] {
        let now = Calendar.current.component(.year, from: Date())
        let found = Set(CostBook.spends(cars).map { Calendar.current.component(.year, from: $0.date) })
        return ([now] + found.sorted(by: >)).reduce(into: [Int]()) { if !$0.contains($1) { $0.append($1) } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if cars.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ChipButton(selected: carID == nil) { carID = nil } label: { Text("All vehicles") }
                            ForEach(cars) { car in ChipButton(selected: carID == car.id) { carID = car.id } label: { Text(car.title) } }
                        }
                        .padding(.vertical, 4)
                    }
                }
                periodPicker

                totalCard
                if !spends.isEmpty {
                    categories
                    smallStats
                    diyCard
                }
                if !spends.isEmpty { insightCard }
                if carID == nil && cars.count > 1 { ranking }
                upcomingCard
            }
            .padding(20)
        }
        .background(Color.hubBackground)
        .navigationTitle("Cost Analysis")
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.rounded)
        .toolbar {
            if let csv {
                ShareLink(item: csv) { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Export a spreadsheet")
            }
        }
        .task(id: "\(carID?.uuidString ?? "all")-\(year)-\(spends.count)") { csv = writeCSV() }
    }

    // MARK: Pieces

    /// This year, last year, or the last 12 months (older years in a menu).
    private var periodPicker: some View {
        let now = Calendar.current.component(.year, from: Date())
        let options: [(Int, String)] = [(now, "This Year"), (now - 1, "Last Year"), (0, "Last 12 Months")]
        return HStack(spacing: 4) {
            ForEach(options, id: \.0) { option in
                Button { year = option.0 } label: {
                    Text(option.1)
                        .font(.rounded(16, year == option.0 ? .bold : .medium))
                        .foregroundStyle(year == option.0 ? Color.white : .primary)
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .background(year == option.0 ? Color.brandDeep : .clear, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            if years.contains(where: { $0 < now - 1 }) {
                Menu {
                    ForEach(years.filter { $0 < now - 1 }, id: \.self) { y in Button(String(y)) { year = y } }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 36, height: 42).foregroundStyle(.primary)
                }
            }
        }
        .padding(4)
        .background(Color.chip, in: Capsule())
    }

    private var totalCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(carID == nil && cars.count > 1 ? "Total spent on all vehicles" : "Total spent", systemImage: "dollarsign.circle")
                .font(.rounded(17, .semibold))
            Text(Units.money(total)).font(.rounded(40, .heavy)).minimumScaleFactor(0.6)
            Text(summary).font(.rounded(15)).foregroundStyle(.secondary)
            if let change = changeFromLastYear {
                Label("\(change >= 0 ? "Up" : "Down") \(Int(abs(change * 100)))% on last year", systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                    .font(.rounded(13, .bold))
                    .foregroundStyle(change >= 0 ? .red : Color.brand)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background((change >= 0 ? Color.red : Color.brand).opacity(0.12), in: Capsule())
            }
            Chart(spends) { spend in
                BarMark(x: .value("Month", spend.date, unit: .month), y: .value("Spent", spend.amount * grow))
                    .foregroundStyle(by: .value("Kind", spend.category.label))
                    .cornerRadius(4)
            }
            .chartForegroundStyleScale(domain: Spend.Category.allCases.map(\.label), range: Spend.Category.allCases.map(\.color))
            .chartXScale(domain: period.start...max(period.end, period.start.addingTimeInterval(86400 * 28)))
            .chartLegend(.hidden)
            .frame(height: 170)
            .growIn($grow, key: year)
        }
        .card()
    }

    private var summary: String {
        guard !spends.isEmpty else { return "Nothing logged for this time yet. Fill-ups, services and documents with a cost all count." }
        let start = year == 0 ? "In the last 12 months" : "Since \(period.start.formatted(.dateTime.month(.wide).year()))"
        let miles = distanceKm > 0 ? ", over \(Format.distance(km: distanceKm))" : ""
        return "\(start)\(miles). That's about \(moneyShort(total / months)) a month."
    }

    private var changeFromLastYear: Double? {
        guard year != 0 else { return nil }
        let start = Calendar.current.date(from: DateComponents(year: year - 1, month: 1, day: 1)) ?? Date()
        // Same stretch of last year, so a part-year compares fairly.
        let end = start.addingTimeInterval(period.duration)
        let before = allSpends.filter { $0.date >= start && $0.date < end }.reduce(0) { $0 + $1.amount }
        guard before > 0, total > 0 else { return nil }
        return total / before - 1
    }

    private var categories: some View {
        let byKind = Dictionary(grouping: spends, by: \.category)
        let kinds = Spend.Category.allCases.filter { byKind[$0] != nil }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Where it went").font(.rounded(20, .heavy))
            Text("By category • \(kinds.count) \(kinds.count == 1 ? "type" : "types")").font(.rounded(15)).foregroundStyle(.secondary).padding(.top, -8)
            GeometryReader { geo in
                HStack(spacing: 3) {
                    ForEach(kinds) { kind in
                        let amount = byKind[kind]?.reduce(0) { $0 + $1.amount } ?? 0
                        let width = max(4, (geo.size.width - CGFloat(kinds.count) * 3) * amount / max(total, 1))
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(kind.color)
                            .frame(width: width)
                            .overlay {
                                if width > 34 {
                                    Text("\(Int((amount / max(total, 1) * 100).rounded()))%")
                                        .font(.rounded(13, .bold)).foregroundStyle(.white)
                                }
                            }
                    }
                }
            }
            .frame(height: 30)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(kinds) { kind in
                    let list = byKind[kind] ?? []
                    let amount = list.reduce(0) { $0 + $1.amount }
                    NavigationLink {
                        SpendListView(title: kind.label, spends: list, cars: shown)
                    } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top) {
                            Image(systemName: kind.symbol)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(kind == .mods || kind == .repair ? .white : Color.brandDeep)
                                .frame(width: 36, height: 36)
                                .background(kind.color.opacity(kind == .mods || kind == .repair ? 1 : 0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            Text(kind.label).font(.rounded(14)).foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int((amount / max(total, 1) * 100).rounded()))%").font(.rounded(13)).foregroundStyle(.secondary)
                        }
                        Text(moneyShort(amount)).font(.rounded(22, .heavy))
                        Text("\(list.count) \(kind == .fuel ? (list.count == 1 ? "fill-up" : "fill-ups") : (list.count == 1 ? "record" : "records"))")
                            .font(.rounded(12)).foregroundStyle(.secondary)
                    }
                    .card(padding: 14, radius: 20)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// One line that sums it up: the biggest category and how upkeep compares.
    private var insightCard: some View {
        let byKind = Dictionary(grouping: spends, by: \.category).mapValues { $0.reduce(0) { $0 + $1.amount } }
        let top = byKind.max { $0.value < $1.value }
        let upkeep = (byKind[.service] ?? 0) + (byKind[.repair] ?? 0)
        func pct(_ v: Double) -> Int { Int((v / max(total, 1) * 100).rounded()) }
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lightbulb.fill").foregroundStyle(Color.brand)
            (Text("Cost insight: ").bold()
             + Text("\(top?.key.label ?? "Fuel") is \(pct(top?.value ?? 0))% of what you spent. Upkeep and repairs are \(pct(upkeep))%."))
                .font(.rounded(15))
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private var smallStats: some View {
        let fuel = spends.filter { $0.category == .fuel }
        let days = max(1, period.duration / 86400)
        return HStack(spacing: 10) {
            mini(distanceKm > 0 ? Units.money(total / Units.displayDistance(km: distanceKm)) : "-", "Per \(Units.distanceUnit)")
            mini(Units.money(total / days), "Per day")
            mini(fuel.isEmpty ? "-" : moneyShort(fuel.reduce(0) { $0 + $1.amount } / Double(fuel.count)), "Avg fill-up")
        }
    }

    private func mini(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.rounded(12)).foregroundStyle(.secondary)
            Text(value).font(.rounded(18, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private var diyCard: some View {
        let work = spends.filter { $0.category == .service || $0.category == .repair || $0.category == .mods }
        if !work.isEmpty {
            let diy = work.filter(\.diy).reduce(0) { $0 + $1.amount }
            let shop = work.filter { !$0.diy }.reduce(0) { $0 + $1.amount }
            VStack(alignment: .leading, spacing: 10) {
                Text("Did it yourself vs. shop").font(.rounded(17, .bold))
                HStack(spacing: 10) {
                    VStack(alignment: .leading) {
                        Label("Yourself", systemImage: "person.fill").font(.rounded(13)).foregroundStyle(.secondary)
                        Text(moneyShort(diy)).font(.rounded(20, .heavy))
                        Text("\(work.filter(\.diy).count) jobs").font(.rounded(12)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading) {
                        Label("Shop", systemImage: "building.2.fill").font(.rounded(13)).foregroundStyle(.secondary)
                        Text(moneyShort(shop)).font(.rounded(20, .heavy))
                        Text("\(work.filter { !$0.diy }.count) jobs").font(.rounded(12)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .card()
        }
    }

    private struct RankRow: Identifiable {
        let car: Car
        let total: Double
        let byKind: [Spend.Category: Double]
        var id: UUID { car.id }

        func amount(_ kind: Spend.Category) -> Double { byKind[kind] ?? 0 }
    }

    private var rankRows: [RankRow] {
        var rows: [RankRow] = []
        for car in cars {
            let list = CostBook.spends([car]).filter { period.contains($0.date) }
            var byKind: [Spend.Category: Double] = [:]
            var total = 0.0
            for spend in list {
                byKind[spend.category, default: 0] += spend.amount
                total += spend.amount
            }
            rows.append(RankRow(car: car, total: total, byKind: byKind))
        }
        return rows.sorted { $0.total > $1.total }
    }

    /// "The Truck cost $2,370 more than the CR-V, mostly upkeep (+$1,215)".
    private func explanation(_ rows: [RankRow]) -> String? {
        guard rows.count >= 2 else { return nil }
        let first = rows[0], second = rows[1]
        let diff = first.total - second.total
        guard diff > 0 else { return nil }
        var biggest = Spend.Category.fuel
        var gap = -Double.infinity
        for kind in Spend.Category.allCases {
            let d = first.amount(kind) - second.amount(kind)
            if d > gap { gap = d; biggest = kind }
        }
        return "\(first.car.title) cost \(moneyShort(diff)) more than \(second.car.title), mostly \(biggest.label.lowercased()) (+\(moneyShort(gap)))"
    }

    private var ranking: some View {
        let rows = rankRows
        let top = rows.first?.total ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            Text("By vehicle").font(.rounded(20, .heavy))
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                RankRowView(row: row, index: index, top: top)
            }
            if let text = explanation(rows) {
                Label(text, systemImage: "info.circle")
                    .font(.rounded(14))
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .card()
    }

    private struct RankRowView: View {
        let row: RankRow
        let index: Int
        let top: Double

        var body: some View {
            HStack(spacing: 12) {
                ZStack(alignment: .topTrailing) {
                    CarPhoto(car: row.car, height: 46)
                        .frame(width: 46)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    Text("\(index + 1)")
                        .font(.rounded(11, .heavy))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(Color.brand, in: Circle())
                        .offset(x: 6, y: -6)
                }
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(row.car.title).font(.rounded(16, .bold)).lineLimit(1)
                        Spacer()
                        Text(moneyShort(row.total)).font(.rounded(16, .heavy))
                    }
                    Text(index == 0 ? "Highest" : "\(moneyShort(top - row.total)) less than #1")
                        .font(.rounded(12))
                        .foregroundStyle(.secondary)
                    bar
                }
            }
        }

        private var bar: some View {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(Spend.Category.allCases.filter { row.amount($0) > 0 }) { kind in
                        Capsule()
                            .fill(kind.color)
                            .frame(width: top > 0 ? max(3, geo.size.width * row.amount(kind) / top - 2) : 3)
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 6)
        }
    }

    /// Renewals due in the next year (at last time's price) plus the usual running costs.
    private var upcomingCard: some View {
        let soon = Date().addingTimeInterval(365 * 86400)
        let renewals = shown.flatMap(\.currentDocuments).filter { ($0.endDate ?? .distantFuture) <= soon && $0.cost != nil }
        let renewalTotal = renewals.compactMap(\.cost).reduce(0, +)
        let lastYear = allSpends.filter { $0.date >= Date().addingTimeInterval(-365 * 86400) && $0.category != .documents && $0.category != .mods }
        let running = lastYear.reduce(0) { $0 + $1.amount }
        let next = shown.flatMap(\.currentDocuments).filter { ($0.endDate ?? .distantPast) >= Date() }.min { ($0.endDate ?? .distantFuture) < ($1.endDate ?? .distantFuture) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "calendar.badge.plus").foregroundStyle(Color.brandNavy).frame(width: 40, height: 40).background(Color.brandNavy.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Next 12 months").font(.rounded(13)).foregroundStyle(.secondary)
                    Text("Expected spend").font(.rounded(17, .bold))
                    Text("Renewals \(moneyShort(renewalTotal)) · running costs \(moneyShort(running))").font(.rounded(12)).foregroundStyle(.secondary)
                }
                Spacer()
                Text("≈ \(moneyShort(renewalTotal + running))").font(.rounded(18, .heavy))
            }
            if let next, let end = next.endDate {
                Divider()
                HStack(spacing: 12) {
                    Image(systemName: CarDocument.symbol(next.kind)).foregroundStyle(Color.brandSky).frame(width: 40, height: 40).background(Color.brandSky.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Next renewal").font(.rounded(13)).foregroundStyle(.secondary)
                        Text(next.title).font(.rounded(17, .bold))
                        Text("\(next.car?.title ?? "") · in \(next.daysLeft ?? 0) days").font(.rounded(12)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(end.formatted(date: .abbreviated, time: .omitted)).font(.rounded(15, .heavy))
                }
            }
        }
        .card()
    }

    private func writeCSV() -> URL? {
        guard !spends.isEmpty else { return nil }
        var rows = ["Date,Vehicle,Kind,What,Amount"]
        let names = Dictionary(uniqueKeysWithValues: cars.map { ($0.id, $0.title) })
        for s in spends.sorted(by: { $0.date < $1.date }) {
            let fields = [s.date.formatted(.iso8601.year().month().day()), names[s.carID] ?? "", s.category.label, s.title, String(format: "%.2f", s.amount)]
            rows.append(fields.map { "\"\($0.replacingOccurrences(of: "\"", with: "\"\""))\"" }.joined(separator: ","))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("GarageTracker costs.csv")
        try? rows.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}


/// Every record behind a number: tap one for its details.
struct SpendListView: View {
    let title: String
    let spends: [Spend]
    let cars: [Car]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(Units.money(spends.reduce(0) { $0 + $1.amount })).font(.figure(36))
                Text("\(spends.count) \(spends.count == 1 ? "record" : "records")").font(.rounded(15)).foregroundStyle(.secondary)
                ForEach(spends) { spend in
                    NavigationLink { destination(spend) } label: { row(spend) }
                        .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .background(Color.hubBackground)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.rounded)
    }

    private func row(_ spend: Spend) -> some View {
        HStack(spacing: 12) {
            GTIcon(name: "spend-\(spend.category.rawValue)", symbol: spend.category.symbol, size: 17)
                .foregroundStyle(spend.category.color)
                .frame(width: 40, height: 40)
                .background(spend.category.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(spend.title).font(.rounded(16, .bold)).lineLimit(1)
                Text([spend.date.formatted(date: .abbreviated, time: .omitted), cars.first { $0.id == spend.carID }?.title ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.rounded(13)).foregroundStyle(.secondary)
            }
            Spacer()
            Text(Units.money(spend.amount)).font(.rounded(16, .heavy))
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }
        .card(padding: 12, radius: 18)
    }

    @ViewBuilder
    private func destination(_ spend: Spend) -> some View {
        let car = cars.first { $0.id == spend.carID }
        if let fuel = car?.fuelings?.first(where: { $0.id == spend.recordID }) {
            FuelDetailView(entry: fuel)
        } else if let service = car?.services?.first(where: { $0.id == spend.recordID }) {
            ServiceDetailView(entry: service)
        } else if let doc = car?.documents?.first(where: { $0.id == spend.recordID }) {
            DocumentDetailView(document: doc)
        } else {
            Text("This record was removed.").foregroundStyle(.secondary)
        }
    }
}
