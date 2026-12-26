import SwiftData
import SwiftUI

/// "Log service": a sheet that slides up (drag it higher to see everything)
/// with a big, colorful tile for each job. Pick one and the rest of the
/// form opens in the same sheet.
struct LogServiceSheet: View {
    let car: Car
    @State private var picked: String?
    @State private var fuel = false
    @State private var document = false
    @State private var detent: PresentationDetent = .medium
    @State private var search = ""

    var body: some View {
        Group {
            if fuel {
                FuelEditView(car: car, entry: nil)
            } else if document {
                DocumentEditView(car: car, document: nil, kind: "insurance")
            } else if let picked {
                ServiceEditView(car: car, entry: nil, preset: picked)
            } else {
                picker
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(30)
    }

    @State private var filter = "all"
    @Environment(\.dismiss) private var dismiss

    private struct JobGroup: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let tint: Color
        let codes: [String]
    }

    private static let sections: [JobGroup] = [
        JobGroup(id: "routine", title: "ROUTINE MAINTENANCE", symbol: "bolt.fill", tint: .orange,
                codes: ["air_filter", "cabin_air_filter", "wiper_blades", "battery", "spark_plugs", "state_inspection", "car_wash"]),
        JobGroup(id: "brakes", title: "BRAKES & TIRES", symbol: "octagon.fill", tint: .red,
                codes: ["brake_pads", "brake_fluid", "brake_inspection", "tire_replacement", "wheel_alignment"]),
        JobGroup(id: "fluids", title: "FLUIDS & BELTS", symbol: "cylinder.split.1x2.fill", tint: .orange,
                codes: ["coolant_service", "transmission_service", "power_steering_fluid", "differential_service", "timing_belt", "drive_belt", "hvac_service"]),
        JobGroup(id: "repairs", title: "REPAIRS & UPGRADES", symbol: "wrench.and.screwdriver.fill", tint: .gray,
                codes: ["general_repair", "modification", "other_service"]),
    ]

    private static let filters: [(String, String)] = [("all", "All"), ("common", "Most Common"), ("routine", "Routine"), ("brakes", "Brakes & Tires"), ("fluids", "Fluids"), ("repairs", "Repairs")]

    /// The icon color for a job, by what it's about.
    private func tint(_ code: String) -> Color {
        switch code {
        case "brake_pads", "brake_fluid", "brake_inspection": return .red
        case "tire_replacement", "wheel_alignment", "tire_rotation": return .teal
        case "coolant_service", "transmission_service", "power_steering_fluid", "differential_service": return .orange
        case "timing_belt", "drive_belt": return .indigo
        case "hvac_service": return Color.brandSky
        case "general_repair", "other_service": return .gray
        case "modification": return .purple
        default: return Color.brand
        }
    }

    private var picker: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    VehicleGlyph(type: car.vehicleType).frame(width: 24, height: 18).foregroundStyle(Color.brand)
                    Text([car.title, car.subtitle].compactMap { $0 }.joined(separator: " • ")).font(.system(size: 15)).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Button("Cancel") { dismiss() }
                        .font(.system(size: 15, weight: .medium)).foregroundStyle(.primary)
                        .padding(.horizontal, 12).frame(height: 32)
                        .background(Color.chip, in: Capsule())
                        .buttonStyle(.plain)
                }
                .padding(.top, 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text("What did you do?").font(.system(size: 28, weight: .bold))
                    Text("Pick a maintenance job, a repair, or add your own").font(.system(size: 15)).foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search services, parts or shop jobs", text: $search)
                        .onTapGesture { withAnimation { detent = .large } }
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.plain)
                    }
                }
                .font(.system(size: 17))
                .padding(.horizontal, 12).frame(height: 44)
                .background(Color.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                if search.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Self.filters, id: \.0) { id, title in
                                let on = filter == id
                                Button { withAnimation(.snappy) { filter = id } } label: {
                                    Text(title).font(.system(size: 14, weight: on ? .semibold : .regular))
                                        .foregroundStyle(on ? Color.white : .primary)
                                        .padding(.horizontal, 12).frame(height: 32)
                                        .background(on ? Color.navy : Color.card, in: Capsule())
                                        .overlay(Capsule().stroke(on ? Color.clear : Color.primary.opacity(0.15), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if filter == "all" || filter == "common" { quickActions }
                    if filter == "common" {
                        grid(ServiceCatalog.quick.compactMap(ServiceCatalog.kind).filter { !["engine_oil_filter", "tire_rotation", "other_service"].contains($0.code) })
                    }
                    ForEach(Self.sections.filter { filter == "all" || filter == $0.id }) { section in
                        HStack(spacing: 6) {
                            Image(systemName: section.symbol).font(.system(size: 13)).foregroundStyle(section.tint)
                            Text(section.title).font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary)
                        }
                        .padding(.top, 6)
                        grid(section.codes.compactMap(ServiceCatalog.kind))
                        if section.id == "repairs" {
                            Button { withAnimation { document = true; detent = .large } } label: {
                                HStack(spacing: 10) {
                                    GTIcon(name: "doc-insurance", symbol: "doc.text.fill", size: 22).foregroundStyle(Color.brandNavy)
                                    Text("Insurance, registration or other papers").font(.system(size: 15, weight: .medium)).foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(.tertiary)
                                }
                                .padding(12)
                                .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.1), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    let found = ServiceCatalog.search(search)
                    if found.isEmpty {
                        Button { withAnimation { picked = "other_service"; detent = .large } } label: {
                            Label("Add \"\(search)\" as a custom job", systemImage: "plus.circle.fill").font(.system(size: 16, weight: .medium))
                        }
                    }
                    grid(found)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(Color.hubBackground)
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Quick Actions").font(.system(size: 20, weight: .semibold))
            HStack(spacing: 8) {
                quick("Fuel Up", "fuelpump.fill", "svc-fuel", Spend.Category.fuel.color) { withAnimation { fuel = true; detent = .large } }
                quick("Oil Change", "drop.fill", "svc-engine_oil_filter", .orange) { withAnimation { picked = "engine_oil_filter"; detent = .large } }
                quick("Tire Rotation", "arrow.triangle.2.circlepath", "svc-tire_rotation", .teal) { withAnimation { picked = "tire_rotation"; detent = .large } }
                quick("+ Custom", "wrench.adjustable.fill", "svc-other_service", .purple) { withAnimation { picked = "other_service"; detent = .large } }
            }
        }
        .padding(.top, 4)
    }

    private func quick(_ name: String, _ symbol: String, _ custom: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                GTIcon(name: custom, symbol: symbol, size: 24)
                    .foregroundStyle(color)
                    .frame(width: 48, height: 48)
                    .background(color.opacity(0.18), in: Circle())
                Text(name).font(.system(size: 13, weight: .medium)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity).frame(height: 96)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.1), lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(name)
    }

    private func grid(_ kinds: [ServiceCatalog.Kind]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(kinds) { kind in
                tile(name: kind.name, symbol: kind.symbol, color: tint(kind.code), custom: "svc-\(kind.code)") {
                    withAnimation { picked = kind.code; detent = .large }
                }
            }
        }
    }

    private func tile(name: String, symbol: String, color: Color, custom: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                GTIcon(name: custom, symbol: symbol, size: 28)
                    .foregroundStyle(color)
                    .frame(width: 34, height: 34)
                Text(name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity).frame(height: 84)
            .padding(.horizontal, 4)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.1), lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(name)
    }
}

/// Shrinks a little while pressed.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}
