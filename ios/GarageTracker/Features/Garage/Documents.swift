import PhotosUI
import SwiftData
import SwiftUI

// Insurance, registration, inspection and warranty, as cards with the days
// left, plus past years. A heads-up comes 30 and 7 days before one runs out.

/// The colors a document card can be: lots of ready-made pairs, or any color.
enum CardPalette {
    struct Swatch: Identifiable {
        let id: String
        let top: Color
        let bottom: Color
    }

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r / 255, green: g / 255, blue: b / 255) }

    static let swatches: [Swatch] = [
        Swatch(id: "ocean", top: rgb(64, 120, 168), bottom: rgb(92, 158, 204)),
        Swatch(id: "navy", top: rgb(28, 44, 92), bottom: rgb(58, 84, 150)),
        Swatch(id: "sky", top: rgb(56, 152, 230), bottom: rgb(120, 200, 250)),
        Swatch(id: "teal", top: rgb(20, 128, 132), bottom: rgb(56, 186, 178)),
        Swatch(id: "mint", top: rgb(46, 160, 120), bottom: rgb(120, 214, 170)),
        Swatch(id: "forest", top: rgb(30, 90, 60), bottom: rgb(64, 140, 92)),
        Swatch(id: "lime", top: rgb(110, 170, 40), bottom: rgb(176, 214, 72)),
        Swatch(id: "olive", top: rgb(98, 104, 52), bottom: rgb(150, 156, 88)),
        Swatch(id: "sunshine", top: rgb(232, 168, 20), bottom: rgb(250, 210, 80)),
        Swatch(id: "amber", top: rgb(214, 120, 24), bottom: rgb(246, 170, 64)),
        Swatch(id: "copper", top: rgb(168, 90, 50), bottom: rgb(214, 136, 86)),
        Swatch(id: "sunset", top: rgb(236, 96, 72), bottom: rgb(250, 168, 90)),
        Swatch(id: "coral", top: rgb(232, 90, 100), bottom: rgb(250, 140, 130)),
        Swatch(id: "cherry", top: rgb(176, 28, 52), bottom: rgb(226, 70, 88)),
        Swatch(id: "wine", top: rgb(110, 24, 52), bottom: rgb(164, 52, 92)),
        Swatch(id: "rose", top: rgb(214, 88, 150), bottom: rgb(246, 150, 196)),
        Swatch(id: "bubblegum", top: rgb(240, 120, 190), bottom: rgb(255, 180, 220)),
        Swatch(id: "grape", top: rgb(106, 84, 178), bottom: rgb(152, 122, 220)),
        Swatch(id: "violet", top: rgb(130, 60, 210), bottom: rgb(186, 120, 246)),
        Swatch(id: "plum", top: rgb(84, 38, 104), bottom: rgb(140, 76, 160)),
        Swatch(id: "lavender", top: rgb(150, 140, 220), bottom: rgb(200, 190, 250)),
        Swatch(id: "aurora", top: rgb(60, 70, 190), bottom: rgb(40, 190, 170)),
        Swatch(id: "dusk", top: rgb(80, 50, 140), bottom: rgb(240, 120, 110)),
        Swatch(id: "peach", top: rgb(240, 150, 110), bottom: rgb(250, 200, 160)),
        Swatch(id: "lagoon", top: rgb(0, 150, 200), bottom: rgb(90, 220, 190)),
        Swatch(id: "flame", top: rgb(220, 50, 40), bottom: rgb(250, 160, 40)),
        Swatch(id: "slate", top: rgb(80, 90, 110), bottom: rgb(124, 136, 158)),
        Swatch(id: "graphite", top: rgb(36, 38, 44), bottom: rgb(80, 84, 94)),
        Swatch(id: "silver", top: rgb(140, 148, 160), bottom: rgb(196, 202, 212)),
        Swatch(id: "sand", top: rgb(180, 150, 110), bottom: rgb(220, 196, 156)),
        Swatch(id: "chocolate", top: rgb(90, 56, 40), bottom: rgb(140, 96, 70)),
        Swatch(id: "midnight", top: rgb(10, 14, 30), bottom: rgb(44, 52, 92)),
    ]

    /// The default for each kind of document.
    static func standard(_ kind: String) -> String {
        switch kind {
        case "insurance": return "ocean"
        case "registration": return "grape"
        case "inspection": return "mint"
        case "warranty": return "amber"
        case "roadside": return "sunset"
        case "car": return "ocean"
        default: return "slate"
        }
    }

    static func colors(_ choice: String, kind: String) -> [Color] {
        if choice.hasPrefix("#"), let base = Color(hex: choice) {
            return [base, base.opacity(0.72)]
        }
        let id = choice.isEmpty ? standard(kind) : choice
        let swatch = swatches.first { $0.id == id } ?? swatches[0]
        return [swatch.top, swatch.bottom]
    }
}

