import MapKit
import SwiftUI

/// "Kroger → Home": where a drive started and ended. Saved places by name,
/// anywhere else by the business or street there.
struct DriveTitle: View {
    let drive: DayDrive
    var font: Font = .sentient(22, .bold)
    @State private var from: String?
    @State private var to: String?

    var body: some View {
        Text("\(from ?? "…") → \(to ?? "…")")
            .font(font)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .task(id: drive.id) {
                from = drive.fromPlace
                to = drive.toPlace
                if from == nil { from = await PlaceNamer.name(for: drive.from) }
                if to == nil { to = await PlaceNamer.name(for: drive.to) }
            }
    }
}

/// A drive as a card: its route on a little map, from → to, times, distance,
/// top speed and risky moments. Tap it to play it back.
struct DriveCard: View {
    let drive: DayDrive
    let driver: Driver
    @State private var playing = false

    var body: some View {
        Button { playing = true } label: {
            VStack(alignment: .leading, spacing: 0) {
                Map(initialPosition: .rect(Self.fit(drive.coordinates))) {
                    MapPolyline(coordinates: drive.coordinates)
                        .stroke(Color.brand, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    Annotation("", coordinate: drive.coordinates.first ?? drive.from) {
                        Circle().fill(Color.brand).frame(width: 14, height: 14).overlay(Circle().stroke(.white, lineWidth: 3))
                    }
                    Annotation("", coordinate: drive.coordinates.last ?? drive.to) {
                        Image(systemName: "flag.checkered")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Color.brand, in: Circle())
                            .overlay(Circle().stroke(.white, lineWidth: 2))
                    }
                }
                .mapStyle(.standard(pointsOfInterest: .including([.gasStation, .restaurant, .store, .school, .hospital])))
                .frame(height: 180)
                .allowsHitTesting(false)
                .overlay(alignment: .bottomTrailing) {
                    Label("Play", systemImage: "play.fill")
                        .font(.rounded(13, .bold))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(10)
                }

                VStack(alignment: .leading, spacing: 12) {
                    DriveTitle(drive: drive)
                    Text("\(drive.start.formatted(date: .omitted, time: .shortened)) – \(drive.end.formatted(date: .omitted, time: .shortened)) · \(Format.distance(km: drive.distanceKm)) · \(drive.minutes) min")
                        .font(.rounded(15)).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        if let top = drive.topSpeedKmh {
                            Label(Format.speed(kmh: top), systemImage: "gauge.with.dots.needle.67percent")
                                .font(.rounded(15, .bold))
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(Color.chip, in: Capsule())
                        }
                        Spacer()
                        if drive.risky > 0 {
                            HStack(spacing: 8) {
                                Text("\(drive.risky) risky \(drive.risky == 1 ? "moment" : "moments")")
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 28, height: 28)
                                    .background(Color(red: 0.45, green: 0.1, blue: 0.08), in: Circle())
                            }
                            .font(.rounded(15, .bold))
                            .foregroundStyle(Color(red: 0.45, green: 0.1, blue: 0.08))
                            .padding(.leading, 12).padding(.trailing, 5).padding(.vertical, 5)
                            .background(Color.red.opacity(0.1), in: Capsule())
                        } else if drive.summary != nil {
                            Label("Smooth drive", systemImage: "checkmark.seal.fill")
                                .font(.rounded(14, .bold)).foregroundStyle(Color.brand)
                        }
                    }
                }
                .padding(16)
            }
            .background(Color.card)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: .black.opacity(0.08), radius: 10, y: 3)
        }
        .buttonStyle(PressableStyle())
        .fullScreenCover(isPresented: $playing) {
            DrivePlaybackView(drive: drive, driver: driver)
        }
    }

    static func fit(_ coordinates: [CLLocationCoordinate2D]) -> MKMapRect {
        guard let first = coordinates.first else { return .world }
        var rect = MKMapRect(origin: MKMapPoint(first), size: MKMapSize(width: 0, height: 0))
        for c in coordinates.dropFirst() { rect = rect.union(MKMapRect(origin: MKMapPoint(c), size: MKMapSize(width: 0, height: 0))) }
        let minSide = 800.0 * MKMapPointsPerMeterAtLatitude(first.latitude)
        let w = max(rect.width * 1.35, minSide), h = max(rect.height * 1.35, minSide)
        return MKMapRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }
}

/// Watch a drive happen again: their marker moves along the route, with the
/// time and speed at each point. Play, pause, scrub, and speed it up.
struct DrivePlaybackView: View {
    @Environment(\.dismiss) private var dismiss
    let drive: DayDrive
    let driver: Driver

