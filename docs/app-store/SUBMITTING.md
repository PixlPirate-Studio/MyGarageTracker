# Getting GarageTracker onto the App Store

Plain steps, in order. The listing text, review notes and privacy policy are already written in
[listing.md](listing.md) and [privacy-policy.md](privacy-policy.md).

Think of it like opening a shop: the **server** is the stock room every customer builds for
themselves, the **app** is the shop front, and **Apple** is the landlord who checks the shop
before it opens.

---

## What you need

- Your **Mac** with the latest **Xcode** (free, Mac App Store).
- An **Apple Developer Program** membership: $99 a year (for step 3).
- An **iPhone** for testing.

---

## Step 1: Let your Mac build the app for GitHub

Every time app code is pushed, GitHub asks your Mac to build and test it (the **iPhone app**
workflow under the repo's **Actions** tab).

If that run says **"Waiting for a runner"**, your Mac's runner is linked to a different repo.
Add one for this repo:

1. On GitHub open **MyGarageTracker → Settings → Actions → Runners → New self-hosted runner**.
2. Pick **macOS** and the **ARM64** type (Apple chip) or **x64** (Intel).
3. On the Mac, open **Terminal** and paste the commands GitHub shows, one block at a time.
   When it asks for a name, call it `MacBook`. Press Return for everything else.
4. Last, run these so it keeps running after restarts:

   ```sh
   ./svc.sh install
   ./svc.sh start
   ```

5. Install XcodeGen once (it makes the Xcode project file):

   ```sh
   brew install xcodegen
   ```

6. In Xcode, open **Settings → Components** and make sure an **iOS** simulator is installed.

The next push (or **Actions → iPhone app → Run workflow**) builds the app, runs its tests, and
makes the screenshots.

## Step 2: Try it on your own iPhone now (free, no developer account)

1. On the Mac:

   ```sh
   git clone https://github.com/PixlPirate-Studio/MyGarageTracker.git
   cd MyGarageTracker/ios
   xcodegen
   open GarageTracker.xcodeproj
   ```

2. In Xcode, click **GarageTracker** at the top of the left list, then the **Signing &
   Capabilities** tab. Under **Team**, pick your Apple ID (**Personal Team**). If it complains
   about the Bundle Identifier, add something to the end, like
   `com.pixlpirate.garagetracker.jared`.
3. Plug your iPhone into the Mac and pick it at the top of the Xcode window.
4. On the iPhone: **Settings → Privacy & Security → Developer Mode → On** (it restarts).
5. In Xcode press **▶ (Run)**. The first time, the iPhone asks you to trust the developer:
   **Settings → General → VPN & Device Management → your Apple ID → Trust**.

With the free Personal Team the app stops opening after 7 days. Press Run again to renew it.
This goes away once you join the Developer Program.

## Step 3: Join the Apple Developer Program (January)

1. Go to <https://developer.apple.com/programs/enroll/> and sign in with your Apple ID.
2. Choose **Individual**. (An **Organization** shows a company name on the store but needs a
   free D-U-N-S number and takes longer. With Individual, your own name shows as the seller.)
3. Pay the $99. Approval usually takes a day or two.
4. Find your **Team ID**: <https://developer.apple.com/account> → **Membership details**. It's
   10 letters and numbers.
5. Send me the Team ID and I'll put it in `ios/project.yml`, or type it there yourself next to
   `DEVELOPMENT_TEAM:`.

## Step 4: Create the app in App Store Connect

1. Go to <https://appstoreconnect.apple.com> → **Apps** → **+** → **New App**.
2. Fill in:
   - Platforms: **iOS**
   - Name: **GarageTracker** (if it's taken, use `GarageTracker: Family & Cars`)
   - Primary language: **English (U.S.)**
   - Bundle ID: **com.pixlpirate.garagetracker**. If it isn't in the list yet, build the app
     once in Xcode with your paid team selected (Step 5) and it appears.
   - SKU: **garagetracker-ios**
   - User access: **Full Access**
3. Click **Create**.

## Step 5: Upload the app from Xcode

1. In Xcode pick **Any iOS Device (arm64)** at the top, instead of a simulator.
2. Menu **Product → Archive**. It takes a few minutes, then the **Organizer** window opens.
3. Click **Distribute App → App Store Connect → Upload**, and keep clicking **Next**. Xcode
   handles the certificates.
4. Wait for an email that the build has finished processing (10 to 30 minutes).

Each new upload needs a higher build number: in `ios/project.yml`, raise
`CURRENT_PROJECT_VERSION` (1, 2, 3, …). I can do this for you with each change.

## Step 6: Get the screenshots

1. On GitHub: **Actions → iPhone app → Run workflow → Run workflow**.
2. When it finishes, open the run and download **screenshots** at the bottom of the page.
3. Unzip it. You'll have five PNG pictures of the demo at the size Apple needs.

## Step 7: Test with TestFlight first (recommended)

1. In App Store Connect open your app → **TestFlight**.
2. Under **Internal Testing** click **+**, make a group called `Family`, and add yourself
   (and anyone else with access to your App Store Connect account).
3. Install the **TestFlight** app on your iPhone and accept the invite.
4. Use it for a few days: drive around, check the map, check alerts and battery.

To test with people who aren't on your account, use **External Testing**. Apple does a short
check first (about a day).

## Step 8: Fill in the store page

In App Store Connect, open your app and copy everything from [listing.md](listing.md):

1. **App Information**: subtitle, categories, content rights, age rating.
2. **Pricing and Availability**: Price **Free** (USD 0); choose the countries.
3. **App Privacy**: privacy policy URL, then **Get Started → No, we do not collect data**.
4. **iOS App → 1.0 Prepare for Submission**:
   - Drag in the five screenshots under **iPhone 6.9" Display**.
   - Promotional text, description, keywords, support URL, marketing URL.
   - **Build**: click **+** and pick the build you uploaded.
   - **App Review Information**: turn **Sign-in required** off and paste the review notes.
   - **Version Release**: "Manually release this version" lets you pick the day.
5. Click **Add for Review**, then **Submit for Review**.

## Step 9: Apple's review

Usually 1 to 3 days. If Apple rejects it, the message says which rule. The usual ones for an
app like this, and what to do:

| What Apple says | What it means | Fix |
| --- | --- | --- |
| **2.1 Information Needed** | They couldn't test it | Point them at **Try the demo**. If they insist on a real server, give them a test account on yours for the review only. |
| **2.5.4 / 5.1.1 Background location** | They want to see why it's needed | Reply with the review-notes paragraph about location. If they ask for a video, screen-record the app showing your location on the map from another phone. |
| **4.2 Minimum Functionality** | Looks like just a website | Reply that it has native maps, background location, QR sign-in, and a demo mode. We can also add more phone-only features (OBD2 Bluetooth is next). |
| **5.1.2 Data use** | Questions about the privacy label | Reply that data goes only to the user's own server and the developer has no access. Or switch the label to the fallback in listing.md. |

Answer in **App Store Connect → Resolution Center**. You don't need to upload again unless they
ask for a change.

## Step 10: Release, and later updates

- Once approved, click **Release This Version** (or it releases by itself if you chose that).
- For an update: I push the changes and raise the version number, you **Archive → Upload** (Step 5),
  make a new version in App Store Connect (**+** next to iOS App), write "What's New", pick the
  build, and submit.

## Later: upload from GitHub automatically

Once the developer account is ready, your Mac can also do Step 5 for you: every time we tag a
release, GitHub asks your Mac to archive the app and send it to TestFlight. It needs an **App
Store Connect API key** (App Store Connect → Users and Access → Integrations). Tell me when you
want it and I'll set it up.
