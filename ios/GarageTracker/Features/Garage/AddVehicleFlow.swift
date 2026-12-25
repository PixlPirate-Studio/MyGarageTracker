import PhotosUI
import SwiftData
import SwiftUI

/// Adding a vehicle, one friendly question at a time: what kind, who makes
/// it, which model and year, the odometer, roughly when the oil, air filter
/// and tires were last done, and how it's driven. The answers set up the
/// reminders, so the garage is useful straight away. Every step after the
/// model can be skipped. Nothing here needs your server.
struct AddVehicleFlow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    enum Step: Int, CaseIterable {
        case type, brand, model, year, odometer, oil, airFilter, tires, driving, nickname, whose, photo, done
    }

    enum Ago: Hashable { case recent, middle, long, unsure }
    enum Driving: String { case everyday, highway, hard }

    @State private var step: Step = .type
    @State private var forward = true

    // Answers
    @State private var type = VehicleCatalog.types[0]
    @State private var make = ""
    @State private var model = ""
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var odometer = ""
    @State private var oil: Ago?
    @State private var airFilter: Ago?
    @State private var tires: Ago?
    @State private var driving: Driving?
    @State private var nickname = ""
    @State private var personUserId: Int?
    @State private var personName = ""
    @State private var plate = ""
    @State private var photo: Data?
    @State private var vin = ""
    @State private var trim = ""
    @State private var engine = ""
    @State private var fuelType = ""

    // Screens
    @State private var brandSearch = ""
    @State private var modelSearch = ""
    @State private var typingMake = false
    @State private var typingModel = false
    @State private var vinSheet = false
    @State private var picked: PhotosPickerItem?
    @State private var camera = false

    private var tint: Color { type.colors[0] }
    private var shortName: String {
        if !nickname.trimmingCharacters(in: .whitespaces).isEmpty { return nickname }
        return model.isEmpty ? (make.isEmpty ? type.title.lowercased() : make) : model
    }

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                topBar
                ZStack {
                    page
                        .id(step)
                        .transition(.asymmetric(
                            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
                        ))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .environment(\.colorScheme, .dark)
        .fontDesign(.default)
        .sheet(isPresented: $vinSheet) {
            VINLookupSheet { info, found in
                vin = found
                if let y = info.year { year = y }
                make = info.make.capitalized
                model = info.model
                trim = info.trim
                engine = info.engine
                fuelType = info.fuelType
                if let match = VehicleCatalog.types.first(where: { info.vehicleType.localizedCaseInsensitiveContains($0.id) }) { type = match }
                go(.odometer)
            }
            .presentationDetents([.medium])
        }
        .fullScreenCover(isPresented: $camera) {
            CameraPicker { image in
                camera = false
                if let data = image?.jpegData(compressionQuality: 0.85) { photo = Self.shrink(data) }
            }
            .ignoresSafeArea()
        }
        .onChange(of: picked) { _, item in
            Task { if let data = try? await item?.loadTransferable(type: Data.self) { photo = Self.shrink(data) } }
        }
    }

    // MARK: - Frame

    private var background: some View {
        LinearGradient(colors: [Color(hex: 0x1C2536), Color(hex: 0x111827), Color(hex: 0x0D1320)], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }

    private var progress: Double { Double(step.rawValue) / Double(Step.done.rawValue) }

    /// Which of the three parts of adding a vehicle this step is in.
    private var phase: Int {
        switch step {
        case .type: return 1
        case .brand, .model, .year: return 2
        default: return 3
        }
    }

    private var phaseName: String {
        switch step {
        case .type: return "Add Vehicle"
        case .brand: return "Brand Selection"
        case .model: return "Model Selection"
        case .year: return "Model Year"
        case .done: return "All Set"
        default: return "Details"
        }
    }

    private var topBar: some View {
        ZStack {
            VStack(spacing: 10) {
                Text("[ Step \(phase) of 3 • \(phaseName) ]")
                    .font(.rounded(15))
                    .foregroundStyle(.white.opacity(0.6))
                HStack(spacing: 6) {
                    ForEach(1...3, id: \.self) { n in
                        Capsule()
                            .fill(n == phase ? Color.white.opacity(0.75) : Color.white.opacity(0.18))
                            .overlay(Capsule().stroke(.white.opacity(n == phase ? 0.5 : 0), lineWidth: 1))
                            .frame(width: 26, height: 10)
                    }
                }
            }
            HStack {
                Button {
                    if step == .type { dismiss() } else { back() }
                } label: {
                    Image(systemName: step == .type ? "xmark" : "chevron.left")
                        .font(.system(size: 19, weight: .semibold))
                        .frame(width: 58, height: 58)
                        .background(.white.opacity(0.08), in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.12), lineWidth: 1))
                }
                .accessibilityLabel(step == .type ? "Close" : "Back")
                Spacer()
                if canSkip {
                    Button("Skip") { skip() }
                        .font(.rounded(16, .semibold))
                        .padding(.horizontal, 16).frame(height: 46)
                        .background(.white.opacity(0.1), in: Capsule())
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.top, 8)
    }

    private var stepSymbol: String {
        switch step {
        case .type: return "car.2.fill"
        case .brand: return "building.2.fill"
        case .model: return "list.bullet"
        case .year: return "calendar"
        case .odometer: return "gauge.with.dots.needle.67percent"
        case .oil: return "drop.fill"
        case .airFilter: return "aqi.medium"
        case .tires: return "arrow.triangle.2.circlepath"
        case .driving: return "road.lanes"
        case .nickname: return "character.cursor.ibeam"
        case .whose: return "person.fill"
        case .photo: return "camera.fill"
        case .done: return "checkmark"
        }
    }

    private var canSkip: Bool { step.rawValue >= Step.odometer.rawValue && step != .done }

    @ViewBuilder private var page: some View {
        switch step {
        case .type: typePage
        case .brand: brandPage
        case .model: modelPage
        case .year: yearPage
        case .odometer: odometerPage
        case .oil:
            choicePage(question: Text("When was your ") + bold(shortName) + Text("'s last oil change?"),
                       hint: "A rough answer is fine. It sets when the next one is due.",
                       options: agoOptions(1000, 3000), selection: $oil, next: .airFilter)
        case .airFilter:
            choicePage(question: Text("And the engine air filter?"),
                       hint: "A rough answer is fine. It sets when the next one is due.",
                       options: agoOptions(5000, 10000), selection: $airFilter, next: .tires)
        case .tires:
            choicePage(question: Text("When were the tires last rotated?"),
                       hint: "Rotating them every so often makes them last longer.",
                       options: agoOptions(2000, 5000), selection: $tires, next: .driving)
        case .driving: drivingPage
        case .nickname: nicknamePage
        case .whose: whosePage
        case .photo: photoPage
        case .done: donePage
        }
    }

    private func bold(_ text: String) -> Text { Text(text).font(.sentient(30, .bold)) }

    private func question(_ text: Text, hint: String? = nil) -> some View {
        VStack(spacing: 10) {
            text
                .font(.sentient(30))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let hint {
                Text(hint).font(.rounded(16)).foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.center)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 28)
    }

    // MARK: - Steps

    private var typePage: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 8) {
                    ProgressRing(progress: 0.3, symbol: "car.fill", tint: Color.brand)
                        .frame(width: 70, height: 70)
                        .padding(.bottom, 8)
                    Text("Select Vehicle Type").font(.rounded(30, .bold))
                    Text("What kind of vehicle are you adding to your garage?").font(.rounded(17)).opacity(0.65)
                }
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.top, 18).padding(.bottom, 6)
                ForEach(VehicleCatalog.types.indices, id: \.self) { index in
                    let option = VehicleCatalog.types[index]
                    Button {
                        type = option
                        make = ""
                        model = ""
                        go(option.id == "Other" ? .model : .brand)
                    } label: {
                        TypeCard(type: option, artOnRight: true)
                    }
                    .buttonStyle(PressableStyle())
                }
                Label("You can add a nickname, color and license plate next.", systemImage: "lightbulb.fill")
                    .font(.rounded(14))
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
    }

    private var brandPage: some View {
        let all = VehicleCatalog.brands(for: type)
        let shown = all
            .filter { brandSearch.isEmpty || $0.name.localizedCaseInsensitiveContains(brandSearch) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let sections = LetterSection.make(shown, name: \.name)
        return ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 8) {
                    Text("Who makes your \(type.title.lowercased())?").font(.rounded(30, .bold))
                    Text("Choose your vehicle's maker to load its service schedules.").font(.rounded(17)).opacity(0.65)
                }
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.top, 18)
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.system(size: 19)).opacity(0.7)
                    TextField("", text: $brandSearch, prompt: Text("Search brands…").foregroundStyle(.white.opacity(0.45)))
                        .font(.rounded(18))
                        .autocorrectionDisabled()
                    if !brandSearch.isEmpty {
                        Button { brandSearch = "" } label: { Image(systemName: "xmark.circle.fill").opacity(0.6) }
                    }
                    Button { vinSheet = true } label: {
                        Image(systemName: "barcode.viewfinder").font(.system(size: 19)).opacity(0.8)
                    }
                    .accessibilityLabel("Fill it in from the VIN")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18).frame(height: 60)
                .background(.white.opacity(0.08), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.14), lineWidth: 1))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 14) {
                    ForEach(sections.flatMap(\.items)) { brand in
                        Button {
                            make = brand.name
                            model = ""
                            go(.model)
                        } label: {
                            VStack(spacing: 12) {
                                BrandBadge(brand: brand, size: 64)
                                Text(brand.name).font(.rounded(17, .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 150)
                            .background(
                                LinearGradient(colors: [.white.opacity(make == brand.name ? 0.2 : 0.1), .white.opacity(make == brand.name ? 0.12 : 0.04)], startPoint: .top, endPoint: .bottom),
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                            )
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(make == brand.name ? Color.brand : .white.opacity(0.14), lineWidth: make == brand.name ? 2 : 1))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                Color.clear.frame(height: 60)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
        }
        .overlay(alignment: .bottom) {
            Button { typingMake = true } label: {
                HStack(spacing: 6) {
                    Text("Can't find your brand? Enter custom manufacturer")
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                }
                .font(.rounded(15))
                .foregroundStyle(.white.opacity(0.75))
                .padding(.horizontal, 20).frame(height: 50)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.14), lineWidth: 1))
            }
            .padding(.bottom, 8)
        }
        .alert("Who makes it?", isPresented: $typingMake) {
            TextField("Brand", text: $make)
            Button("Next") { if !make.trimmingCharacters(in: .whitespaces).isEmpty { go(.model) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var modelPage: some View {
        let models = VehicleCatalog.models(make: make, group: type.group)
        let shown = modelSearch.isEmpty ? models : models.filter { $0.localizedCaseInsensitiveContains(modelSearch) }
        return VStack(spacing: 16) {
            HStack(spacing: 14) {
                if let brand = VehicleCatalog.brands(for: type).first(where: { $0.name == make }) {
                    BrandBadge(brand: brand, size: 52)
                }
                question(make.isEmpty ? Text("What is it?") : Text("Which ") + bold(make) + Text("?"))
            }
            .padding(.top, 18)
            if models.isEmpty {
                VStack(spacing: 14) {
                    TextField("Model, like \(type.group == "moto" ? "Road King" : "Camry")", text: $model)
                        .font(.sentient(26))
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 14)
                        .overlay(alignment: .bottom) { Rectangle().fill(Color.brandDeep).frame(height: 3) }
                        .padding(.horizontal, 40)
                    Button("Continue") { go(.year) }
                        .buttonStyle(.pill(.strong))
                        .disabled(model.trimmingCharacters(in: .whitespaces).isEmpty)
                        .padding(.horizontal, 20)
                }
                Spacer()
            } else {
                SearchField(text: $modelSearch, prompt: "Search \(models.count) models").padding(.horizontal, 20)
                ScrollView {
                    LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                        ForEach(LetterSection.make(shown, name: { $0 })) { section in
                            Section {
                                ForEach(section.items, id: \.self) { name in
                                    Button {
                                        model = name
                                        go(.year)
                                    } label: {
                                        HStack {
                                            Text(name).font(.rounded(19, .medium))
                                            Spacer()
                                            if model == name { Image(systemName: "checkmark").foregroundStyle(Color.brandDeep) }
                                        }
                                        .foregroundStyle(.white)
                                        .padding(.vertical, 14)
                                        .padding(.horizontal, 20)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    Divider().overlay(.white.opacity(0.08)).padding(.leading, 20)
                                }
                            } header: {
                                LetterHeader(letter: section.letter).padding(.horizontal, 20)
                            }
                        }
                        Button { typingModel = true } label: {
                            Label("Not listed? Type it", systemImage: "keyboard").font(.rounded(16, .semibold)).foregroundStyle(Color.brandDeep)
                        }
                        .padding(.vertical, 18)
                    }
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .padding(.horizontal, 20)
                    .padding(.bottom, 30)
                }
            }
        }
        .alert("Which model?", isPresented: $typingModel) {
            TextField("Model", text: $model)
            Button("Next") { if !model.trimmingCharacters(in: .whitespaces).isEmpty { go(.year) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var yearPage: some View {
        let thisYear = Calendar.current.component(.year, from: Date())
        return VStack(spacing: 20) {
            question(Text("What year is your ") + bold(shortName) + Text("?"))
                .padding(.top, 18)
            Picker("Year", selection: $year) {
                ForEach(Array((1950...(thisYear + 1)).reversed()), id: \.self) { Text(String($0)).font(.sentient(28, .medium)).tag($0) }
            }
            .pickerStyle(.wheel)
            .frame(height: 240)
            .padding(.horizontal, 40)
            Spacer()
            Button("Continue") { go(.odometer) }
                .buttonStyle(.pill(.strong))
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
        }
    }

    private var odometerPage: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 10)
            question(Text("What does your ") + bold(shortName) + Text("'s odometer read?"))
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(odometer.isEmpty ? " " : Units.number(Double(odometer) ?? 0))
                    .font(.sentient(52, .medium))
                    .contentTransition(.numericText())
                    .animation(.snappy, value: odometer)
                Text(Units.distanceUnit).font(.rounded(26)).foregroundStyle(.white.opacity(0.5))
            }
            .foregroundStyle(.white)
            .frame(minWidth: 180)
            .padding(.top, 30)
            .padding(.bottom, 10)
            .overlay(alignment: .bottom) { Capsule().fill(Color.brandDeep).frame(height: 3) }
            Spacer(minLength: 20)
            Button("Continue") { go(.oil) }
                .buttonStyle(.pill(.strong))
                .disabled(odometer.isEmpty)
                .padding(.horizontal, 20)
                .padding(.bottom, 14)
            NumberPad(text: $odometer, maxDigits: 7)
        }
    }

    private func agoOptions(_ low: Double, _ high: Double) -> [(Ago, String, String?)] {
        let scale = Units.miles ? 1.0 : 1.5
        func n(_ v: Double) -> String { Units.number((v * scale / 500).rounded() * 500) }
        let unit = Units.distanceUnit
        return [
            (.recent, "Under \(n(low)) \(unit) ago", nil),
            (.middle, "\(n(low)) – \(n(high)) \(unit) ago", nil),
            (.long, "Over \(n(high)) \(unit) ago", nil),
            (.unsure, "Not sure", nil),
        ]
    }

    private func choicePage<T: Hashable>(question text: Text, hint: String?, options: [(T, String, String?)], selection: Binding<T?>, next: Step) -> some View {
        VStack(spacing: 14) {
            Spacer()
            question(text, hint: hint).padding(.bottom, 16)
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                Button {
                    selection.wrappedValue = option.0
                    Haptics.tap()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { go(next) }
                } label: {
                    VStack(spacing: 3) {
                        Text(option.1).font(.rounded(19, .semibold))
                        if let detail = option.2 { Text(detail).font(.rounded(15)).foregroundStyle(.white.opacity(0.55)) }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
                    .background(.white.opacity(selection.wrappedValue == option.0 ? 0.22 : 0.08), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(selection.wrappedValue == option.0 ? Color.brandDeep : .clear, lineWidth: 2))
                }
                .buttonStyle(PressableStyle())
            }
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 20)
    }

    private var drivingPage: some View {
        choicePage(
            question: Text("How is your ") + bold(shortName) + Text(" driven?"),
            hint: "Hard use needs service sooner.",
            options: [
                (Driving.everyday, "Everyday driving", "Commuting, errands, a mix"),
                (Driving.highway, "Mostly highway", "Long, steady trips"),
                (Driving.hard, "Towing or off-road", "Also lots of short trips or dust"),
            ],
            selection: $driving, next: .nickname
        )
    }

    private var nicknamePage: some View {
        VStack(spacing: 22) {
            Spacer()
            question(Text("Give it a nickname?"), hint: "Optional. It's how it shows up in your garage.")
            TextField(model.isEmpty ? "Like The Truck" : "Like \(model)", text: $nickname)
                .font(.sentient(28))
                .multilineTextAlignment(.center)
                .padding(.vertical, 12)
                .overlay(alignment: .bottom) { Capsule().fill(Color.brandDeep).frame(height: 3) }
                .padding(.horizontal, 40)
            TextField("License plate (optional)", text: $plate)
                .textInputAutocapitalization(.characters)
                .font(.rounded(18, .semibold))
                .multilineTextAlignment(.center)
                .padding(.vertical, 14)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 60)
            Spacer()
            Button("Continue") { go(hasFamily ? .whose : .photo) }
                .buttonStyle(.pill(.strong))
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
        }
    }

    /// With a family server: whose vehicle it is.
    private var hasFamily: Bool { app.hasFamily }

    private var whosePage: some View {
        VStack(spacing: 22) {
            Spacer()
            question(Text("Whose ") + bold(shortName) + Text(" is it?"),
                     hint: "It shows up with them on the family map. You can change it later.")
            WhosePicker(userId: $personUserId, name: $personName, onDark: true)
                .padding(.horizontal, 20)
            Spacer()
            Button("Continue") { go(.photo) }
                .buttonStyle(.pill(.strong))
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
        }
    }

    private var photoPage: some View {
        VStack(spacing: 22) {
            Spacer()
            question(Text("Add a photo of your ") + bold(shortName) + Text("?"), hint: "It goes on its card in your garage.")
            ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(LinearGradient(colors: type.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                if let photo, let image = UIImage(data: photo) {
                    Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }
                        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                } else {
                    VehicleTypeArt(type: type, height: 110)
                }
            }
            .frame(height: 200)
            .padding(.horizontal, 20)
            HStack(spacing: 12) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { camera = true } label: { Label("Take photo", systemImage: "camera.fill") }
                        .buttonStyle(.pill(.soft))
                }
                PhotosPicker(selection: $picked, matching: .images) { Label("Library", systemImage: "photo.on.rectangle") }
                    .buttonStyle(.pill(.soft))
            }
            .padding(.horizontal, 20)
            Spacer()
            Button(photo == nil ? "Skip for now" : "Continue") { go(.done) }
                .buttonStyle(.pill(.strong))
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
        }
    }

    private var donePage: some View {
        VStack(spacing: 20) {
            Spacer()
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(LinearGradient(colors: type.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                if let photo, let image = UIImage(data: photo) {
                    Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }
                        .overlay(LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom))
                        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                } else {
                    VehicleTypeArt(type: type, height: 120)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(20)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(nickname.isEmpty ? (model.isEmpty ? make : model) : nickname).font(.sentient(32, .bold))
                    Text([String(year), make, model].filter { !$0.isEmpty }.joined(separator: " ")).font(.rounded(16, .semibold)).opacity(0.8)
                    if let km = parseNumber(odometer) {
                        Text("\(Units.number(km)) \(Units.distanceUnit)").font(.rounded(15)).opacity(0.7)
                    }
                }
                .foregroundStyle(.white)
                .padding(22)
            }
            .frame(height: 260)
            .padding(.horizontal, 20)
            question(Text("Your ") + bold(shortName) + Text(" is ready"), hint: summaryLine)
            Spacer()
            Button("Add to my garage") { save() }
                .buttonStyle(.pill(.brand))
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
        }
    }

    private var summaryLine: String {
        let count = [oil, airFilter, tires].compactMap { $0 }.count
        return count == 0 ? "You can add reminders any time." : "We set up \(count) reminder\(count == 1 ? "" : "s") from your answers."
    }

    // MARK: - Moving around

    private func go(_ next: Step) {
        forward = next.rawValue > step.rawValue
        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { step = next }
    }

    private func back() {
        var previous = Step(rawValue: step.rawValue - 1) ?? .type
        if previous == .whose && !hasFamily { previous = .nickname }
        if previous == .brand && type.id == "Other" { previous = .type }
        if previous == .model && !vin.isEmpty && step == .odometer { previous = .brand }
        forward = false
        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { step = previous }
    }

    private func skip() {
        var next = Step(rawValue: step.rawValue + 1) ?? .done
        if next == .whose && !hasFamily { next = .photo }
        go(next)
    }

    // MARK: - Saving

    private func save() {
        let car = Car(name: nickname.trimmingCharacters(in: .whitespaces), year: year, make: make, model: model,
                      vin: vin, vehicleType: type.id)
        car.plate = plate.trimmingCharacters(in: .whitespaces).uppercased()
        car.trim = trim
        car.engine = engine
        car.fuelType = fuelType
        car.photo = photo
        car.personUserId = personUserId
        car.personName = personName
        car.personSynced = personUserId == nil
        let odometerDisplay = parseNumber(odometer)
        if let odometerDisplay {
            car.odometerKm = Units.km(fromDisplay: odometerDisplay)
            car.odometerUpdated = Date()
        }
        let oilMiles: Double = driving == .highway ? 7500 : driving == .hard ? 3000 : 5000
        car.oilIntervalKm = oilMiles * Units.kmPerMile
        context.insert(car)

        let factor = driving == .hard ? 0.7 : 1.0
        remind(car, code: "engine_oil_filter", ago: oil, low: 1000, high: 3000, everyKm: car.oilIntervalKm, starred: true)
        remind(car, code: "air_filter", ago: airFilter, low: 5000, high: 10000, everyKm: 15000 * Units.kmPerMile * factor)
        remind(car, code: "tire_rotation", ago: tires, low: 2000, high: 5000, everyKm: 6000 * Units.kmPerMile * factor)
        try? context.save()
        Haptics.success()
        dismiss()
    }

    /// A reminder from a rough "how long ago" answer (in miles, scaled for km).
    private func remind(_ car: Car, code: String, ago: Ago?, low: Double, high: Double, everyKm: Double, starred: Bool = false) {
        guard let ago, let kind = ServiceCatalog.kind(code) else { return }
        let scale = Units.miles ? Units.kmPerMile : 1.5
        let agoKm: Double
        switch ago {
        case .recent: agoKm = low / 2 * scale
        case .middle: agoKm = (low + high) / 2 * scale
        case .long: agoKm = high * 1.2 * scale
        case .unsure: agoKm = everyKm // treat as due now
        }
        let now = car.odometerKm
        let reminder = ReminderItem(
            title: kind.name,
            dueDate: kind.everyMonths > 0 ? Calendar.current.date(byAdding: .month, value: max(0, kind.everyMonths - Int(agoKm / (1600 * 1.0))), to: Date()) : nil,
            dueOdometerKm: now > 0 ? max(now, now - agoKm + everyKm) : nil,
            repeatMonths: kind.everyMonths > 0 ? kind.everyMonths : nil,
            repeatKm: everyKm
        )
        reminder.code = code
        reminder.starred = starred
        context.insert(reminder)
        reminder.car = car
        Notifier.schedule(reminder)
    }

    static func shrink(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, 1600 / max(image.size.width, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            .jpegData(compressionQuality: 0.8)
    }
}

