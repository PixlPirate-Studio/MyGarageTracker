import PhotosUI
import SwiftData
import SwiftUI

/// How you show up on the map: your photo, your initials in a color, a
/// vehicle's photo, the vehicle's make (like "GMC"), a vehicle icon in a
/// color, or your own picture. Kept on this phone, and sent to your family
/// server when one is connected.
enum MyLook {
    static let styleKey = "look.style"
    static let iconKey = "look.icon"
    static let colorKey = "look.color"
    static let vehicleKey = "look.vehicle"

    struct Style: Identifiable, Hashable {
        let id: String
        let title: String
        let symbol: String
    }

    static let styles: [Style] = [
        Style(id: "photo", title: "My photo", symbol: "person.crop.circle.fill"),
        Style(id: "avatar", title: "Initials", symbol: "textformat"),
        Style(id: "vehicle_photo", title: "Vehicle photo", symbol: "photo.fill"),
        Style(id: "make", title: "Vehicle make", symbol: "character.textbox"),
        Style(id: "icon", title: "Vehicle icon", symbol: "car.fill"),
        Style(id: "custom", title: "My own picture", symbol: "sparkles"),
    ]

    /// The icon choices (the server's names).
    static let icons: [(id: String, title: String)] = [
        ("car", "Car"), ("truck", "Truck"), ("suv", "SUV"), ("motorcycle", "Motorcycle"), ("van", "Van"),
    ]

    /// Marker colors: the same palette as the insurance cards.
    static var colors: [(id: String, color: Color)] { CardPalette.swatches.map { ($0.id, $0.top) } }

    /// "#RRGGBB" for a swatch name or a picked color.
    static func hex(_ choice: String) -> String? {
        if choice.hasPrefix("#") { return choice }
        return CardPalette.swatches.first { $0.id == choice }?.top.hexString
    }
}

/// Your own profile photo, kept on this phone (and uploaded when connected).
enum MyPhoto {
    static var file: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("my-photo.jpg")
    }

    static func load() -> UIImage? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return UIImage(data: data)
    }

    /// Square-ish and small (about 600 px), JPEG.
    static func save(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, 600 / max(image.size.width, image.size.height, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let jpeg = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        try? jpeg.write(to: file, options: .atomic)
        return jpeg
    }

    static func remove() { try? FileManager.default.removeItem(at: file) }
}

/// A round (or rounded-square) marker drawn from a look, used for you on the
/// map and in the settings preview.
struct LookMarker: View {
    let style: String
    let icon: String
    let color: Color
    let name: String
    var photo: UIImage?
    var vehiclePhoto: UIImage?
    var make: String?
    var customPicture: UIImage?
    var size: CGFloat = 44

    private var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap(\.first).map(String.init).joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }

    var body: some View {
        Group {
            switch style {
            case "photo" where photo != nil:
                round { Image(uiImage: photo!).resizable().scaledToFill() }
            case "vehicle_photo" where vehiclePhoto != nil:
                Image(uiImage: vehiclePhoto!).resizable().scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).stroke(.white, lineWidth: max(2, size * 0.07)))
            case "make" where !(make ?? "").isEmpty:
                MakeBadge(make: make ?? "", color: color, size: size)
            case "custom" where customPicture != nil:
                Image(uiImage: customPicture!).resizable().scaledToFit()
                    .frame(width: size * 1.15, height: size * 1.15)
            case "icon", "make", "vehicle_photo":
                IconMarker(icon: icon, color: color, size: size)
            default:
                round {
                    ZStack {
                        color
                        Text(initials)
                            .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
    }

    private func round<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().stroke(.white, lineWidth: max(2, size * 0.07)))
    }
}

/// A vehicle icon on a colored circle.
struct IconMarker: View {
    let icon: String
    let color: Color
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            Circle().fill(color)
            VehicleGlyph(type: icon == "auto" ? nil : icon)
                .frame(width: size * 0.62, height: size * 0.62)
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .overlay(Circle().stroke(.white, lineWidth: max(2, size * 0.07)))
    }
}