    @State private var progress = 0.0 // 0...1 through the drive's time
    @State private var playing = true
    @State private var rate = 30.0 // seconds of drive per real second
    @State private var camera: MapCameraPosition = .automatic
    /// Off: the whole drive stays in view while the marker moves along it.
    @State private var follow = false

    private var duration: TimeInterval { max(1, drive.end.timeIntervalSince(drive.start)) }

    /// Where they were, and how fast, at this point in the drive.
    private var now: (coordinate: CLLocationCoordinate2D, time: Date, speed: Double?, index: Int) {
        let time = drive.start.addingTimeInterval(duration * progress)
        let pts = drive.points
        guard let firstPoint = pts.first, let lastPoint = pts.last else { return (drive.from, time, nil, 0) }
        guard let next = pts.firstIndex(where: { ($0.timestamp ?? drive.end) >= time }), next > 0 else {
            let p = progress <= 0 ? firstPoint : lastPoint
            return (p.coordinate, time, p.speedKmh, progress <= 0 ? 0 : pts.count - 1)
        }
        let a = pts[next - 1], b = pts[next]
        let ta = a.timestamp ?? time, tb = b.timestamp ?? time
        let f = tb > ta ? time.timeIntervalSince(ta) / tb.timeIntervalSince(ta) : 0
        let spot = CLLocationCoordinate2D(latitude: a.latitude + (b.latitude - a.latitude) * f,
                                          longitude: a.longitude + (b.longitude - a.longitude) * f)
        return (spot, time, b.speedKmh ?? a.speedKmh, next)
    }

    var body: some View {
        let here = now
        ZStack(alignment: .bottom) {
            Map(position: $camera) {
                MapPolyline(coordinates: drive.coordinates)
                    .stroke(Color.brand.opacity(0.3), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: Array(drive.coordinates.prefix(here.index)) + [here.coordinate])
                    .stroke(Color.brand, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                Annotation("", coordinate: drive.coordinates.last ?? drive.to) {
                    Image(systemName: "flag.checkered").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 28, height: 28).background(Color.brand, in: Circle())
                }
                Annotation(driver.firstName, coordinate: here.coordinate) {
                    DriverMapIcon(driver: driver, size: 44)
                }
                .annotationTitles(.hidden)
            }
            .ignoresSafeArea()
            .onMapCameraChange(frequency: .onEnd) { context in
                // Moving the map yourself stops it following.
                if !playing { follow = false }
                _ = context
            }

            VStack(alignment: .leading, spacing: 14) {
                DriveTitle(drive: drive, font: .sentient(24, .bold))
                HStack(alignment: .firstTextBaseline) {
                    Text(here.time.formatted(date: .omitted, time: .shortened)).font(.figure(30))
                    Spacer()
                    Text(here.speed.map { Format.speed(kmh: $0) } ?? "—").font(.figure(30))
                        .contentTransition(.numericText())
                }
                Slider(value: Binding(get: { progress }, set: { progress = $0 }), in: 0...1)
                    .tint(Color.brand)
                HStack(spacing: 12) {
                    Button {
                        if progress >= 1 { progress = 0 }
                        playing.toggle()
                    } label: {
                        Image(systemName: playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Color.onStrong)
                            .frame(width: 58, height: 58)
                            .background(Color.strong, in: Circle())
                    }
                    .accessibilityLabel(playing ? "Pause" : "Play")
                    ForEach([10.0, 30.0, 90.0], id: \.self) { option in
                        Button { rate = option } label: {
                            Text(option == 10 ? "Slow" : option == 30 ? "Normal" : "Fast")
                                .font(.rounded(15, .bold))
                                .foregroundStyle(rate == option ? Color.onStrong : .primary)
                                .padding(.horizontal, 14).frame(height: 40)
                                .background(rate == option ? Color.strong : Color.chip, in: Capsule())
                        }
                    }
                    Spacer()
                }
                Text("\(Format.distance(km: drive.distanceKm)) · \(drive.minutes) min")
                    .font(.rounded(14)).foregroundStyle(.secondary)
                DriveMoments(drive: drive)
            }
            .padding(22)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .overlay(alignment: .topLeading) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 17, weight: .bold))
                    .frame(width: 46, height: 46).background(.regularMaterial, in: Circle())
            }
            .foregroundStyle(.primary)
            .padding(.leading, 16).padding(.top, 8)
            .accessibilityLabel("Close")
        }
        .fontDesign(.rounded)
        .onAppear { camera = .rect(Self.wideFit(drive.coordinates)) }
        .task(id: playing) {
            guard playing else { return }
            var last = Date()
            while playing && !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                let tick = Date().timeIntervalSince(last)
                last = Date()
                progress = min(1, progress + tick * rate / duration)
                if follow {
                    camera = .camera(MapCamera(centerCoordinate: now.coordinate, distance: 6000))
                }
                if progress >= 1 { playing = false }
            }
        }
    }
}

