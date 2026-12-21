# Serializd export for Vesper (Firefox)

Serializd has no export, so this makes one. It comes as a Tampermonkey script and as a Firefox add-on. It reads your Serializd account the same way the site does, so a private profile works while you're signed in. It saves a file that Vesper imports. Nothing on Serializd is changed.

## Install

**Tampermonkey (recommended).** Firefox only keeps add-ons that Mozilla has signed, so the easiest way is the Tampermonkey script. With Tampermonkey installed, open
https://raw.githubusercontent.com/Sezekai/vesper/main/extensions/serializd-export/serializd-export.user.js
and press **Install** on the page Tampermonkey shows. It runs only on serializd.com.

**Or the Firefox add-on, for one session.** Download `Vesper-serializd-export-firefox-<version>.xpi` from the latest Vesper release. In Firefox, go to `about:debugging#/runtime/this-firefox`, choose **Load Temporary Add-on…** and pick it. It's removed when Firefox closes.

## If it can't find your diary

Serializd changes its addresses now and then. The script watches which addresses Serializd's own pages load, remembers them and uses the same ones. If an export says it can't find your diary:

1. Open your Diary page on Serializd and scroll until more entries load.
2. Press Export again.

If it still fails, press **Copy report** and send that to Claude. The report lists the addresses the site loaded and what the script tried, with your username replaced by {user}.

## Export

1. Open serializd.com and sign in.
2. Click **Export to Vesper** in the bottom-right corner (or in Tampermonkey's menu; with the add-on, its toolbar button). A panel opens in the corner with your username filled in. Check it's right, then press **Export**.
3. The panel shows a progress bar, a percentage, the time gone and the time left. It reads your diary (every log and review, with dates, ratings and rewatches), your ratings and reviews, then your Watched, Currently watching, Watchlist, Paused and Dropped lists.
4. When it's done, two files go to your downloads:
   - `serializd-<user>-<date>.csv`: this is the one to import. There's one row per season you logged, and one per show that's only on a list.
   - `serializd-<user>-<date>-raw.json`: everything Serializd sent, untouched. Vesper skips it. It's there in case anything needs checking.

In Vesper: **Import → Bring everything over → Serializd → Choose files…**, and pick the .csv.

## What goes in each row

One row per season. If the script hasn't seen your Reviews page load yet, it opens it first, because ratings that aren't in the diary are only there.

| Column | From |
| --- | --- |
| Season / TMDB season ID | the season. The number is left empty when Serializd doesn't give it: Vesper finds it from the id. `next` means the first season you haven't watched. |
| Status | Watched and Watchlist are per season. Watching, Paused and Dropped are per show, so they get a `next` row. |
| Rating out of 10 / Liked | your latest rating of that season, and its heart |
| Whole show rating | your rating of the show itself, apart from its seasons |
| Started / Finished / Earlier watches | diary dates only |
| Review date, Date rated, Date updated | from your rating or review of that season (updated only if Serializd gives it) |
| Added to Watched, Currently watching, Watchlist, Paused, Dropped | when the show was added to that list |
