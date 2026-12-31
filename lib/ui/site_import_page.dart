import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart' hide Title;

import '../core/dates.dart';
import '../core/goodreads.dart';
import '../core/jobs.dart';
import '../core/lookup.dart';
import '../core/model.dart';
import '../core/net.dart';
import '../core/platform.dart';
import '../core/site_import.dart';
import 'app.dart';
import 'common.dart';
import 'cover.dart';
import 'import_page.dart' show MatchRow, matchOne;
import 'title_panel.dart' show pickDate;
import 'widgets.dart';

/// How each site's export is made (shown on its card).
const siteHelp = {
  'imdb': '**IMDb**: Your ratings → ⋯ → Export; Your watchlist → ⋯ → Export; Your lists → Check-ins → ⋯ → Export. Choose all the .csv files together.',
  'letterboxd': '**Letterboxd**: Settings → Data → Export your data. Choose the .zip as it is.',
  'serializd': '**Serializd**: the .csv from the Vesper exporter for Tampermonkey. Every season with its rating, dates and list. Needs your TMDB key (Settings → Lookup).',
  'backloggd': '**Backloggd**: the .json and/or .csv from the Backloggd export extension (pick both if you have both). Status, rating, every playthrough with its dates, platform, hours, reviews and liked games.',
  'goodreads': '**Goodreads**: on a computer, My Books → Import and export (under Tools) → Export Library, then the link that appears. Every book with its shelf, rating, the day you finished it, rereads, review and series. Books in a series get a series page.',
  'anilist': '**AniList**: your username (the profile must be public). Everything: status, score, progress, dates, rewatches, notes.',
};

/// The cards for bringing everything over from a site, once.
class SiteImportCards extends StatefulWidget {
  const SiteImportCards({super.key, required this.onDone});
  final VoidCallback onDone;
  @override
  State<SiteImportCards> createState() => _SiteImportCardsState();
}

class _SiteImportCardsState extends State<SiteImportCards> {
  final user = TextEditingController();
  String? busy;
  String? error;

  Future<void> _go(String site, Future<SiteBatch> Function() read) async {
    setState(() {
      busy = site;
      error = null;
    });
    try {
      final b = await read();
      if (!mounted) return;
      if (b.entries.any((e) => e.ref?.startsWith('tmdb:') ?? false) && !Lookup.I.tmdb.ready) {
        setState(() => error = 'TV shows are looked up on TMDB. Add your TMDB key in Settings → Lookup first, then import again.');
        return;
      }
      if (b.entries.isEmpty) {
        setState(() => error = 'Nothing to import was found in ${b.files.isEmpty ? 'that' : b.files.join(', ')}.');
        return;
      }
      widget.onDone();
      startSiteImport(b);
    } catch (e) {
      if (mounted) setState(() => error = e is NetError ? e.message : '$e');
    } finally {
      if (mounted) setState(() => busy = null);
    }
  }

  Future<void> _files(String site) async {
    final f = await FilePicker.pickFiles(
      dialogTitle: 'Your ${importSites[site]} export',
      type: isPhone ? FileType.any : FileType.custom,
      allowedExtensions: isPhone ? null : ['csv', 'json', 'zip', 'gz'],
    );
    final paths = [for (final x in f) ?x.path];
    if (paths.isEmpty) return;
    await _go(site, () => readSiteFiles(site, paths));
  }

  @override
  Widget build(BuildContext context) {
    final memo = st.importMemo().values;
    String done(String site) {
      final mine = memo.where((r) => r.f['site'] == site);
      if (mine.isEmpty) return '';
      final n = <String, int>{};
      for (final r in mine) {
        n['${r.f['decision']}'] = (n['${r.f['decision']}'] ?? 0) + 1;
      }
      return 'Imported before: ${[
        if (n['added'] != null) '${n['added']} added',
        if (n['updated'] != null) '${n['updated']} updated',
        if (n['same'] != null) '${n['same']} already up to date',
        if (n['skipped'] != null) '${n['skipped']} left out',
      ].join(', ')}. Those are skipped next time (Settings → Data clears this).';
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (busy != null) ...[Progress(value: null, height: 3), const SizedBox(height: 8)],
      if (error != null) ...[Banner1(icon: Icons.info_outline, lead: 'Hmm', text: error!), const SizedBox(height: 10)],
      for (final site in importSites.keys)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(lk.rPanel), border: Border.all(color: tk.line)),
          child: Flex(
            direction: isPhone ? Axis.vertical : Axis.horizontal,
            crossAxisAlignment: isPhone ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
            children: [
              Flexible(
                fit: isPhone ? FlexFit.loose : FlexFit.tight,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SelectableText.rich(markdownSpan(siteHelp[site]!, ts(c: tk.sec, size: 12.5))),
                  if (done(site).isNotEmpty) ...[const SizedBox(height: 4), Text(done(site), style: ts(c: lk.acc, size: 12))],
                ]),
              ),
              const SizedBox(width: 12, height: 8),
              if (site == 'anilist')
                Row(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(width: isPhone ? 180 : 200, child: Field(controller: user, hint: 'Username', onSubmitted: (_) => _go(site, () => readAniListUser(user.text)))),
                  const SizedBox(width: 6),
                  Btn.primary('Import', onTap: busy != null ? null : () => _go(site, () => readAniListUser(user.text))),
                ])
              else
                Btn.primary('Choose files…', icon: Icons.upload_file, onTap: busy != null ? null : () => _files(site)),
            ],
          ),
        ),
    ]);
  }
}

