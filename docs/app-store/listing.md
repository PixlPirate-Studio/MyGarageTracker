# App Store listing for GarageTracker

Copy each box into App Store Connect exactly. The limits Apple allows are in brackets.

## App Information

| Field | Value |
| --- | --- |
| Name [30] | `GarageTracker` |
| Subtitle [30] | `Car care, OBD2 & drive log` |
| Primary category | Utilities |
| Secondary category | Navigation |
| Content rights | No, it does not contain, show, or access third-party content |
| Age rating | Answer **None** / **No** to every question → **4+** |
| Bundle ID | `com.pixlpirate.garagetracker` |
| SKU | `garagetracker-ios` |
| Price | Free |

## Version page

**Promotional text** [170] (can be changed any time without review)

```
Service records, reminders, MPG, check-engine codes and live data from a cheap OBD2 dongle, every drive logged. All on your iPhone. No account, no subscription.
```

**Description** [4000]

```
GarageTracker keeps every vehicle you own in great shape, records your drives, and reads your car's computer through a cheap OBD2 dongle. Everything stays on your iPhone. No account, no subscription, no ads.

YOUR GARAGE
• Add a vehicle by typing or scanning its VIN: year, make, model and engine fill in for you
• Log service, oil changes, tires and repairs, with costs and shops
• Oil life at a glance, based on miles since your last oil change
• Reminders for anything (oil, registration, inspection) by date or mileage, with notifications
• Snap the fuel receipt or pump: gallons, price and total are read for you
• Miles per gallon from your fill-ups

OBD2 DONGLE (OPTIONAL)
• Works with Bluetooth LE dongles like Vgate iCar Pro BLE, OBDLink CX and Veepeak BLE
• Live speed, RPM, fuel level, coolant temperature, battery voltage and instant MPG
• Read check-engine codes in plain English, and clear them when the problem's fixed
• Connects by itself every time you start the car
• Warns you about low fuel and new check-engine codes

YOUR DRIVES
• Every drive recorded automatically with the dongle: route, distance, time, top speed, fuel used
• Remembers where you parked, with walking directions back

FAMILY (OPTIONAL)
Run the free, open-source GarageTracker server at home to add:
• A live family map with everyone's photo: "Sam at Home", "Alex · 42 mph"
• Arrive and leave alerts for places like Home, Work and School
• Your garage on a website too
The app talks only to your own server; the developer never receives your data.

SAFETY
• SOS: hold the button for 3 seconds to alert your family with your location, text your emergency contacts or call 911
• Crash detection asks if you're OK after a hard impact, and alerts your family if you don't answer
• Check in with one tap: "Home safe"
• Low battery and speeding alerts for your family
• A score for every drive, with hard braking, fast starts, speeding and phone use

OUR PRIVACY PROMISE
GarageTracker is a safe alternative to family-locator apps that make money from your location.
• No ads, ever
• No tracking, analytics or data collection of any kind
• Your locations, drives and records are never sold, shared or looked at. They stay on your phone and your own server.
• No account with us and no subscription. Every feature is free.
• Open source, so anyone can check

TRY IT FIRST
Tap "Try the demo" to explore with made-up vehicles and a pretend dongle.

Continued use of GPS running in the background can decrease battery life.
```

> Apple expects that last sentence in apps that use background location.

**Keywords** [100]

```
obd2,obd,car,maintenance,mpg,fuel,check engine,vin,oil change,trip,log,garage,family,locator
```

| Field | Value |
| --- | --- |
| Support URL | `https://github.com/PixlPirate-Studio/MyGarageTracker/issues` |
| Marketing URL | `https://github.com/PixlPirate-Studio/MyGarageTracker` |
| Privacy Policy URL | `https://github.com/PixlPirate-Studio/MyGarageTracker/blob/main/docs/app-store/privacy-policy.md` |
| Copyright | `2027 PixlPirate Studio` |
| Version | `1.0.0` |

**What's New in This Version** (first version: Apple doesn't ask for it)

## App Privacy ("nutrition label")

Answer: **"No, we do not collect data from this app."**

Why that's correct: Apple counts data as "collected" when it leaves the phone in a way that
lets the developer (or companies working with them) get to it. GarageTracker sends data only to
the server the user runs themselves, and the developer has no access to it. If App Review
disagrees, change the answer to: Location (Precise) and Name, "App Functionality", linked to the
user, not used for tracking.

## App Review Information

| Field | Value |
| --- | --- |
| Sign-in required | **No** (turn the switch off). Reviewers use Demo mode. |
| Contact | Your name, phone and email |

**Notes** (paste this):

```
GarageTracker works on its own: tap "Get started" to add a vehicle (type or scan a VIN, or just type a make and model), log service and fuel, and set reminders. Everything is stored on the device.

To see every feature with sample data, tap "Try the demo" on the first screen. Demo mode includes a simulated OBD2 dongle (Drive tab), recorded trips, a garage, and a family map. Nothing is sent anywhere in Demo mode.

OBD2 (Bluetooth): the app connects to Bluetooth LE OBD2 dongles (ELM327-compatible, such as Vgate iCar Pro BLE or OBDLink CX) to read live engine data and trouble codes. bluetooth-central background mode lets it reconnect when the user starts their car.

Background location (UIBackgroundModes: location): used to record drives while the car is on (route, distance, where it was parked), kept on the device. If the user optionally connects their own self-hosted GarageTracker family server and turns on "Send this phone's location", their location is also sent to that server so their family can see them and get arrive/leave alerts. Location only ever goes to the server address the user signs in to. Both can be turned off at any time.

Safety features (SOS, crash detection, check-ins): these alert the user's own family through their own server, and let the user text their own emergency contacts or call 911 themselves. The app never contacts emergency services on its own, and the crash detection screen says it can't detect every crash.

Deleting data: there are no accounts made by the app. Settings > "Erase everything on this phone" deletes all of the app's data on the device and disconnects from a family server.

The family server is optional, open source and self-hosted (one Docker container): https://github.com/PixlPirate-Studio/MyGarageTracker . There is no account with the developer.

Camera: scanning a VIN, fuel receipts (read on device, not kept), and the family server's sign-in QR code.
```

## Screenshots

Upload the **6.9-inch** set (1320 × 2868 pixels, from the iPhone Pro Max simulator). Apple
scales them down for smaller iPhones, so one set is enough. Order:

1. Garage (vehicle tiles with fuel, oil life, reminders)
2. A vehicle page (health, reminders, service, fuel)
3. Drive (live OBD2 gauges and check-engine codes)
4. Map (parked vehicles and family)
5. Welcome screen
6. Settings

The "iPhone app" workflow makes these automatically from Demo mode. See SUBMITTING.md, step 6.
