# Changelog — RetroRadio (iOS 6.1.3 / armv7)

## v1.0.0 (2026-12-25) — M4 Final Release
- Full `CFBundleIconFiles` + `CFBundleIconFile` metadata with 4× supersampled walnut/brass/amber-dial skeuomorphic app icons (`Icon.png` 57×57, `Icon@2x.png` 114×114, `Icon-Small.png` 29×29, `Icon-Small@2x.png` 58×58), full-bleed opaque RGB without `UIPrerenderedIcon` so iOS 6 SpringBoard applies its native rounded gloss mask.
- Data-partition install layout (`/var/mobile/LegacyApps/RetroRadio.app` + `/Applications/RetroRadio.app` symlink) keeping `/` partition usage delta at `0 KB` (only 4 KB symlink).
- Clean Release build physically strips `RRAutotestRunner` when `ENABLE_AUTOTEST=0`.
- Full `suite=all` regression (49 assertions, 0 failures) + 10-minute continuous live playback stability verification on iPhone 4s (iOS 6.1.3).

## v0.4.0 (2026-12-25) — M3 Skeuomorphic UI & Soak Test
- Classic iOS 6 native skeuomorphic 4-tab UI (`发现` / `收藏` / `搜索` / `设置`) + floating 46pt `RRMiniPlayerBar` + full-screen `RRNowPlayingViewController` with vintage walnut/amber dial artwork, glowing LED signal status, ICY `StreamTitle`, sleep timer countdown, stream info dialog, and native `MPVolumeView`.
- `RRTheme` pre-baked `CGContext` bitmaps (glossy black nav bar, metallic tab bar, pinstripe grouped settings background, circular brushed transport buttons, genre-colored rounded station badges) — zero offscreen rendering in list cells.
- `RRImageCache` with 6 MB `NSCache` bitmap-costed memory pool, disk cache, and directory recreation after clear.
- 6-screen `@2x` PNG screenshot verification and 20-switch soak test (`avg=8.35ms`, peak `20.24 MB`).

## v0.3.0 (2026-12-25) — M2 Modern TLS, API & Persistence
- Statically linked `LegacyNetworkKit` (OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2) with embedded `ca-bundle.crt` and isolated control/media `LNKClient` threads.
- Upgraded `RRStreamRelay` with HTTPS upstream audio streams and HTTPS HLS (`.m3u8`) playlist rewriting proxy (64-entry sliding window).
- Added `RRRadioBrowserAPI` (multi-node failover `de1`/`nl1`/`at1`/`all`, top/CN/tag/search/click reporting), `RRStationStore` (favorites, recents, custom stations, URL dedupe, plist persistence), and `RRPreferences`.

## v0.2.0 (2026-12-25) — M1 HTTP/ICY Relay & Audio Engine
- Implemented `RRStreamRelay` loopback HTTP proxy (`127.0.0.1:<random>`) supporting `ICY 200 OK`, `HTTP/1.0`, `HTTP/1.1`, redirects, and byte-exact `icy-metaint` metadata stripping.
- Implemented `RRAudioEngine` with single-`AVPlayer` reuse, explicit KVO attach tracking, generation guards, 3-step auto-reconnect, `AVAudioSessionCategoryPlayback`, interruption/route handling, `MPNowPlayingInfoCenter`, remote control events, and sleep timer.
- Added `RRM3UParser` (`.m3u`, `.pls`, HLS detection) and verified `Resources/seed_stations.json`.

## v0.1.0 (2026-12-25) — M0 Skeleton & Smoke Gate
- Established Theos project with all 4 mandatory iOS 6 build gates (`armv7`, `6.1:6.0`, `-Hsha1 -S`, `gzip` via `deb_pack.sh`), LF scripts, `verify.sh`, `deploy.sh`, `dev.sh`, `run_autotest.sh`, `RRLogger`, and `RRAutotestRunner`.