// ---------------------------------------------------------------- matching

/// One title the import would add or change (several sites' entries for the
/// same title become one row).
class ImpRow {
  ImpRow(this.entries, this.m) : kind = (m.item as SiteEntry).book?.kind;

  /// A Goodreads book: what type of title it becomes.
  String? kind;
  BookInfo? get book => entries.first.book;

  /// The match was picked by hand, so its own name is used.
  bool byHand = false;
  final List<SiteEntry> entries;
  final MatchRow m;
  Title? have;
  bool include = true;
  late String status;
  String? start;
  String? end;
  int? rating;
  int? progress;
  final List<Run> runs = [];
  final List<String> notes = [];
  bool favourite = false;
  final List<DateChoice> dateChoices = [];
  final List<int> ratingChoices = [];
  int? season;

  /// The whole show's rating, on the first row of each show only.
  int? showRating;
  bool showFavourite = false;
  String? get showId {
    final id = have?.source == 'tmdb' ? have!.sourceId : (m.match?.source == 'tmdb' ? m.match!.sourceId : null);
    return RegExp(r'^tv:([^:]+)').firstMatch(id ?? '')?.group(1);
  }

  /// For a title you have: each change, and whether to make it.
  final Map<String, bool> changeOn = {};
  Map<String, (String, String)> changes = {};

  String get sites => {for (final e in entries) importSites[e.site] ?? e.site}.join(' · ');
  /// Dates were found for a title you have that has none.
  bool get offersDates => have != null && have!.start == null && have!.end == null && have!.status != S.planned && dateChoices.isNotEmpty;
  bool filled = false;
  String get section => m.local == null && m.match == null ? 'missing' : (have != null ? (changes.isEmpty && !offersDates ? 'same' : 'changes') : 'new');
}

/// Reads → leaves out what earlier imports already did → matches (a job with
/// progress) → the review.
void startSiteImport(SiteBatch b) {
  final memo = st.importMemo();
  final fresh = b.entries.where((e) => !memo.containsKey(e.memoKey)).toList();
  final before = b.entries.length - fresh.length;
  final name = importSites[b.site] ?? b.site;
  if (fresh.isEmpty) {
    toast('Everything in that $name import was imported before ($before titles). Settings → Data can forget it.');
    return;
  }
  Jobs.I.add(Job('Matching ${fresh.length} titles from $name', (j) async {
    // Seasons first (what was imported before still counts as watched).
    await resolveSeasons(b.entries, Lookup.I.tmdb.seasonNumbers, onShow: (i, n, show) async {
      j.progress(i, total: n + fresh.length, detail: 'Finding the seasons of $show');
      return j.checkpoint();
    });
    fresh.removeWhere((e) => !b.entries.contains(e));
    final rows = [for (final e in fresh) MatchRow(e)];
    for (var i = 0; i < rows.length; i++) {
      if (!await j.checkpoint()) break;
      j.progress(i, total: rows.length, detail: rows[i].item.name);
      final e = rows[i].item as SiteEntry;
      if (e.unresolved != null || ((e.nextSeason || e.seasonId != null) && e.season == null)) {
        rows[i].error = e.unresolved ?? 'Its season wasn\'t looked up.';
      } else if (e.book != null) {
        await matchBook(rows[i]);
      } else {
        await matchOne(rows[i]);
      }
    }
    j.progress(rows.length, total: rows.length);
    final ctx = navKey.currentContext;
    if (ctx != null && ctx.mounted) {
      showDialog<void>(context: ctx, barrierColor: Colors.black54, barrierDismissible: false, builder: (_) => SiteReview(site: b.site, rows: _group(rows), before: before));
    }
    return 'Matched ${rows.where((r) => r.match != null || r.local != null).length} of ${rows.length} from $name · check them before anything is added';
  }, canPause: true));
}

/// A Goodreads book: one you have (by name and author, or the same number of
/// the same series), else found on Open Library or Google Books.
Future<void> matchBook(MatchRow r) async {
  final e = r.item as SiteEntry;
  final b = e.book!;
  r.error = null;
  r.confidence = 1;
  final names = {normTitle(b.title), normTitle(b.title.split(RegExp(r':\s')).first)};
  final kinds = {b.kind, 'book'};
  for (final t in st.titles) {
    if (!kinds.contains(t.media)) continue;
    final sr = st.seriesOf(t);
    final samePart = b.part != null && sr != null && t.seriesNo == b.part && normTitle(sr.name) == normTitle(b.series!);
    final sameName = [t.name, ...t.altNames].any((n) => normTitle(n) == names.first) || (names.contains(normTitle(t.name)) && t.creators.isNotEmpty);
    if (samePart || (sameName && sameAuthor(b.author, t.creators))) {
      r.local = t;
      return;
    }
  }
  final m = await findBook(b);
  r.match = m.found;
  r.confidence = m.confidence;
  r.others = m.others;
  r.error = m.error;
  if (m.error != null) e.unresolved = m.error;
}

/// The title you have for a row's match. Open Library files every volume of
/// some manga under one entry, so a volume only counts if it's the same one.
Title? haveFor(ImpRow r) {
  final f = r.m.match;
  if (f == null) return null;
  final t = st.findBySource(f.source, f.sourceId);
  final b = r.book;
  if (t == null || b == null || b.part == null || r.byHand) return t;
  return t.seriesNo == b.part || normTitle(t.name) == normTitle(b.title) ? t : null;
}

