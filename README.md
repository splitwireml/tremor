<div align="center">
  <img src="Assets/TremorAppIcon.svg" alt="Tremor for macOS" width="88" height="88" />
  <h1>Tremor <sub>for macOS</sub></h1>
  <p><strong>Know before your Wi-Fi drops.</strong><br/>A calm, native menu bar network monitor that warns you before connections freeze, tracks hotspot data, runs quick speed checks, and maps Wi-Fi across every room at home.</p>
  <p>
    <img src="https://img.shields.io/badge/Built%20for-macOS%2013%2B-0F172A?style=for-the-badge&logo=apple&logoColor=white" alt="Built for macOS 13+" />
    <img src="https://img.shields.io/badge/Apple%20Silicon%20%26%20Intel-10B981?style=for-the-badge" alt="Universal Apple Silicon and Intel" />
    <img src="https://img.shields.io/badge/Native%20Swift%20%C2%B7%20~18%20MB%20RAM-1E293B?style=for-the-badge" alt="Native Swift ~18 MB RAM" />
    <img src="https://img.shields.io/badge/License-MIT-334155?style=for-the-badge" alt="MIT License" />
  </p>
  <p>
    <a href="https://github.com/splitwireml/tremor/releases/latest/download/Tremor.dmg"><strong>⬇ Download Tremor for Mac (.dmg)</strong></a>
  </p>
</div>

<p align="center">
  <a href="https://github.com/splitwireml/tremor/raw/main/promo/tremor-explainer-30s.mp4">
    <img src="promo/assets/video-poster.jpg" alt="Watch the 30-second Tremor for macOS explainer video" width="760" />
  </a>
</p>
<p align="center">
  <em>▶ <a href="https://github.com/splitwireml/tremor/raw/main/promo/tremor-explainer-30s.mp4">Watch the 30-second explainer video</a> (<code>promo/tremor-explainer-30s.mp4</code> · real Retina captures in <code>promo/assets/shots/</code>)</em>
</p>

---

## Everyday Use Cases

- **Never get caught mid-sentence on video calls** — Tremor watches for rising ping spikes and jitter on Zoom, Google Meet, or Teams and pops up a gentle warning *before* your audio freezes, giving you time to wrap up or switch networks.
- **Commuting by train, flight, or cafe Wi-Fi** — Spot fading signal as your train enters a tunnel or you walk away from an access point, with a few seconds' heads-up to save your work before total blackout.
- **Keep an eye on mobile hotspots & metered plans** — Watch live session usage (`This Mac` + `Tremor only`) from your menu bar. Tremor uses negligible background data (~288 KB/hr) and drops to `0 B` automatically whenever your Mac goes offline or sleeps.
- **Find Wi-Fi dead zones around your home** — Opt in to your home router, tap room chips (*Office*, *Living Room*, *Kitchen*, *Bedroom*) as you walk around, and build a 14-day **Wi-Fi Score (`A+`–`F`)**—complete with automatic mesh pod switching and alerts if a room gets unusually slow.
- **Check real speed in one click** — Run a clean 8-second download/upload speed test straight from the menu bar without opening a browser tab or ads.

---

## Quick Install

**Requirements:** macOS 13 (Ventura) or newer.

### Option 1: Download the app (easiest)

