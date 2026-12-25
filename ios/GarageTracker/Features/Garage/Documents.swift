import PhotosUI
import SwiftData
import SwiftUI

// Insurance, registration, inspection and warranty, as cards with the days
// left, plus past years. A heads-up comes 30 and 7 days before one runs out.

/// The card-style look of one document.
struct DocumentCard: View {
    let document: CarDocument
    var compact = false

    private var colors: [Color] {
        switch document.kind {
        case "insurance": return [Color(red: 0.25, green: 0.47, blue: 0.66), Color(red: 0.36, green: 0.62, blue: 0.80)]
        case "registration": return [Color(red: 0.42, green: 0.33, blue: 0.70), Color(red: 0.60, green: 0.48, blue: 0.86)]
        case "inspection": return [Color(red: 0.20, green: 0.55, blue: 0.42), Color(red: 0.34, green: 0.72, blue: 0.55)]
        case "warranty": return [Color(red: 0.72, green: 0.48, blue: 0.20), Color(red: 0.88, green: 0.65, blue: 0.32)]
        default: return [Color(red: 0.35, green: 0.38, blue: 0.45), Color(red: 0.50, green: 0.54, blue: 0.62)]
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(document.title.uppercased()).font(.rounded(11, .heavy)).tracking(1).opacity(0.8)
                    Text(document.provider.isEmpty ? document.title : document.provider)
                        .font(.rounded(compact ? 17 : 22, .bold)).lineLimit(1)
                }
                Spacer()
                Image(systemName: CarDocument.symbol(document.kind)).font(.title2).opacity(0.9)
            }
            if !compact {
                HStack(alignment: .top, spacing: 24) {
                    if !document.number.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("NUMBER").font(.rounded(10, .heavy)).tracking(1).opacity(0.75)
                            Text(document.number).font(.system(.body, design: .monospaced).weight(.semibold)).textSelection(.enabled)
                        }
                    }
                    if let car = document.car {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("VEHICLE").font(.rounded(10, .heavy)).tracking(1).opacity(0.75)
                            Text(car.title).font(.rounded(15, .semibold)).lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 8)
            }
            HStack {
                if let start = document.startDate, let end = document.endDate {
                    Text("VALID \(start.formatted(.dateTime.month(.twoDigits).year(.twoDigits))) – \(end.formatted(.dateTime.month(.twoDigits).year(.twoDigits)))")
                        .font(.rounded(11, .heavy)).tracking(0.8).opacity(0.85)
                } else if let end = document.endDate {
                    Text("UNTIL \(end.formatted(date: .abbreviated, time: .omitted).uppercased())").font(.rounded(11, .heavy)).tracking(0.8).opacity(0.85)
                }
                Spacer()
                if let days = document.daysLeft {
                    Text(days < 0 ? "Ran out \(-days) days ago" : days == 0 ? "Runs out today" : "\(days) days left")
                        .font(.rounded(13, .bold))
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
        .padding(compact ? 14 : 18)
        .frame(maxWidth: .infinity, minHeight: compact ? 0 : 190, alignment: .topLeading)
        .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: colors[0].opacity(0.35), radius: 10, y: 5)
    }
}

