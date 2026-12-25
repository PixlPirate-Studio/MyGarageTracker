import MapKit
import PhotosUI
import SwiftUI

/// How a saved place looks on the map: an icon on a color, your own photo,
/// or a picture you added to the app (images named "placeart-..." in
/// Assets). Kept on this phone.
enum PlaceLook {
    struct Option: Identifiable, Hashable {
        let id: String
        let symbol: String
        let color: Color
    }

    struct Group: Identifiable {
        let id: String
        let symbol: String
        let options: [Option]
    }

    private static func c(_ swatch: String) -> Color { CardPalette.swatches.first { $0.id == swatch }?.top ?? .blue }

    static let groups: [Group] = [
        Group(id: "Homes", symbol: "house", options: [
            Option(id: "home-blue", symbol: "house.fill", color: c("ocean")),
            Option(id: "home-red", symbol: "house.fill", color: c("cherry")),
            Option(id: "home-green", symbol: "house.fill", color: c("forest")),
            Option(id: "lodge", symbol: "house.lodge.fill", color: c("copper")),
            Option(id: "apartment", symbol: "building.fill", color: c("slate")),
            Option(id: "condo", symbol: "building.2.fill", color: c("grape")),
            Option(id: "cabin", symbol: "tent.fill", color: c("olive")),
            Option(id: "family", symbol: "figure.2.and.child.holdinghands", color: c("coral")),
        ]),
        Group(id: "Work and school", symbol: "briefcase", options: [
            Option(id: "work", symbol: "briefcase.fill", color: c("navy")),
            Option(id: "office", symbol: "building.columns.fill", color: c("graphite")),
            Option(id: "school", symbol: "graduationcap.fill", color: c("amber")),
            Option(id: "library", symbol: "books.vertical.fill", color: c("chocolate")),
            Option(id: "shop-work", symbol: "hammer.fill", color: c("flame")),
            Option(id: "hospital", symbol: "cross.case.fill", color: c("cherry")),
        ]),
        Group(id: "Shops and food", symbol: "storefront", options: [
            Option(id: "groceries", symbol: "cart.fill", color: c("mint")),
            Option(id: "shopping", symbol: "bag.fill", color: c("rose")),
            Option(id: "restaurant", symbol: "fork.knife", color: c("sunset")),
            Option(id: "coffee", symbol: "cup.and.saucer.fill", color: c("chocolate")),
            Option(id: "gas", symbol: "fuelpump.fill", color: c("sky")),
            Option(id: "garage", symbol: "wrench.and.screwdriver.fill", color: c("slate")),
        ]),
        Group(id: "Outdoors", symbol: "tree", options: [
            Option(id: "park", symbol: "tree.fill", color: c("forest")),
            Option(id: "nature", symbol: "leaf.fill", color: c("lime")),
            Option(id: "mountains", symbol: "mountain.2.fill", color: c("teal")),
            Option(id: "beach", symbol: "beach.umbrella.fill", color: c("lagoon")),
            Option(id: "sports", symbol: "sportscourt.fill", color: c("amber")),
            Option(id: "running", symbol: "figure.run", color: c("violet")),
        ]),
        Group(id: "Other", symbol: "mappin.and.ellipse", options: [
            Option(id: "gym", symbol: "dumbbell.fill", color: c("graphite")),
            Option(id: "friends", symbol: "heart.fill", color: c("bubblegum")),
            Option(id: "favorite", symbol: "star.fill", color: c("sunshine")),
            Option(id: "airport", symbol: "airplane", color: c("sky")),
            Option(id: "vet", symbol: "pawprint.fill", color: c("peach")),
            Option(id: "pin", symbol: "mappin", color: c("ocean")),
        ]),
    ]

    static var allOptions: [Option] { groups.flatMap(\.options) }

    /// Pictures you added to the app (Assets: placeart-house1 ...).
    static let artNames: [String] = (1...24).flatMap { n in ["placeart-\(n)", "placeart-house\(n)"] }
        .filter { UIImage(named: $0) != nil }

    static func key(_ placeId: Int) -> String { "placeLook.\(placeId)" }

    static func photoFile(_ placeId: Int) -> URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("place-\(placeId).jpg")
    }

    /// The chosen look, or a sensible one from the name ("Home", "Work").
    static func current(_ place: Place) -> String {
        if let saved = UserDefaults.standard.string(forKey: key(place.id)) { return saved }
        let name = place.name.lowercased()
        if name.contains("home") { return "home-blue" }
        if name.contains("work") || name.contains("office") { return "work" }
        if name.contains("school") || name.contains("college") { return "school" }
        if name.contains("gym") { return "gym" }
        if name.contains("store") || name.contains("grocery") { return "groceries" }
        return "pin"
    }
}

/// A place on the map: its picture or icon, a bit bigger than a dot.
struct PlaceMarkerView: View {
    let place: Place
    var size: CGFloat = 34
    /// Bump to redraw after the look changes.
    var version = 0

