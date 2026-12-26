import MapKit
import SwiftUI

// Pieces shared by the add/edit forms (fill-up, service, reminder): white
// cards, outlined fields, a small map, and the big save button at the bottom.

extension View {
    /// An outlined field box.
    func formBox(minHeight: CGFloat = 46) -> some View {
        self
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: minHeight)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.primary.opacity(0.14), lineWidth: 1))
    }

    /// A white card holding a group of fields.
    func formCard() -> some View {
        self
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
            .shadow(color: .black.opacity(0.04), radius: 6, y: 2)
    }

    /// The big navy save button pinned to the bottom.
    func saveBar(_ title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        safeAreaInset(edge: .bottom) {
            Button(action: action) {
                Text(title)
                    .font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 54)
                    .background(enabled ? Color.navy : Color.navy.opacity(0.4), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
            .background(.bar)
        }
    }
}

/// A small gray label above a field.
struct FormLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.system(size: 14)).foregroundStyle(.secondary) }
}

/// A small "Use Current Location" pill.
struct CurrentLocationPill: View {
    var busy = false
    var title = "Use Current Location"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if busy { ProgressView().controlSize(.small) } else {
                Label(title, systemImage: "location.fill")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.primary)
                    .padding(.horizontal, 8).frame(height: 26)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}

/// A short map of a place with a pin and a "View on Map" button.
struct PlaceMapStrip: View {
    let coordinate: CLLocationCoordinate2D
    let name: String
    @Environment(\.openURL) private var openURL

    var body: some View {
        Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 500, longitudinalMeters: 500)), interactionModes: []) {
            Marker(name.isEmpty ? "Here" : name, coordinate: coordinate)
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .frame(height: 96)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .trailing) {
            Button {
                let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
                item.name = name.isEmpty ? nil : name
                item.openInMaps()
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Label("Get Directions", systemImage: "location.north.circle.fill").font(.system(size: 11)).foregroundStyle(.secondary)
                    Text("View on Map").font(.system(size: 15, weight: .semibold)).foregroundStyle(.primary)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(8)
        }
    }
}

/// Navy chips with a checkmark on the picked one.
struct CheckChip: View {
    let title: String
    var symbol: String? = nil
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if selected { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)) }
                else if let symbol { Image(systemName: symbol).font(.system(size: 13)) }
                Text(title)
            }
            .font(.system(size: 15, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.white : .primary)
            .padding(.horizontal, 14).frame(height: 36)
            .background(selected ? Color.navy : Color.card, in: Capsule())
            .overlay(Capsule().stroke(selected ? Color.clear : Color.primary.opacity(0.15), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