/// Pick a card color: a grid of swatches plus a "any color" picker.
struct CardColorPicker: View {
    @Binding var choice: String
    let kind: String
    @State private var custom = Color.blue

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Card color").font(.system(size: 16, weight: .medium))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 8), spacing: 10) {
                ForEach(CardPalette.swatches) { swatch in
                    let picked = choice == swatch.id || (choice.isEmpty && swatch.id == CardPalette.standard(kind))
                    Button { choice = swatch.id } label: {
                        Circle()
                            .fill(LinearGradient(colors: [swatch.top, swatch.bottom], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(height: 30)
                            .overlay {
                                if picked {
                                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                                }
                            }
                            .overlay(Circle().stroke(Color.primary, lineWidth: picked ? 2 : 0).padding(-3))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(swatch.id.capitalized)
                    .accessibilityAddTraits(picked ? .isSelected : [])
                }
            }
            ColorPicker(selection: Binding(get: { custom }, set: { new in
                custom = new
                choice = new.hexString
            }), supportsOpacity: false) {
                Label("Custom color", systemImage: "paintpalette.fill").font(.system(size: 15, weight: .medium))
            }
        }
        .onAppear { if choice.hasPrefix("#"), let c = Color(hex: choice) { custom = c } }
    }
}

extension Color {
    /// "#RRGGBB", for saving a picked color.
    var hexString: String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(max(0, min(1, r)) * 255), Int(max(0, min(1, g)) * 255), Int(max(0, min(1, b)) * 255))
    }
}

/// The card-style look of one document: a compact card for the vehicle
/// page, and a full "digital pass" for the documents pages.
struct DocumentCard: View {
    let document: CarDocument
    var compact = false
    /// The vehicle, for a preview that isn't saved yet.
    var vehicle: Car? = nil

    private var colors: [Color] { CardPalette.colors(document.color, kind: document.kind) }

    var body: some View {
        if compact { compactCard } else { pass }
    }

    // MARK: Pass

    private var kindLine: String {
        switch document.kind {
        case "registration": return "Vehicle registration"
        case "insurance": return "Auto insurance"
        case "inspection": return "Inspection"
        case "warranty": return "Warranty"
        case "roadside": return "Roadside assistance"
        default: return "Document"
        }
    }

    private var statusText: String {
        guard let days = document.daysLeft else { return "Active" }
        if days < 0 { return "Expired \(-days) days ago" }
        if days == 0 { return "Runs out today" }
        return "Active • \(days) \(days == 1 ? "day" : "days") left"
    }

