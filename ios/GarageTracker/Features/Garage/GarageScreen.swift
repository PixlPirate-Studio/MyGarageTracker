import SwiftData
import SwiftUI

/// The garage on this phone, plus any vehicles on a connected family server.
struct GarageScreen: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \Car.createdAt) private var cars: [Car]
    @State private var adding = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 16) {
                    if cars.isEmpty {
                        ContentUnavailableView {
                            Label("Add your first vehicle", systemImage: "car.badge.gearshape")
                        } description: {
                            Text("Type or scan the VIN and GarageTracker fills in the rest.")
                        } actions: {
                            Button("Add a vehicle") { adding = true }
                                .buttonStyle(.borderedProminent)
                        }
                        .padding(.top, 40)
                    }
                    ForEach(cars) { car in
                        NavigationLink(value: car.id) {
                            CarCard(car: car)
                        }
                        .buttonStyle(.plain)
                    }

                    if app.isConnected && !app.vehicles.isEmpty {
                        HStack {
                            Text("On your family server").font(.headline)
                            Spacer()
                        }
                        .padding(.top, 8)
                        ForEach(app.vehicles) { vehicle in
                            NavigationLink(value: vehicle.vin) {
                                VehicleCard(vehicle: vehicle)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding()
            }
            .refreshable { await app.refresh() }
            .navigationTitle(app.isDemo ? "Garage (demo)" : "Garage")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        adding = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add a vehicle")
                }
            }
            .navigationDestination(for: UUID.self) { id in
                if let car = cars.first(where: { $0.id == id }) { CarDetailView(car: car) }
            }
            .navigationDestination(for: String.self) { vin in
                VehicleDetailView(vin: vin)
            }
            .sheet(isPresented: $adding) { CarEditView(car: nil) }
        }
    }
}

/// A vehicle's photo, or its colour and icon.
struct CarPhoto: View {
    let car: Car
    var height: CGFloat = 170

    var body: some View {
        Group {
            if let data = car.photo, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(
                    colors: [Color.brand.opacity(0.85), Color.brand.opacity(0.45)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .overlay(
                    Image(systemName: vehicleSymbol(car.vehicleType))
                        .font(.system(size: height * 0.38))
                        .foregroundStyle(.white.opacity(0.85))
                )
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .clipped()
    }
}

struct CarCard: View {
    @Environment(AppModel.self) private var app
    let car: Car

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                CarPhoto(car: car)
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                    .frame(height: 170)
                VStack(alignment: .leading, spacing: 2) {
                    Text(car.title).font(.title3.bold()).foregroundStyle(.white)
                    if let subtitle = car.subtitle {
                        Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                    }
                }
                .padding(14)
            }
            .overlay(alignment: .topTrailing) {
                if app.drive.activeCarID == car.id && app.drive.obd.state == .connected {
                    Label("Live", systemImage: "dot.radiowaves.left.and.right")
                        .font(.caption.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.green, in: Capsule())
                        .foregroundStyle(.white)
                        .padding(10)
                }
            }

            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    StatPill(
                        symbol: "fuelpump.fill",
                        value: car.fuelLevelPct.map { "\(Int($0))%" } ?? "-",
                        label: "Fuel",
                        tint: (car.fuelLevelPct ?? 100) < 20 ? .orange : .secondary
                    )
                    StatPill(
                        symbol: "drop.fill",
                        value: car.oilLife.map { "\(Int($0 * 100))%" } ?? "-",
                        label: "Oil life",
                        tint: (car.oilLife ?? 1) < 0.15 ? .orange : .secondary
                    )
                    StatPill(
                        symbol: car.overdueCount > 0 ? "exclamationmark.triangle.fill" : "bell",
                        value: "\(car.openReminders.count)",
                        label: "Reminders",
                        tint: car.overdueCount > 0 ? .orange : .secondary
                    )
                }
                HStack {
                    if car.odometerKm > 0 {
                        Label(Format.distance(km: car.odometerKm), systemImage: "gauge.with.dots.needle.33percent")
                    }
                    Spacer()
                    if !car.troubleCodes.isEmpty {
                        Label("Check engine", systemImage: "engine.combustion.fill").foregroundStyle(.orange)
                    } else if let economy = car.averageLPer100km {
                        Label(Format.economy(lPer100km: economy), systemImage: "leaf")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .padding(14)
        }
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.quaternary))
    }
}