// MARK: - Pieces

/// A big colorful vehicle-type card, picture on one side.
private struct TypeCard: View {
    let type: VehicleCatalog.VehicleType
    let artOnRight: Bool

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(type.title).font(.rounded(26, .bold))
                Text(type.detail).font(.rounded(15)).opacity(0.75).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VehicleTypeArt(type: type).frame(width: 120, alignment: .trailing)
            Image(systemName: "chevron.right").font(.system(size: 16, weight: .semibold)).opacity(0.6)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .frame(height: 108)
        .background(LinearGradient(colors: type.colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.15)))
    }
}

/// The ring at the top that fills as you go, with the step's icon inside.
struct ProgressRing: View {
    let progress: Double
    let symbol: String
    var tint: Color = Color.brandDeep

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.12), lineWidth: 4)
            Circle()
                .trim(from: 0, to: max(0.03, progress))
                .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.6, dampingFraction: 0.8), value: progress)
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
        }
    }
}

/// A big number pad, like the phone's own.
struct NumberPad: View {
    @Binding var text: String
    var maxDigits = 7

    var body: some View {
        let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "⌫"]
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(keys.indices, id: \.self) { index in
                let key = keys[index]
                if key.isEmpty {
                    Color.clear.frame(height: 56)
                } else {
                    Button {
                        Haptics.tap()
                        if key == "⌫" { if !text.isEmpty { text.removeLast() } }
                        else if text.count < maxDigits, !(text.isEmpty && key == "0") { text += key }
                    } label: {
                        Group {
                            if key == "⌫" { Image(systemName: "delete.left").font(.system(size: 22)) }
                            else { Text(key).font(.rounded(28, .medium)) }
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(key == "⌫" ? Color.clear : Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(key == "⌫" ? "Delete" : key)
                }
            }
        }
        .padding(10)
        .background(.white.opacity(0.05), in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous))
        .ignoresSafeArea(edges: .bottom)
    }
}