    private var pass: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: CarDocument.symbol(document.kind))
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(.white.opacity(0.2), in: Circle())
                Text(([document.provider.isEmpty ? nil : document.provider, kindLine].compactMap { $0 }).joined(separator: " • ").uppercased())
                    .font(.system(size: 12, weight: .medium)).tracking(0.5).opacity(0.85).lineLimit(1)
                Spacer(minLength: 4)
                GTIcon(name: "doc-\(document.kind)", symbol: CarDocument.symbol(document.kind), size: 20, template: true).opacity(0.85)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(document.number.isEmpty ? (document.provider.isEmpty ? document.title : document.provider) : document.number)
                    .font(.system(size: 34, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                    .textSelection(.enabled)
                if !document.provider.isEmpty && !document.number.isEmpty {
                    Text(document.provider).font(.system(size: 16)).opacity(0.9).lineLimit(1)
                }
            }
            Rectangle().fill(.white.opacity(0.25)).frame(height: 1)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow {
                    field("VEHICLE", (vehicle ?? document.car).map { car in [car.subtitle, "(\(car.title))"].compactMap { $0 }.joined(separator: " ") } ?? "-")
                    if let cost = document.cost { field("COST", Units.money(cost)) } else { Color.clear.frame(height: 1) }
                }
                GridRow {
                    field("VALIDITY", validity)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("STATUS").font(.system(size: 10, weight: .medium)).opacity(0.7)
                        HStack(spacing: 5) {
                            Circle().fill(statusColor).frame(width: 7, height: 7)
                            Text(statusText).font(.system(size: 14, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        if let used = document.used {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(.white.opacity(0.25))
                                    Capsule().fill(statusColor == .green ? Color(red: 0.45, green: 0.95, blue: 0.6) : statusColor).frame(width: max(5, geo.size.width * (1 - used)))
                                }
                            }
                            .frame(height: 5)
                        }
                    }
                }
            }
            Rectangle().fill(.white.opacity(0.2)).frame(height: 1)
            HStack {
                Barcode(seed: document.id.uuidString).frame(width: 120, height: 16).opacity(0.6)
                Spacer()
                Text("DIGITAL PASS • GARAGE ID: \(String(document.id.uuidString.filter(\.isNumber).prefix(5)))")
                    .font(.system(size: 10, weight: .medium)).opacity(0.6)
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                PassWaves().opacity(0.12)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.white.opacity(0.25), lineWidth: 1))
        .shadow(color: colors[0].opacity(0.35), radius: 10, y: 5)
    }

    private var statusColor: Color {
        guard let days = document.daysLeft else { return .green }
        return days < 0 ? .red : days <= 30 ? .orange : .green
    }

    private var validity: String {
        let f = Date.FormatStyle.dateTime.month(.abbreviated).day(.twoDigits).year()
        switch (document.startDate, document.endDate) {
        case let (s?, e?): return "\(s.formatted(f)) – \(e.formatted(f))"
        case let (nil, e?): return "Until \(e.formatted(f))"
        case let (s?, nil): return "From \(s.formatted(f))"
        default: return "-"
        }
    }

    private func field(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10, weight: .medium)).opacity(0.7)
            Text(value).font(.system(size: 14, weight: .medium)).lineLimit(2).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Compact

    private var compactCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(document.title.uppercased()).font(.rounded(9, .bold)).tracking(1).opacity(0.8)
                    Text(document.provider.isEmpty ? document.title : document.provider)
                        .font(.rounded(17, .bold)).lineLimit(1)
                }
                Spacer()
                GTIcon(name: "doc-\(document.kind)", symbol: CarDocument.symbol(document.kind), size: 22, template: true).opacity(0.9)
            }
            HStack {
                if let start = document.startDate, let end = document.endDate {
                    Text("VALID \(start.formatted(.dateTime.month(.twoDigits).year(.twoDigits))) – \(end.formatted(.dateTime.month(.twoDigits).year(.twoDigits)))")
                        .font(.rounded(9, .bold)).tracking(0.8).opacity(0.85)
                } else if let end = document.endDate {
                    Text("UNTIL \(end.formatted(date: .abbreviated, time: .omitted).uppercased())").font(.rounded(9, .bold)).tracking(0.8).opacity(0.85)
                }
                Spacer()
                if let days = document.daysLeft {
                    Text(days < 0 ? "Ran out \(-days) days ago" : days == 0 ? "Runs out today" : "\(days) days left")
                        .font(.rounded(11, .bold))
                        .padding(.horizontal, days <= 30 ? 8 : 0)
                        .padding(.vertical, days <= 30 ? 3 : 0)
                        .background(days <= 30 ? Color.red.opacity(0.85) : .clear, in: Capsule())
                }
            }
            if let used = document.used {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.25))
                        Capsule().fill(.white).frame(width: max(6, geo.size.width * used))
                    }
                }
                .frame(height: 6)
            }
        }
        .foregroundStyle(.white)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: colors[0].opacity(0.35), radius: 10, y: 5)
    }
}