/// The vehicle's make: its real brand logo on a white circle ringed in the
/// chosen color, or the make as text when there's no logo for it.
struct MakeBadge: View {
    let make: String
    let color: Color
    var size: CGFloat = 44

    private var logo: UIImage? {
        let slug = make.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return UIImage(named: "brand-\(slug)")
    }

    var body: some View {
        if let logo {
            Image(uiImage: logo)
                .resizable()
                .scaledToFit()
                .padding(size * 0.16)
                .frame(width: size, height: size)
                .background(.white, in: Circle())
                .overlay(Circle().stroke(color, lineWidth: max(2.5, size * 0.08)))
        } else {
            Text(make.uppercased())
                .font(.system(size: size * 0.32, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .padding(.horizontal, size * 0.1)
                .frame(width: size * 1.25, height: size)
                .background(color, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).stroke(.white, lineWidth: max(2, size * 0.07)))
        }
    }
}

/// You on the map, drawn from your chosen look. The app's data and vehicles
/// are passed in: map pins don't always get them from their surroundings.
struct MyMapMarker: View {
    let app: AppModel?
    let cars: [Car]
    @AppStorage(MyLook.styleKey) private var style = "custom"
    @AppStorage(MyLook.iconKey) private var icon = "car"
    @AppStorage(MyLook.colorKey) private var color = "ocean"
    @AppStorage(MyLook.vehicleKey) private var vehicleID = ""
    var size: CGFloat = 44

