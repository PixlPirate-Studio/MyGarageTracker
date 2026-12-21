# App Store listing for GarageTracker

Copy each box into App Store Connect exactly. The limits Apple allows are in brackets.

## App Information

| Field | Value |
| --- | --- |
| Name [30] | `GarageTracker` |
| Subtitle [30] | `Family locator & car care` |
| Primary category | Navigation |
| Secondary category | Utilities |
| Content rights | No, it does not contain, show, or access third-party content |
| Age rating | Answer **None** / **No** to every question → **4+** |
| Bundle ID | `com.pixlpirate.garagetracker` |
| SKU | `garagetracker-ios` |
| Price | Free |

## Version page

**Promotional text** [170] (can be changed any time without review)

```
See your family and vehicles on one live map, get alerts when they arrive and leave, and keep every car's service history. All on a server you own. No subscriptions.
```

**Description** [4000]

```
GarageTracker puts your whole household on one private map: where everyone is, where every vehicle is, and what each car needs next. It runs on your own server, so your location is never sold, shared or stored by anyone else. No subscriptions, no ads, no accounts with us.

LIVE FAMILY MAP
• See everyone who shares their location, with their photo
• "Sam at Home", "Alex · 42 mph": know who's driving and who's arrived
• Every vehicle on the map, with its photo and who's driving it
• Apple Maps with Map, Hybrid and Satellite views, in light and dark mode

ARRIVE AND LEAVE ALERTS
• Save places like Home, Work and School on your server
• Get a notification when someone arrives or leaves

YOUR GARAGE
• A tile for every vehicle with its photo, service records, fill-ups and reminders
• Odometer and fuel economy at a glance
• Overdue maintenance stands out, so oil changes don't get missed

LOCATION SHARING THAT'S EASY ON BATTERY
• Shares in the background, and rests the GPS while you're not moving
• Battery saver mode for even less drain
• "This phone also moves" your usual vehicle, only while you're driving it
• Points are saved while you have no signal and sent later
• Turn sharing off any time

PRIVATE BY DESIGN
• You run the free GarageTracker server (one Docker container) at home or anywhere you like
• The app talks only to your server; the developer receives nothing
• Sign in once by scanning a QR code from your server's website

TRY IT FIRST
Tap "Try the demo" to explore with made-up data, no server needed.

WHAT YOU NEED
GarageTracker needs a GarageTracker server, which is free and open source. Setup instructions: github.com/PixlPirate-Studio/MyGarageTracker

Continued use of GPS running in the background can decrease battery life.
```

> Apple expects that last sentence in apps that use background location.

**Keywords** [100]

```
family,locator,location,share,car,maintenance,vehicle,gps,tracker,selfhosted,fuel,service,garage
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
GarageTracker is a self-hosted app: each household runs their own free GarageTracker server (an open-source Docker container) and the app connects only to that server. There is no central service and no account with the developer.

To review without a server: on the first screen tap "Try the demo". Demo mode shows the full app (live map with people and a moving vehicle, garage, vehicle pages, settings) using made-up data built into the app. Nothing is sent anywhere in Demo mode.

Background location (UIBackgroundModes: location): when the user turns on "Send this phone's location" in Settings, the app sends the phone's location to the user's own server so their family can see where they are on the map and receive arrive/leave alerts for places like Home. This is the app's core feature (a family locator like Life360 or Find My). Location goes only to the server address the user signed in to. The user can turn it off at any time in the app or in iPhone Settings. Battery use is limited: GPS rests while the phone is still (a region fence wakes it), and a battery saver mode uses significant-change updates only.

Camera: used only to scan the sign-in QR code from the user's server website.

Server source code and setup instructions: https://github.com/PixlPirate-Studio/MyGarageTracker
```

## Screenshots

Upload the **6.9-inch** set (1320 × 2868 pixels, from the iPhone Pro Max simulator). Apple
scales them down for smaller iPhones, so one set is enough. Order:

1. Map (people and vehicles)
2. Garage (vehicle tiles)
3. A vehicle page
4. Settings (location sharing)
5. Welcome screen (connect to your server / try the demo)

The "iPhone app" workflow makes these automatically from Demo mode. See SUBMITTING.md, step 6.
