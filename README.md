# TubeBar

A tiny, fast macOS menu bar app for keeping an eye on the stats of any number of YouTube channels — yours or anyone else's.

No Electron, no accounts, no tracking. One ~1 MB native binary, your own YouTube API key, and stats that refresh hourly in the background (toggleable) or whenever you click **Refresh** — with the change since the last refresh shown right next to every number.

![Platform](https://img.shields.io/badge/platform-macOS%2013%2B-blue)
![Swift](https://img.shields.io/badge/Swift-5.9-orange)
![License](https://img.shields.io/badge/license-MIT-green)

## Features

- **Multi-channel** — add any channel by `@handle`, URL, channel ID, or name.
- **At-a-glance stats** — every channel shows subscribers, total videos, and total views right in the menu, each with a color-coded delta (+green / −red) since your last refresh.
- **Growth windows** — each channel's submenu shows its subscriber and view change over the last **1, 3, and 7 days**.
- **Per-video stats** — hover a channel to see its latest 20 uploads (videos *and* Shorts) with views, likes, comments, and age — plus the change in each since the last refresh. Videos are lazy-loaded only when you open the submenu.
- **Load more** — paginate further back in 20-video pages.
- **Sortable** — sort the video list by date, views, likes, or comments.
- **Hourly auto-refresh (toggleable)** — a background refresh keeps trends current (~1 quota unit each), and you can switch it off from the menu and refresh on demand with ⌘R.
- **Your key, your data** — bring your own YouTube Data API key. It's stored locally and only ever sent to `googleapis.com`. Channels are stored locally too.
- **Native & compact** — pure AppKit, menu-bar-only (no Dock icon), zero dependencies.

```
▶  (menu bar)
├── MKBHD
│   19.5M subs · 1.7K videos · 4.6B views (+1.2M)
│   ├── Open Channel in Browser
│   ├── ───────────────
│   ├── Growth
│   │   1d   +3.4K subs · +1.2M views
│   │   3d   +9.1K subs · +3.4M views
│   │   7d   +20K subs · +8.9M views
│   ├── ───────────────
│   ├── Sort Videos By ▸  (Date ✓ / Views / Likes / Comments)
│   ├── ───────────────
│   ├── The iPhone 17 Review
│   │   3.1M views (+24K) · 142K likes (+1.1K) · 8.4K comments · 2d ago
│   ├── …18 more…
│   ├── Load 20 More…
│   └── Remove Channel
├── ───────────────
├── Add Channel…        ⌘N
├── Refresh Stats       ⌘R
├── Auto-Refresh Hourly ✓
├── Set API Key…
└── Quit                ⌘Q
```

## Install

### Download

Grab the latest `TubeBar-x.y.z.dmg` from [Releases](https://github.com/VladislavKorzh/TubeBar/releases), open it, and drag **TubeBar** to **Applications**.

Releases from **v1.1.0** onward are Developer ID signed and notarized by Apple — they open like any other app. (The old v1.0.0 build was ad-hoc signed; if you use it, clear the quarantine flag first: `xattr -cr /Applications/TubeBar.app`.)

If you'd rather not trust a pre-built binary, build it yourself — it's one command:

### Build from source

Requires Xcode 15+ or the Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/VladislavKorzh/TubeBar.git
cd TubeBar
./Scripts/build-app.sh
open dist/TubeBar.app          # or move it to /Applications first
```

Locally built apps have no quarantine flag, so they open without the `xattr` step.

For development you can just run it directly:

```bash
swift run
```

### Start at login

System Settings → General → Login Items → **+** → select `TubeBar.app`.

## Getting a YouTube API key

TubeBar uses the official [YouTube Data API v3](https://developers.google.com/youtube/v3). A free key gives you **10,000 quota units per day** — far more than this app can realistically use.

1. Go to the [Google Cloud Console](https://console.cloud.google.com/) and create (or pick) a project.
2. Open [YouTube Data API v3](https://console.cloud.google.com/apis/library/youtube.googleapis.com) and click **Enable**.
3. Go to **APIs & Services → Credentials → Create Credentials → API key**.
4. (Recommended) Click the key → **API restrictions** → restrict it to *YouTube Data API v3*.
5. Copy the key, click the TubeBar menu bar icon → **Set API Key…**, and paste it.

### Quota usage

| Action | Quota cost |
|---|---|
| Refresh stats (up to 50 channels) | 1 unit |
| Hourly auto-refresh, if enabled | 1 unit × ~24/day |
| Open a channel's video list (20 videos) | 2 units |
| Load 20 more videos | 2 units |
| Add a channel by handle/URL/ID | 1 unit |
| Add a channel by free-text name (search fallback) | ~101 units |

Even with hourly auto-refresh left on, plus browsing your channels' videos a few times a day, you'll use well under 5% of the free daily quota.

## Usage notes

- **Adding channels** accepts any of: `@mkbhd`, `https://youtube.com/@mkbhd`, `https://youtube.com/channel/UCBJycsmduvYEL83R_U4JriQ`, a raw `UC…` ID, or just a name (name lookup falls back to search, which costs more quota).
- **Lazy loading**: a channel's videos are fetched the first time you open its submenu and cached until the next refresh (manual or automatic).
- **Deltas** next to each stat show the change since the *previous* refresh. Subscriber counts are rounded by YouTube (see below), so short-interval subscriber deltas may read `±0` while view deltas are exact.
- **Growth windows** (1/3/7 days) fill in as snapshots accumulate across refreshes — leave **Auto-Refresh Hourly** on, or refresh across several days, to populate them. Until enough history exists a window shows `—`.
- **Auto-Refresh Hourly** can be toggled from the menu; the checkmark shows whether it's on. Snapshot history persists locally between launches.
- Clicking a video or **Open Channel in Browser** opens it on youtube.com.
- Subscriber counts are the public (rounded) values YouTube exposes; channels that hide their subscriber count show `0`.

## Privacy

- Your API key and channel list live in local `UserDefaults` (`defaults read com.velzie.TubeBar` / the `TubeBar` domain when run via `swift run`).
- The app makes network requests exclusively to `https://www.googleapis.com/youtube/v3/*`.
- No analytics, no telemetry, no third-party services.

## Project layout

```
Sources/TubeBar/
├── main.swift                  # app bootstrap (accessory activation policy)
├── StatusMenuController.swift  # menu bar UI, lazy loading, sorting, dialogs
├── YouTubeAPI.swift            # minimal YouTube Data API v3 client
├── Models.swift                # Channel, Video, snapshots, VideoSort
├── Store.swift                 # UserDefaults persistence (channels + stat history)
└── Formatters.swift            # compact counts, relative time
Assets/                         # app icon (icon-raw.png → AppIcon.icns)
Scripts/build-app.sh            # builds dist/TubeBar.app (signs if possible)
Scripts/make-dmg.sh             # builds + signs + notarizes the DMG
Scripts/make-icon.sh            # regenerates AppIcon.icns from icon-raw.png
```

Releases are automated: pushing a `v*` tag builds the DMG on GitHub Actions and publishes it as a GitHub release.

## Signing releases (maintainers)

Both build scripts auto-detect a **Developer ID Application** identity in the keychain and use it with hardened runtime; without one they fall back to ad-hoc signing, so contributors need no Apple Developer account.

**Local signed + notarized build** — install your Developer ID Application certificate, store notary credentials once, then build:

```bash
xcrun notarytool store-credentials tubebar \
  --apple-id you@example.com --team-id YOURTEAMID   # asks for an app-specific password
NOTARY_KEYCHAIN_PROFILE=tubebar ./Scripts/make-dmg.sh
```

**CI (release workflow)** — add these repository secrets (Settings → Secrets and variables → Actions); if they're absent the workflow still works and ships an ad-hoc build:

| Secret | Value |
|---|---|
| `MACOS_CERT_P12` | Developer ID Application certificate exported as `.p12`, base64-encoded (`base64 -i cert.p12 \| pbcopy`) |
| `MACOS_CERT_PASSWORD` | password chosen when exporting the `.p12` |
| `NOTARY_APPLE_ID` | your Apple ID email |
| `NOTARY_PASSWORD` | an [app-specific password](https://account.apple.com/account/manage) (not your Apple ID password) |
| `NOTARY_TEAM_ID` | 10-character team ID from the developer portal |

## Contributing

Issues and PRs are welcome. The codebase is intentionally small (~700 lines of Swift, zero dependencies) — please keep it that way:

```bash
swift build          # compile
swift run            # run from the terminal
./Scripts/build-app.sh   # produce the .app bundle
```

## License

[MIT](LICENSE)