    var body: some View {
        let car = cars.first { $0.id.uuidString == vehicleID } ?? cars.first
        LookMarker(
            style: style,
            icon: icon,
            color: Color(hex: MyLook.hex(color)) ?? Color.brandNavy,
            name: app?.profile?.name ?? "Me",
            photo: app?.myPhoto,
            vehiclePhoto: car?.photo.flatMap(UIImage.init(data:)),
            make: car?.make,
            customPicture: app?.myMapIcon,
            size: size
        )
    }
}

/// Settings > My look: pick how you show up, with a live preview.
struct MyLookSection: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \Car.createdAt) private var cars: [Car]
    @AppStorage(MyLook.styleKey) private var style = "custom"
    @AppStorage(MyLook.iconKey) private var icon = "car"
    @AppStorage(MyLook.colorKey) private var color = "ocean"
    @AppStorage(MyLook.vehicleKey) private var vehicleID = ""
    @AppStorage(AppMode.garageKey) private var garageOn = true
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var pickedPicture: PhotosPickerItem?
    @State private var custom = Color.blue
    @State private var problem: String?

    private var needsVehicle: Bool { style == "vehicle_photo" || style == "make" }
    private var needsColor: Bool { style == "avatar" || style == "icon" || style == "make" }

    var body: some View {
        Section {
            HStack(spacing: 16) {
                MyMapMarker(app: app, cars: cars, size: 58).frame(width: 78, height: 70)
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.profile?.name ?? "You").font(.rounded(18, .bold))
                    Text(MyLook.styles.first { $0.id == style }?.title ?? "")
                        .font(.rounded(14)).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)

            // Your photo (used for "My photo", and next to your name).
            HStack {
                PhotosPicker(selection: $pickedPhoto, matching: .images) {
                    Label(app.myPhoto == nil ? "Add a profile photo" : "Change profile photo", systemImage: "camera.fill")
                }
                Spacer()
                if app.myPhoto != nil {
                    Button("Remove", role: .destructive) { Task { await app.removeMyPhoto() } }
                        .font(.subheadline)
                }
            }
            .buttonStyle(.borderless)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(MyLook.styles.filter { garageOn || !["vehicle_photo", "make"].contains($0.id) }) { option in
                    Button {
                        style = option.id
                        sync()
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: option.symbol).font(.system(size: 20, weight: .semibold))
                            Text(option.title).font(.rounded(12, .bold)).multilineTextAlignment(.center).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .foregroundStyle(style == option.id ? Color.onStrong : .primary)
                        .background(style == option.id ? Color.strong : Color.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(style == option.id ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)

            if style == "icon" {
                Picker("Icon", selection: Binding(get: { icon }, set: { icon = $0; sync() })) {
                    ForEach(MyLook.icons, id: \.id) { Text($0.title).tag($0.id) }
                }
                .pickerStyle(.segmented)
            }

            if needsVehicle {
                if cars.isEmpty {
                    Text("Add a vehicle in Garage first.").foregroundStyle(.secondary)
                } else {
                    Picker("Vehicle", selection: Binding(get: { vehicleID.isEmpty ? (cars.first?.id.uuidString ?? "") : vehicleID }, set: { vehicleID = $0 })) {
                        ForEach(cars) { Text($0.title).tag($0.id.uuidString) }
                    }
                }
            }

            if style == "custom" {
                HStack {
                    PhotosPicker(selection: $pickedPicture, matching: .images) {
                        Label(app.myMapIcon == nil ? "Choose a picture" : "Change picture", systemImage: "photo")
                    }
                    Spacer()
                    if app.myMapIcon != nil {
                        Button("Remove", role: .destructive) { Task { await app.removeMyMapIcon() } }
                            .font(.subheadline)
                    }
                }
                .buttonStyle(.borderless)
            }

            if needsColor {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Color").font(.rounded(14, .semibold)).foregroundStyle(.secondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 8), spacing: 10) {
                        ForEach(MyLook.colors, id: \.id) { swatch in
                            Button {
                                color = swatch.id
                                sync()
                            } label: {
                                Circle().fill(swatch.color).frame(height: 30)
                                    .overlay(Circle().stroke(Color.primary, lineWidth: color == swatch.id ? 3 : 0).padding(-4))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(swatch.id.capitalized)
                        }
                    }
                    ColorPicker(selection: Binding(get: { custom }, set: { new in
                        custom = new
                        color = new.hexString
                        sync()
                    }), supportsOpacity: false) {
                        Label("Any color", systemImage: "paintpalette.fill").font(.rounded(15, .semibold))
                    }
                }
                .padding(.vertical, 4)
            }

            if let problem {
                Text(problem).font(.footnote).foregroundStyle(Color.important)
            }
        } header: {
            Text("My look")
        } footer: {
            Text(app.isConnected
                ? "How you show up on the map. Your family sees it too. Vehicle photo and make show the vehicle you're driving, or the one picked here."
                : "How you show up on the map. With a family server connected, your family sees it too.")
        }
        .onAppear {
            if color.hasPrefix("#"), let c = Color(hex: color) { custom = c }
            if let server = app.profile?.markerStyle, !server.isEmpty, server != style, app.isConnected {
                style = server
                if let i = app.profile?.markerIcon, MyLook.icons.contains(where: { $0.id == i }) { icon = i }
                if let c = app.profile?.markerColor, !c.isEmpty { color = c }
            }
        }
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                defer { pickedPhoto = nil }
                guard let data = try? await item.loadTransferable(type: Data.self) else { return }
                do {
                    try await app.setMyPhoto(data)
                    if style != "photo" { style = "photo"; sync() }
                } catch { problem = errorText(error) }
            }
        }
        .onChange(of: pickedPicture) { _, item in
            guard let item else { return }
            Task {
                defer { pickedPicture = nil }
                guard let data = try? await item.loadTransferable(type: Data.self) else { return }
                do { try await app.setMyMapIcon(data) } catch { problem = errorText(error) }
            }
        }
    }

    /// Send the look to the family server, if there is one.
    private func sync() {
        problem = nil
        Task {
            do { try await app.setMarker(style: style, icon: style == "icon" ? icon : "auto", color: MyLook.hex(color)) } catch {
                problem = errorText(error)
            }
        }
    }
}
