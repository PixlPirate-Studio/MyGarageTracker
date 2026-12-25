import MapKit
import SwiftUI

// The map look chooser (with little live previews) and the SOS walkthrough
// with a practice button that sends nothing.

enum MapLook: String, CaseIterable, Identifiable {
    case standard, hybrid, satellite
    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Streets"
        case .hybrid: return "Hybrid"
        case .satellite: return "Satellite"
        }
    }

    func style(details: Bool) -> MapStyle {
        let points: PointOfInterestCategories = details ? .all : .excludingAll
        switch self {
        case .standard: return .standard(elevation: .realistic, pointsOfInterest: points, showsTraffic: false)
        case .hybrid: return .hybrid(elevation: .realistic, pointsOfInterest: points, showsTraffic: false)
        case .satellite: return .imagery(elevation: .realistic)
        }
    }
}

/// Which map look, and what's drawn on it.
struct MapTypeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("map.look") private var look = MapLook.standard.rawValue
    @AppStorage("map.showPlaces") private var showPlaces = true
    @AppStorage("map.showVehicles") private var showVehicles = true
    @AppStorage("map.showItems") private var showItems = true
    @AppStorage("map.businesses") private var businesses = false
    @AppStorage(FeatureFlag.holidayFun.key) private var holidayFun = true
    let center: CLLocationCoordinate2D?

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Map") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Map type").font(.rounded(20, .heavy))
                    HStack(spacing: 12) {
                        ForEach(MapLook.allCases) { option in
                            Button {
                                look = option.rawValue
                            } label: {
                                VStack(spacing: 8) {
                                    preview(option)
                                        .frame(height: 92)
                                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                                .stroke(look == option.rawValue ? Color.brand : .clear, lineWidth: 3)
                                        )
                                    Text(option.title)
                                        .font(.rounded(15, look == option.rawValue ? .bold : .medium))
                                        .foregroundStyle(look == option.rawValue ? Color.brand : .primary)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(look == option.rawValue ? .isSelected : [])
                        }
                    }
                    Text("On the map").font(.rounded(20, .heavy)).padding(.top, 6)
                    VStack(spacing: 0) {
                        toggle("Places", "mappin.circle.fill", $showPlaces)
                        Divider().padding(.leading, 54)
                        toggle("Vehicles", "car.fill", $showVehicles)
                        Divider().padding(.leading, 54)
                        toggle("Pets and items", "tag.fill", $showItems)
                        Divider().padding(.leading, 54)
                        toggle("Shops and restaurants", "fork.knife", $businesses)
                        Divider().padding(.leading, 54)
                        toggle("Holiday fun", "snowflake", $holidayFun)
                    }
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                .padding(20)
            }
        }
        .background(Color.hubBackground)
    }

    private func preview(_ option: MapLook) -> some View {
        let spot = center ?? CLLocationCoordinate2D(latitude: 39.7684, longitude: -86.1581)
        return Map(initialPosition: .region(MKCoordinateRegion(center: spot, latitudinalMeters: 1200, longitudinalMeters: 1200)), interactionModes: [])
            .mapStyle(option.style(details: false))
            .allowsHitTesting(false)
    }

    private func toggle(_ title: String, _ symbol: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .foregroundStyle(Color.brand)
                    .frame(width: 26)
                Text(title).font(.rounded(17, .semibold))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

// MARK: - SOS walkthrough

struct SOSIntroView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @State private var page = 0
    @State private var practicing = false
    @State private var practiceDone = false
    @AppStorage("sos.introSeen") private var introSeen = false

    private let pages: [(String, String, String)] = [
        ("exclamationmark.shield.fill", "For when you feel unsafe", "SOS is for emergencies, or any time you need your family to know right away that something's wrong."),
        ("hand.tap.fill", "Hold the button", "Press and hold the red SOS button for 3 seconds. Holding (not tapping) stops it going off by accident in a pocket."),
        ("bell.and.waves.left.and.right.fill", "Your family is told", "Everyone in your family gets an alert with where you are. You can text your emergency contacts or call 911 from the same screen."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "SOS") {
                introSeen = true
                dismiss()
            }
            if practicing {
                practice
            } else {
                TabView(selection: $page) {
                    ForEach(pages.indices, id: \.self) { i in
                        VStack(spacing: 22) {
                            Spacer()
                            ZStack {
                                Circle().fill(Color.red.opacity(0.12)).frame(width: 190, height: 190)
                                Circle().fill(Color.red.gradient).frame(width: 120, height: 120)
                                Image(systemName: pages[i].0)
                                    .font(.system(size: 50, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            Text(pages[i].1).font(.hubTitle).multilineTextAlignment(.center)
                            Text(pages[i].2)
                                .font(.rounded(17))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 28)
                            Spacer()
                        }
                        .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))
                VStack(spacing: 10) {
                    Button(page < pages.count - 1 ? "Next" : "Try a practice SOS") {
                        withAnimation {
                            if page < pages.count - 1 { page += 1 } else { practicing = true }
                        }
                    }
                    .buttonStyle(.pill(.strong))
                    Button("Done") {
                        introSeen = true
                        dismiss()
                    }
                    .font(.rounded(16, .semibold))
                }
                .padding(20)
            }
        }
        .background(Color.hubBackground)
    }

    private var practice: some View {
        VStack(spacing: 22) {
            Spacer()
            Text(practiceDone ? "That's it!" : "Practice")
                .font(.hubTitle)
            Text(practiceDone
                ? "In a real emergency your family would get an alert with your location now. Nothing was sent: this was only practice."
                : "Hold the button for 3 seconds. This is only practice: nothing is sent.")
                .font(.rounded(17))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            SOSButton(sending: false) {
                withAnimation { practiceDone = true }
            }
            .sensoryFeedback(.success, trigger: practiceDone)
            Spacer()
            Button("Finish") {
                introSeen = true
                dismiss()
            }
            .buttonStyle(.pill(.strong))
            .padding(20)
        }
    }
}