extension DrivePlaybackView {
    /// The whole drive, zoomed well out, sitting above the card at the bottom.
    static func wideFit(_ coordinates: [CLLocationCoordinate2D]) -> MKMapRect {
        let base = DriveCard.fit(coordinates)
        let w = base.width * 1.9, h = base.height * 2.9
        // The card covers the bottom half, so shift the view down to put the route up top.
        return MKMapRect(x: base.midX - w / 2, y: base.midY - h * 0.32, width: w, height: h)
    }
}

/// "How the drive went": top speed, speeding, hard braking, phone use and
/// fast starts for one drive (Life360 calls these drive events).
struct DriveMoments: View {
    let drive: DayDrive

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How the drive went").font(.rounded(18, .heavy))
            if let s = drive.summary {
                WrapLayout(spacing: 8) {
                    chip("gauge.with.dots.needle.67percent", "\(Format.speed(kmh: s.maxSpeedKmh)) top speed", Color.brand)
                    chip("gauge.with.dots.needle.100percent", s.speedingSeconds > 0 ? "\(max(1, s.speedingSeconds / 60)) min speeding" : "No speeding", s.speedingSeconds > 0 ? .red : Color.brand)
                    chip("exclamationmark.octagon.fill", "\(s.hardBrakes) hard \(s.hardBrakes == 1 ? "stop" : "stops")", s.hardBrakes > 0 ? .orange : Color.brand)
                    chip("hare.fill", "\(s.rapidAccels) fast \(s.rapidAccels == 1 ? "start" : "starts")", s.rapidAccels > 0 ? .orange : Color.brand)
                    chip("iphone.gen3", s.phoneSeconds > 0 ? "\(max(1, s.phoneSeconds / 60)) min on phone" : "No phone use", s.phoneSeconds > 0 ? .red : Color.brand)
                }
            } else if let top = drive.topSpeedKmh {
                WrapLayout(spacing: 8) {
                    chip("gauge.with.dots.needle.67percent", "\(Format.speed(kmh: top)) top speed", Color.brand)
                }
                Text("Braking, speeding and phone use show up once their phone sends this drive.")
                    .font(.rounded(13)).foregroundStyle(.secondary)
            }
        }
    }

    private func chip(_ symbol: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(text).font(.rounded(15, .bold))
        }
        .padding(.leading, 6).padding(.trailing, 12).padding(.vertical, 6)
        .background(Color.chip, in: Capsule())
    }
}

/// Driving directions in whichever maps app you like: Apple Maps, plus
/// Google Maps and Waze when they're installed.
enum NavApps {
    struct App: Identifiable, Hashable {
        let id: String
        let name: String
    }

    static func installed() -> [App] {
        var apps = [App(id: "apple", name: "Apple Maps")]
        if let url = URL(string: "comgooglemaps://"), UIApplication.shared.canOpenURL(url) { apps.append(App(id: "google", name: "Google Maps")) }
        if let url = URL(string: "waze://"), UIApplication.shared.canOpenURL(url) { apps.append(App(id: "waze", name: "Waze")) }
        return apps
    }

    static func open(_ app: App, to spot: CLLocationCoordinate2D, name: String) {
        let ll = "\(spot.latitude),\(spot.longitude)"
        switch app.id {
        case "google":
            if let url = URL(string: "comgooglemaps://?daddr=\(ll)&directionsmode=driving") { UIApplication.shared.open(url) }
        case "waze":
            if let url = URL(string: "waze://?ll=\(ll)&navigate=yes") { UIApplication.shared.open(url) }
        default:
            let item = MKMapItem(placemark: MKPlacemark(coordinate: spot))
            item.name = name
            item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
        }
    }
}

/// A Directions button that asks which maps app to use.
struct DirectionsButton<Label: View>: View {
    let spot: CLLocationCoordinate2D
    let name: String
    @ViewBuilder var label: () -> Label
    @State private var asking = false
    @State private var apps: [NavApps.App] = []

    var body: some View {
        Button {
            apps = NavApps.installed()
            asking = true
        } label: { label() }
        .confirmationDialog("Which app do you want to use for driving directions?", isPresented: $asking, titleVisibility: .visible) {
            ForEach(apps) { app in
                Button(app.name) { NavApps.open(app, to: spot, name: name) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}
