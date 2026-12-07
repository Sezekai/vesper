# Vesper

Plan and track everything you watch, read and play: films, TV, anime, manga, light novels, web novels, books, comics and games, in one library that works like Mihon (Tachiyomi): status tabs, your own categories, covers, progress, ratings and a full history with undo.

Vesper runs on Windows now. The Android app and sync through your Google Drive (the same way Docket syncs) come in stage 2.

## Install and update

1. Download `Vesper-vX.Y.Z-windows.zip` from the [Releases](https://github.com/Sezekai/vesper/releases) page.
2. Unzip it anywhere (for example `E:\Vesper`). You get `Vesper\App\Vesper.exe`.
3. Run `Vesper.exe`. There's no installer and nothing goes in the registry.

To update, replace the `App` folder with the new one. Your library and settings live outside it and stay.

The in-app browser (for looking things up by hand and reading web novels) uses Microsoft Edge WebView2, which Windows 10 and 11 already have.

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

Flutter 3.50, Dart 3.14. `flutter test` runs the unit tests (`VESPER_LIVE=1 flutter test test/lookup_live_test.dart` also tries the real lookups). `flutter build windows` builds; `Vesper.exe --selftest` with `VESPER_ROOT` and `VESPER_DATA` set runs the packaged self-test, which makes a sample library, goes through every screen and saves screenshots to the logs folder. GitHub Actions does all of this on every push to `main` and publishes the release named after the version in `pubspec.yaml`.