/// Thin wavy lines, like the security print on an ID card.
private struct PassWaves: View {
    var body: some View {
        Canvas { ctx, size in
            for i in 0..<14 {
                var p = Path()
                let y0 = CGFloat(i) * size.height / 10 - 20
                p.move(to: CGPoint(x: 0, y: y0))
                var x: CGFloat = 0
                while x <= size.width {
                    p.addLine(to: CGPoint(x: x, y: y0 + sin(x / 38 + CGFloat(i)) * 9 + x * 0.12))
                    x += 6
                }
                ctx.stroke(p, with: .color(.white), lineWidth: 0.7)
            }
        }
        .allowsHitTesting(false)
    }
}

/// A decorative barcode made from an ID, so each card's looks different.
private struct Barcode: View {
    let seed: String

    var body: some View {
        Canvas { ctx, size in
            let bytes = Array(seed.utf8)
            var x: CGFloat = 0
            var i = 0
            while x < size.width {
                let w = CGFloat(1 + Int(bytes[i % bytes.count]) % 3)
                if i % 2 == 0 { ctx.fill(Path(CGRect(x: x, y: 0, width: w, height: size.height)), with: .color(.white)) }
                x += w + 1
                i += 1
            }
        }
    }
}

/// All of a vehicle's documents, newest of each kind first, and buttons to add more.
struct DocumentsView: View {
    @Bindable var car: Car
    @State private var adding: String?
    @State private var camera = false
    @State private var scanned: Data?
    @State private var pickKind = false

