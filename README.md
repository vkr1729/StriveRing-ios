# StriveRing

StriveRing is a private, native offline-first iOS 27 application for Kedar. It turns the reality of the 24-hour day (1,440 minutes) into an honest **Daily Alignment Score (0–100)** and a **Clear Glass Segmented Rhythm Ring**.

It is designed for unyielding personal accountability: locking in 8 hours of deep focus with a mandatory 6-hour minimum gate, reviving 5–6 weekly workouts with full credit for 40-minute sessions, safeguarding uninterrupted evening presence with his growing son, and catching mindless social media drift before it consumes the day.

## What is implemented

- **100% Native SwiftUI, offline JSON store**: Zero npm/JavaScript dependencies, instant 120Hz micro-interactions, and native Clear Glass materials. Sessions live in one JSON file in the app's Application Support folder (`SessionStore`), with JSON export/import for backups.
- **Clear Glass Segmented Rhythm Ring**: 4 concentric progress tracks (Sleep, Focus Work, Workout, Family Time) with tabular `.monospacedDigit()` alignment score.
- **Focus Gate Accountability**: 8.0h daily weekday target with a mandatory **≥6.0h lock-in milestone** (+30 pts up to 6h, max 40 pts).
- **Workout Rebound (5–6x / Week)**: Flexible qualifying threshold (**≥ 35–40 mins**) awarding full **+20 points** and tracking weekly consistency (`Day X of 6`).
- **Sacred Family Presence**: 1.5–2.5h dedicated screen-free evening presence (dinner, play, bedtime). Expands to 4.0h on weekends.
- **Drift & Social Media Audit**: 30-minute free grace buffer (0 penalty); excess video/social scrolling deducts **-5 pts per 30m**; unlogged waking gaps > 5.0h trigger a gentle upkeep reminder.
- **Active Floating Stopwatch Dock**: Running session timer with zero clock drift across backgrounding, plus runaway session safeguards.
- **24-Hour Timeline & Weekly Trends**: Chronological daily stream, consistency streaks, focus compliance, and data export.
- **Local Linux builds**: `scripts/build-ipa.sh` runs the core tests and builds the IPA with **xtool** and the Xcode 27 SDK, then optionally signs it with DNS Guard. GitHub Actions only runs the simulator UI tests, on PRs or on demand.

## Build & Sideloading

Target: iOS 27+, iPhone only. Light-mode first.

### On Linux (primary)

Requires [xtool](https://github.com/xtool-org/xtool) with its Darwin SDK built from Xcode 27 (`xtool sdk install`) and the matching Swift 6.4.2 toolchain (default `~/.local/share/swift-6.4.2-RELEASE-ubuntu26.04`, override with `SWIFT_TOOLCHAIN_BIN`).

```bash
scripts/build-ipa.sh            # core tests + xtool release build → dist/StriveRing-unsigned.ipa
scripts/build-ipa.sh --sign     # …and sign with ~/DNS/tools/resign-ios.sh → dist/StriveRing-signed.ipa
```

The signed IPA embeds the provisioning profile, so it is gitignored. Install it from DNS Guard's **Apps** card, with `ideviceinstaller`, or import the unsigned IPA into **SideStore** / **LiveContainer**.

Core logic (scoring engine, live timer, JSON store) is the `StriveRingCore` module and its tests run natively on Linux:

```bash
STRIVERING_CORE_ONLY=1 swift test
```

### On macOS / CI

The repository also uses [XcodeGen](https://github.com/yonaskolb/XcodeGen) for Xcode 27 and the simulator UI tests (`.github/workflows/build-ios.yml`, PRs and manual runs only):

```bash
xcodegen generate
open StriveRing.xcodeproj
```

### Upgrading from 2.0.x (SwiftData builds)

2.1.0 stores sessions in a JSON file instead of SwiftData, because SwiftData's macros can't be built on Linux. To keep existing history, open the **old** app → Trends → Target Calibration & Settings → **Export Sessions JSON**, then save it to Files (or copy it). In 2.1.0, use **Import Sessions JSON File** (or **Paste**) on the same screen. Re-importing never duplicates sessions. The last SwiftData build is kept at `dist/archive/v2.0.2/`.

## Sources of truth

- `PROJECT.md` — project blueprint, scoring equations, and system architecture.
- `design-system/strivering/MASTER.md` — selected Clear Glass tokens and rules.
- `DESIGN_DECISION.md` — comparison of 5 visual directions and why Clear Glass Signature won.
- `UAT.md` — automated acceptance journeys on the newest iPhone simulator (iOS 27).
- `mockups/strivering-mockups.html` — interactive visual board with real-time day simulation scrubber.