/// Puts imported books on their series' pages: a series you have, or a new one
/// once there are two or more books of it.
int groupBookSeries(List<(String id, BookInfo b, String kind)> done) {
  final by = <String, List<(String, BookInfo, String)>>{};
  for (final x in done) {
    if (x.$2.series != null) (by['${normTitle(x.$2.series!)}|${x.$3}'] ??= []).add(x);
  }
  var made = 0;
  st.batch(() {
    for (final es in by.values) {
      final free = es.where((x) => st.title(x.$1)?.seriesId == null).toList();
      if (free.isEmpty) continue;
      final name = es.first.$2.series!, kind = es.first.$3;
      var sid = st.allSeries.where((s) => s.media == kind && normTitle(s.name) == normTitle(name)).map((s) => s.id).firstOrNull ??
          es.map((x) => st.title(x.$1)?.seriesId).whereType<String>().firstOrNull;
      if (sid == null) {
        if (free.length < 2) continue;
        free.sort((a, b) => (a.$2.part ?? 1e9).compareTo(b.$2.part ?? 1e9));
        final t = st.title(free.first.$1)!;
        sid = st.seriesFor({
          'name': name,
          'media': kind,
          if (t.coverUrl.isNotEmpty) 'cover': t.coverUrl,
          for (final k in ['creators', 'genres', 'release', 'studios'])
            if (t.f[k] != null) k: t.f[k],
        });
        made++;
      }
      for (final (id, b, _) in free) {
        final t = st.title(id);
        if (t == null) continue;
        // A box set has no number: it goes at the end.
        b.part == null ? st.update(t, {'series': sid}, kind: 'series') : st.joinSeries(t, sid, b.part!);
      }
    }
  });
  return made;
}

/// Entries that matched the same title become one row; the row's tab, dates
/// and rating are worked out, with the other dates and ratings to pick from.
List<ImpRow> _group(List<MatchRow> ms) {
  final by = <String, ImpRow>{};
  final out = <ImpRow>[];
  for (final m in ms) {
    final e = m.item as SiteEntry;
    final key = m.local != null ? 'local:${m.local!.id}' : (m.match != null ? '${m.match!.source}:${m.match!.sourceId}:${e.season ?? e.book?.part ?? ''}' : null);
    if (key != null && by.containsKey(key)) {
      by[key]!.entries.add(e);
      continue;
    }
    final r = ImpRow([e], m);
    if (key != null) by[key] = r;
    out.add(r);
  }
  final rated = <String>{};
  for (final r in out) {
    settleRow(r);
    // Once a show is enough for the show's own rating.
    if ((r.showRating != null || r.showFavourite) && r.showId != null && !rated.add(r.showId!)) {
      for (final e in r.entries) {
        e.showRating = null;
        e.showFavourite = false;
      }
      settleRow(r);
    }
  }
  return out;
}

/// Works out a row from its entries (and what you already have).
void settleRow(ImpRow r) {
  final es = r.entries;
  const order = [S.completed, S.progress, S.hold, S.dropped, S.planned];
  r.status = order.firstWhere((s) => es.any((e) => e.status == s), orElse: () => S.planned);
  r.dateChoices
    ..clear()
    ..addAll(mergeDates([for (final e in es) ...e.dates]));
  final best = r.dateChoices.where((d) => d.auto).firstOrNull;
  r.filled = false;
  r.start = best == null ? null : best.start ?? best.end;
  r.end = best == null ? null : (r.status == S.completed ? best.end ?? best.start : best.end);
  r.ratingChoices
    ..clear()
    ..addAll({for (final e in es) ?e.rating});
  r.rating = r.ratingChoices.firstOrNull;
  r.progress = es.map((e) => e.progress).whereType<int>().fold<int?>(null, (a, b) => a == null || b > a ? b : a);
  r.runs
    ..clear()
    ..addAll(es.map((e) => e.runs).fold<List<Run>>([], (a, b) => b.length > a.length ? b : a));
  r.notes
    ..clear()
    ..addAll({for (final e in es) ?e.note});
  r.season = es.map((e) => e.season).whereType<int>().firstOrNull;
  r.favourite = es.any((e) => e.favourite);
  r.showRating = es.map((e) => e.showRating).whereType<int>().firstOrNull;
  r.showFavourite = es.any((e) => e.showFavourite);
  r.have = r.m.local ?? haveFor(r);
  diffRow(r);
  if (r.section == 'missing') r.include = false;
}

