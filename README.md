<div align="center">

# My Garage Tracker

Self-hosted vehicle maintenance **plus live GPS tracking** for the whole household.
Vehicle tiles, service history, reminders, fuel, tires and documents, with a live map
at the top of the dashboard showing where every vehicle is right now.

[![Build](https://github.com/PixlPirate-Studio/MyGarageTracker/actions/workflows/docker-publish.yml/badge.svg)](https://github.com/PixlPirate-Studio/MyGarageTracker/actions/workflows/docker-publish.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

</div>

---

## What it does

- **Live map** on the dashboard: one marker per vehicle, refreshed every 15 seconds, showing speed while driving and "parked" or last-seen time otherwise.
- **Phone trackers**: any phone running the free **Traccar Client** app (iPhone or Android) can report its location for a vehicle. The My Garage Tracker phone app (coming later) will use the same connection and add live OBD2 data from a Bluetooth dongle.
- **Share Location** test page: share a browser's location for a vehicle while the page is open, to try the map without installing anything.
- Everything from MyGarage: VIN decoding, service visits, reminders, fuel and receipts, tires, recalls, insurance, documents, multi-user households, LiveLink OBD2 devices and more.

Your data stays on your server. Nothing is sent to anyone else.

## Install on Unraid

1. Copy `unraid/my-garage-tracker.xml` to `/boot/config/plugins/dockerMan/templates-user/` on your Unraid flash drive.
2. In Unraid, go to **Docker → Add Container**, choose **MyGarageTracker** from the template list, and click **Apply**.
3. Open `http://<your-unraid-ip>:8686` and create your account.

Or with Docker Compose, see `compose.example.yml`.

The image is `ghcr.io/pixlpirate-studio/mygaragetracker:latest`. It is rebuilt automatically every time code is pushed to `main`.

## Track a vehicle with your phone

Your server has to be reachable from the phone when you're away from home, for example through a Cloudflare tunnel to port 8686.

1. Open a vehicle, click **Edit**, scroll to **Connected devices** and click **Phone trackers**.
2. Click **Add phone tracker**. Copy the **Server URL** and the **Device identifier** (the identifier is only shown once).
3. Install **Traccar Client** from the App Store or Google Play. Paste the Server URL and Device identifier into its settings.
4. Set location access to **Always**, then turn tracking on.
5. Go back to the dashboard. The vehicle appears on the live map after the phone's first update.

## Credits

My Garage Tracker is built on [MyGarage](https://github.com/homelabforge/mygarage) by HomelabForge (MIT license); the original license notice is kept in [LICENSE](LICENSE). Phone tracking speaks the open protocol used by [Traccar](https://www.traccar.org/) (Apache 2.0) so Traccar Client works with it. See [NOTICE.md](NOTICE.md).
