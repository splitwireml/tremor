# Tremor

An ultra-lightweight native macOS menu bar network seismograph that detects latency spikes, rising RTT slopes, jitter bursts, and early packet loss — alerting you **before** your connection drops (for example, right as a metro train enters an underground tunnel segment).

## Highlights

- **Menu-Bar-Only (`LSUIElement`)**: Lives quietly in your macOS top bar with no Dock icon and a native Swift + AppKit + CoreGraphics footprint (~12–22 MB RSS, <0.2% CPU).
- **Zero Subprocess Overhead**: Probes directly over non-privileged Darwin `SOCK_DGRAM` `IPPROTO_ICMP` sockets with automatic TCP port-443 handshake fallback (when a captive or restricted Wi-Fi network blocks ICMP).
- **Predictive Drop Seismograph**: Computes rolling past baseline, current-vs-baseline delta (`Δ`), linear latency slope, RFC 3550 jitter, and sliding packet loss inside a fixed-capacity 120-sample ring buffer.
- **Single-Channel Early Warnings**: Non-activating frosted HUD toast (`Tremor HUD`) or macOS Notification Center (`macOS Banner`) with cooldown gating so duplicate alerts never fire together.
- **On-Demand Speed Test & Tunnel Simulator**: Click **Speed Test** for an 8-second steady-state download & upload benchmark (warm-up excluded, never runs in the background), or click **Simulate Tunnel** to preview the underground drop-warning workflow anytime.
- **Opt-In Per-SSID Home Wi-Fi Heat Map**: Click **Room Map** to map rooms per opted-in Wi-Fi SSID (OFF by default so mobile hotspots are excluded), sample RSSI/latency/speed, and receive anomaly alerts against a rolling 14-day room baseline.
- **Lightweight Auto-Updater**: Checks GitHub Releases via conditional `ETag`/`304` requests, verifies SHA-256 + code signature, and quietly swaps & restarts `Tremor.app` when idle (can be toggled or checked manually in **Settings**).
- **Negligible Background Data Footprint**: Sends tiny 20-byte ICMP echo payloads (~80 B IP-layer round-trip = ~288 KB/hour at 1s cadence), automatically suspends probes when offline or during Mac sleep, and displays **Tremor only** consumption separately inside the **DATA SESSION** card.
- **Session Data Usage Tracker**: Tracks active interface consumption (`B` → `KB` → `MB` → `GB` auto-scaling) alongside Tremor's own ping & speed-test bytes with **Start / Stop / Reset** session timer controls.
- **Scalable Vector Iconography**: Custom SVG mark (`Assets/TremorIcon.svg`) and CoreGraphics live sparkline rendered crisply across Retina and light/dark menu bars.

## Build & Run Locally

Requirements: macOS 13 (Ventura) or newer and Apple Swift toolchain / Command Line Tools.

```bash
# Run unit tests
swift test

# Build signed Tremor.app into dist/Tremor.app
./scripts/build-app.sh

# Launch menu bar widget
open dist/Tremor.app
```

To copy into `/Applications/Tremor.app`:

```bash
./scripts/install-local.sh
```

## Homebrew Packaging & Distribution (Held Until Verified)

Tremor includes a draft Homebrew Cask template in `Casks/tremor.rb` and release script `scripts/package-release.sh`. Automated Homebrew tap publishing is **disabled** until you test and visually inspect a release build:

1. Build a universal (`arm64` + `x86_64`) release archive and print its SHA-256:

   ```bash
   ./scripts/package-release.sh --universal
   ```

   *(Optional: set `CODESIGN_IDENTITY="Developer ID Application: ..."` and notarize with `xcrun notarytool` before zipping for Gatekeeper-smooth installs on other Macs.)*

2. Tagging `vX.Y.Z` (or running the **Release Build** workflow) creates a **draft** GitHub Release with `Tremor-X.Y.Z-macos.zip` attached so you can download and inspect it first.
3. Once verified, publish the GitHub Release, update `sha256` inside `Casks/tremor.rb`, and either run the manual **Publish Homebrew Cask** workflow or push `Casks/tremor.rb` to `splitwireml/homebrew-tap`:

   ```bash
   brew tap splitwireml/tap
   brew install --cask tremor
   ```