    private static let blurbs: [String: (String, Color)] = [
        "insurance": ("Policy card & coverage", .blue),
        "registration": ("Plate & state certificate", .purple),
        "inspection": ("Emissions & safety check", .teal),
        "warranty": ("Coverage & protection plans", .indigo),
        "roadside": ("Assistance & club cards", .orange),
        "other": ("Title, receipts, bills", .gray),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if car.currentDocuments.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "doc.text.magnifyingglass").font(.system(size: 33)).foregroundStyle(Color.brand)
                        Text("Keep your insurance and registration here").font(.system(size: 17, weight: .semibold)).multilineTextAlignment(.center)
                        Text("You'll get a reminder 30 days and 7 days before one runs out, and they show on your resale report.")
                            .font(.system(size: 14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .formCard()
                }
                ForEach(car.currentDocuments) { document in
                    NavigationLink { DocumentDetailView(document: document) } label: { DocumentCard(document: document) }
                        .buttonStyle(.plain)
                }
                Text("Add New Document").font(.system(size: 20, weight: .semibold)).padding(.top, 6)
                if CameraPicker.isAvailable {
                    Button { camera = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "camera.viewfinder").font(.system(size: 20)).foregroundStyle(Color.brand)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Scan New Document / Card").font(.system(size: 16, weight: .semibold)).foregroundStyle(.primary)
                                Text("Take a photo, then fill in the details").font(.system(size: 13)).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .background(Color.brand.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.brand.opacity(0.3), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(CarDocument.kinds, id: \.self) { kind in
                        let (blurb, tint) = Self.blurbs[kind] ?? ("", .gray)
                        Button { adding = kind } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: CarDocument.symbol(kind)).font(.system(size: 18)).foregroundStyle(tint).frame(width: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(kind == "other" ? "Other Document" : CarDocument.label(kind).capitalized).font(.system(size: 16, weight: .semibold)).foregroundStyle(.primary)
                                    Text(blurb).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
                            .background(tint.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(tint.opacity(0.25), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(Color.hubBackground)
        .navigationTitle("Documents")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if CameraPicker.isAvailable {
                ToolbarItem(placement: .primaryAction) {
                    Button { camera = true } label: { Image(systemName: "camera") }
                        .accessibilityLabel("Scan a document")
                }
            }
        }
        .sheet(item: Binding(get: { adding.map(KindBox.init) }, set: { adding = $0?.kind; if $0 == nil { scanned = nil } })) { box in
            DocumentEditView(car: car, document: nil, kind: box.kind, initialPhoto: scanned)
        }
        .fullScreenCover(isPresented: $camera) {
            CameraPicker { image in
                camera = false
                if let image {
                    scanned = ReceiptScannerView.shrink(image)
                    pickKind = true
                }
            }
            .ignoresSafeArea()
        }
        .confirmationDialog("What is it?", isPresented: $pickKind, titleVisibility: .visible) {
            ForEach(CarDocument.kinds, id: \.self) { kind in
                Button(kind == "other" ? "Other document" : CarDocument.label(kind)) { adding = kind }
            }
        }
    }

    private struct KindBox: Identifiable {
        let kind: String
        var id: String { kind }
    }
}

struct DocumentDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var document: CarDocument
    @State private var editing = false
    @State private var renewing = false
    @State private var confirmDelete = false
    @State private var showPhoto = false

    private var history: [CarDocument] {
        (document.car?.documents ?? []).filter { $0.kind == document.kind }.sorted { ($0.startDate ?? .distantPast) > ($1.startDate ?? .distantPast) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                DocumentCard(document: document)
                HStack(spacing: 12) {
                    GarageTile(title: "Cost", value: document.cost.map(moneyShort) ?? "-", detail: "", symbol: "dollarsign.circle.fill", color: .yellow)
                    GarageTile(title: "Valid from", value: document.startDate?.formatted(.dateTime.month(.abbreviated).day()) ?? "-", detail: document.startDate?.formatted(.dateTime.year()) ?? "", symbol: "calendar", color: .blue)
                }
                GarageTile(title: "Runs out", value: document.endDate?.formatted(.dateTime.month(.abbreviated).day()) ?? "-", detail: document.endDate?.formatted(.dateTime.year()) ?? "", symbol: "calendar.badge.exclamationmark", color: .orange)
                if !document.notes.isEmpty {
                    Text(document.notes).font(.rounded(13)).card()
                }
                if let data = document.photo, let image = UIImage(data: data) {
                    Button { showPhoto = true } label: {
                        HStack(spacing: 12) {
                            Image(uiImage: image).resizable().scaledToFill().frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 10))
                            Text("Card or document photo").font(.rounded(13, .bold))
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .card(padding: 12)
                    }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $showPhoto) { ScrollView { Image(uiImage: image).resizable().scaledToFit().padding() } }
                }
                Button { renewing = true } label: { Label("Renewed: add the new term", systemImage: "arrow.clockwise") }
                    .buttonStyle(.pill(.strong))
                if history.count > 1 {
                    Text("History").font(.rounded(16, .bold)).padding(.top, 6)
                    VStack(spacing: 0) {
                        ForEach(history) { past in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(past.startDate?.formatted(date: .abbreviated, time: .omitted) ?? "No start date").font(.rounded(13, .semibold))
                                        if past == document {
                                            Text("Viewing").font(.rounded(9, .bold)).padding(.horizontal, 6).padding(.vertical, 2)
                                                .background(Color.brand.opacity(0.2), in: Capsule()).foregroundStyle(Color.brand)
                                        }
                                    }
                                    if let end = past.endDate {
                                        Text("Valid until \(end.formatted(date: .abbreviated, time: .omitted))").font(.rounded(11)).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if let cost = past.cost { Text(Units.money(cost)).font(.rounded(13, .bold)) }
                            }
                            .padding(11)
                            if past != history.last { Divider().padding(.leading, 14) }
                        }
                    }
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                Button("Delete", role: .destructive) { confirmDelete = true }
                    .font(.rounded(13, .semibold)).frame(maxWidth: .infinity).padding(.top, 6)
            }
            .padding(16)
        }
        .background(Color.hubBackground)
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.default)
        .toolbar { Button("Edit") { editing = true } }
        .sheet(isPresented: $editing) {
            if let car = document.car { DocumentEditView(car: car, document: document, kind: document.kind) }
        }
        .sheet(isPresented: $renewing) {
            if let car = document.car { DocumentEditView(car: car, document: nil, kind: document.kind, renewing: document) }
        }
        .confirmationDialog("Delete this \(document.title.lowercased())?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Notifier.cancel(document)
                context.delete(document)
                try? context.save()
                dismiss()
            }
        }
    }
}