/// All of a vehicle's documents, newest of each kind first.
struct DocumentsView: View {
    @Bindable var car: Car
    @State private var adding: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if car.currentDocuments.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "doc.text.magnifyingglass").font(.system(size: 40)).foregroundStyle(Color.brand)
                        Text("Keep your insurance and registration here").font(.rounded(18, .bold)).multilineTextAlignment(.center)
                        Text("You'll get a reminder 30 days and 7 days before one runs out, and they show on your resale report.")
                            .font(.rounded(15)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .card()
                }
                ForEach(car.currentDocuments) { document in
                    NavigationLink { DocumentDetailView(document: document) } label: { DocumentCard(document: document) }
                        .buttonStyle(.plain)
                }
                Text("Add").font(.rounded(20, .heavy)).padding(.top, 6)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(CarDocument.kinds, id: \.self) { kind in
                        Button { adding = kind } label: {
                            HStack {
                                Image(systemName: CarDocument.symbol(kind)).foregroundStyle(Color.brand)
                                Text(CarDocument.label(kind)).font(.rounded(15, .semibold))
                                Spacer()
                            }
                            .card(padding: 14, radius: 18)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(20)
        }
        .background(Color.hubBackground)
        .navigationTitle("Documents")
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.rounded)
        .sheet(item: Binding(get: { adding.map(KindBox.init) }, set: { adding = $0?.kind })) { box in
            DocumentEditView(car: car, document: nil, kind: box.kind)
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
            VStack(alignment: .leading, spacing: 14) {
                DocumentCard(document: document)
                HStack(spacing: 12) {
                    GarageTile(title: "Cost", value: document.cost.map(moneyShort) ?? "-", detail: "", symbol: "dollarsign.circle.fill", color: .yellow)
                    GarageTile(title: "Valid from", value: document.startDate?.formatted(.dateTime.month(.abbreviated).day()) ?? "-", detail: document.startDate?.formatted(.dateTime.year()) ?? "", symbol: "calendar", color: .blue)
                }
                GarageTile(title: "Runs out", value: document.endDate?.formatted(.dateTime.month(.abbreviated).day()) ?? "-", detail: document.endDate?.formatted(.dateTime.year()) ?? "", symbol: "calendar.badge.exclamationmark", color: .orange)
                if !document.notes.isEmpty {
                    Text(document.notes).font(.rounded(16)).card()
                }
                if let data = document.photo, let image = UIImage(data: data) {
                    Button { showPhoto = true } label: {
                        HStack(spacing: 12) {
                            Image(uiImage: image).resizable().scaledToFill().frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 10))
                            Text("Card or document photo").font(.rounded(16, .bold))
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
                    Text("History").font(.rounded(20, .heavy)).padding(.top, 6)
                    VStack(spacing: 0) {
                        ForEach(history) { past in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(past.startDate?.formatted(date: .abbreviated, time: .omitted) ?? "No start date").font(.rounded(16, .semibold))
                                        if past == document {
                                            Text("Viewing").font(.rounded(11, .bold)).padding(.horizontal, 6).padding(.vertical, 2)
                                                .background(Color.brand.opacity(0.2), in: Capsule()).foregroundStyle(Color.brand)
                                        }
                                    }
                                    if let end = past.endDate {
                                        Text("Valid until \(end.formatted(date: .abbreviated, time: .omitted))").font(.rounded(13)).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if let cost = past.cost { Text(Units.money(cost)).font(.rounded(16, .bold)) }
                            }
                            .padding(14)
                            if past != history.last { Divider().padding(.leading, 14) }
                        }
                    }
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                Button("Delete", role: .destructive) { confirmDelete = true }
                    .font(.rounded(16, .semibold)).frame(maxWidth: .infinity).padding(.top, 6)
            }
            .padding(20)
        }
        .background(Color.hubBackground)
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .fontDesign(.rounded)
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

    @State private var provider = ""
    @State private var number = ""
    @State private var cost = ""
    @State private var hasStart = true
    @State private var start = Date()
    @State private var hasEnd = true
    @State private var end = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    @State private var notes = ""
    @State private var photo: Data?
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var camera = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 14) {
                        CardField(label: kind == "insurance" ? "Insurance company" : kind == "registration" ? "State or office" : "Who it's with", prompt: "", text: $provider)
                        CardField(label: kind == "insurance" ? "Policy number" : kind == "registration" ? "Plate or registration number" : "Number", prompt: "Optional", text: $number)
                        CardField(label: "Cost", prompt: "0.00", text: $cost, keyboard: .decimalPad)
                    }
                    .card()
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Has a start date", isOn: $hasStart.animation()).font(.rounded(16, .semibold))
                        if hasStart { DatePicker("Valid from", selection: $start, displayedComponents: .date) }
                        Toggle("Runs out", isOn: $hasEnd.animation()).font(.rounded(16, .semibold))
                        if hasEnd {
                            DatePicker("On", selection: $end, displayedComponents: .date)
                            HStack(spacing: 8) {
                                ForEach([6, 12], id: \.self) { months in
                                    Button("\(months == 12 ? "1 year" : "6 months")") {
                                        end = Calendar.current.date(byAdding: .month, value: months, to: hasStart ? start : Date()) ?? end
                                    }
                                    .font(.rounded(14, .semibold)).padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(Color.chip, in: Capsule()).buttonStyle(.plain)
                                }
                            }
                            Text("You'll get a reminder 30 days and 7 days before.").font(.rounded(13)).foregroundStyle(.secondary)
                        }
                    }
                    .card()
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Photo of the card").font(.rounded(14, .semibold)).foregroundStyle(.secondary)
                        if let photo, let image = UIImage(data: photo) {
                            Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 180).clipShape(RoundedRectangle(cornerRadius: 12))
                            Button("Remove photo", role: .destructive) { self.photo = nil }.font(.rounded(15, .semibold))
                        } else {
                            HStack(spacing: 10) {
                                if CameraPicker.isAvailable {
                                    Button { camera = true } label: { Label("Take a photo", systemImage: "camera.fill") }.buttonStyle(.pill(.soft))
                                }
                                PhotosPicker(selection: $pickedPhoto, matching: .images) { Label("Choose", systemImage: "photo") }
                                    .buttonStyle(.pill(.soft))
                            }
                        }
                        CardField(label: "Notes", prompt: "Like the agent's phone number", text: $notes)
                    }
                    .card()
                    Button("Save", action: save).buttonStyle(.pill(.strong))
                }
                .padding(20)
            }
            .background(Color.hubBackground)
            .navigationTitle(document == nil ? CarDocument.label(kind) : "Edit \(CarDocument.label(kind).lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            .fontDesign(.rounded)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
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

    private func load() {
        if let document {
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
        target.photo = photo
        if kind == "registration", car.plate.isEmpty, !target.number.isEmpty { car.plate = target.number }
        try? context.save()
        Notifier.askPermission()
        Notifier.schedule(target)
        dismiss()
    }
}
