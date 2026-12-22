# Testing the iPhone app before it's on the App Store

Every time the app changes, GitHub builds a fresh `GarageTracker.ipa` and puts it on the
**"iPhone app (test build)"** page:
https://github.com/PixlPirate-Studio/MyGarageTracker/releases/tag/ios-test-build

The file isn't signed. You sign it with your own free Apple ID while installing it, using
Sideloadly on your Mac.

## Install it (about 5 minutes the first time)

1. **On your Mac,** download Sideloadly from https://sideloadly.io and install it.
2. **Download `GarageTracker.ipa`** from the test build page above.
3. **Plug your iPhone into the Mac** with a cable. Unlock it and tap **Trust** if it asks.
4. **Open Sideloadly.** Your iPhone shows at the top.
   - Drag `GarageTracker.ipa` onto the big IPA box.
   - Type your Apple ID email in the Apple ID box.
   - Click **Start**, then type your Apple ID password when it asks.
   It's sent only to Apple. Use an app-specific password if Sideloadly asks for one.
5. **On your iPhone, trust it:** Settings → General → VPN & Device Management → tap your
   Apple ID → **Trust**.
6. **Turn on Developer Mode** (only asked once): Settings → Privacy & Security →
   Developer Mode → on. The iPhone restarts.
7. Open GarageTracker.

Do the same for each family phone. Each person can use their own Apple ID, or yours.

## Things to know

- **It stops opening after 7 days.** That's Apple's rule for free Apple IDs. Plug in and
  click Start again in Sideloadly to renew it; your garage and trips stay.
  Sideloadly can also renew it by itself over Wi-Fi while the Mac is on: in Sideloadly,
  turn on **Automatic refresh** for the app.
- **Up to 3 sideloaded apps per Apple ID** at a time.
- **Updating:** download the newest `GarageTracker.ipa` and do step 4 again. Your data stays.
- **Everything in the app works** this way: the garage, OBD2 dongle, drives, background
  location, the family server, safety features and the app's own reminders.
  iCloud family sharing and Apple's push notifications come later with the developer
  account.

## Once the developer account is active

Switch to **TestFlight**. Builds last 90 days, update themselves, and family members install
them with a link instead of a Mac.