/// What would change on a title you already have (only what's new or different).
void diffRow(ImpRow r) {
  final t = r.have;
  r.changes = {};
  if (t == null) return;
  String day(String? d) => d == null ? 'not set' : fullDayLabel(Day.tryParse(d)!);
  if (r.status != t.status && !(t.status == S.completed && r.status == S.planned)) r.changes['status'] = (S.tabName(t.status), S.tabName(r.status));
  if (r.start != null && r.start != t.start?.toString()) r.changes['start'] = (day(t.start?.toString()), day(r.start));
  if (r.end != null && r.end != t.end?.toString()) r.changes['end'] = (day(t.end?.toString()), day(r.end));
  if (r.rating != null && r.rating != t.rating) r.changes['rating'] = (t.rating == null ? 'none' : '${t.rating}/10', '${r.rating}/10');
  if (r.runs.length > t.runs.length) r.changes['runs'] = ('${t.runs.length}', '${r.runs.length}');
  if (r.progress != null && r.progress! > t.progress) r.changes['progress'] = ('${t.progress}', '${r.progress}');
  final show = st.seriesOf(t);
  if (r.showRating != null && r.showRating != show?.rating) r.changes['showRating'] = (show?.rating == null ? 'none' : '${show!.rating}/10', '${r.showRating}/10');
  if (r.showFavourite && !(show?.favourite ?? false)) r.changes['showFavourite'] = ('', 'yes');
  if (r.favourite && !t.favourite) r.changes['favourite'] = ('', 'yes');
  final existingNotes = st.notesOf(t.id).map((n) => n.text).toSet();
  if (r.notes.any((n) => !existingNotes.contains(n))) r.changes['note'] = ('', r.notes.firstWhere((n) => !existingNotes.contains(n)));
  for (final k in r.changes.keys) {
    r.changeOn.putIfAbsent(k, () => true);
  }
}

// ---------------------------------------------------------------- the review

/// Puts a TMDB show's seasons on one series page, and rates the show itself.
Future<void> groupShow(String showId, int? rating, {bool favourite = false}) async {
  final parts = st.seasonsOfShow('tmdb', 'tv:$showId');
  if (parts.isEmpty) return;
  var sid = parts.map((t) => t.seriesId).whereType<String>().firstOrNull;
  if (sid == null) {
    Map<String, Object?> f;
    try {
      f = (await Lookup.I.tmdb.details(Found(source: 'tmdb', sourceId: 'tv:$showId', name: parts.first.name, media: 'tv'))).toFields();
    } catch (_) {
      // Offline: what its first season says will do.
      f = {...parts.first.f, 'name': parts.first.name.split(' — ').first, 'source': 'tmdb', 'sourceId': 'tv:$showId'};
    }
    sid = st.seriesFor(f);
  }
  st.batch(() {
    for (final t in parts.where((t) => t.seriesId == null)) {
      st.joinSeries(t, sid!, int.tryParse(t.sourceId!.split(':s').last) ?? st.nextPartNo(sid));
    }
    final x = st.series(sid);
    final f = {
      if (rating != null && x?.rating != rating) 'rating': rating,
      if (favourite && !(x?.favourite ?? true)) 'favourite': true,
    };
    if (x != null && f.isNotEmpty) st.update(x, f, kind: 'import', source: 'import');
  });
}

class SiteReview extends StatefulWidget {
  const SiteReview({super.key, required this.site, required this.rows, required this.before});
  final String site;
  final List<ImpRow> rows;
  final int before;
  @override
  State<SiteReview> createState() => _SiteReviewState();
}

/// Presses Apply on the open site review (for the self-test).
VoidCallback? applyOpenSiteReview;
void Function(String label)? fillOpenSiteReview;

class _SiteReviewState extends State<SiteReview> {
  late String section = _count('new') > 0 ? 'new' : (_count('changes') > 0 ? 'changes' : 'missing');
  final q = TextEditingController();

  /// Also make lists out of your own Goodreads shelves.
  bool shelves = false;
  late final Set<String> shelfNames = {for (final r in widget.rows) for (final e in r.entries) ...?e.book?.shelves};

  int _count(String s) => widget.rows.where((r) => r.section == s).length;

