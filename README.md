<p align="center">
  <img src="assets/phoenix-pic/phoenix-player-logo.png" alt="Phoenix Player logo" width="150">
</p>

<h1 align="center">Phoenix Player</h1>

<p align="center">
  <strong>Your music. Your way.</strong><br>
  A fast, private desktop music player for Windows — your library never leaves your PC.
</p>

<p align="center">
  <strong>English</strong> | <a href="README-fa.md">فارسی</a>
</p>

<p align="center">
  <a href="https://github.com/mmdphoenixa/phoenix-player/releases/latest"><img src="https://img.shields.io/github/v/release/mmdphoenixa/phoenix-player?style=for-the-badge&color=7C3AED" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue?style=for-the-badge" alt="MIT License"></a>
  <img src="https://img.shields.io/badge/Flutter-3.47-02569B?style=for-the-badge&logo=flutter" alt="Flutter">
  <img src="https://img.shields.io/badge/Platform-Windows%2010%2F11-0078D6?style=for-the-badge&logo=windows" alt="Windows 10/11">
  <a href="https://github.com/mmdphoenixa/phoenix-player/actions/workflows/flutter.yml"><img src="https://img.shields.io/github/actions/workflow/status/mmdphoenixa/phoenix-player/flutter.yml?style=for-the-badge&label=CI" alt="CI status"></a>
</p>

<p align="center">
  <a href="#-download">Download</a> ·
  <a href="#-screenshots">Screenshots</a> ·
  <a href="#-features">Features</a> ·
  <a href="#-keyboard-shortcuts">Shortcuts</a> ·
  <a href="#-build-from-source">Build from source</a> ·
  <a href="#-project-structure">Structure</a>
</p>

---

## 📸 Screenshots

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/home.png" alt="Home screen with Daily Mix"></td>
    <td width="50%"><img src="docs/screenshots/music.png" alt="Music library"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>Home</b> — Daily Mix, Recently played, Recently added</sub></td>
    <td align="center"><sub><b>Music</b> — Songs / Albums / Artists / Folders with lazy virtualized lists</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/settings.png" alt="Settings"></td>
    <td width="50%"><img src="docs/screenshots/mini-mode.png" alt="Mini mode player"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>Settings</b> — themes, player background, Switch Player engine, sleep timer</sub></td>
    <td align="center"><sub><b>Mini mode</b> — the compact always-on-top player</sub></td>
  </tr>
</table>

---

## ⬇️ Download

