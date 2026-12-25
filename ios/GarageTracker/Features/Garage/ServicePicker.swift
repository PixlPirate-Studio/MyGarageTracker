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

    private var picker: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    VehicleGlyph(type: car.vehicleType).frame(width: 24, height: 18).foregroundStyle(Color.brand)
                    Text(car.title).font(.rounded(15, .bold)).foregroundStyle(.secondary)
                }
                .padding(.top, 18)
                Text("What did you do?").font(.hubTitle)
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search, like brakes or wipers", text: $search)
                        .onTapGesture { withAnimation { detent = .large } }
                }
                .padding(12)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    if search.isEmpty {
                        tile(name: "Fill up", symbol: "fuelpump.fill", color: Spend.Category.fuel.color, custom: "svc-fuel") {
                            withAnimation { fuel = true; detent = .large }
                        }
                    }
                    ForEach(ServiceCatalog.search(search)) { kind in
                        tile(name: kind.name, symbol: kind.symbol, color: kind.color, custom: "svc-\(kind.code)") {
                            withAnimation { picked = kind.code; detent = .large }
                        }
                    }
                    if search.isEmpty {
                        tile(name: "Insurance or papers", symbol: "doc.text.fill", color: Color.brandNavy, custom: "doc-insurance") {
                            withAnimation { document = true; detent = .large }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .background(Color.hubBackground)
        .fontDesign(.rounded)
    }

    private func tile(name: String, symbol: String, color: Color, custom: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: [color.opacity(0.95), color.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 58, height: 58)
                        .shadow(color: color.opacity(0.4), radius: 6, y: 3)
                    GTIcon(name: custom, symbol: symbol, size: 24)
                        .foregroundStyle(.white)
                }
                Text(name)
                    .font(.rounded(13, .bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .frame(height: 34, alignment: .top)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 6)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.05), radius: 5, y: 2)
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