  @override
  void initState() {
    super.initState();
    applyOpenSiteReview = _apply;
    fillOpenSiteReview = (l) => _fill(widget.rows, l);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final words = q.text.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final rows = widget.rows.where((r) => r.section == section && words.every((w) => _name(r).toLowerCase().contains(w) || r.entries.first.name.toLowerCase().contains(w))).toList();
    final adding = widget.rows.where((r) => r.include && r.section == 'new').length;
    final changing = widget.rows.where((r) => r.include && r.section == 'changes' && r.changeOn.values.any((v) => v)).length;
    final leaving = widget.rows.where((r) => !r.include && r.section != 'same').length;
    final name = importSites[widget.site] ?? widget.site;
    return Dialog(
      backgroundColor: tk.panel,
      insetPadding: EdgeInsets.all(isPhone ? 6 : 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(lk.rPanel), side: BorderSide(color: tk.line2)),
      child: SizedBox(
        width: isPhone ? size.width - 12 : (size.width - 48).clamp(760, 1400),
        height: isPhone ? size.height - 12 : (size.height - 48).clamp(500, 940),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text('Importing from $name', style: ts(size: 16, w: FontWeight.w700))),
              IconBtn(Icons.close, tooltip: 'Close without importing (nothing is remembered)', onTap: () => Navigator.pop(context)),
            ]),
            Text(
              'Nothing changes until you press Import. Untick anything to leave it out; what you leave out is remembered too, so the next import from $name skips it.${widget.before > 0 ? ' ${widget.before} titles imported before were skipped.' : ''}',
              style: ts(c: tk.sec, size: 12.5),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Seg<String>(
                value: section,
                items: [
                  ('new', 'New  ${_count('new')}'),
                  ('changes', 'More info for ones you have  ${_count('changes')}'),
                  ('missing', 'Not found  ${_count('missing')}'),
                  ('same', 'Already up to date  ${_count('same')}'),
                ],
                onChanged: (v) => setState(() => section = v),
              ),
              SizedBox(width: isPhone ? double.infinity : 220, child: Field(controller: q, hint: 'Search these', icon: Icons.search, onChanged: (_) => setState(() {}))),
              if (section != 'same') ...[
                Btn.ghost('Tick all', dense: true, onTap: () => setState(() {
                      for (final r in rows) {
                        if (r.section != 'missing' || r.m.match != null) r.include = true;
                      }
                    })),
                Btn.ghost('Untick all', dense: true, onTap: () => setState(() {
                      for (final r in rows) {
                        r.include = false;
                      }
                    })),
              ],
            ]),
            if (section != 'same' && section != 'missing') _fillBar(rows),
            if (shelfNames.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  Checkbox(value: shelves, onChanged: (v) => setState(() => shelves = v ?? false)),
                  Expanded(
                    child: Text(
                      'Also make lists from your ${shelfNames.length} own shel${shelfNames.length == 1 ? 'f' : 'ves'}: ${shelfNames.take(8).join(', ')}${shelfNames.length > 8 ? '…' : ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ts(c: tk.sec, size: 12.5),
                    ),
                  ),
                ]),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: rows.isEmpty
                  ? Center(child: Text(section == 'same' ? 'None.' : 'Nothing here.', style: ts(c: tk.faint)))
                  : ListView.builder(itemCount: rows.length, itemBuilder: (_, i) => _row(rows[i], i)),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(['$adding to add', '$changing to update', '$leaving left out'].join(' · '), style: ts(c: tk.sec)),
              Btn.primary('Import', icon: Icons.download_done, onTap: _apply),
            ]),
          ]),
        ),
      ),
    );
  }

  String _name(ImpRow r) => r.have?.name ?? (r.book != null && !r.byHand && r.m.match != null ? r.book!.title : r.m.match?.name) ?? r.entries.first.name;

  Widget _row(ImpRow r, int i) {
    final f = r.m.match;
    final t = r.have;
    final e = r.entries.first;
    final cover = t?.coverUrl ?? f?.cover ?? e.cover ?? '';
    final media = t?.media ?? r.kind ?? f?.media ?? e.media ?? 'movie';
    final mt = mediaOf(media);
    final head = Row(children: [
      if (r.section != 'same')
        Checkbox(value: r.include, onChanged: r.section == 'missing' && f == null ? null : (v) => setState(() => r.include = v ?? false)),
      SizedBox(width: 40, height: 60, child: CoverImage(cover, media: media, small: true)),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_name(r), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w600, c: f == null && t == null ? tk.danger : null)),
          Text(
            [
              'From ${r.sites}: "${e.name}"${e.year != null ? ' (${e.year})' : ''}${r.season != null ? ' · Season ${r.season}' : ''}${r.book?.series != null ? ' · ${r.book!.series}${r.book!.part == null ? '' : ' #${r.book!.part}'}' : ''}',
              if (t == null && f != null) [f.format ?? mt.name, if (f.year != null) '${f.year}', Lookup.I.byId(f.source)?.name ?? (f.source == 'goodreads' ? 'details from your file, no cover (the book sites don\'t have it)' : '')].where((x) => x.isNotEmpty).join(' · '),
              if (t != null) 'In your ${S.tabName(t.status)}',
              if (r.m.local == null && f != null && r.m.confidence < 0.75) 'check this match',
              if (t == null && f == null) ?r.m.error,
            ].join('  ·  '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ts(c: r.m.local == null && f != null && r.m.confidence < 0.75 ? tk.warn : tk.faint, size: 11.5),
          ),
        ]),
      ),
      if (t == null) ...[
        if (r.m.others.length > 1) Builder(builder: (b) => Btn('Other matches', dense: true, onTap: () => _others(b, r))),
        const SizedBox(width: 6),
        Btn('Search', dense: true, icon: Icons.search, onTap: () => _search(r)),
      ],
    ]);
    Widget body;
    if (r.section == 'changes') {
      body = Wrap(spacing: 6, runSpacing: 6, children: [
        for (final c in r.changes.entries)
          FilterChip(
            selected: r.changeOn[c.key] ?? true,
            onSelected: (v) => setState(() => r.changeOn[c.key] = v),
            label: Text(
              switch (c.key) {
                'status' => 'Tab: ${c.value.$1} → ${c.value.$2}',
                'start' => 'Started: ${c.value.$1} → ${c.value.$2}',
                'end' => 'Finished: ${c.value.$1} → ${c.value.$2}',
                'rating' => 'Rating: ${c.value.$1} → ${c.value.$2}',
                'showRating' => 'Whole show: ${c.value.$1} → ${c.value.$2}',
                'showFavourite' => 'Mark the whole show as a favourite',
                'runs' => 'Earlier ${mt.group == 'read' ? 'reads' : mt.group == 'play' ? 'playthroughs' : 'watches'}: ${c.value.$1} → ${c.value.$2}',
                'progress' => 'Progress: ${c.value.$1} → ${c.value.$2} ${mt.units}',
                'favourite' => 'Mark as a favourite',
                _ => 'Add note: "${c.value.$2.length > 40 ? '${c.value.$2.substring(0, 40)}…' : c.value.$2}"',
              },
              style: ts(size: 12),
            ),
          ),
        if (r.dateChoices.isNotEmpty) ...[_dateBtn(r, true), _dateBtn(r, false)],
        if (r.dateChoices.length > 1 || r.dateChoices.any((d) => !d.auto)) _dateChoice(r),
        if (r.ratingChoices.length > 1) _ratingChoice(r),
      ]);
    } else if (r.section == 'new') {
      body = _editors(r, mt);
    } else {
      body = const SizedBox.shrink();
    }
    return Opacity(
      opacity: r.include || r.section == 'same' ? 1 : 0.5,
      child: Container(
        margin: const EdgeInsets.only(bottom: 5),
        padding: const EdgeInsets.fromLTRB(4, 6, 10, 8),
        decoration: BoxDecoration(color: i.isOdd ? tk.raised.withValues(alpha: 0.5) : tk.raised, borderRadius: BorderRadius.circular(lk.rControl)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          head,
          if (r.section == 'new' || r.section == 'changes') Padding(padding: EdgeInsets.only(left: isPhone ? 4 : 92, top: 6), child: body),
        ]),
      ),
    );
  }

  /// The tab, dates, rating and rewatches a new title gets.
  Widget _editors(ImpRow r, MediaType mt) {
    return Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (r.kind != null)
        Drop<String>(
          value: r.kind!,
          tooltip: 'What type of title it is. Goodreads doesn\'t say, so this is worked out from your shelves, its name and its publisher.',
          items: [for (final k in ['book', 'lightnovel', 'webnovel', 'manga', 'comic']) (k, mediaOf(k).name)],
          onChanged: (v) => setState(() => r.kind = v),
        ),
      Drop<String>(value: r.status, items: [for (final s in S.all) (s, S.label(s, mt))], onChanged: (v) => setState(() => r.status = v)),
      _dateBtn(r, true),
      _dateBtn(r, false),
      Drop<int>(value: r.rating ?? 0, prefix: 'Rating: ', items: [(0, 'none'), for (var n = 10; n >= 1; n--) (n, '$n/10')], onChanged: (v) => setState(() => r.rating = v == 0 ? null : v)),
      if (r.showRating != null && r.showId != null)
        Drop<int>(value: r.showRating!, prefix: 'Whole show: ', items: [(0, 'none'), for (var n = 10; n >= 1; n--) (n, '$n/10')], onChanged: (v) => setState(() => r.showRating = v)),
      if (r.dateChoices.length > 1 || r.dateChoices.any((d) => !d.auto)) _dateChoice(r),
      if (r.runs.isNotEmpty) Text('+ ${r.runs.length} earlier ${mt.group == 'read' ? 'read${r.runs.length == 1 ? '' : 's'}' : 'watch${r.runs.length == 1 ? '' : 'es'}'}', style: ts(c: tk.sec, size: 12)),
      if (r.progress != null && r.progress! > 0) Text('${r.progress} ${mt.units}', style: ts(c: tk.sec, size: 12)),
      if (r.favourite) Text('♥ favourite', style: ts(c: tk.sec, size: 12)),
      if (r.showFavourite) Text('♥ whole show', style: ts(c: tk.sec, size: 12)),
      if (r.notes.isNotEmpty) Tooltip(message: r.notes.first, child: Text('+ note', style: ts(c: tk.sec, size: 12))),
    ]);
  }

  static String _dayOf(String d) => fullDayLabel(Day.tryParse(d)!);

  /// Started or Finished: one of the dates found, any other day, or none.
  Widget _dateBtn(ImpRow r, bool start) => Builder(
        builder: (b) {
          final v = start ? r.start : r.end;
          final label = start ? 'Started' : 'Finished';
          return Btn('$label ${v == null ? 'not set' : _dayOf(v)}', icon: Icons.event_outlined, dense: true, onTap: () async {
            void set(String? x) => setState(() {
                  start ? r.start = x : r.end = x;
                  r.filled = false;
                  diffRow(r);
                });
            var pick = 'other';
            if (r.dateChoices.isNotEmpty) {
              final got = await menuAt(b, [
                for (var k = 0; k < r.dateChoices.length; k++)
                  ('${_dayOf(start ? r.dateChoices[k].start ?? r.dateChoices[k].day : r.dateChoices[k].day)} · ${r.dateChoices[k].label}', Icons.event_outlined, '$k'),
                ('Another date…', Icons.edit_calendar_outlined, 'other'),
                if (v != null) ('No date', Icons.close, 'none'),
              ], width: 420);
              if (got == null) return;
              pick = got;
            }
            if (pick == 'none') return set(null);
            if (pick == 'other') {
              if (!b.mounted) return;
              final got = await pickDate(b, v == null ? null : Day.tryParse(v), label);
              if (got != null) set(got.$1 ? null : got.$2.toString());
              return;
            }
            final c = r.dateChoices[int.parse(pick)];
            set(start ? c.start ?? c.end : c.day);
          });
        },
      );

  void _use(ImpRow r, DateChoice c) {
    r.start = c.start ?? c.end;
    r.end = r.status == S.completed ? c.end ?? c.start : (c.auto ? c.end : null);
    diffRow(r);
  }

  bool _empty(ImpRow r) => r.status != S.planned && r.start == null && r.end == null && (r.have == null || r.offersDates);

  void _fill(List<ImpRow> rows, String label) => setState(() {
        for (final r in rows.where(_empty).toList()) {
          final c = r.dateChoices.where((c) => c.label == label).firstOrNull;
          if (c == null) continue;
          _use(r, c);
          r.filled = true;
        }
      });

  /// For all the titles shown that have no dates: use one kind of date the site had.
  Widget _fillBar(List<ImpRow> rows) {
    final empty = rows.where(_empty);
    final n = <String, int>{};
    for (final r in empty) {
      for (final l in {for (final c in r.dateChoices) c.label}) {
        n[l] = (n[l] ?? 0) + 1;
      }
    }
    final filled = rows.where((r) => r.filled).toList();
    if (n.isEmpty && filled.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (n.isNotEmpty) ...[
          Text('${empty.length} here have no dates.', style: ts(c: tk.sec, size: 12.5)),
          Builder(
            builder: (b) => Btn('Fill empty dates from…', icon: Icons.event_available_outlined, dense: true, onTap: () async {
              final pick = await menuAt(b, [for (final e in n.entries) ('${e.key} (${e.value})', Icons.event_outlined, e.key)], width: 420);
              if (pick == null) return;
              _fill(rows, pick);
            }),
          ),
        ],
        if (filled.isNotEmpty)
          Btn.ghost('Take back ${filled.length} filled dates', dense: true, onTap: () => setState(() {
                for (final r in filled) {
                  r.start = r.end = null;
                  r.filled = false;
                  diffRow(r);
                }
              })),
      ]),
    );
  }

  /// More than one date for it (a diary date, a check-in, the day rated…): one for both.
  Widget _dateChoice(ImpRow r) => Builder(
        builder: (b) => Btn('${r.dateChoices.length} date${r.dateChoices.length == 1 ? '' : 's'} found', icon: Icons.event_repeat, dense: true, onTap: () async {
          final pick = await menuAt(b, [
            for (var k = 0; k < r.dateChoices.length; k++)
              (
                '${r.dateChoices[k].end != null ? fullDayLabel(Day.tryParse(r.dateChoices[k].end)!) : fullDayLabel(Day.tryParse(r.dateChoices[k].start)!)} · ${r.dateChoices[k].label}',
                Icons.event_outlined,
                '$k'
              ),
          ], width: 380);
          if (pick == null) return;
          final c = r.dateChoices[int.parse(pick)];
          setState(() {
            _use(r, c);
            r.filled = false;
          });
        }),
      );

  Widget _ratingChoice(ImpRow r) => Builder(
        builder: (b) => Btn('${r.ratingChoices.length} ratings found', icon: Icons.star_outline, dense: true, onTap: () async {
          final pick = await menuAt(b, [for (final v in r.ratingChoices) ('$v/10', Icons.star_outline, '$v')], width: 200);
          if (pick == null) return;
          setState(() {
            r.rating = int.parse(pick);
            diffRow(r);
          });
        }),
      );

  Future<void> _others(BuildContext b, ImpRow r) async {
    final pick = await menuAt(b, [
      for (var k = 0; k < r.m.others.length; k++)
        ('${r.m.others[k].name} · ${[r.m.others[k].format ?? mediaOf(r.m.others[k].media).name, if (r.m.others[k].year != null) '${r.m.others[k].year}'].join(' · ')}', mediaIcon(r.m.others[k].media), '$k'),
    ], width: 440);
    if (pick == null) return;
    setState(() {
      r.m.match = r.m.others[int.parse(pick)];
      r.m.confidence = 1;
      r.m.local = null;
      r.byHand = true;
      settleRow(r);
      r.include = true;
    });
  }

  Future<void> _search(ImpRow r) async {
    final q0 = await ask(context, 'Search for the right one', initial: r.entries.first.name, confirmLabel: 'Search');
    if (q0 == null || q0.trim().isEmpty) return;
    await matchOne(r.m, query: q0);
    if (!mounted) return;
    setState(() {
      r.byHand = r.m.match != null;
      settleRow(r);
      if (r.m.match != null) r.include = true;
    });
  }

  void _apply() {
    final rows = widget.rows;
    final site = widget.site;
    final makeLists = shelves;
    Navigator.pop(context);
    Jobs.I.add(Job('Importing from ${importSites[site] ?? site}', (j) async {
      var added = 0, updated = 0, left = 0, failed = 0;
      final memo = st.importMemo();
      // Shows with a season added, or a rating of their own: show → that rating.
      final shows = <String, int?>{};
      final hearts = <String>{};
      final books = <(String, BookInfo, String)>[];
      for (var i = 0; i < rows.length; i++) {
        if (!await j.checkpoint()) break;
        final r = rows[i];
        j.progress(i, total: rows.length, detail: _name(r));
        void remember(String decision, String? id) {
          for (final e in r.entries) {
            st.rememberImport(e.site, e.key, decision, titleId: id, memo: memo);
          }
        }

        switch (r.section) {
          case 'same':
            remember('same', r.have?.id);
          case 'missing':
            // Its lookup failed: leave it for next time.
            if (!r.entries.any((e) => e.unresolved != null)) remember('skipped', null);
            left++;
          case 'changes':
            if (!r.include || !r.changeOn.values.any((v) => v)) {
              remember('skipped', r.have!.id);
              left++;
              break;
            }
            st.batch(() {
              final t = st.title(r.have!.id)!;
              bool on(String k) => r.changes.containsKey(k) && (r.changeOn[k] ?? true);
              final was = t.status, start0 = t.start?.toString(), end0 = t.end?.toString();
              if (on('status')) st.setStatus(t, r.status);
              final now = st.title(t.id)!;
              st.update(now, {
                // Changing tab fills in today's date: put back what it was.
                if (on('status') && r.status == S.completed) 'end': end0,
                if (on('status') && r.status == S.progress && was != S.completed) 'start': start0,
                if (on('start')) 'start': r.start,
                if (on('end')) 'end': r.end,
                if (on('rating')) 'rating': r.rating,
                if (on('progress')) 'progress': r.progress,
                if (on('favourite')) 'favourite': true,
                if (on('runs')) 'runs': [...now.runs, ...r.runs.skip(now.runs.length)].map((x) => x.toJson()).toList(),
              }, kind: 'import', source: 'import');
              if (on('note')) {
                for (final n in r.notes) {
                  st.addNote(t.id, n);
                }
              }
              if (on('showRating') && r.showId != null) shows[r.showId!] = r.showRating;
              if (on('showFavourite') && r.showId != null) {
                shows.putIfAbsent(r.showId!, () => null);
                hearts.add(r.showId!);
              }
              if (r.book != null) books.add((t.id, r.book!, t.media));
              remember('updated', t.id);
            });
            updated++;
          default:
            if (!r.include) {
              remember('skipped', null);
              left++;
              break;
            }
            var f = r.m.match!;
            try {
              if (f.source == 'tmdb' && f.media == 'tv' && f.sourceId.split(':').length == 2) {
                f = await Lookup.I.tmdb.season(f.sourceId.split(':')[1], r.season ?? 1);
              } else if (!f.detailed) {
                f = await Lookup.I.details(f);
              }
            } catch (e) {
              failed++;
            }
            r.m.match = f;
            final have = haveFor(r);
            if (have != null) {
              remember('same', have.id);
              if (r.showId != null && (r.showRating ?? 0) > 0) shows[r.showId!] = r.showRating;
              continue;
            }
            st.batch(() {
              final id = st.addTitle({
                ...f.toFields(),
                if (r.book != null) ..._bookFields(r, f),
                if (r.start != null) 'start': r.start,
                if (r.end != null && r.status == S.completed) 'end': r.end,
                if (r.rating != null) 'rating': r.rating,
                if (r.progress != null && r.status != S.completed) 'progress': r.progress,
                if (r.runs.isNotEmpty) 'runs': [for (final x in r.runs) x.toJson()],
                if (r.favourite) 'favourite': true,
              }, status: r.status, source: 'import', dates: false);
              if (r.book != null) books.add((id, r.book!, r.kind!));
              for (final n in r.notes) {
                st.addNote(id, n);
              }
              remember('added', id);
            });
            if (r.showId != null && r.showFavourite) hearts.add(r.showId!);
            if (r.showId != null) shows[r.showId!] = shows[r.showId!] ?? (r.showRating == 0 ? null : r.showRating);
            added++;
        }
      }
      // Each show gets its page, with its seasons in it and its own rating.
      var k = 0;
      for (final MapEntry(key: id, value: rating) in shows.entries) {
        j.progress(rows.length + k++, total: rows.length + shows.length, detail: 'Grouping seasons');
        await groupShow(id, rating, favourite: hearts.contains(id));
      }
      final series = groupBookSeries(books);
      if (makeLists) _shelfLists(books);
      j.progress(rows.length + shows.length, total: rows.length + shows.length);
      final msg = 'Imported from ${importSites[site] ?? site}: $added added, $updated updated, $left left out${series > 0 ? ' · $series series page${series == 1 ? '' : 's'} made' : ''}${failed > 0 ? ' · $failed with fewer details (their lookups failed)' : ''}';
      toast(msg);
      return msg;
    }, canPause: true));
  }
}

