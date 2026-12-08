# Vesper: product

**Who:** one owner, on a Windows laptop and an Android phone (Honor Magic V3).

**Purpose:** one place to plan and track everything watched, read and played, kept separate from other tracking sites (nothing is sent to them), working like Mihon / Tachiyomi J2K.

## Stages

1. **The Windows app** (this release): library, lookups, tracking, lists, franchise, web-novel reader, Upcoming, History with undo, Trash, Stats, imports, backups.
2. **Sync and the Android app (done in 1.2.0):** Google Drive sync reusing Docket's sync engine (every change is already recorded field by field with a hybrid clock, so devices will swap changes, not databases), and the phone app with a bottom bar (Library, Lists, Upcoming, History, Settings).

## Decisions made with the owner

- Tabs: In Progress, Planned, On Hold, Completed, Dropped (last). Categories inside each tab; a title is in one category at a time.
- Restarting a finished title is a rewatch/reread: a new run, the old one kept, with a times-watched count.
- TV seasons are separate titles, linked as related.
- Lists only order or group titles; every title in a list is in the library.
- No release notifications for now; the Upcoming screen stays.
- Notes: several per title, not tied to a run.
- Trash keeps titles 30 days, then removes them for good (the history keeps a line).
- Web novels: manual lookup through the in-app browser (Google Images, NovelUpdates), a reading link, and a saved place.
- Kept separate from Shiori and Sable, and from AniList/MAL/Trakt etc. (import only, never sync).
- English titles first; DESIGN.md's default colours.

## Differences from STANDARDS.md and DESIGN.md

- **The rail** has Library, Lists, Upcoming and History, then Settings, Keys and Log. Appearance (Look) is inside Settings with Stats, as the owner wanted everything else in Settings. On the phone the same five sit in a bottom bar; Trash is inside Settings there.
- **The rail** shows icon and name side by side (176 px wide), as in Docket, instead of the 64 px icon rail.
- **Package is a zipped folder** (`Vesper\App\Vesper.exe`), as Flutter's Windows apps need their DLLs beside the program.
- **Permanent removal:** titles left in Vesper's trash for 30 days are removed from its database (the owner asked for this). No files on disk are deleted; old automatic backups go to the Recycle Bin.
- **Lookup keys** (TMDB, IGDB, Comic Vine) are the owner's own free keys, typed into Settings → Lookup.
- **No NSFW/Very filters:** this isn't an art-sorting app. Adult results in searches are off unless turned on in Settings.

## Never in it

Ads, accounts or a server of its own; sending anything to tracking sites; AI features.
