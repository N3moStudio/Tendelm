<p align="center">
  <img src="branding/tendelm/previews/Tendelm-01-128x128px.png" width="84" height="84" alt="Tendelm app icon">
</p>

<h1 align="center">Tendelm</h1>

<p align="center">Log daily habits, see your patterns, and keep track of how long it’s been since a reset.</p>
<p align="center"><strong>iPhone &amp; iPad · iOS 18+ · On-device storage</strong></p>
<p align="center">
  <a href="https://github.com/N3moStudio/Tendelm/releases/download/v1.0.15/Tendelm-1.0.15-build-21.ipa"><strong>Download the IPA</strong></a> ·
  <a href="https://github.com/N3moStudio/Tendelm/releases/tag/v1.0.15">Release notes</a> ·
  <a href="#build-from-source">Build from source</a>
</p>

## Inside the app

| Today | Time Since | Appearance |
| :---: | :---: | :---: |
| <a href="docs/screenshots/readme/today.jpg"><img src="docs/screenshots/readme/today.jpg" width="235" alt="Habit cards for Morning meditation, Read, and Drink water, with daily history and quick-log controls"></a> | <a href="docs/screenshots/readme/tracker-detail.jpg"><img src="docs/screenshots/readme/tracker-detail.jpg" width="235" alt="A late-night scrolling tracker with elapsed time, reset controls, and dated history"></a> | <a href="docs/screenshots/readme/appearance.jpg"><img src="docs/screenshots/readme/appearance.jpg" width="235" alt="System display mode and separate palettes for the app and habit colors"></a> |

## What you can do

- **Log a habit from Today.** Check off a habit, record a slip, add to a counter, or log minutes toward a timer. Switch between a list and cards, which show a small calendar for each habit.
- **Time a session.** Start a timer habit, leave the app, and return to stop it. Review minutes and seconds before adding the session to the day it ended.
- **Review your week.** Open This Week in Overview to see progress against each habit’s schedule, compare previous days, and explore current and best Time Since runs.
- **Share a report.** Pick 7, 30, or 90 days and the habits or trackers to include. Each text report includes a readable summary and JSON for analysis. Personal notes are off by default.
- **See patterns in Overview.** Scan your habits across days, open an entry to correct it or add a note, and check a habit’s streak, score, and history.
- **Track time since a start or reset.** Start a tracker now, backdate it, or schedule it for the future. Record a reset you missed, review it in History, or tap Undo after adding or removing one.
- **Make it yours.** Choose light, dark, or system appearance. Set the app palette and habit colors independently, reorder trackers, and choose when your day and week begin.
- **Bring your history with you.** Import a Streaks or Habitify daily CSV and review it before saving. Export a JSON or CSV backup with active and archived habits, dated entries, notes, and Time Since reset history. JSON keeps each tracker’s history together for analysis. [Import formats and examples](docs/HABIT-DATA-MIGRATION.md)

## Install on your device

1. Download **Tendelm 1.0.15 (build 21)** from the [GitHub release](https://github.com/N3moStudio/Tendelm/releases/tag/v1.0.15).
2. Open the unsigned IPA in your sideloading tool. Sign it with a certificate and provisioning profile valid for your device, then install it.
3. Open **Settings → About Tendelm** inside the app to see the installed version and build.

### Backups and recovery

Your records stay on your device. Tendelm works without an account, subscription, or analytics. Use **Settings → Import & export → Export backup** to save a copy before uninstalling or changing signing identities. To restore it, choose a file or paste backup text and review the changes. Tendelm also reads original Kadō version-1 backups.

**Settings → Recently Deleted** keeps deleted habits and trackers with their history for 30 days. **Settings → Privacy & reset → Erase all data** clears the app’s local records and preferences. Backups you saved in Files remain available.

## Build from source

For the source used to build the IPA, check out the [v1.0.15 tag](https://github.com/N3moStudio/Tendelm/tree/v1.0.15). Open `Tendelm.xcodeproj` on a Mac, select the **Tendelm** scheme, and choose an iPhone or iPad simulator. The release used Xcode 26.6.

```sh
git clone --branch v1.0.15 --depth 1 https://github.com/N3moStudio/Tendelm.git
cd Tendelm
open Tendelm.xcodeproj
```

To run the personal-build checks and package an unsigned IPA on a Mac, run `bash Scripts/build-personal.sh`. Release-branch [simulator runs](https://github.com/N3moStudio/Tendelm/actions/workflows/simulator-regression.yml?query=branch%3Arelease%2F1.0.15) cover the device package, unit tests, and iPhone and iPad journeys.

## Credits and licensing

Tendelm is N3mo Studio’s personal edition of [Kadō](https://github.com/scastiel/kado) by Sébastien Castiel. Kadō’s code retains its [MIT license](LICENSES/Kado-MIT.txt). ThinkingOrbsKit by Jakub Antalik also uses the MIT license. The [bundled acknowledgments](Tendelm/Resources/OpenSourceNotices.txt) are available in the app under **Settings → About Tendelm → Credits**.

Original Tendelm contributions and branding are reserved under the [project license](LICENSE). Third-party licenses and previously granted rights continue to apply.