struct DocumentEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let car: Car
    let document: CarDocument?
    let kind: String
    /// Copy the provider and number from the last term.
    var renewing: CarDocument?
    /// A photo taken first (from "Scan New Document").
    var initialPhoto: Data? = nil

    @State private var provider = ""
    @State private var number = ""
    @State private var cost = ""
    @State private var hasStart = true
    @State private var start = Date()
    @State private var hasEnd = true
    @State private var end = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    @State private var notes = ""
    @State private var color = ""
    @State private var photo: Data?
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var camera = false

    private var label: String { CarDocument.label(kind).capitalized }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    DocumentCard(document: preview, vehicle: car).padding(.bottom, 6)

                    heading("CARD STYLE")
                    CardColorPicker(choice: $color, kind: kind).formCard()

                    heading("DOCUMENT DETAILS")
                    VStack(spacing: 0) {
                        detailRow(kind == "insurance" ? "Insurance company" : kind == "registration" ? "State or issuing office" : "Who it's with") {
                            TextField("Name", text: $provider).multilineTextAlignment(.trailing)
                        }
                        Divider()
                        detailRow(kind == "insurance" ? "Policy number" : kind == "registration" ? "Plate or registration number" : "Number") {
                            TextField("Optional", text: $number).multilineTextAlignment(.trailing).textInputAutocapitalization(.characters)
                        }
                        Divider()
                        detailRow("Cost") {
                            HStack(spacing: 4) {
                                Image(systemName: "dollarsign.circle.fill").foregroundStyle(.secondary)
                                TextField("0.00", text: $cost).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            }
                        }
                    }
                    .formCard()

                    heading("VALIDITY & RENEWAL")
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Has a start date", isOn: $hasStart.animation()).font(.system(size: 16, weight: .medium)).tint(Color.navy)
                        if hasStart {
                            HStack {
                                Text("Valid from").font(.system(size: 14)).foregroundStyle(.secondary)
                                DatePicker("Valid from", selection: $start, displayedComponents: .date).labelsHidden()
                                Spacer()
                            }
                        }
                        Divider()
                        Toggle("Has expiration date", isOn: $hasEnd.animation()).font(.system(size: 16, weight: .medium)).tint(Color.navy)
                        if hasEnd {
                            HStack(spacing: 6) {
                                Text("Runs out").font(.system(size: 14)).foregroundStyle(.secondary)
                                DatePicker("Runs out", selection: $end, displayedComponents: .date).labelsHidden()
                                Spacer(minLength: 4)
                                ForEach([6, 12], id: \.self) { months in
                                    Button(months == 12 ? "1 year" : "6 months") {
                                        end = Calendar.current.date(byAdding: .month, value: months, to: hasStart ? start : Date()) ?? end
                                    }
                                    .font(.system(size: 13, weight: .medium)).foregroundStyle(.primary)
                                    .padding(.horizontal, 8).frame(height: 28)
                                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Color.primary.opacity(0.18), lineWidth: 1))
                                    .buttonStyle(.plain)
                                }
                            }
                            Label("Reminders are set for 30 days and 7 days before it runs out.", systemImage: "alarm")
                                .font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                    }
                    .formCard()

                    heading("ATTACHMENTS & NOTES")
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            if let photo, let image = UIImage(data: photo) {
                                Image(uiImage: image).resizable().scaledToFill().frame(width: 76, height: 50)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            } else {
                                Image(systemName: "photo").font(.system(size: 20)).foregroundStyle(.secondary)
                                    .frame(width: 76, height: 50)
                                    .background(Color.chip, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Photo of document card").font(.system(size: 16))
                                HStack(spacing: 8) {
                                    if CameraPicker.isAvailable {
                                        smallButton(photo == nil ? "Take photo" : "Retake photo", "camera.fill") { camera = true }
                                    }
                                    PhotosPicker(selection: $pickedPhoto, matching: .images) {
                                        smallLabel(photo == nil ? "Choose" : "Replace", "photo")
                                    }
                                    .buttonStyle(.plain)
                                    if photo != nil {
                                        Button { photo = nil } label: { Image(systemName: "trash").foregroundStyle(.red) }
                                            .buttonStyle(.plain)
                                            .accessibilityLabel("Remove photo")
                                    }
                                }
                            }
                        }
                        Divider()
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("Notes").font(.system(size: 16))
                            TextField("Like agent's phone number, renewal office hours", text: $notes, axis: .vertical)
                                .font(.system(size: 15)).formBox(minHeight: 38)
                        }
                    }
                    .formCard()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .background(Color.hubBackground)
            .saveBar("Save \(label)", enabled: true, action: save)
            .navigationTitle(document == nil ? "New \(label)" : "Edit \(label)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
            .onAppear(perform: load)
            .onChange(of: pickedPhoto) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        photo = ReceiptScannerView.shrink(image)
                    }
                }
            }
            .fullScreenCover(isPresented: $camera) {
                CameraPicker { image in
                    camera = false
                    if let image { photo = ReceiptScannerView.shrink(image) }
                }
                .ignoresSafeArea()
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary).padding(.top, 6).padding(.leading, 4)
    }

    private func detailRow<Field: View>(_ title: String, @ViewBuilder field: () -> Field) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 16))
            Spacer(minLength: 8)
            field()
                .font(.system(size: 16, weight: .medium))
                .padding(.horizontal, 10).frame(minWidth: 90, minHeight: 34)
                .fixedSize(horizontal: false, vertical: true)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.primary.opacity(0.15), lineWidth: 1))
                .frame(maxWidth: 190)
        }
        .padding(.vertical, 8)
    }

    private func smallLabel(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 13, weight: .medium)).foregroundStyle(.primary)
            .padding(.horizontal, 9).frame(height: 28)
            .background(Color.chip, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func smallButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { smallLabel(title, symbol) }.buttonStyle(.plain)
    }

    /// What the card will look like, as you type.
    private var preview: CarDocument {
        let doc = CarDocument(kind: kind)
        doc.provider = provider
        doc.number = number
        doc.startDate = hasStart ? start : nil
        doc.endDate = hasEnd ? end : nil
        doc.color = color
        doc.cost = parseNumber(cost)
        return doc
    }

    private func load() {
        if let document {
            color = document.color
            provider = document.provider
            number = document.number
            cost = numberText(document.cost, digits: 2)
            hasStart = document.startDate != nil
            start = document.startDate ?? Date()
            hasEnd = document.endDate != nil
            end = document.endDate ?? end
            notes = document.notes
            photo = document.photo
        } else if let renewing {
            color = renewing.color
            provider = renewing.provider
            number = renewing.number
            start = renewing.endDate ?? Date()
            if let s = renewing.startDate, let e = renewing.endDate {
                end = start.addingTimeInterval(e.timeIntervalSince(s))
            } else {
                end = Calendar.current.date(byAdding: .year, value: 1, to: start) ?? end
            }
        } else if kind == "registration" {
            number = car.plate
        }
        if document == nil, let initialPhoto { photo = initialPhoto }
    }

    private func save() {
        let target = document ?? CarDocument(kind: kind)
        if document == nil {
            context.insert(target)
            target.car = car
        }
        target.provider = provider.trimmingCharacters(in: .whitespaces)
        target.number = number.trimmingCharacters(in: .whitespaces)
        target.cost = parseNumber(cost)
        target.startDate = hasStart ? start : nil
        target.endDate = hasEnd ? end : nil
        target.notes = notes
        target.color = color
        target.photo = photo
        if kind == "registration", car.plate.isEmpty, !target.number.isEmpty { car.plate = target.number }
        try? context.save()
        Notifier.askPermission()
        Notifier.schedule(target)
        dismiss()
    }
}
