# Building MeloRoam

Use Xcode 26.3 and Swift 6.2 or later. Open `MeloRoam.xcodeproj`, choose a signing team, and run the MeloRoam scheme on an iPhone with iOS 26 or later.

Regenerate the project after adding Swift files or changing the version in `MeloRoam/Info.plist`:

```sh
swift Scripts/GenerateXcodeProject.swift
```

On macOS, `bash Scripts/BuildIPA.sh` builds and verifies an unsigned `dist/MeloRoam.ipa`.

Version requirements live in [version-requirements.md](version-requirements.md). Files under `docs/` are repository documentation only. The Xcode project copies the asset catalog, privacy manifest, app icon, `LICENSE`, and `Localizable.xcstrings` into the app; it does not copy `docs/`, so these files stay out of the IPA and App Store build.

On Linux, use xtool with a compatible iOS 27 SDK:

```sh
xtool dev build -c release --triple arm64-apple-ios26.0 --ipa
```

This writes `xtool/MeloRoam.ipa`. Linux uses `AppIcon.png`; Xcode uses the `MeloRoamIcon.icon` source. The bundle identifier is `app.hojun.meloroam`.

Run core tests and format checks:

```sh
swift test --package-path Core
swift format lint --strict --recursive MeloRoam MeloRoamWidget Core/Sources Core/Tests Scripts Package.swift Core/Package.swift
```

Device validation:

1. Import tagged MP3, M4A/ALAC, FLAC, WAV, and AIFF samples from Files, including one cloud provider and an audio file reported as generic data.
2. Check title/artist/album, artwork, album order, search, and filename fallback for untagged files.
3. Relaunch, enable airplane mode, and verify playback, seeking, queue, repeat/shuffle, background audio, and lock-screen controls.
4. Verify an unsupported or damaged file reports an import error while other selected files still import.
5. Share a track, then remove its imported copy; verify the source file remains unchanged.
6. Update a library imported by build 1 or 2 and verify missing embedded artwork, artist/album tags, and lyrics are recovered without reimporting.
7. Pull down on artist pages and verify the portrait stretches to cover the top edge without a black refresh gap. Check artist rows and pages for local album artwork or unified placeholder.
8. Open an audio file through Files → Share → MeloRoam and confirm it imports.
9. Start with an empty library and import two different HTTPS audio links, one per line. Tap **View in Library** and verify that **Songs** shows both tracks. Tap Back once and verify that the Library home appears. Repeat with a new single URL in the populated library.
10. Repeat the Songs and Back checks after Google Drive, Dropbox, Apple Music, and Wi-Fi imports. For partial successes, verify that retry remains available alongside the option to view added songs. For Files, shared files, and manually linked folders, use **View Songs** in the success alert. Confirm that background rescans stay silent.
11. Link a folder with `Song.flac` and `Song.lrc` in the same subfolder. Verify the player shows the LRC, then edit the LRC externally and rescan. Check that removing the LRC brings back the embedded lyrics and that a different folder's LRC is ignored.
12. In the lyrics menu, import an LRC with an offset, adjust timing and tap a line. Check the seek target, highlight and preview agree after relaunch. Switch tracks while the picker is open and verify the result never applies to another song. Import a plain TXT, then use **Restore embedded lyrics** and verify the original files are unchanged. For linked songs, re-enable **Match LRC in folder**.
13. Import Ogg Vorbis (`.ogg` and `.oga`) from Files, a linked folder, Wi-Fi and the share extension. Verify the codec, title, cover, lyrics, duration, seeking and equalizer. Switch tracks during preparation, then check Ogg Opus still plays. Confirm the original files are unchanged.