private struct SearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.5))
            TextField(prompt, text: $text).autocorrectionDisabled()
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.5)) }
            }
        }
        .font(.rounded(17))
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .frame(height: 48)
        .background(.white.opacity(0.08), in: Capsule())
    }
}

/// Type or scan a VIN; fills in the make, model and year from NHTSA.
private struct VINLookupSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onFound: (VINDecoder.Info, String) -> Void
    @State private var vin = ""
    @State private var busy = false
    @State private var message: String?
    @State private var scanning = false

    var body: some View {
        VStack(spacing: 16) {
            Text("Fill in from the VIN").font(.sentient(26, .bold)).padding(.top, 24)
            Text("It's on the driver's side of the dashboard, the door frame, your registration or insurance card.")
                .font(.rounded(14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            HStack {
                TextField("17-character VIN", text: $vin)
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .font(.body.monospaced())
                if VINScannerView.isAvailable {
                    Button { scanning = true } label: { Image(systemName: "barcode.viewfinder").font(.title2) }
                        .accessibilityLabel("Scan the VIN")
                }
            }
            .padding(14)
            .background(Color.chip, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            if let message { Text(message).font(.rounded(14)).foregroundStyle(.secondary) }
            Button {
                Task { await lookUp() }
            } label: {
                if busy { ProgressView() } else { Text("Look it up") }
            }
            .buttonStyle(.pill(.strong))
            .disabled(!VINDecoder.isValid(vin) || busy)
            Spacer()
        }
        .padding(.horizontal, 20)
        .sheet(isPresented: $scanning) {
            VINScannerView { found in
                scanning = false
                vin = found
                Task { await lookUp() }
            }
            .ignoresSafeArea()
        }
    }

    private func lookUp() async {
        busy = true
        defer { busy = false }
        do {
            let info = try await VINDecoder.decode(vin)
            dismiss()
            onFound(info, vin.uppercased())
        } catch {
            message = (error as? LocalizedError)?.errorDescription ?? "Couldn't look that up. Check your connection, or pick the brand instead."
        }
    }
}

/// An A-to-Z list in one run (no letter headings).
struct LetterSection<Item>: Identifiable {
    let letter: String
    let items: [Item]
    var id: String { letter }

    static func make(_ items: [Item], name: (Item) -> String) -> [LetterSection<Item>] {
        let sorted = items.sorted { name($0).localizedCaseInsensitiveCompare(name($1)) == .orderedAscending }
        return sorted.isEmpty ? [] : [LetterSection(letter: "all", items: sorted)]
    }
}

/// No longer shows a letter; lists are just alphabetical.
struct LetterHeader: View {
    let letter: String
    var body: some View { EmptyView() }
}

/// Little taps you can feel.
enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}
