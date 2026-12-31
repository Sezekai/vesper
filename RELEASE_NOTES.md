Vesper 1.9.0

- **Goodreads import.** Import → Bring everything over → Goodreads. It brings each book's shelf, rating, the day you finished it, rereads, review, favourites and series, and you check it all before anything is added.
  - Books of a series are put on a series page, in order.
  - Goodreads calls everything a book, so Vesper works out which are manga, light novels or comics. You can change it for each one.
  - Your own shelves can become lists.
  - Books that Open Library and Google Books don't have are still added, from what the file says.
- **Fixed: closing by itself while scrolling (PC).** The NVIDIA graphics driver was failing while it drew covers. On a laptop with two graphics cards, Vesper now uses the built-in one. If a driver ever closes it again, Vesper says so the next time it starts.
- **Fixed: wrong finish dates from imports.** Finished titles with no date on the other site were given the day of the import. Now they have no date. If you have any, Settings → Data → Imports from other sites shows a button to clear them.

Vesper 1.8.1

- **If an update can't be installed, Vesper says why and stays open.** Press "Try again" and it installs the copy it already downloaded, instead of downloading it again.
- An update is only offered once your device's file is ready to download.

Vesper 1.8.0

**From this version on, Vesper updates itself.**

- **Vesper updates itself.** When there's a new version, press Update: it shows the size and what's new, downloads with a progress bar, percentage, speed, time elapsed and time left (and Stop), and checks the file.
  - On the PC, choose "Restart now" or "When I quit". The new version goes in place and Vesper opens again. If anything goes wrong, the old version is put back.
  - On the phone, Android's installer opens. The first time, Android asks you to allow installing from Vesper.
- **Update from Tether.** Vesper's tile in Tether shows when there's an update, and can install it on the PC from your phone.
- It checks when it starts and twice a day while it's open. You can turn that off in Settings → About and updates.

Vesper 1.7.5

