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

    @State private var fromName: String?
    @State private var toName: String?

    var body: some View {
        let here = now
        ZStack(alignment: .bottom) {
            Map(position: $camera) {
                MapPolyline(coordinates: drive.coordinates)
                    .stroke(Color.brand, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                Annotation("", coordinate: drive.coordinates.last ?? drive.to) {
                    Circle().fill(Color.brand).frame(width: 22, height: 22).overlay(Circle().stroke(.white, lineWidth: 3))
                }
                Annotation(driver.firstName, coordinate: here.coordinate, anchor: .center) {
                    HStack(spacing: -4) {
                        DriverMapIcon(driver: driver, size: 46)
                        Text(here.speed.map { Format.speed(kmh: $0) } ?? "0 mph")
                            .font(.rounded(17, .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 12).frame(height: 36)
                            .background(.white, in: Capsule())
                            .shadow(color: .black.opacity(0.15), radius: 4, y: 1)
                            .contentTransition(.numericText())
                    }
                    .offset(x: 30)
                }
                .annotationTitles(.hidden)
            }
            .ignoresSafeArea()
            .onMapCameraChange(frequency: .onEnd) { _ in
                if !playing { follow = false }
            }

            VStack(spacing: 10) {
                playBar
                card
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
        }
        .overlay(alignment: .topLeading) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
                    .frame(width: 58, height: 50)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
            }
            .padding(.leading, 16).padding(.top, 8)
            .accessibilityLabel("Back")
        }
        .fontDesign(.rounded)
        .onAppear { camera = .rect(Self.wideFit(drive.coordinates)) }
        .task(id: drive.id) {
            fromName = drive.fromPlace
            toName = drive.toPlace
            if fromName == nil { fromName = await PlaceNamer.name(for: drive.from) }
            if toName == nil { toName = await PlaceNamer.name(for: drive.to) }
        }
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

    /// Play/pause, the scrubber and how fast it plays.
    private var playBar: some View {
        HStack(spacing: 14) {
            Button {
                if progress >= 1 { progress = 0 }
                playing.toggle()
            } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel(playing ? "Pause" : "Play")
            Slider(value: Binding(get: { progress }, set: { progress = $0 }), in: 0...1)
                .tint(.primary)
            Menu {
                Button("Slow") { rate = 10 }
                Button("Normal") { rate = 30 }
                Button("Fast") { rate = 90 }
            } label: {
                Text(rate == 10 ? "1×" : rate == 30 ? "3×" : "9×")
                    .font(.rounded(15, .bold))
                    .foregroundStyle(.primary)
                    .frame(width: 40, height: 36)
                    .background(Color.chip, in: Capsule())
            }
            .accessibilityLabel("Playback speed")
        }
        .padding(.horizontal, 18)
        .frame(height: 62)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
    }

    /// "Jess's drive": length, where from and to, and the drive events.
    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            Capsule().fill(Color.secondary.opacity(0.4)).frame(width: 40, height: 5)
                .frame(maxWidth: .infinity).padding(.top, 10)
            Text("\(driver.firstName)'s drive").font(.rounded(30, .heavy)).padding(.top, 14)
            Text("\(Format.distance(km: drive.distanceKm)) • \(drive.minutes) min")
                .font(.rounded(19)).foregroundStyle(.secondary).padding(.top, 2)

            VStack(alignment: .leading, spacing: 0) {
                timelineRow(icon: Circle().fill(.primary).frame(width: 14, height: 14).frame(width: 28),
                            name: fromName ?? "…", time: drive.start)
                VStack(spacing: 6) {
                    Circle().fill(Color.secondary.opacity(0.5)).frame(width: 5, height: 5)
                    Circle().fill(Color.secondary.opacity(0.5)).frame(width: 5, height: 5)
                }
                .frame(width: 28).padding(.vertical, 6)
                timelineRow(icon: Image(systemName: "flag.checkered").font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Color.onStrong).frame(width: 28, height: 28).background(Color.strong, in: Circle()),
                            name: toName ?? "…", time: drive.end)
            }
            .padding(.top, 20)

            Text("Drive events").font(.rounded(22, .heavy)).padding(.top, 24)
            DriveMoments(drive: drive).padding(.top, 12)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 34, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 10, y: -2)
    }

    private func timelineRow<Icon: View>(icon: Icon, name: String, time: Date) -> some View {
        HStack(spacing: 14) {
            icon
            Text(name).font(.rounded(18)).lineLimit(1)
            Spacer()
            Text(time.formatted(date: .omitted, time: .shortened)).font(.rounded(18))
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

/// A drive's events: top speed, speeding, hard braking, phone use and rapid
/// acceleration, each as a chip with a count (Life360 calls these drive events).
struct DriveMoments: View {
    let drive: DayDrive
    @State private var explaining: DriveEventKind?

    var body: some View {
        let s = drive.summary ?? drive.estimatedSummary
        WrapLayout(spacing: 10) {
            chip(symbol: "gauge.with.needle", color: .eventTopSpeed, glyph: Color(hex: 0x2E7D46),
                 text: "\(Format.speed(kmh: max(s.maxSpeedKmh, drive.topSpeedKmh ?? 0))) Top speed")
            ForEach([DriveEventKind.speeding, .braking, .phone, .accel]) { kind in
                let n = kind.count(hardBrakes: s.hardBrakes, rapidAccels: s.rapidAccels, speedingSeconds: s.speedingSeconds, phoneSeconds: s.phoneSeconds)
                Button { explaining = kind } label: {
                    chip(symbol: kind.symbol, color: kind.color, text: "\(n) \(kind.short)")
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(item: $explaining) { kind in
            DriveEventExplainer(
                kind: kind,
                count: kind.count(hardBrakes: s.hardBrakes, rapidAccels: s.rapidAccels, speedingSeconds: s.speedingSeconds, phoneSeconds: s.phoneSeconds),
                period: "on this drive"
            )
        }
    }

    private func chip(symbol: String, color: Color, glyph: Color = Color(hex: 0x1C1B22), text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(glyph)
                .frame(width: 40, height: 40)
                .background(color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(text).font(.rounded(17, .bold)).foregroundStyle(.primary)
        }
        .padding(.leading, 8).padding(.trailing, 14).padding(.vertical, 7)
        .background(Color.chip.opacity(0.6), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

extension DayDrive {
    /// When there's no record of the drive from their phone, work out what we
    /// can from the route itself: top speed, speeding, sudden stops and starts.
    var estimatedSummary: DriveSummary {
        let limit = DriveService.speedingSetting
        var speeding = 0.0, brakes = 0, accels = 0, top = topSpeedKmh ?? 0
        let pts = points.filter { $0.timestamp != nil }
        for (a, b) in zip(pts, pts.dropFirst()) {
            guard let ta = a.timestamp, let tb = b.timestamp else { continue }
            let dt = tb.timeIntervalSince(ta)
            guard dt > 0, dt <= 10, let va = a.speedKmh, let vb = b.speedKmh else { continue }
            top = max(top, vb)
            if vb > limit { speeding += dt }
            let change = (vb - va) / dt // km/h each second
            if change <= -12 { brakes += 1 }
            if change >= 12 { accels += 1 }
        }
        return DriveSummary(
            id: 0, startedAt: start, endedAt: end, distanceKm: distanceKm, maxSpeedKmh: top,
            hardBrakes: brakes, rapidAccels: accels, speedingSeconds: Int(speeding), phoneSeconds: 0, score: 100
        )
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