1. [Download Tremor.dmg](https://github.com/splitwireml/tremor/releases/latest/download/Tremor.dmg).
2. Open it and drag **Tremor** into **Applications**.
3. Open Tremor from Applications. If macOS says `"Tremor" Not Opened`, open **System Settings → Privacy & Security** and click **Open Anyway**.

### Option 2: Homebrew Cask (for Terminal users)

```bash
brew install --cask splitwireml/tap/tremor
open -a Tremor
```

*(Using the fully-qualified `splitwireml/tap/tremor` cask name automatically taps and trusts it in Homebrew 7+, and clears macOS quarantine during installation. If you already ran `brew tap splitwireml/tap`, trust it once with `brew trust splitwireml/tap` and then run `brew install --cask tremor`.)*

### Option 3: Direct .zip Download (GitHub Releases)

Download `Tremor-0.1.0-macos.zip` from [GitHub Releases](https://github.com/splitwireml/tremor/releases/latest), unzip, move `Tremor.app` into `/Applications`, and clear macOS quarantine before first launch:

```bash
xattr -dr com.apple.quarantine /Applications/Tremor.app
open -a Tremor
```

*(Alternatively, if macOS displays `"Tremor" Not Opened`, open **System Settings → Privacy & Security** and click **Open Anyway**.)*

### Already Tried Installing & Hit an Error?

- **Tried Homebrew earlier** (saw `Refusing to load cask ... from untrusted tap` or `"Tremor" Not Opened`, even if you clicked *Move to Trash*):

  ```bash
  brew update
  brew trust splitwireml/tap 2>/dev/null || true
  brew reinstall --cask --force splitwireml/tap/tremor
  open -a Tremor
  ```

- **Downloaded the `.zip` directly** and saw `"Tremor" Not Opened`:
  *(If you clicked **Move to Trash**, drag `Tremor.app` back into `/Applications` first.)*

  ```bash
  xattr -dr com.apple.quarantine /Applications/Tremor.app
  open -a Tremor
  ```

### Option 3: Build & Install from Source

Requires Xcode Command Line Tools (`xcode-select --install`):

```bash
git clone https://github.com/splitwireml/tremor.git
cd tremor
./scripts/install-local.sh
open -a Tremor
```

Or build into `dist/Tremor.app` without touching `/Applications`:

```bash
./scripts/build-app.sh
open dist/Tremor.app
```

---

## Features

### 1. Live Menu Bar Seismograph & Predictive Drop Warnings
See your connection health in the top bar and get warned early when latency begins to climb:
- **Menu Bar Readout**: Displays a crisp CoreGraphics vector sparkline + live monospaced RTT (`ms`) directly in the macOS top bar, or switchable **Icon + ms** / **Icon Only** modes derived from [`Assets/TremorIcon.svg`](Assets/TremorIcon.svg). Turns amber on **Tremor** and coral-red on **Drop Imminent** / **Offline**.
- **Zero-Subprocess Packet Prober**: Sends minimal 20-byte ICMP echo payloads over non-privileged Darwin `SOCK_DGRAM` `IPPROTO_ICMP` sockets (`NetworkProber`) with automatic TCP port-443 handshake fallback on restrictive Wi-Fi networks and instant offline detection via `NWPathMonitor`.
- **Early Drop Prediction**: Tracks a fixed-capacity 120-sample `RingBuffer` comparing live RTT against the rolling past baseline (`Δ ms`), linear latency slope (`ms/sample`), RFC 3550 jitter, and sliding packet loss. Alerts trigger as latency starts climbing rather than waiting for complete connection blackout.
- **Built-In Tunnel Demo**: Click **Simulate Tunnel** inside the popover (or right-click the menu bar icon) to replay a 20-tick metro tunnel fade → blackout → recovery sequence and preview alerts anytime.

### 2. Single-Channel Notifications (`Tremor HUD` / `macOS Banner`)
- **No Duplicate Alerts**: Delivers through a single chosen channel in **Settings → Alerts**:
  - **Tremor HUD** *(default)*: Sleek, non-activating frosted floating banner anchored just under the menu bar with 2-line word wrapping and auto-dismiss.
  - **macOS Banner**: Uses native `UNUserNotificationCenter` banners when authorized, falling back to `Tremor HUD` only if macOS notification permissions are denied.
  - **Silent**: Suppresses popups while keeping visual menu bar indicators active.
- Cooldown gating (45s default) and per-incident deduplication keep alerts quiet during ongoing outages and send one calm notice once your connection stabilizes.

### 3. Negligible Background Data & Sleep-Aware Pausing
Tremor is designed to stay invisible on metered links and mobile hotspots:

| Mode / Cadence | Packet Payload | Wire Size (Round-Trip) | Approximate Usage |
| :--- | :--- | :--- | :--- |
| **ICMP** at `1.0s` *(default)* | 20 B echo | ~80 B (incl. IPv4 headers) | **~4.8 KB/min (~288 KB/hr)** |
| **ICMP** at `2.0s` | 20 B echo | ~80 B (incl. IPv4 headers) | **~2.4 KB/min (~144 KB/hr)** |
| **ICMP** at `0.5s` | 20 B echo | ~80 B (incl. IPv4 headers) | **~9.6 KB/min (~576 KB/hr)** |
| **Offline or Mac Asleep** | None | `0 B` | **0 B** (auto-suspended via `NWPathMonitor` & `NSWorkspace` sleep/wake hooks) |

### 4. `DATA SESSION` Tracker (`This Mac` + `Tremor only`)
- Reads active physical interface counters (`en*` Wi-Fi/Ethernet, `pdp_ip*` cellular) directly via `Darwin.getifaddrs` with 32-bit wraparound and reset protection—zero external tools spawned.
- Auto-scales units cleanly across **`B` → `KB` → `MB` → `GB` → `TB`**.
- Includes a live **`MM:SS` / `H:MM:SS`** session stopwatch with **Start / Stop / Reset** controls (freezing traffic while stopped and ignoring bytes transferred while paused).
- Displays a dedicated **`Tremor only`** line beneath a hairline divider showing the exact bytes Tremor itself used for pings and any manual speed tests.

### 5. Sustained Download & Upload Speed Test
- Click **Speed Test** to run an on-demand ~8-second benchmark (**4s** multi-stream download + **4s** multi-stream upload) with a live progress bar.
- Uses `ThroughputWindow` to exclude the initial `0.6s` TCP slow-start / TLS handshake warmup ramp so readouts reflect true steady-state average Mbps. Never runs automatically in the background.

### 6. Opt-In Per-SSID Home Wi-Fi Room Heat Map, Evolving Wi-Fi Score & 14-Day Baselines
Click **Room Map** in the popover footer (or press `⌘M` from the menu) to track Wi-Fi quality across rooms in your home and build an evolving network score over time:
- **Strictly Opt-In Per SSID**: Every detected or saved network starts with **Track Wi-Fi** unchecked (`false`) so mobile hotspots and travel Wi-Fi never pollute your home baselines or rating.
- **Room Heat Tiles, Multiple Spots & Ubiquitous Switcher**: In **Rooms** mode, tap 1-click quick-add chips (*Living Room*, *Office*, *Bedroom*, *Kitchen*, *Router*), add multiple spots inside the same room (`+ Spot`, e.g., *Living Room · Couch* vs *Living Room · Desk*), or switch rooms in 1 click directly from the menu bar popover's compact room pill. Switch to **Floor Map** anytime if you want to drag pins spatially.
- **Automatic 2-Minute Sampling & Mesh Pod (`BSSID`) Recognition**: Once opted in, Tremor automatically logs a sample every **2 minutes** (plus on wake from sleep and after Speed Tests) with a live `Auto · sampled Xs ago` status, and automatically switches rooms when your Mac roams to a different mesh node `BSSID` unique to that room.
- **Time-Maturing Wi-Fi Score (`0–100`, `A+`–`F`)**: Click the Wi-Fi Score card to expand its 4-pillar breakdown — **Coverage (30%)**, **Stability (30%)** from passive hourly health buckets, **Signal (20%)**, and **Speed/RTT (20%)** — while tracking confidence progression (**New** → **Learning** → **Reliable** → **Established**), **Improving / Steady / Declining** 48h trends, and your strongest/weakest room.
- **14-Day Rolling Baselines & Anomaly Alerts**: Stores up to 14 days of history per room locally in `~/Library/Application Support/Tremor/wifi-heatmap.json`. Once a room reaches 6+ samples, Tremor alerts you (`Unusual drop in <Room>`) if signal or speed regresses sharply compared to that room's 14-day median.
- **Guided 3-Step Onboarding & Privacy**: First launch opens a lightweight 3-step **Welcome Guide** (re-openable anytime from **Settings → Guide** or **Right-Click → Welcome Guide…**) with expandable drill-down explanations covering drop prediction, ~120 KB/hr ping overhead, and macOS Location/SSID privacy. You can also add custom networks directly from the bottom of the Wi-Fi dropdown (**Add network manually…**).

### 7. Lightweight Auto-Updater & Quiet Self-Restart
- Checks GitHub Releases (`https://api.github.com/repos/splitwireml/tremor/releases/latest`) 30 seconds after launch and every **6 hours** using conditional `If-None-Match` (`ETag` / `304`) requests so unchanged checks transfer zero release payload.
- Downloads only from verified `https` GitHub hosts, verifies the `.zip` against its `.sha256` asset with `CryptoKit.SHA256`, unpacks with `ditto`, and verifies `CFBundleIdentifier == "com.tremor.network-seismograph"` plus `codesign --verify --deep --strict`.
- **Idle-Time Self-Replace**: Stages verified updates and swaps + restarts `Tremor.app` automatically (with automatic rollback on failure) only when the popover/Room Map are closed, no Speed Test is running, and signal state is calm. Toggle **Auto-Update** or click **Check Updates** in **Settings** anytime.

---

## Controls & Shortcuts

- **Left-click menu bar item**: Open/close live seismograph popover (hover over the chart to inspect past samples and `Δ ms`).
- **Right-click menu bar item**: Quick context menu (`Pause Monitoring`, `Simulate Tunnel Drop`, `Run Speed Test`, `Start/Stop/Reset Data Session`, `Open Room Heat Map...` `⌘M`, `Check for Updates...`, `Settings...` `⌘,`, `Quit Tremor` `⌘Q`).
- **Settings Drawer**: Target presets (`1.1.1.1`, `8.8.8.8`, `9.9.9.9`, or custom `host[:port]`), Probe mode (`Auto`, `ICMP`, `TCP`), Cadence (`0.5s`, `1.0s`, `2.0s`), Sensitivity (`Sensitive`, `Balanced`, `Relaxed`), Menu Bar style, Alert channel, Sound, Launch at Login (`SMAppService.mainApp`), Auto-Update, and **Test Alert**.

---

## Project Architecture

Pure native macOS app built in Swift, AppKit, and CoreGraphics (`LSUIElement` accessory app — zero Dock icon, zero Electron/WebView runtime, universal `arm64 + x86_64` binary).

```text
├── Assets/
│   ├── TremorIcon.svg                 # Scalable 24x24 menu bar template mark
│   └── TremorAppIcon.svg              # 512x512 app icon artwork
├── Sources/
│   ├── TremorCore/                    # Zero-UI Swift package library
│   │   ├── RingBuffer.swift           # Fixed-capacity O(1) history buffer
│   │   ├── Models.swift               # Settings, alerts, probe/speed models
│   │   ├── ICMPPacket.swift           # 20-byte ICMP echo encoder/decoder + IPv4 strip
│   │   ├── NetworkProber.swift        # Non-privileged ICMP + TCP socket prober
│   │   ├── SeismographAnalyzer.swift  # Baseline Δ, slope, jitter, loss predictor
│   │   ├── SpeedTester.swift          # 8s multi-stream DL/UL + warmup exclusion
│   │   ├── DataUsageTracker.swift     # getifaddrs byte counter & self-usage tracker
│   │   ├── WiFiHeatMap.swift          # Per-SSID opt-in store, health buckets & 14d anomaly engine
│   │   ├── WiFiRating.swift           # Evolving 0-100 Wi-Fi Score, letter grades & trend engine
│   │   ├── UpdateChecker.swift        # GitHub ETag polling + CryptoKit SHA-256 + codesign
│   │   └── TunnelSimulator.swift      # 20-tick underground transit simulation
│   └── TremorApp/                     # Native AppKit + CoreGraphics menu bar app
│       ├── AppDelegate.swift
│       ├── MonitorController.swift
│       ├── PopoverViewController.swift
│       ├── SeismographView.swift
│       ├── RiskMeterView.swift
│       ├── VectorIcons.swift
│       ├── HUDToastController.swift
│       ├── NotificationManager.swift
│       ├── WiFiMonitor.swift
│       ├── HeatMapWindowController.swift
│       ├── OnboardingWindowController.swift
│       ├── AppUpdater.swift
│       └── main.swift
├── Tests/TremorCoreTests/             # Swift Testing suite (8 suites, 51 tests)
├── scripts/
│   ├── build-app.sh                   # Release build, Info.plist, iconset, codesign
│   ├── generate-icons.swift           # Renders AppIcon.icns via CoreGraphics + iconutil
│   ├── install-local.sh               # Builds and copies to /Applications/Tremor.app
│   └── package-release.sh             # Builds universal/arch zip + prints SHA-256
├── Casks/tremor.rb                    # Homebrew Cask template
└── .github/workflows/                 # Split CI, draft release, and manual tap publish
```

---

## Development & Testing

Run the full Swift Testing suite:

```bash
swift test
```

*(If running on Command Line Tools without full Xcode and incremental macro resolution needs the testing plugin path explicitly, run: `swift test -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing`.)*

Build a universal (`arm64` + `x86_64`) release archive locally:

```bash
./scripts/package-release.sh --universal
```

*(Optionally set `CODESIGN_IDENTITY="Developer ID Application: ..."` along with `NOTARYTOOL_PROFILE` or `APPLE_ID` / `APPLE_TEAM_ID` / `APPLE_APP_SPECIFIC_PASSWORD` to sign with Hardened Runtime, notarize via `xcrun notarytool`, and staple automatically.)*

---

## Release & Homebrew Workflow

CI/CD is intentionally split across three workflows in `.github/workflows/` so nothing reaches Homebrew automatically before visual inspection:

1. [`ci.yml`](.github/workflows/ci.yml): Runs `swift test`, validates SVG XML + Cask syntax, and builds/verifies `Tremor.app` on every push and PR to `main`.
2. [`release.yml`](.github/workflows/release.yml): Triggered manually or by pushing a `v*` tag; builds `Tremor-X.Y.Z-macos.zip` + `.sha256` and uploads a **draft** GitHub Release for inspection.
3. [`homebrew-publish.yml`](.github/workflows/homebrew-publish.yml): Triggered **only via manual `workflow_dispatch`** once a release has been tested, updating `Casks/tremor.rb` in the target Homebrew tap (`splitwireml/homebrew-tap`).