- **Serializd imports**: a heart on a whole show makes the show a favourite (there's a heart on its page now), and the day you rated a whole show is one of the dates you can choose.
- **Serializd exporter 1.5.0**: leaves out other people's reviews, which could come in as yours. It also exports hearts and rating dates for whole shows, and reads on through your Reviews page by itself, or tells you if it couldn't get all of it.

Vesper 1.7.4

- **Serializd imports bring in every season.** Seasons are matched by their exact TMDB id, so each one comes in as itself with its own rating. Before, every season of a show would have matched season 1. This needs your TMDB key (Settings → Lookup).
  - A show that Serializd only lists as watching, paused or dropped goes on the first season you haven't watched. If you've watched every season, nothing extra is added.
  - Hearts become favourites, and earlier watches come in too.
- **Whole-show ratings.** Your rating for a show is kept apart from its seasons' ratings and shown on the show's own page, where you can change it. Imported seasons are now grouped on that page.
- **Choose the dates when importing.** Started and Finished each list every date the site had: your diary, the day you rated it, the date on your review, the day you last changed it, and the days it was added to Watched, Currently watching, Watchlist, Paused or Dropped.
  - Only diary dates are filled in for you. The others are offered.
  - "Fill empty dates from…" uses one kind of date for every title shown that has none, and can be taken back.
- **Serializd exporter 1.4.0**: reads your Reviews page for all your ratings, writes one row per season, and exports every date.

Vesper 1.7.3

- **The Serializd exporter now works in Tampermonkey**, because Firefox won't keep an unsigned add-on. Install it from https://raw.githubusercontent.com/Sezekai/vesper/main/extensions/serializd-export/serializd-export.user.js (Tampermonkey offers to install it). On serializd.com, click **Export to Vesper** in the bottom-right corner, or use Tampermonkey's menu. It's also attached to this release as serializd-export.user.js.

Vesper 1.7.2

- **Backloggd imports read the export extension's files.** Pick the .json, the .csv, or both. With both, the .json is used first because it says more, and the .csv fills any gaps.
  - The tab comes from Playing, Played, Backlog and Wishlist. Shelved games go to On hold, abandoned ones to Dropped, and completed, mastered or just played games to Completed.
  - Your rating for each game is read too.
  - Every playthrough is read with its start and finish dates. The latest becomes the title's dates and earlier ones become earlier playthroughs.
  - The platform you played on, hours played, mastered, replays, playthrough names and reviews go into a note.
  - Liked games are marked as favourites.
- Games are matched by their IGDB id when your IGDB keys are set (Backloggd uses IGDB's ids), and by name otherwise.
- Liked or favourite titles from any import can now mark a title you already have as a favourite. This shows as its own tick in the review, like the other changes.

Vesper 1.7.1

- **Serializd export (a Firefox extension).** Serializd has no export, so the release now comes with `Vesper-serializd-export-firefox-1.0.0.xpi`.
  - Load it in Firefox from about:debugging → This Firefox → Load Temporary Add-on.
  - On serializd.com, click its toolbar button and press Export. It shows a progress bar, a percentage, the time gone and the time left.
  - It saves a .csv with every season you logged (start and finish dates, rating, review, episodes watched, rewatches) and every show on your Watched, Watching, Watchlist, Paused and Dropped lists.
  - Import that file in Vesper under Serializd.
- Serializd imports: a "Rating out of 10" column stays out of 10, a "Rewatches" column counts as rewatches, and the exporter's -raw.json file is skipped if you pick it too.

Vesper 1.7.0

- **Bring everything over from IMDb, Letterboxd, Serializd, Backloggd and AniList.** Import → Bring everything over. Choose the export files (or the .zip) from each site, or type your AniList username. It's a one-off copy: nothing stays linked or syncs afterwards.
  - Everything each site has comes in: status, rating, start and finish dates, rewatches, progress, notes and the platform.
  - IMDb: your ratings, check-ins and watchlist are read together. A check-in date is used when there's no other date. When there are several dates you choose which one to use.
  - A title with only one date gets it as both its start and its finish.
  - Before anything changes you see every title in four groups: New, More info for ones you have (dates, ratings and other details, each one ticked separately), Not found, and Already up to date. Untick anything to leave it out. If a match is wrong, pick another match or search for the right one.
  - Vesper remembers what came from each site, both what you added and what you left out. Importing from the same site again skips those titles. Settings → Data → Imports from other sites lets you forget either group (or both) for each site, so they can come in again.
- **Tracking** (new, beside History): every title you've started or finished, listed once, by its later date (the finish if it has one, otherwise the start).
  - Group by All, Day, Week, Month or Year.
  - Filter by year, a date range, media type, started or finished, or your rating, and search. All of these can be combined.
  - On the phone, Tracking and History share a tab.
- **For you** (new): suggestions for what to watch, read or play next.
  - Your plan list and anything on hold.
  - Sequels, other seasons and the next volumes in your series.
  - More by the directors, writers, authors and studios behind things you rated well.
  - What fans of your best-rated titles liked (from AniList, TMDB and IGDB). Your ratings decide how much each one counts.
  - Find more looks the suggestions up again.
  - Add anything straight to any tab, or look at it first. Hide what you're not interested in.
  - Filter by in your library or not, where the suggestion came from, media type, genres, length, release years, rating and release status. Sort by best match, rating, newest, oldest, shortest, longest or name. Filters and sorting all combine.
- Your rating boxes now share one gradient that runs across all ten boxes, instead of a separate gradient in each box.

Vesper 1.6.0

- **Add from a log of what you've watched or read.** Drop a .txt like your "Media Consumed" note on the Library or the Add dialog (or use From a file…, or paste it into Add many at once). Each line like `[W] Beast Games. S:21/12/24. F:14/02/25. 8/10` becomes a title:
  - a start and a finish: Completed, with both dates and the rating;
  - only a start: In Progress from that day;
  - only a finish: Completed, started and finished that day.
  - [W] searches only things you watch, [R] things you read, [P] games. "Season 2" at the end picks that season.
- Before anything is added you see every match with its tab, start and finish dates and rating, and can change any of them, pick another match or search again, or skip it. Titles already in your library are updated to the log's tab, dates and rating instead of added again.
- The phone shows what's running (matching, adding…) above the bottom bar, with a progress bar, percentage, time gone and time left.

Vesper 1.5.1

- Fixed: adding from a file could leave the "Reading files" window stuck on Done. A drop reached both the Add dialog and the Library under it, so the file was read twice; it's now read once, and the window always closes itself.
- Saved Novel Updates pages: drop one (or pick it with From a file…) and the title, other names, type, country, genres, author, year, chapters, status, publishers, language, description, rating, link and the cover kept in the page are all filled in.
- Dates are written as 15/12/2026 everywhere (no day or month names).
- The date picker: click the month at the top to pick a year, then a month, then the day.
- The cover menu opens next to where you clicked again (it was going to the top left from the Edit window).

Vesper 1.5.0

- **Updates.** Settings → About and updates shows which version you have. When Vesper starts it asks GitHub whether there's a newer one; if there is, you get a message, an Update button in the sidebar (on the phone: a card at the top of Settings and a dot on its icon), and the new version's notes. The button opens the download page; you download and install it yourself. You can turn the start-up check off there.
- The logo from 1.4.1 (no line under the stars, stars centred) on the phone too.

Vesper 1.4.1

- New logo: the line under the stars is gone and the two stars sit in the middle (app icon, taskbar, phone icon and the logo in the app).

Vesper 1.4.0

- **Series.** A light novel's volumes, a book series' books and a show's seasons can each be their own title, with their own status, rating, dates and cover, and share a series page.
  - On a title: More → Split into N volumes (when the lookup knows how many), Start a series from this, or Put it in a series.
  - The series page shows every part with its status (click to change it), rating and dates, how many you've read, and an Add button for the next one. More → Add volumes up to…, Add from files… (or drop EPUBs/PDFs on it: the number in each file's name picks the volume and its cover is used), and Put titles from the library in it.
  - New volumes start with the series' description and details; change any of them on the volume.
  - Each part's page has a strip with the other parts, previous/next, and a link to the series page.
  - Adding seasons of a show makes its series page and puts the seasons (and any you'd added before) in it.
- Status and category bars open and close when you click anywhere on them, and empty ones start closed.
- A title's history no longer repeats its name on every line.
- Changing a cover: the menu opens beside the cover with every option showing.
- The title window: both columns start at the same line, with space around the edges and a line between them.
- Names: the English title first, the romaji under it, and names in other scripts under Details (Native title). AniList titles without an English name use an English alternative name when there is one.

Vesper 1.3.0

- **Add from a file.** In the Add dialog, press From a file… or drop files on it (or straight onto the Library or a list). Vesper reads what it can and opens it for you to check and change before anything is added:
  - EPUB: title, author, description, genres, release date, publisher and the cover.
  - PDF: title, author, keywords and page count, with the first page as the cover.
  - Comic archives (CBZ): series, writer, summary, year and issue count from ComicInfo.xml, with the first page as the cover.
  - Images: the picture is the cover and the file name is the title (tags like [1080p] and the year are tidied out).
  - Notes (.txt, .md, .docx, .odt, .rtf, .json, .nfo, web pages, links): labels like "Author:", "Episodes:", "Status:", "Synopsis:", front matter, two-column tables and links are read into the right fields.
  - Anything else: the title (and author or year) from the file name.
- When only a name came out of a file, **Find the rest online** searches with it and fills in only what's still empty, keeping your cover.
- Several files at once are read with a progress bar (percentage, time gone and time left), then shown one by one with Skip and Stop.

Vesper 1.2.1

- Google sign-in is built in on the PC and the phone: Settings → Sync → Connect Google Drive works without pasting a client ID.
- The Android app is signed with the release key, so later versions install over it and keep the phone's library.

Vesper 1.2.0

- **The Android app.** The same library on the phone, with a bar along the bottom: Library, Lists, Upcoming, History and Settings. Tap a cover to open it, hold it for the quick actions, and use + to add a title.
- **Sync through Google Drive.** Settings → Sync → Connect Google Drive on the PC and on the phone (same Google account). Changes go across a few seconds after you make them and merge field by field, so nothing is overwritten. Covers you picked yourself go across too. A sync shows a bar, the percentage, the time gone and the time left.
- Titles emptied from the trash on one device go on the other too.

Vesper 1.1.1

- The Library has space at the top and both sides again, and the status headings, category names and covers all start from the same line.

Vesper 1.1.0

- **All** tab first in the Library: everything, grouped by status (In Progress, Planned…) and then by category, in the same order as the tabs.
- Titles open in a **window** over the library instead of a side panel. Drag its edges to resize it (the size is kept), click outside or press Esc to close it, and the button at the top fills the whole window.
- **Drag a title into any category at the exact place you drop it**, including empty categories and other statuses in the All tab (dropping on a status heading moves it there).
- **Types along the top** of the Library and lists: click one to show only that type, Ctrl+click to add another.
- **How long each title takes** under every cover and in the list view: runtimes for films and shows, hours for games, and an estimate for reading. Started titles show what's left. Sort and filter by "Time to finish".
- **Lists: add from a list of names or a .txt file**, in the order written. Titles already in your library go into the list as they are; the rest are looked up and added.
- History sits in the middle with space either side, and each entry has a small cover.
- The list view sits in the middle with bigger covers.
- The random pick is a small window in the middle.
- The title bar, side menu and status bar now change straight away with the theme.
- Keys: 1 to 6 are All, In Progress, Planned, On Hold, Completed, Dropped.
