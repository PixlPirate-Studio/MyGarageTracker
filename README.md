<div align="center">

# GarageTracker

Self-hosted vehicle maintenance **plus live location sharing** for the whole household.
Vehicle tiles, service history, reminders, fuel and documents, a live map of every
person and vehicle, and arrive/leave alerts. Free, private, no subscriptions.

[![Build](https://github.com/PixlPirate-Studio/MyGarageTracker/actions/workflows/docker-publish.yml/badge.svg)](https://github.com/PixlPirate-Studio/MyGarageTracker/actions/workflows/docker-publish.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

</div>

---

GarageTracker has two parts:

1. **The server**, which you run yourself (one Docker container). It keeps all your data and
   is also the website.
2. **The GarageTracker iPhone app**, which signs in to *your* server, shows the live map and
   your garage, and shares your location. It never talks to anyone else's server.

Nobody else hosts your data, and there's no account to make with us.

## Our privacy promise

GarageTracker is a safe alternative to family-locator apps that make money from your location.

- **No ads, ever.**
- **No tracking, analytics or data collection** of any kind, in the server, the website or the app.
- **Your locations, drives and records are never sold, shared or looked at.** They stay on your
  own server and phones.
- **No account with us and no subscription.** Every feature is free.
- **Open source**, so anyone can check that these promises are kept.

## What it does

- **Live map** of everyone sharing their location and every vehicle, with photos, speed while
  driving, and "at Home" when someone is at a saved place.
- **Places** (Home, Work, School) with arrive and leave alerts sent to your phone through
  ntfy, Pushover, Gotify and other notification services.
- **Timeline**: where a person or vehicle went on any day.
- **Garage**: VIN decoding, service visits, reminders, fuel and receipts, tires, recalls,
  insurance, documents, photos and multi-user households (everything from MyGarage).
- **Phone tracking** from the GarageTracker app, or from the free Traccar Client app.

## 1. Run the server

You need a computer that stays on (a home server, NAS, Raspberry Pi 4/5, or a small cloud
server) with Docker installed.

### Docker Compose

Save this as `compose.yml`, then run `docker compose up -d`:

```yaml
services:
  garagetracker:
    image: ghcr.io/pixlpirate-studio/mygaragetracker:latest
    container_name: garagetracker
    ports:
      - "8686:8686"
    volumes:
      - ./data:/data
    environment:
      TZ: "America/New_York"   # your time zone
      # PUID: "1000"           # the user and group that own ./data
      # PGID: "1000"
    restart: unless-stopped
```

### Docker run

```sh
docker run -d --name garagetracker -p 8686:8686 \
  -v /path/to/garagetracker:/data -e TZ=America/New_York \
  --restart unless-stopped ghcr.io/pixlpirate-studio/mygaragetracker:latest
```

### Unraid

**Docker → Add Container**, then fill in:

| Field | Value |
| --- | --- |
| Name | `GarageTracker` |
| Repository | `ghcr.io/pixlpirate-studio/mygaragetracker:latest` |
| Icon URL | `https://raw.githubusercontent.com/PixlPirate-Studio/MyGarageTracker/main/docs/app-store/icon.png` |
| WebUI | `http://[IP]:[PORT:8686]` |
| Port | Container port `8686`, host port `8686` |
| Path | Container path `/data`, host path `/mnt/user/appdata/garagetracker` |
| Variables | `PUID` = `99`, `PGID` = `100`, `TZ` = your time zone |

Click **Apply**.

### First start

1. Open `http://<server-ip>:8686` and create your account.
2. Go to **Settings → System → Authentication Mode** and choose **Local**, so everyone signs in.
   (The phone app needs this.)
3. Add the rest of your household under **Settings → Users**.

## 2. Make it reachable from your phone

The app has to reach your server when you're away from home too. Use an address with
**https**, for example:

- a **Cloudflare Tunnel** (free) pointing at `http://<server-ip>:8686`, or
- your own reverse proxy (Nginx Proxy Manager, Caddy, Traefik, SWAG) with a certificate, or
- **Tailscale** on the server and every phone.

At home only, the app also works with the server's local address (like `http://192.168.1.20:8686`).

## 3. Connect the iPhone app

1. Install **GarageTracker** from the App Store.
2. Either tap **Connect to my server**, type your server's address, and sign in, or on the
   website open **My driver profile → Phone app → Connect the app** and scan the QR code.
3. In the app's **Settings**, turn on **Send this phone's location** and allow location
   **Always**.
4. Optional: pick the vehicle you usually drive under **This phone also moves**. It follows
   your phone only while you're driving.

Want to look around first? Tap **Try the demo** in the app. It uses made-up data and needs no server.

### No iPhone app? Traccar Client works too

On the website: **My driver profile → My phone → Add my phone**, then paste the Server URL
and device identifier into the free **Traccar Client** app (iPhone or Android).

## Updating

Pull the new image and recreate the container (`docker compose pull && docker compose up -d`,
or **Apply** in Unraid). Your data in `/data` is kept.

## Privacy

Everything stays on your server. The app sends your location only to the server you sign in
to, and the developer receives nothing. See the [privacy policy](docs/app-store/privacy-policy.md).

## Building the iPhone app yourself

The app is in [`ios/`](ios). See [docs/app-store/SUBMITTING.md](docs/app-store/SUBMITTING.md).

## Credits

GarageTracker is built on [MyGarage](https://github.com/homelabforge/mygarage) by HomelabForge
(MIT license); the original license notice is kept in [LICENSE](LICENSE). Phone tracking speaks
the open protocol used by [Traccar](https://www.traccar.org/) (Apache 2.0) so Traccar Client
works with it. See [NOTICE.md](NOTICE.md).
