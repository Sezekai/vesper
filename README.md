# Vesper

Plan and track everything you watch, read and play: films, TV, anime, manga, light novels, web novels, books, comics and games, in one library that works like Mihon (Tachiyomi): status tabs, your own categories, covers, progress, ratings and a full history with undo.

Vesper runs on Windows and Android, and keeps the two the same through your Google Drive (the same way Docket syncs).

## Install and update

1. Download `Vesper-vX.Y.Z-windows.zip` from the [Releases](https://github.com/Sezekai/vesper/releases) page.
2. Unzip it anywhere (for example `E:\Vesper`). You get `Vesper\App\Vesper.exe`.
3. Run `Vesper.exe`. There's no installer and nothing goes in the registry.

**To update, press Update** when Vesper says there's a new version (or Settings → About and updates). It downloads and checks the new version, closes, puts it in place and opens again. Your library and settings live outside the `App` folder and stay, and if anything goes wrong the old version is put back. [Tether](https://github.com/Sezekai/tether) can do the same from your phone.

By hand: close Vesper and replace the `App` folder with the new one.

The in-app browser (for looking things up by hand and reading web novels) uses Microsoft Edge WebView2, which Windows 10 and 11 already have.

**On the phone:** download `Vesper-vX.Y.Z-android.apk` from the same release on the phone, open it and allow installing from your browser if Android asks. After that, press Update in Vesper: it downloads the new version and opens Android's installer (the first time, Android asks you to allow installing from Vesper). Each new version installs over the old one and keeps the phone's library.

## Series (volumes, books, seasons)

Each volume of a light novel, book of a series or season of a show can be its own title (its own status, rating, dates, notes and cover) and share a **series page**.

- On a title, **More → Split into N volumes** (when the lookup knows the count), **Start a series from this**, or **Put it in a series…**.
- The series page lists every part; click a part's status to change it, right-click (or hold) for its cover, number or to take it out. **Add Vol. N** adds the next one; **More** adds parts up to a number, adds them from files (or drop EPUBs/PDFs on the page: "Vol. 3", "v03", "Book 2" in a name picks which part, and its cover is used), or puts titles you already have in it.
- New parts start with the series' description and details; change any of them on the part itself.
- A part's page shows the other parts, previous and next, and a link to the series page.
- Adding a show's seasons makes its series page automatically.
- Removing a series keeps its parts as separate titles.

## Adding from a file

In the Add dialog press **From a file…**, or drop files on the dialog, the Library or a list (on the PC). Vesper reads the file and opens what it found for you to check; nothing is added until you press Add.

| File | What's read |
|---|---|
| EPUB | Title, other titles, author, description, genres, release date, publisher, language, cover |
| PDF | Title, author, keywords, page count; the first page becomes the cover |
| CBZ / ZIP | ComicInfo.xml (series, writer, summary, year, issues, manga or not); the first page is the cover |
| Images | The picture is the cover; the file name is the title |
| .txt, .md, .docx, .odt, .rtf, .json, .nfo | Labelled notes ("Author: …", "Episodes: 24", "Status: ongoing", "Synopsis:" …), YAML front matter, two-column tables, links; the first line or # heading is the title if nothing is labelled |
| Web pages, .url | Title, description and picture from the page's tags; the link |
| Videos and anything else | The title (and year) from the file name |

If only the name came out, **Find the rest online** searches with it and fills in what's still empty (your cover stays). Drop several files and they're read with a progress bar, then shown one at a time with **Skip this one** and **Stop**.

## Sync between the PC and the phone

Settings → Sync → **Connect Google Drive** on each device, with the same Google account. Vesper signs in in the browser and asks only for its own hidden Drive folder, so it can't see any of your other files.

After that, every change (adding, progress, ratings, moving between tabs and categories, lists, notes, the trash) is sent a few seconds after you make it, and each device checks for the other's changes every few minutes, when the phone app comes back to the front, and when you press Sync now. The two devices don't need to be on at the same time or on the same Wi-Fi. Changes merge field by field, so editing different things on each device never clashes; if both change the same thing, the later change wins. Covers you picked yourself go across too; downloaded covers are fetched again on each device.

Vesper can share Docket's Google project: its files in the hidden folder all start with `vesper.`, so the two apps never mix.

### The phone app

The bar along the bottom has **Library, Lists, Upcoming, Tracking (with History), For you and Settings**. The Library has the same tabs (swipe them sideways), types, categories, search, filters and sorts as the PC. Tap a cover to open the title; hold it for the quick actions (one more episode, move to another tab or category, add to a list, select several). The + button adds a title. Settings has the same parts as on the PC, plus the Trash. Back closes the open title, then the list or settings part, then returns to the Library.

## First steps

1. **Settings → Lookup:** AniList, MangaUpdates, Open Library and Google Books work straight away. Films and TV need a free **TMDB** key, games a free **IGDB** (Twitch) app, comics a free **Comic Vine** key. Each has step-by-step instructions and a Test button.
2. **Add title** (or press N): pick a type, search, pick the right result and choose the tab. TV shows ask which seasons to add; each season is its own title, linked to the others.
3. **Import** (Settings → Backups and import): bring titles in from AniList, MyAnimeList, Trakt, Letterboxd, IMDb, Goodreads or a Steam wishlist, or paste a list of names. You tick what to add and check each match first.

## The library

- **Tabs:** In Progress · Planned · On Hold · Completed · Dropped (keys 1 to 5). The status uses each type's words: Watching, To Read, Played…
- **Categories** in each tab (Now, Next, Later, Eventually, or your own). A title is in one category at a time. Moving a title to another tab puts it in that tab's first category. Each category can have its own sort and filters (the ⋯ on its heading), and can be collapsed.
- **Dates:** starting something sets its start date to today; finishing it sets the end date. Both can be changed by hand.
- **Progress** in episodes, chapters, pages, issues or hours, with − and + (or the − and + keys). Adding progress to something Planned starts it. At the last episode or chapter Vesper offers to mark it Completed.
- **Rewatches and rereads:** starting a Completed title again begins a new run; the old one keeps its dates and rating. Times watched or read shows on the cover and in the details.
- **Rating** 1 to 10, favourites, your own tags, and as many notes as you like on each title.
- **Sort** by your own order (drag to reorder), title, date added, start or finish date, last updated, release date, your rating, public rating, length, running time, progress, what's left, times watched, type, or at random. Each can be reversed.
- **Filters** combine and each can include or leave out: type, genre, your tags, platform, country, release status, release year, running time, length, your rating, public rating, times finished, favourites, what's still to go, and who made it. Save any mix as a **preset**.
- **Random pick** (R): a random title from what's shown.
- **Grid, compact or list**, with a cover size slider (or Ctrl + mouse wheel).
- **Right-click** a cover for quick actions; Ctrl-click and Shift-click tick several for moving, adding to a list or deleting together.

## Lists

Ordered or ranked lists (#1, #2…) that mix any types, such as an MCU watch order or your favourite films. Every title in a list is in your library too; lists only put titles in an order or a group, and a title can be in many lists. Lists have the same sort, filters and presets; a ranked title keeps its real rank while sorted.

## Franchise and watch order

Related titles (sequels, prequels, other seasons, side stories, adaptations, other films in a collection, other games in a series) show in each title's details, with ones not in your library ready to add. **Watch order** shows the whole franchise in release order, or in your own dragged order, and can become a list.

## Web novels and looking things up by hand

- **Look it up** opens Google Images, Google, NovelUpdates or MangaUpdates in Vesper's own browser. Click a picture to use it as the cover; select text and send it to the description, author, chapters and so on.
- **Reading link:** give a web novel (or anything read online) the link to where you read it. **Read** opens it inside Vesper; **Save my place** stores the page you're on (closing asks too), and next time Read opens that page. When the page says which chapter it is, Vesper offers to set your progress to it.

## Importing everything from other sites

Import → **Bring everything over** copies your whole IMDb, Letterboxd, Serializd, Backloggd, Goodreads or AniList history once. Nothing stays linked afterwards. Export your data from the site (IMDb: ratings, check-ins and watchlist CSVs; Letterboxd: the export .zip; Serializd: the file from the Firefox exporter in extensions/serializd-export, released as Vesper-serializd-export-firefox-*.xpi; Backloggd: a CSV or JSON export; Goodreads: My Books → Import and export → Export Library, the .csv), choose the files, and check what will be added or changed before you press Import. AniList just needs your username. Titles you added or left out are remembered for each site, so the next import from that site skips them. Settings → Data → Imports from other sites can forget them.

## Tracking and For you

- **Tracking:** every title you've started or finished, listed once, by its later date. You can group it by day, week, month or year, and filter by year, dates, type, started or finished, and rating.
- **For you:** suggestions from your plan list, sequels and series, people behind what you rated well, and what fans of your favourites liked. All the filters and sorts combine. Find more looks them up again.

## Upcoming, History, Trash and Stats

- **Upcoming:** next episodes (AniList, TMDB), chapters, and film, game and book release dates, as a list or a month calendar, with filters. Checked once a day, or with Check now.
- **History:** every add, start, finish, progress change, rating, edit, move, list change, deletion and restore, with an **Undo** on each (and undoing is recorded too). Ctrl+Z undoes the last change.
- **Trash:** deleted titles stay for 30 days with their notes, then go for good. Restore brings everything back.
- **Stats** (in Settings): time watched, chapters and pages read, hours played, titles finished each month, ratings, top genres and creators, most rewatched, and a **year in review** for each year.

## Backups and moving to a new PC or phone

Settings → Backups and import:

- **Make a backup** saves one `.vesper.zip` with everything: titles, lists, notes, the whole history, covers you picked and your settings. **Restore a backup** on the new device brings it all back; restoring the same backup twice adds nothing.
- **Automatic backups** are made every week by default (you choose how often, how many to keep, and where). Old ones go to the Recycle Bin.
- **Export** the library or the lists as CSV, or everything as JSON.

## Where things live

| What | Where |
| --- | --- |
| The program | `<root>\App\Vesper.exe` (replaced by each update) |
| Downloaded covers (safe to clear) | `<root>\Cache\Covers` |
| Covers you picked yourself | `<root>\Covers` |
| Automatic backups | `<root>\Backups` |
| Exports | `<root>\Exports` |
| Library, history and settings (`vesper.db`, `settings.json`, `appearance.json`) | `%LOCALAPPDATA%\Vesper` |
| Daily database copies (14 days) | `%LOCALAPPDATA%\Vesper\backups` |
| Browser sign-ins and cookies | `%LOCALAPPDATA%\Vesper\browser` |
| Logs | `%LOCALAPPDATA%\Vesper\logs` |

`<root>` is the folder above `App`. Settings → Storage shows every place with its size, and can move the data folder and the cover cache.

## Keys

| Key | Does |
| --- | --- |
| K | Keyboard shortcuts |
| N, A | Add a title |
| /, Ctrl+F | Search |
| 1 to 6 | All, In Progress, Planned, On Hold, Completed, Dropped |
| R | Random pick from what's shown |
| ← → / PgUp PgDn | Previous / next title |
| Home, End | First / last title |
| + − | One more / one less episode, chapter… (an open title), otherwise cover size |
| Enter | Full page / side panel for the open title |
| Delete | Move to the trash |
| Ctrl+A | Tick everything shown |
| Ctrl+Z | Undo the last change |
| F, F11 | Full screen |
| H | Hide panels |
| M | Show or hide the side menu |
| L | The log |
| S | Settings |
| Ctrl+W | Close Vesper |
| Esc | Close, innermost first |
| Mouse back / forward | Back / forward |

## Building (for the developer)

Stage 2 secrets (Settings → Secrets and variables → Actions on the repo):

- `VESPER_GOOGLE_ID` and `VESPER_GOOGLE_SECRET`: a Google Cloud OAuth client of the "Desktop app" type with the Google Drive API switched on (Docket's client works). Without them the app asks for a client ID in Settings → Sync.
- `VESPER_KEYSTORE_B64` (the keystore file as base64), `VESPER_KEYSTORE_PASSWORD`, and `VESPER_KEY_ALIAS` if the key isn't called `vesper` (Docket's key is called `docket`). Without them the APK is test-built but not released, because an APK signed with a throwaway key couldn't be updated later.

`VESPER_PHONE=1` runs the phone layout in a phone-sized window on a PC (the CI self-test does this too), and `VESPER_SYNC_DIR` syncs through a plain folder instead of Google Drive.

Flutter 3.50, Dart 3.14. `flutter test` runs the unit tests (`VESPER_LIVE=1 flutter test test/lookup_live_test.dart` also tries the real lookups). `flutter build windows` builds; `Vesper.exe --selftest` with `VESPER_ROOT` and `VESPER_DATA` set runs the packaged self-test, which makes a sample library, goes through every screen and saves screenshots to the logs folder. GitHub Actions does all of this on every push to `main` and publishes the release named after the version in `pubspec.yaml`.

Updates follow kit 1.3 of [app-standards](https://github.com/Sezekai/app-standards) (`updates/UPDATES.md`). `lib/core/app_updater.dart` and `tools/updates/` are copies: change them there, not here. `Vesper.exe --quit` closes a running copy properly. Before publishing, GitHub Actions updates a pretend 0.0.1 to the new build (`--selftest-update`) and checks `--quit`.
