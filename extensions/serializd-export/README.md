# Serializd export for Vesper (Firefox)

Serializd has no export, so this Firefox extension makes one. It reads your Serializd account the same way the site does, so a private profile works while you're signed in. It saves a file that Vesper imports. Nothing on Serializd is changed.

## Install (one-off)

1. Download `Vesper-serializd-export-firefox-<version>.xpi` from the latest Vesper release.
2. In Firefox, go to `about:debugging#/runtime/this-firefox` and choose **Load Temporary Add-on…**, then pick the .xpi.
   It stays until Firefox is closed, which is enough for an export. (Firefox only keeps unsigned add-ons for the session.)

## Export

1. Open serializd.com and sign in.
2. Click the Vesper button in the toolbar. A panel opens in the corner with your username filled in. Check it's right, then press **Export**.
3. The panel shows a progress bar, a percentage, the time gone and the time left. It reads your diary (every log and review, with dates, ratings and rewatches), then your Watched, Currently watching, Watchlist, Paused and Dropped lists, then each show's name, year and seasons.
4. When it's done, two files go to your downloads:
   - `serializd-<user>-<date>.csv`: this is the one to import. There's one row per season you logged, and one per show that's only on a list.
   - `serializd-<user>-<date>-raw.json`: everything Serializd sent, untouched. Vesper skips it. It's there in case anything needs checking.

In Vesper: **Import → Bring everything over → Serializd → Choose files…**, and pick the .csv.

## What goes in each row

| Column | From |
| --- | --- |
| Started / Finished | the first and last diary date for that season (Finished only when the season is watched) |
| Status | your Serializd list. If a show is on none, a season review counts as Watched and episode logs as Watching. While watching, earlier seasons count as Watched. |
| Rating out of 10 | your latest season review's rating |
| Episodes watched | how many different episodes you logged |
| Rewatches | season logs marked as a rewatch |
| Review | your latest season review |
| TMDB ID | Serializd's show id (Serializd uses TMDB) |