    var body: some View {
        let look = PlaceLook.current(place)
        Group {
            if look == "photo", let image = UIImage(contentsOfFile: PlaceLook.photoFile(place.id).path) {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(.white, lineWidth: 2.5))
            } else if look.hasPrefix("placeart-"), UIImage(named: look) != nil {
                Image(look).resizable().scaledToFit().frame(width: size * 1.5, height: size * 1.5)
            } else {
                let option = PlaceLook.allOptions.first { $0.id == look } ?? PlaceLook.allOptions.last!
                PlaceIconBadge(option: option, size: size)
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
        .id("\(place.id)-\(version)")
    }
}

/// An icon on a soft gradient circle.
struct PlaceIconBadge: View {
    let option: PlaceLook.Option
    var size: CGFloat = 34

    var body: some View {
        Image(systemName: option.symbol)
            .font(.system(size: size * 0.46, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [option.color, option.color.opacity(0.7)], startPoint: .top, endPoint: .bottom), in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: max(2, size * 0.07)))
    }
}

/// "Pick a look for this place": a map preview with the look on it, groups of
/// looks to choose from, or your own photo.
struct PlaceLookPicker: View {
    @Environment(\.dismiss) private var dismiss
    let place: Place
    var saved: () -> Void = {}
    @State private var choice = ""
    @State private var group = PlaceLook.groups[0].id
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var photo: UIImage?

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Map(initialPosition: .region(MKCoordinateRegion(center: place.coordinate, latitudinalMeters: 450, longitudinalMeters: 450)))
                    .allowsHitTesting(false)
                preview.scaleEffect(1)
            }
            .frame(height: 172)
            .overlay(alignment: .topLeading) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                        .frame(width: 33, height: 33).background(.regularMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .padding(11)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Choose how \(place.name) looks").font(.sentient(23, .bold))
                    let options = PlaceLook.groups.first { $0.id == group }?.options ?? []
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                        if group == "Mine" {
                            PhotosPicker(selection: $pickedPhoto, matching: .images) {
                                VStack(spacing: 8) {
                                    Image(systemName: "photo.on.rectangle.angled").font(.system(size: 25))
                                    Text("Your photo").font(.rounded(11, .bold))
                                }
                                .frame(maxWidth: .infinity, minHeight: 96)
                                .background(Color.chip, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(choice == "photo" ? Color.brand : .clear, lineWidth: 3))
                            }
                            .buttonStyle(.plain)
                            ForEach(PlaceLook.artNames, id: \.self) { name in
                                tile(selected: choice == name) { choice = name } content: {
                                    Image(name).resizable().scaledToFit().padding(6)
                                }
                            }
                        } else {
                            ForEach(options) { option in
                                tile(selected: choice == option.id) { choice = option.id } content: {
                                    PlaceIconBadge(option: option, size: 58)
                                }
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        ForEach(PlaceLook.groups) { g in
                            groupButton(g.id, g.symbol)
                        }
                        groupButton("Mine", "photo")
                    }
                    Button("Save this look") {
                        UserDefaults.standard.set(choice, forKey: PlaceLook.key(place.id))
                        saved()
                        dismiss()
                    }
                    .buttonStyle(.pill(.strong))
                    .disabled(choice.isEmpty)
                }
                .padding(16)
            }
        }
        .background(Color.hubBackground)
        .fontDesign(.default)
        .onAppear {
            choice = PlaceLook.current(place)
            photo = UIImage(contentsOfFile: PlaceLook.photoFile(place.id).path)
            if choice == "photo" || choice.hasPrefix("placeart-") { group = "Mine" }
            else if let g = PlaceLook.groups.first(where: { $0.options.contains { $0.id == choice } }) { group = g.id }
        }
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                defer { pickedPhoto = nil }
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
                let side = min(600, max(image.size.width, image.size.height))
                let scale = side / max(image.size.width, image.size.height)
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                let jpeg = UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.85) { _ in
                    image.draw(in: CGRect(origin: .zero, size: size))
                }
                try? jpeg.write(to: PlaceLook.photoFile(place.id), options: .atomic)
                photo = UIImage(data: jpeg)
                choice = "photo"
            }
        }
    }

    @ViewBuilder private var preview: some View {
        if choice == "photo", let photo {
            Image(uiImage: photo).resizable().scaledToFill()
                .frame(width: 79, height: 79).clipShape(Circle())
                .overlay(Circle().stroke(.white, lineWidth: 4))
                .shadow(radius: 6)
        } else if choice.hasPrefix("placeart-") {
            Image(choice).resizable().scaledToFit().frame(width: 123, height: 123).shadow(radius: 6)
        } else if let option = PlaceLook.allOptions.first(where: { $0.id == choice }) {
            PlaceIconBadge(option: option, size: 96).shadow(radius: 6)
        }
    }

    private func groupButton(_ id: String, _ symbol: String) -> some View {
        Button { withAnimation(.snappy) { group = id } } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(group == id ? Color.onStrong : .primary)
                .background(group == id ? Color.strong : Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(id)
    }

    private func tile<Content: View>(selected: Bool, action: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            content()
                .frame(maxWidth: .infinity, minHeight: 96)
                .background(selected ? Color.brand.opacity(0.14) : Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(selected ? Color.brand : .clear, lineWidth: 3))
        }
        .buttonStyle(.plain)
    }
}