/// What a Goodreads book gets over the looked-up details: the name you know it
/// by, its type, and your edition's pages.
Map<String, Object?> _bookFields(ImpRow r, Found f) {
  final b = r.book!;
  final kind = r.kind!;
  final own = !r.byHand && f.name != b.title;
  return {
    'media': kind,
    if (own) 'name': b.title,
    if (own) 'edited': ['name'],
    if (own) 'altNames': {f.name, ...f.altNames}.toList(),
    // Manga and light novels count chapters, which neither site knows.
    'total': kind == 'book' ? (r.byHand ? f.total ?? b.pages : b.pages ?? f.total) : null,
    'format': kind == 'book' ? 'Book' : 'Volume',
    // Volumes are often filed in Japanese: the author the way Goodreads has it.
    if (b.author.isNotEmpty && !f.creators.any((c) => RegExp('[a-zA-Z]{3}').hasMatch(c) && sameAuthor(b.author, [c]))) 'creators': [b.author],
    // First published, not when this translation was.
    if (b.year != null && (f.year == null || b.year! < f.year!)) 'release': '${b.year}',
  };
}

/// Your own shelves as lists (added to a list of the same name if there is one).
void _shelfLists(List<(String, BookInfo, String)> books) {
  final by = <String, List<String>>{};
  for (final (id, b, _) in books) {
    for (final s in b.shelves) {
      (by[s] ??= []).add(id);
    }
  }
  st.batch(() {
    for (final MapEntry(key: name, value: ids) in by.entries) {
      final have = st.lists.where((l) => normTitle(l.name) == normTitle(name)).firstOrNull;
      if (have != null) {
        st.addToList(have, ids);
      } else {
        st.create(T.list, {'name': name, 'items': ids, 'order': st.nextOrder(st.lists)}, source: 'import');
      }
    }
  });
}
