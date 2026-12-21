import MapKit
import SwiftUI

/// A tile for each vehicle, like the website's home page.
struct GarageScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 16) {
                    if app.vehicles.isEmpty {
                        ContentUnavailableView(
                            "No vehicles yet",
                            systemImage: "car.2",
                            description: Text("Add your vehicles on the website, then pull down here to refresh.")
                        )
                        .padding(.top, 60)
                    }
                    ForEach(app.vehicles) { vehicle in
                        NavigationLink(value: vehicle.vin) {
                            VehicleCard(vehicle: vehicle)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .refreshable { await app.refresh() }
            .navigationTitle(app.isDemo ? "Garage (demo)" : "Garage")
            .navigationDestination(for: String.self) { vin in
                VehicleDetailView(vin: vin)
            }
        }
    }
}

struct VehicleCard: View {
    @Environment(AppModel.self) private var app
    let vehicle: GarageVehicle

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                ServerImage(path: vehicle.mainPhotoUrl) {
                    LinearGradient(
                        colors: [Color.brand.opacity(0.85), Color.brand.opacity(0.45)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .overlay(
                        Image(systemName: vehicleSymbol(vehicle.vehicleType))
                            .font(.system(size: 64))
                            .foregroundStyle(.white.opacity(0.85))
                    )
                }
                .frame(height: 170)
                .frame(maxWidth: .infinity)
                .clipped()

                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                    .frame(height: 170)

                VStack(alignment: .leading, spacing: 2) {
                    Text(vehicle.title).font(.title3.bold()).foregroundStyle(.white)
                    if let subtitle = vehicle.subtitle {
                        Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                    }
                }
                .padding(14)
            }
            .overlay(alignment: .bottomTrailing) {
                if let driver = app.driver(for: vehicle.vin) {
                    PersonAvatar(driver: driver, size: 52, ring: ringColor(driver))
                        .offset(x: -14, y: 26)
                }
            }

            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    StatPill(symbol: "wrench.adjustable", value: "\(vehicle.totalServiceRecords)", label: "Service")
                    StatPill(symbol: "fuelpump", value: "\(vehicle.totalFuelRecords)", label: "Fuel")
                    StatPill(
                        symbol: vehicle.overdueMaintenanceCount > 0 ? "exclamationmark.triangle.fill" : "bell",
                        value: "\(vehicle.upcomingMaintenanceCount + vehicle.overdueMaintenanceCount)",
                        label: "Reminders",
                        tint: vehicle.overdueMaintenanceCount > 0 ? .orange : .secondary
                    )
                }
                HStack {
                    if let km = vehicle.latestOdometerKm?.value {
                        Label(Format.distance(km: km), systemImage: "gauge.with.dots.needle.33percent")
                    }
                    Spacer()
                    if let economy = vehicle.averageLPer100km?.value {
                        Label(Format.economy(lPer100km: economy), systemImage: "leaf")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.top, 34)
            .padding(.bottom, 14)
        }
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.quaternary))
    }

    /// Green while that person is driving it right now.
    private func ringColor(_ driver: Driver) -> Color {
        if let seen = driver.seenAt, Date().timeIntervalSince(seen) < 5 * 60 { return .green }
        return .white
    }
}

/// One vehicle: its photo, where it is, and its numbers.
struct VehicleDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    let vin: String

    var body: some View {
        if let vehicle = app.vehicle(vin) {
            List {
                Section {
                    VehicleCard(vehicle: vehicle)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                if let position = app.position(vin) {
                    Section("Where it is") {
                        Map(initialPosition: .region(MKCoordinateRegion(
                            center: position.coordinate, latitudinalMeters: 700, longitudinalMeters: 700
                        ))) {
                            Marker(vehicle.title, systemImage: vehicleSymbol(vehicle.vehicleType), coordinate: position.coordinate)
                        }
                        .frame(height: 200)
                        .listRowInsets(EdgeInsets())
                        LabeledContent("Status", value: MapLabel.vehicleStatus(position))
                        LabeledContent("Updated", value: Format.ago(position.timestamp))
                        if let battery = position.phoneBatteryPct {
                            LabeledContent("Phone battery", value: "\(Int(battery))%")
                        }
                    }
                }

                Section("Records") {
                    LabeledContent("Service records", value: "\(vehicle.totalServiceRecords)")
                    LabeledContent("Fill-ups", value: "\(vehicle.totalFuelRecords)")
                    LabeledContent("Documents", value: "\(vehicle.totalDocuments)")
                    LabeledContent("Photos", value: "\(vehicle.totalPhotos)")
                    LabeledContent("Reminders coming up", value: "\(vehicle.upcomingMaintenanceCount)")
                    if vehicle.overdueMaintenanceCount > 0 {
                        LabeledContent("Overdue", value: "\(vehicle.overdueMaintenanceCount)")
                            .foregroundStyle(.orange)
                    }
                    if !vehicle.vin.hasPrefix("DEMO") {
                        LabeledContent("VIN", value: vehicle.vin)
                            .textSelection(.enabled)
                    }
                }

                if let url = app.webURL("/vehicles/\(vin)") {
                    Section {
                        Button {
                            openURL(url)
                        } label: {
                            Label("Add service, fuel and more on the website", systemImage: "safari")
                        }
                    } footer: {
                        Text("Adding records from the app is coming in a later version.")
                    }
                }
            }
            .navigationTitle(vehicle.title)
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await app.refresh() }
        } else {
            ContentUnavailableView("Vehicle not found", systemImage: "car")
        }
    }
}