**[⬇️ Download Phoenix Player 1.3.0 from Releases](https://github.com/mmdphoenixa/phoenix-player/releases/latest)**

| File | What it is |
|---|---|
| `PhoenixPlayer-Setup-1.3.0.exe` | **Installer** — installs to your user profile, Start-menu + optional desktop shortcuts, proper uninstaller. Recommended for most people. |
| `PhoenixPlayer-Portable.zip` | **Portable** — unzip anywhere and run `PhoenixPlayer.exe`. No installation, nothing written outside its folder (except settings). |

> Windows 10/11 (64-bit) required. No account, no network, no telemetry.
> Because the app is not code-signed yet, Windows SmartScreen may show a
> “publisher unknown” prompt — choose **More info → Run anyway**.
>
> **Updating:** in the app, go to **Settings → About → Check for updates**.
> It downloads the newest Setup from GitHub Releases and runs the installer
> wizard over your current install — playlists, favorites and history are
> preserved.

---

## 🆕 What's new in 1.3.0

- **Online lyrics now come from [LRCLIB](https://lrclib.net)** — the Search online dialog queries the LRCLIB database by title, artist and album (empty fields are omitted) and installs synced lyrics next to your audio file with one click, replacing the small community GitHub repository. Results show 10 at a time with a **Show more** button for the next batch.
- **Mini-mode lyric box** — in the compact mini player, the current synced lyric line now shows in a full-width box under the progress bar (plain lyrics keep showing the artist there; the bottom playback bar is unchanged).
- **Faster, smoother full player** — lyric rows are cached and scrolled by index (no more per-line keys or overlapping scroll animations), lyric highlights follow the music with ≤200ms latency instead of up to ~500ms, the ambient background no longer repaints on every animation frame, and the window can now be dragged by the full player's top bar. Typing in search/edit fields no longer fires single-key shortcuts (T/E/M/… just type).
- **Performance mode** (Settings) simplifies full-player effects for slower PCs: flat background, no neighboring covers, no marquee scrolling, instant lyric transitions.
- **Artwork cache safety** — evicted cover pictures are disposed only after older frames have moved on, and decoded cover memory is capped.

---

## 🆕 What's new in 1.2.1

- **Correct track durations everywhere** — files saved with the wrong extension (e.g. M4A audio named `.mp3`) and VBR MP3s without Xing headers now show their real length in lists and on the timeline, and playback always ends where the timeline says it should.
- **Faster library load** — tag parsing now runs in parallel worker isolates, and the splash screen stays up until the first scan finishes instead of revealing an empty, still-scanning library.
- **Smoother window resizing** from every edge and corner: content follows the drag live, with no more clipping mid-drag or hangs on consecutive drags.
- **Splash screen cleaned up** — the stray yellow underlines under the logo text are gone.
- **Developer links** — GitHub, Telegram and Instagram tiles in Settings → About.

---

## ✨ Features

### 🎵 Library — yours, on your PC
- Scan your own folders (MP3, FLAC, WAV, OGG, M4A, AAC, Opus…) — tags, durations and cover art are read **locally**; nothing is uploaded.
- Rescans are incremental (path + size + mtime), with a persistent on-disk metadata cache, so restarts and folder-watcher refreshes are fast. Tag parsing runs in parallel worker isolates and never blocks the UI.
- Albums, Artists and Folders open a detail view (Play all / Shuffle / track list) instead of playing instantly; hover buttons still play directly.
- **Every section remembers its own sort order** — Songs, Albums, Artists and Folders tabs, each detail view, the playlists page and playlist details each keep their last-used sorting across restarts.

### ▶️ Playback
- Play/pause, next/previous (deterministic in shuffle order — Previous always returns to the song you actually heard), repeat off/all/one, seek, volume + mute.
- **Switch Player engine** (Settings → Switch player):
  - **Legacy** — single player, the classic behavior.
  - **Gapless** — the next track is preloaded into a second player and swapped in with no gap.
  - **Crossfade** — tracks fade into each other over 1–12 seconds.
- **System media keys** — `Fn+F7` play/pause, `Fn+F8` next, `Fn+F9` previous (plus dedicated media keys) while the app window is focused.
- **Resume playback** — reopening the app restores your last queue, track and exact position (paused, ready to press play). The Recently played shelf/panel remembers your last 20 tracks across restarts.
- Long track titles **marquee-scroll** in the full and mini players instead of truncating.
- Synced **lyrics**: `.lrc` sidecars next to your audio files, smooth highlight + auto-scroll, tap a line to seek. The built-in editor supports paste, importing an `.lrc` file, inserting a timestamp at the current playback position, and deleting lyrics. You can also search the [LRCLIB](https://lrclib.net) lyrics database from the lyrics panel (by title, artist and album) and install a match with one click — results are paged 10 at a time with a **Show more** button. In the compact mini player, the current synced line shows in a full-width box under the progress bar.
- **Sleep timer**: pause after 5–60 minutes (with a volume fade-out in the last 5 seconds) or at the end of the current track.

### 📋 Playlists
- Smart mixes that build themselves: **Daily Mix** (a fresh deterministic shuffle every day), Recently played, Most played, Favorites.
- Your own playlists: create them, add songs from any song's “Add to playlist” menu or the Add-songs picker, remove songs inline — **all persisted on this device** across restarts.

### 🔍 Search
- Debounced live search over songs, albums, artists and playlists with a cached index; recent searches are remembered and clearable.

### 🎨 Appearance
- Dark/light themes with six accent palettes (including Black). In dark mode the sidebar and title bar follow the accent color.
- **Player background**: ambient gradient from the cover, a preset gradient, or a flat solid colour.
- **Mini mode**: a compact always-on-top player (`Esc` to expand) — toggle it from the title-bar button, the bottom bar, or `Esc`.

### ⚡ Performance
- Lazy virtualized lists (only visible rows are built), cached artwork decoding, no ripple/animation overhead in lists, and inactive pages are not built at all.
- Smooth mouse-wheel/trackpad scrolling everywhere via [silky_scroll](https://pub.dev/packages/silky_scroll).
- **Performance mode** (Settings) reduces full-player effects — flat background, no neighboring covers, no marquee scrolling, instant lyric transitions — for smoother playback on low-end PCs.
- Shutdown is clean and fast (~0.5s); crashes are logged to `%TEMP%\phoenix_player\crash.log` (the app never auto-restarts or spawns helper processes).
- The window is completely frameless (edge-to-edge content, square corners) with smooth resizing from every edge/corner — and it remembers its last size, position and maximized state.
- Scrollbars on every list are always visible and draggable.

### 🎛️ Equalizer — honest note
Six bands, bass, presets, bass boost and virtualiser are fully editable and persisted. The Windows audio engine in Flutter (`just_audio`) does not expose EQ processing yet, so settings are saved for when engine support lands — the UI says so rather than pretending otherwise.

---

## ⌨️ Keyboard shortcuts

| Key | Action |
|---|---|
| `Fn+F7` / Media Play-Pause | Play / pause |
| `Fn+F8` / Media Next | Next track |
| `Fn+F9` / Media Previous | Previous track |
| `Space` | Play / pause |
| `Ctrl+F` | Search |
| `Ctrl+1…4` | Go to Home / Music / Playlists / Settings |
| `←` / `→` | Seek ∓5s |
| `↑` / `↓` | Volume ± |
| `M` | Mute toggle |
| `L` | Like current song |
| `S` | Shuffle toggle |
| `R` | Cycle repeat mode |
| `T` | Toggle light/dark theme |
| `E` | Equalizer |
| `P` / `Q` | Open player (Lyrics / Queue tab) |
| `Esc` | Close search/player · exit mini mode |

---

## 🔨 Build from source

Requirements: [Flutter](https://docs.flutter.dev/get-started/install) (stable), Windows 10/11 with Visual Studio 2022/2026 C++ desktop workload.

```powershell
git clone https://github.com/mmdphoenixa/phoenix-player.git
cd phoenix-player
flutter pub get
flutter analyze
flutter test -j 1   # serialized: deterministic locally and in CI
flutter build windows --release
```

The release output lands in `build\windows\x64\runner\Release\` (`PhoenixPlayer.exe` + DLLs + `data\`).

**Installer:** with [Inno Setup 6](https://jrsoftware.org/isdl.php) installed, compile `installer\PhoenixPlayer.iss`:

```powershell
& "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" installer\PhoenixPlayer.iss
# -> dist\PhoenixPlayer-Setup-1.3.0.exe
```

CI (`.github/workflows/flutter.yml`) runs `flutter analyze` + `flutter test` on every push and pull request.

---

## 🗂️ Project structure

```
lib/
├── data/          Song/Album/Artist/Playlist models + generated cover palettes
├── platform/      window_manager integration (Windows / stub)
├── screens/       Home · Music · Playlists · Settings · Full player · Search
├── services/      audio engine · library scanner · lyrics · settings · crash log
├── state/         PhoenixController — library, queue, playback, EQ, sleep timer
├── theme/         palettes, accent themes, background gradient presets
└── widgets/       artwork cache & painter · mini/compact players · song rows · brand glyphs
test/              widget, layout, lyrics, crash-handler, media-key & perf tests
installer/         Inno Setup script for the official installer
assets/phoenix-pic/ app icon + brand logo
```

## 🧪 Testing & performance

```powershell
flutter test -j 1       # full suite, serialized (unit + widget + layout + perf benchmarks)
```

The perf benchmark (`test/perf_benchmark_test.dart`) measures first-frame and scroll costs against a synthetic 4,000-song library, so regressions show up in CI rather than in reviews.

## 📜 License

MIT — see [LICENSE](LICENSE). The Phoenix logo artwork in `assets/phoenix-pic/` is part of this project.

---

<p align="center"><sub>Built with Flutter · Your music stays on your PC · Phoenix Player © 2026</sub></p>
