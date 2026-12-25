import Foundation
import SwiftData
import WidgetKit

/// Saves what the widgets show (people, what's due, spending) where they can
/// read it, and asks them to redraw when something changed.
@MainActor
enum WidgetWriter {
    private static var last: (people: [WidgetSnapshot.Person], cars: [WidgetSnapshot.Car])?

    static func update(_ app: AppModel) {
        var snapshot = WidgetSnapshot()
        snapshot.currencyCode = Units.currencyCode
        snapshot.groupName = app.isDemo ? "Rivera family" : "Family"
        let myID = app.profile?.userId

        snapshot.people = app.live.people.map { person in
            WidgetSnapshot.Person(
                id: person.driver.userId,
                name: person.driver.name,
                colorHex: person.driver.markerColor,
                status: status(person),
                battery: person.batteryPct.map { Int($0) },
                updated: person.timestamp,
                isMe: person.driver.userId == myID
            )
        }
        .sorted { !$0.isMe && $1.isMe }

        let cars = (try? app.store.mainContext.fetch(FetchDescriptor<Car>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let monthStart = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
        snapshot.cars = cars.map { car in
            let spent = CostBook.spends([car]).filter { $0.date >= monthStart }.reduce(0) { $0 + $1.amount }
            return WidgetSnapshot.Car(
                id: car.id.uuidString,
                title: car.title,
                subtitle: car.subtitle,
                odometer: car.odometerKm > 0 ? Format.distance(km: car.odometerKm) : nil,
                due: car.mostUrgent.map { due(of: $0, car: car) },
                overdue: car.overdueCount,
                spentThisMonth: spent
            )
        }
        snapshot.spentThisMonth = snapshot.cars.reduce(0) { $0 + $1.spentThisMonth }
        snapshot.save()

        if last?.people != snapshot.people || last?.cars != snapshot.cars {
            last = (snapshot.people, snapshot.cars)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private static func due(of reminder: ReminderItem, car: Car) -> WidgetSnapshot.Due {
        let kind = reminder.catalog
        let status = reminder.status(odometerKm: car.odometerKm)
        return WidgetSnapshot.Due(
            title: reminder.title,
            code: kind.code,
            symbol: kind.symbol,
            colorHex: kind.color.hexString,
            text: reminder.nextText(odometerKm: car.odometerKm),
            life: reminder.lifeLeft(odometerKm: car.odometerKm),
            status: status == .overdue ? "overdue" : status == .soon ? "soon" : "good"
        )
    }

    private static func status(_ person: LivePerson) -> String {
        if let note = person.privacyNote { return note }
        let live = Date().timeIntervalSince(person.timestamp) < MapLabel.liveWindow
        if live, let speed = person.speedKmh, speed >= 5 { return "Driving · \(Format.speed(kmh: speed))" }
        if let place = person.atPlace { return "At \(place)" }
        return live ? "Out and about" : "Seen \(Format.ago(person.timestamp))"
    }
}