Vorbis uses the vendored [stb_vorbis decoder](https://github.com/nothings/stb/blob/21866938dc8288aec83f31bb02e655a0d3847cd7/stb_vorbis.c). The player prepares a temporary 16-bit PCM file for AVPlayer. Stereo at 44.1 kHz requires about 10 MiB per minute. Gapless playback can prepare one adjacent Vorbis track. The test bundle includes a generated 440 Hz tone.

Core tests cover FLAC comments, legacy library upgrades, LRC timestamps/offsets, grouping, disc/track ordering, persistence, search, deletion, queue behavior, playback timing, now-playing publication, player dismissal, entitlement policy, and recently played history. UI, file provider, metadata extraction, and audio output checks require a device.

The **Build iOS IPA** GitHub Actions workflow also builds and launches MeloRoam on an iOS 26 iPhone simulator.

The picker uses the system document picker in copy mode and permits generic files because some providers do not classify audio correctly. AVFoundation validates each selected file before adding it to the library. No iCloud container or custom document-access entitlement is required by this import path.

To compare FLAC extraction against an independent metadata oracle, run the core tests with `MELOROAM_METADATA_FIXTURE` pointing to a FLAC and `MELOROAM_METADATA_EXPECTED` pointing to a JSON TrackMetadata document. The real-file test is skipped when these variables are absent.

## Playback and playlists

Check Cassette with and without cover art, including a long album title. In Now Playing, select Cassette in Player Style, pause, seek in both directions, resume, skip tracks, and toggle Reduce Motion. Verify that closing the free preview restores Classic and that applying Cassette after unlocking Pro survives a relaunch. Repeat in light and dark appearances, across color themes, phone landscape, iPad split view, and Duo tabletop mode.

For a signed iPhone build, use the same signing team for the app, share extension and `MeloRoamWidget`. The widget bundle ID is `app.hojun.meloroam.Widget`. All three targets use the `group.app.hojun.meloroam` App Group. The app writes the current title, artist and a thumbnail to this group. The widget opens `meloroam://player` and requests a timeline refresh on track changes. Check both widget sizes with an empty queue, then with two different covers. WidgetKit controls refresh timing.

1. Seek into a song, pause and relaunch. Verify that the queue, repeat or shuffle mode and position return silently. Resume and check the player and lock screen. Repeat with a missing file.
2. In the player menu, test **Sleep Timer** while the device is locked. Test cancellation, then **End of Track** with repeat-one and gapless playback. Drag the last upcoming song into the next position and confirm the current track keeps playing.
3. In **Playlists**, select a playlist with more than ten tracks. Scroll to the last track on the same page and verify that tapping a track past the tenth starts the correct song. Open **Details**, search inside the playlist, clear the search and compare the original order. Check multi-selection, cancellation, mixed new and existing selections, and removal without file deletion. Export a playlist containing spaces and non-ASCII filenames. Return to **Playlists** and choose **… → Import M3U** in the upper-right corner. Import the UTF-8 M3U or M3U8 under a new name and check the order and unmatched paths.
4. Check that **Recently added** and **Most Played** work when the manual playlist allowance is exhausted. The listening threshold is the smaller of 30 seconds and half the track. Seeking does not earn listening time. Counts stay on the device.
5. In **Settings → Playback & Audio**, choose one transition mode. **Standard** is the default. **Gapless** prepares up to 64 consecutive local tracks on a shared timeline. A changed next song, an unavailable source or the end of a batch can require a new timeline. **Fade** uses separate ramps of up to two seconds each, capped at a quarter of the track length.
6. For gapless validation, split a continuous 48 kHz recording at known frame boundaries, play the parts in sequence and compare the captured samples on both sides of each boundary with the source. Test the built-in speaker and headphones. For **Volume Leveling**, compare two tracks of different RMS levels with the setting on and off. The adjustment only attenuates loud tracks during playback.

## App icon

MeloRoam’s icon uses a single white musical note on an indigo-to-violet gradient. It has no headphones, decorative details, pre-rounded outer mask, or baked-in highlights. The native `MeloRoamIcon.icon` source keeps the musical note in its own vector layer, with system material effects and automatic dark/tinted appearances. Xcode uses that source; Linux/xtool builds use the opaque flattened `AppIcon.png`.

Keep appearance overrides inside `fill-specializations`, including the default gradient as the entry with no `appearance` key. A top-level `fill` next to `fill-specializations` takes precedence and silently disables the dark and tinted variants. Clear and tinted renderings are otherwise derived by the system; the note carries an explicit tinted fill so it stays legible.

After editing the vector layers or background colors, regenerate the PNG fallback and matching asset-catalog image:

```sh
python3 Scripts/RenderIcon.py
```

This requires FFmpeg built with its librsvg decoder. The renderer reads geometry and colors from the Icon Composer source so the native and flattened artwork stay consistent. On a Mac, `bash Scripts/RenderIconPreviews.sh` checks the actual native default, dark, clear, and tinted renderings. Native appearance previews cannot be verified by the Linux build.

Design references: [Apple’s app icon guidelines](https://developer.apple.com/design/human-interface-guidelines/app-icons/) and [Icon Composer](https://developer.apple.com/icon-composer/).

## TestFlight

The **Upload to TestFlight** workflow (`.github/workflows/testflight.yml`) runs by hand from the repository's Actions tab. It tests, archives with Xcode automatic signing through an App Store Connect API key, and uploads the build. Xcode creates the distribution certificate and App Store profile itself, so nothing is stored in the repository.

Set the `ASC_TEAM_ID` repository variable to your Apple Developer Team ID. Create an App Store Connect app for `app.hojun.meloroam` and set these three repository secrets (Settings → Secrets and variables → Actions):

- `ASC_KEY_ID`: the API key's Key ID.
- `ASC_ISSUER_ID`: the Issuer ID shown above the key list in App Store Connect.
- `ASC_PRIVATE_KEY`: the full contents of the `.p8` file, including the BEGIN and END lines. `Scripts/WriteAppStoreKey.sh` tolerates altered line breaks and rejects an unreadable key with a clear message.

Each run sets the build number to `run number × 10 + attempt`, so repeated uploads never collide. The marketing version still comes from `MeloRoam/Info.plist`. Internal testers get processed builds without beta review.
