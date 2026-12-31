import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart' hide Title;

import '../core/dates.dart';
import '../core/imports.dart';
import '../core/jobs.dart';
import '../core/lookup.dart';
import '../core/model.dart';
import '../core/net.dart';
import '../core/platform.dart';
import 'app.dart';
import 'common.dart';
import 'cover.dart';
import 'site_import_page.dart' show SiteImportCards;
import 'title_panel.dart' show pickDate;
import 'widgets.dart';

// ---------------------------------------------------------------- importing from other sites

Future<void> showImport(BuildContext context) => showDialog<void>(context: context, barrierColor: Colors.black54, builder: (_) => const _ImportDialog());

class _ImportDialog extends StatefulWidget {
  const _ImportDialog();
  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  final user = TextEditingController();
  final steam = TextEditingController();
  final search = TextEditingController();
  ImportBatch? batch;
  bool loading = false;
  String? error;
  String list = '';
  String media = '';
  bool hideHave = true;

  Future<void> _load(Future<ImportBatch> Function() f) async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final b = await f();
      if (!mounted) return;
      setState(() {
        batch = b;
        list = '';
        media = '';
        if (b.items.isEmpty) error = b.note ?? 'Nothing was found in that.';
      });
    } catch (e) {
      if (mounted) setState(() => error = e is NetError ? e.message : '$e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _file([String? path]) async {
    if (path == null) {
      final f = await FilePicker.pickFiles(dialogTitle: 'Choose an export file', type: FileType.custom, allowedExtensions: ['csv', 'xml', 'json', 'txt', 'gz']);
      path = f.isEmpty ? null : f.first.path;
    }
    if (path == null) return;
    await _load(() => importFile(path!));
  }

  Title? _have(ImportItem it) {
    final f = it.found;
    if (f != null) {
      final s = st.findBySource(f.source, f.sourceId);
      if (s != null) return s;
    }
    return st.findByName(it.name.split(' — ').first, year: it.year, media: it.media);
  }

  List<ImportItem> get shown {
    final b = batch;
    if (b == null) return const [];
    final q = search.text.trim().toLowerCase();
    return b.items.where((it) {
      if (list.isNotEmpty && it.list != list) return false;
      if (media.isNotEmpty && it.media != media) return false;
      if (q.isNotEmpty && !it.name.toLowerCase().contains(q)) return false;
      if (hideHave && _have(it) != null) return false;
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return Dialog(
      backgroundColor: tk.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(lk.rPanel), side: BorderSide(color: tk.line2)),
      child: SizedBox(
        width: (size.width - 48).clamp(600, 1100),
        height: (size.height - 48).clamp(480, 860),
        child: DropTarget(
          onDragDone: (d) {
            if (d.files.isNotEmpty) _file(d.files.first.path);
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: batch == null || batch!.items.isEmpty ? _start() : _pick(),
          ),
        ),
      ),
    );
  }

  Widget _start() {
    Widget card(String title, String body, Widget action) => Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(lk.rPanel), border: Border.all(color: tk.line)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: ts(w: FontWeight.w700)),
                const SizedBox(height: 2),
                SelectableText.rich(markdownSpan(body, ts(c: tk.sec, size: 12.5))),
              ]),
            ),
            const SizedBox(width: 12),
            action,
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Text('Import from another site', style: ts(size: 16, w: FontWeight.w700)),
        const Spacer(),
        IconBtn(Icons.close, tooltip: 'Close', onTap: () => Navigator.pop(context)),
      ]),
      const SizedBox(height: 4),
      Text('Everything is read once: nothing syncs with those sites afterwards, and nothing is sent back.', style: ts(c: tk.sec)),
      const SizedBox(height: 12),
      if (loading) ...[Progress(value: null, height: 3), const SizedBox(height: 8)],
      if (error != null) ...[Banner1(icon: Icons.info_outline, lead: 'Hmm', text: error!), const SizedBox(height: 10)],
      Expanded(
        child: ListView(children: [
          Text('Bring everything over', style: ts(w: FontWeight.w700, size: 15)),
          const SizedBox(height: 2),
          Text('Every title with its tab, dates, rating, rewatches and notes. You check what will be added or changed first; titles already imported (or left out) are skipped next time.',
              style: ts(c: tk.faint, size: 12.5)),
          const SizedBox(height: 8),
          SiteImportCards(onDone: () => Navigator.pop(context)),
          const SizedBox(height: 12),
          Text('Or pick titles from a list', style: ts(w: FontWeight.w700, size: 15)),
          const SizedBox(height: 2),
          Text('Choose which titles to add (to one tab), without their ratings or dates.', style: ts(c: tk.faint, size: 12.5)),
          const SizedBox(height: 8),
          card('AniList', 'Your anime and manga lists, read by username (the profile must be public).', Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: 200, child: Field(controller: user, hint: 'Username', onSubmitted: (_) => _load(() => importAniListUser(user.text)))),
            const SizedBox(width: 6),
            Btn.primary('Load', onTap: () => _load(() => importAniListUser(user.text))),
          ])),
          card('A file from another site',
              '**MyAnimeList**: Profile → Export Lists, then unzip the .xml.gz (or choose it as it is). **Trakt**: Settings → Data → Export, the watchlist .json. **Letterboxd**: Settings → Data → Export, watchlist.csv. **IMDb**: your Watchlist → ⋯ → Export (.csv). **Goodreads**: My Books → Import and export → Export library (.csv). Or any spreadsheet (.csv) or text file of titles. You can drop the file here too.',
              Btn.primary('Choose a file…', icon: Icons.upload_file, onTap: _file)),
          card('Steam wishlist', 'Your profile link (the wishlist must be public). Names come faster when IGDB is set up in Settings → Lookup.', Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: 260, child: Field(controller: steam, hint: 'steamcommunity.com/id/…', onSubmitted: (_) => _load(() => importSteamWishlist(steam.text)))),
            const SizedBox(width: 6),
            Btn.primary('Load', onTap: () => _load(() => importSteamWishlist(steam.text))),
          ])),
        ]),
      ),
    ]);
  }

  Widget _pick() {
    final b = batch!;
    final items = shown;
    final picked = b.items.where((i) => i.picked).length;
    final lists = b.lists;
    final types = {for (final i in b.items) if (i.media != null) i.media!}.toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        IconBtn(Icons.arrow_back, tooltip: 'Back', onTap: () => setState(() => batch = null)),
        const SizedBox(width: 6),
        Text('${b.site}: ${b.items.length} titles', style: ts(size: 16, w: FontWeight.w700)),
        const Spacer(),
        IconBtn(Icons.close, tooltip: 'Close', onTap: () => Navigator.pop(context)),
      ]),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(width: 220, child: Field(controller: search, hint: 'Search', icon: Icons.search, onChanged: (_) => setState(() {}))),
        if (lists.length > 1) Drop<String>(value: list, prefix: 'List: ', items: [('', 'All lists'), for (final l in lists) (l, l)], onChanged: (v) => setState(() => list = v)),
        if (types.length > 1) Drop<String>(value: media, prefix: 'Type: ', items: [('', 'All types'), for (final m in types) (m, mediaOf(m).plural)], onChanged: (v) => setState(() => media = v)),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Checkbox(value: hideHave, onChanged: (v) => setState(() => hideHave = v ?? true)),
          Text('Hide ones already in your library', style: ts(c: tk.sec)),
        ]),
        Btn.ghost('Tick all shown', dense: true, onTap: () => setState(() {
              for (final i in items) {
                i.picked = true;
              }
            })),
        Btn.ghost('Untick all', dense: true, onTap: () => setState(() {
              for (final i in b.items) {
                i.picked = false;
              }
            })),
      ]),
      const SizedBox(height: 8),
      Expanded(
        child: ListView.builder(
          itemCount: items.length,
          itemBuilder: (context, i) {
            final it = items[i];
            final have = _have(it);
            return GestureDetector(
              onTap: () => setState(() => it.picked = !it.picked),
              child: Container(
                height: 50,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                color: it.picked ? lk.tint(tk.panel, 0.14) : (i.isOdd ? tk.raised.withValues(alpha: 0.4) : null),
                child: Row(children: [
                  Checkbox(value: it.picked, onChanged: (v) => setState(() => it.picked = v ?? false)),
                  SizedBox(width: 28, height: 42, child: CoverImage(it.cover ?? '', media: it.media ?? '', small: true)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(it.name.isEmpty ? '(name not known yet: ${it.ref})' : it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w600)),
                  ),
                  SizedBox(width: 60, child: Text(it.year?.toString() ?? '', style: ts(c: tk.faint, tab: true))),
                  SizedBox(width: 100, child: Text(it.media == null ? 'Type: guess' : mediaOf(it.media!).name, style: ts(c: tk.sec, size: 12))),
                  SizedBox(width: 180, child: Text(it.list, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(c: tk.faint, size: 12))),
                  SizedBox(width: 130, child: have == null ? const SizedBox() : Text('In ${S.tabName(have.status)}', style: ts(c: lk.acc, size: 12, w: FontWeight.w600))),
                ]),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 10),
      Row(children: [
        Text('$picked ticked', style: ts(w: FontWeight.w600)),
        const SizedBox(width: 10),
        Expanded(child: Text('Next, Vesper matches each one and shows you the matches to check before anything is added.', style: ts(c: tk.faint, size: 12))),
        Btn.primary(picked == 0 ? 'Match' : 'Match $picked titles', icon: Icons.arrow_forward, onTap: picked == 0
            ? null
            : () {
                final chosen = b.items.where((i) => i.picked).toList();
                Navigator.pop(context);
                matchThenReview(chosen, from: b.site);
              }),
      ]),
    ]);
  }
}

// ---------------------------------------------------------------- adding many by name

/// Add many titles by name. With [listId], they also go into that list, in
/// the order written; ones already in the library aren't added again, just
/// put in the list.
Future<void> showBulkAdd(BuildContext context, {String status = S.planned, String? listId}) => showDialog<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (dc) {
        final text = TextEditingController();
        String? media;
        return StatefulBuilder(
          builder: (dc, set) => AppDialog(
            title: listId == null ? 'Add many at once' : 'Add to "${st.list(listId)?.name ?? 'the list'}" from a list of names',
            width: 720,
            body: DropTarget(
              onDragDone: (d) async {
                if (d.files.isEmpty) return;
                final b = await importFile(d.files.first.path);
                set(() => text.text = b.items.map((i) => i.year == null ? i.name : '${i.name} (${i.year})').join('\n'));
              },
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(listId == null
                    ? 'One title per line. A year in brackets helps: "Dune (2021)". You can drop a .txt or .csv file here too.'
                    : 'One title per line, in the order you want them in the list. Titles already in your library are put in the list as they are; the rest are looked up and added. A year in brackets helps: "Dune (2021)". You can drop a .txt file here too.',
                    style: ts(c: tk.sec)),
                const SizedBox(height: 8),
                TextField(
                  controller: text,
                  maxLines: 14,
                  minLines: 10,
                  style: ts(),
                  decoration: fieldDeco(hint: 'Saga\nInvincible\nThe Sandman (1989)'),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Text('They\'re all', style: ts(c: tk.sec)),
                  const SizedBox(width: 8),
                  Drop<String>(
                    value: media ?? '',
                    items: [('', 'Mixed: guess each one'), for (final m in mediaTypes) (m.id, m.plural)],
                    onChanged: (v) => set(() => media = v.isEmpty ? null : v),
                  ),
                  const Spacer(),
                  Btn('From a file…', icon: Icons.upload_file, onTap: () async {
                    final f = await FilePicker.pickFiles(dialogTitle: 'A list of titles', type: FileType.custom, allowedExtensions: ['txt', 'csv']);
                    final path = f.isEmpty ? null : f.first.path;
                    if (path == null) return;
                    final b = await importFile(path);
                    set(() => text.text = b.items.map((i) => i.year == null ? i.name : '${i.name} (${i.year})').join('\n'));
                  }),
                ]),
                if (media != null && keyNeeded(media).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Banner1(icon: Icons.key, lead: 'Needs a key', text: '${mediaOf(media!).plural} are looked up with ${keyNeeded(media)}. Add it in Settings → Lookup first.'),
                  ),
              ]),
            ),
            actions: [
              Btn('Cancel', onTap: () => Navigator.pop(dc)),
              Btn.primary('Look them up', icon: Icons.search, onTap: () {
                final b = textList(text.text);
                if (b.items.isEmpty) return;
                for (final i in b.items) {
                  i.media = media;
                }
                Navigator.pop(dc);
                matchThenReview(b.items, from: 'your list', status: status, listId: listId);
              }),
            ],
          ),
        );
      },
    );

// ---------------------------------------------------------------- matching and the review screen

/// One line being matched: what was typed or imported, and what it matched.
class MatchRow {
  MatchRow(this.item);
  final ImportItem item;
  Found? match;
  double confidence = 0;
  List<Found> others = [];
  String? error;
  bool skip = false;

  /// Already in the library (found by name).
  Title? local;
}

/// Matches every item (a background job with progress), then opens the review.
void matchThenReview(List<ImportItem> items, {required String from, String status = S.planned, String? listId}) {
  final rows = [for (final i in items) MatchRow(i)];
  Jobs.I.add(Job('Matching ${items.length} titles from $from', (j) async {
    for (var i = 0; i < rows.length; i++) {
      if (!await j.checkpoint()) break;
      final r = rows[i];
      j.progress(i, total: rows.length, detail: r.item.name.isEmpty ? (r.item.ref ?? '') : r.item.name);
      await matchOne(r);
    }
    j.progress(rows.length, total: rows.length);
    final ctx = navKey.currentContext;
    if (ctx != null && ctx.mounted) {
      showDialog<void>(context: ctx, barrierColor: Colors.black54, builder: (_) => _Review(rows: rows, from: from, status: status, listId: listId));
    }
    final good = rows.where((r) => r.match != null && r.confidence >= 0.75).length;
    return 'Matched $good of ${rows.length} titles from $from · check them before adding';
  }, canPause: true));
}

Future<void> matchOne(MatchRow r, {String? query}) async {
  final it = r.item;
  r.error = null;
  r.local = null;
  // One season of a show, known exactly: only that season is a match, not whichever one you have.
  if (query == null && it.season != null && (it.ref?.startsWith('tmdb:tv:') ?? false) && Lookup.I.tmdb.ready) {
    try {
      r.local = st.findBySource('tmdb', '${it.ref!.substring(5)}:s${it.season}');
      if (r.local == null) {
        final f = r.match = await resolveRef(it);
        if (f != null) r.local = st.findByName(f.name, year: f.year, media: 'tv');
      }
      r.confidence = 1;
    } catch (e) {
      r.error = e is NetError ? e.message : '$e';
    }
    return;
  }
  if (query == null && it.found == null) {
    final have = st.findByName(it.name.split(' — ').first, year: it.year, media: it.media);
    if (have != null) {
      r.local = have;
      r.confidence = 1;
      return;
    }
  }
  try {
    if (query == null && it.found != null) {
      r.match = it.found;
      r.confidence = 1;
      return;
    }
    if (query == null && it.ref != null) {
      final f = await resolveRef(it);
      if (f != null) {
        r.match = f;
        r.confidence = 1;
        if (it.name.isEmpty) return;
        return;
      }
      if (it.ref!.startsWith('steam:') && it.name.isEmpty) {
        final n = await steamName(it.ref!.substring(6));
        if (n != null) {
          r.item.found = null;
          await matchOne(r, query: n);
          return;
        }
      }
    }
    final name = (query ?? it.name).split(' — ').first.trim();
    if (name.isEmpty) {
      r.error = 'No name to look up.';
      return;
    }
    final media = it.media;
    var (results, note) = await Lookup.I.search(media == 'book' && it.name.contains(' — ') ? '$name ${it.name.split(' — ').last}' : name, media: media);
    // From a log: "Season 2" of an anime is its own entry; a TV show's seasons are added later.
    if (query == null && it.season != null && it.season! > 1) {
      try {
        final (more, _) = await Lookup.I.search('$name Season ${it.season}', media: media);
        results = [...more.where((f) => f.media == 'anime'), ...results.where((f) => !more.any((m) => m.source == f.source && m.sourceId == f.sourceId))];
      } catch (_) {}
    }
    // [W] watched, [R] read, [P] played: only those kinds.
    if (it.group != null) {
      final same = results.where((f) => mediaOf(f.media).group == it.group).toList();
      if (same.isNotEmpty) results = same;
    }
    r.others = results.take(12).toList();
    final seasonName = it.season != null && it.season! > 1 ? '$name Season ${it.season}' : name;
    var (best, conf) = bestMatch(name, results, year: query == null ? it.year : null);
    if (seasonName != name) {
      final anime = results.where((f) => f.media == 'anime').toList();
      final (b2, c2) = bestMatch(seasonName, anime);
      if (b2 != null && c2 >= conf - 0.05) (best, conf) = (b2, c2);
    }
    r.match = best;
    r.confidence = query != null && best != null ? 1 : conf;
    if (best == null) r.error = note ?? 'Nothing found.';
  } catch (e) {
    r.error = e is NetError ? e.message : '$e';
  }
}

class _Review extends StatefulWidget {
  const _Review({required this.rows, required this.from, required this.status, this.listId});
  final String? listId;
  final List<MatchRow> rows;
  final String from;
  final String status;
  @override
  State<_Review> createState() => _ReviewState();
}

/// Presses Add on the open review (for the self-test).
VoidCallback? addOpenReview;

class _ReviewState extends State<_Review> {
  late String status = widget.status;
  String? category;
  late String? listId = widget.listId;
  String show = 'all';

  @override
  void initState() {
    super.initState();
    category = st.defaultCategory(status);
    addOpenReview = _add;
    // Already in the library: not added again. Going into a list, they're still put in it.
    for (final r in widget.rows) {
      final f = r.match;
      if (f != null && st.findBySource(f.source, f.sourceId) != null) r.local ??= st.findBySource(f.source, f.sourceId);
      if (r.local != null && widget.listId == null && !r.item.logged) r.skip = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final rows = widget.rows.where((r) => switch (show) {
          'check' => r.local == null && (r.match == null || r.confidence < 0.75),
          'sure' => r.local != null || (r.match != null && r.confidence >= 0.75),
          _ => true,
        }).toList();
    final adding = widget.rows.where((r) => !r.skip && r.local == null && r.match != null).length;
    final updating = widget.rows.where((r) => !r.skip && r.local != null && r.item.logged).length;
    final log = widget.rows.isNotEmpty && widget.rows.every((r) => r.item.logged || r.item.group != null);
    final listed = widget.rows.where((r) => !r.skip && (r.local != null || r.match != null)).length;
    final cats = st.categoriesOf(status);
    if (category != null && !cats.any((c) => c.id == category)) category = st.defaultCategory(status);
    final ls = st.lists.toList()..sort((a, b) => a.order.compareTo(b.order));
    final unsure = widget.rows.where((r) => r.local == null && (r.match == null || r.confidence < 0.75)).length;
    return Dialog(
      backgroundColor: tk.panel,
      insetPadding: EdgeInsets.all(isPhone ? 6 : 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(lk.rPanel), side: BorderSide(color: tk.line2)),
      child: SizedBox(
        width: isPhone ? size.width - 12 : (size.width - 48).clamp(700, 1300),
        height: isPhone ? size.height - 12 : (size.height - 48).clamp(480, 900),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (isPhone) ...[
              Row(children: [
                Expanded(child: Text('Check the matches', style: ts(size: 16, w: FontWeight.w700))),
                IconBtn(Icons.close, tooltip: 'Close without adding', onTap: () => Navigator.pop(context)),
              ]),
              Text('${widget.rows.length} from ${widget.from} · $unsure to check', style: ts(c: tk.faint)),
              const SizedBox(height: 6),
              Seg<String>(value: show, items: [('all', 'All'), ('check', 'To check  $unsure'), ('sure', 'Sure')], onChanged: (v) => setState(() => show = v)),
            ] else
              Row(children: [
                Text('Check the matches', style: ts(size: 16, w: FontWeight.w700)),
                const SizedBox(width: 10),
                Text('${widget.rows.length} from ${widget.from} · $unsure to check', style: ts(c: tk.faint)),
                const Spacer(),
                Seg<String>(value: show, items: [('all', 'All'), ('check', 'To check  $unsure'), ('sure', 'Sure')], onChanged: (v) => setState(() => show = v)),
                const SizedBox(width: 8),
                IconBtn(Icons.close, tooltip: 'Close without adding', onTap: () => Navigator.pop(context)),
              ]),
            const SizedBox(height: 4),
            Text(
                log
                    ? 'Nothing is added until you press Add. Check each match (pick another, search again or skip), and its tab, dates and rating. TV shows are added as the season on the row.'
                    : 'Nothing is added until you press Add. Pick another match from the list, search again, or skip. TV shows are added as their first season; the other seasons are linked to it.',
                style: ts(c: tk.sec, size: 12.5)),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) => _row(rows[i], i),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (log)
                Text('Each goes to the tab on its row, with its dates and rating.', style: ts(c: tk.sec))
              else ...[
                Text('Add to', style: ts(c: tk.sec)),
                Seg<String>(value: status, items: [for (final s in S.all) (s, S.tabName(s))], onChanged: (v) => setState(() => status = v)),
              ],
              if (cats.isNotEmpty && !log)
                Drop<String>(value: category ?? '', prefix: 'Category: ', items: [('', 'No category'), for (final c in cats) (c.id, c.name)], onChanged: (v) => setState(() => category = v.isEmpty ? null : v)),
              Drop<String>(
                value: listId ?? '',
                prefix: 'List: ',
                items: [('', 'No list'), for (final l in ls) (l.id, l.name), ('new', 'A new list…')],
                onChanged: (v) async {
                  if (v == 'new') {
                    final n = await ask(context, 'New list', confirmLabel: 'Make list');
                    if (n == null || n.isEmpty) return;
                    final id = st.create(T.list, {'name': n, 'items': <String>[], 'order': st.nextOrder(st.lists)});
                    setState(() => listId = id);
                    return;
                  }
                  setState(() => listId = v.isEmpty ? null : v);
                },
              ),
              const SizedBox(width: 20),
              Btn.primary(
                listId != null
                    ? (listed == 0 ? 'Add' : 'Put $listed in the list ($adding new)')
                    : (adding + updating == 0 ? 'Add' : ['Add $adding titles', if (updating > 0) 'update $updating'].join(', ')),
                icon: Icons.add,
                onTap: (listId != null ? listed : adding + updating) == 0 ? null : _add,
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _row(MatchRow r, int i) {
    if (isPhone) return _phoneRow(r, i);
    final local = r.local;
    final f = r.match;
    final conf = r.confidence;
    final have = local ?? (f == null ? null : st.findBySource(f.source, f.sourceId));
    final (label, color) = local != null
        ? ('In your library', tk.ok)
        : f == null
        ? ('Not found', tk.danger)
        : conf >= 0.9
            ? ('Sure', tk.ok)
            : conf >= 0.75
                ? ('Likely', tk.ok)
                : conf >= 0.5
                    ? ('Check', tk.warn)
                    : ('Unsure', tk.danger);
    final logged = r.item.logged || r.item.group != null;
    return Opacity(
      opacity: r.skip ? 0.45 : 1,
      child: Container(
        height: logged ? 118 : 78,
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: i.isOdd ? tk.raised.withValues(alpha: 0.5) : tk.raised, borderRadius: BorderRadius.circular(lk.rControl)),
        child: Column(children: [
          SizedBox(height: 66, child: Row(children: [
          SizedBox(
            width: 250,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.item.name.isEmpty ? (r.item.ref ?? '') : r.item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w600)),
              Text([if (r.item.season != null) 'Season ${r.item.season}', if (r.item.year != null) '${r.item.year}', if (r.item.media != null) mediaOf(r.item.media!).name, if (r.item.list.isNotEmpty) r.item.list].join(' · '),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(c: tk.faint, size: 11.5)),
            ]),
          ),
          Icon(Icons.arrow_forward, size: 16 * sc, color: tk.faint),
          const SizedBox(width: 10),
          SizedBox(width: 44, height: 66, child: CoverImage(local?.coverUrl ?? f?.cover ?? '', media: local?.media ?? f?.media ?? '', small: true)),
          const SizedBox(width: 10),
          Expanded(
            child: local != null
                ? Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(local.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w600)),
                    Text('${local.mt.name} · in ${S.tabName(local.status)}${listId != null ? ' · goes in the list as it is' : ' · not added again'}', style: ts(c: lk.acc, size: 11.5)),
                  ])
                : f == null
                ? Text(r.error ?? 'Nothing found.', style: ts(c: tk.danger, size: 12.5))
                : Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w600)),
                    Text([f.format ?? mediaOf(f.media).name, if (f.year != null) '${f.year}', Lookup.I.byId(f.source)?.name ?? '', if (have != null) 'already in ${S.tabName(have.status)}'].where((x) => x.isNotEmpty).join(' · '),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(c: have != null ? lk.acc : tk.faint, size: 11.5)),
                  ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(9), border: Border.all(color: color.withValues(alpha: 0.5))),
            child: Text(label, style: ts(size: 11, w: FontWeight.w700, c: color)),
          ),
          const SizedBox(width: 8),
          if (r.others.length > 1)
            Builder(
              builder: (b) => Btn('Other matches', dense: true, onTap: () => _otherMatches(b, r)),
            ),
          const SizedBox(width: 6),
          Btn('Search again', dense: true, onTap: () async {
            final q = await ask(context, 'Search again', initial: r.item.name.split(' — ').first, confirmLabel: 'Search');
            if (q == null || q.isEmpty) return;
            await matchOne(r, query: q);
            if (mounted) setState(() => r.skip = false);
          }),
          const SizedBox(width: 6),
          Btn.ghost(r.skip ? 'Add it' : 'Skip', dense: true, onTap: () => setState(() => r.skip = !r.skip)),
          ])),
          if (logged) ...[const SizedBox(height: 6), _logControls(r)],
        ]),
      ),
    );
  }

  Future<void> _otherMatches(BuildContext b, MatchRow r) async {
                final pick = await popupAt<Found>(
                  b,
                  (c) => SizedBox(
                    height: 420,
                    child: ListView(children: [
                      for (final o in r.others)
                        GestureDetector(
                          onTap: () => Navigator.pop(c, o),
                          child: Container(
                            height: 56,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            color: o == r.match ? lk.tint(tk.panel, 0.12) : null,
                            child: Row(children: [
                              SizedBox(width: 32, height: 48, child: CoverImage(o.cover ?? '', media: o.media, small: true)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(o.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w600, size: 12.5)),
                                  Text([o.format ?? mediaOf(o.media).name, if (o.year != null) '${o.year}'].join(' · '), style: ts(c: tk.faint, size: 11.5)),
                                ]),
                              ),
                            ]),
                          ),
                        ),
                    ]),
                  ),
                  width: 380,
                );
                if (pick != null) {
                  setState(() {
                    r.match = pick;
                    r.confidence = 1;
                    r.skip = false;
                  });
                }
  }

  Future<void> _searchAgain(MatchRow r) async {
    final q = await ask(context, 'Search again', initial: r.item.name.split(' — ').first, confirmLabel: 'Search');
    if (q == null || q.isEmpty) return;
    await matchOne(r, query: q);
    if (mounted) setState(() => r.skip = false);
  }

  /// A log entry's tab, dates, rating (and season): change any before adding.
  Widget _logControls(MatchRow r) {
    final it = r.item;
    final mt = mediaOf(r.local?.media ?? r.match?.media ?? (it.group == 'read' ? 'book' : it.group == 'play' ? 'game' : 'tv'));
    Day? d(String? x) => x == null ? null : Day.tryParse(x);
    Widget date(String label, String? v, void Function(String?) set) => Builder(
          builder: (b) => Btn(
            '$label ${d(v) == null ? 'not set' : fullDayLabel(d(v)!)}',
            icon: Icons.event_outlined,
            dense: true,
            onTap: () async {
              final got = await pickDate(b, d(v), label);
              if (got == null) return;
              setState(() => set(got.$1 ? null : got.$2.toString()));
            },
          ),
        );
    final isShow = r.local == null && r.match?.source == 'tmdb' && r.match?.media == 'tv';
    return Padding(
      padding: EdgeInsets.only(left: isPhone ? 0 : 260),
      child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Drop<String>(
          value: it.status ?? S.planned,
          items: [for (final s in S.all) (s, S.label(s, mt))],
          onChanged: (v) => setState(() {
            it.status = v;
            if (v == S.completed && it.end == null) it.end = it.start ?? Day.today().toString();
            if (v == S.progress) it.start ??= Day.today().toString();
          }),
        ),
        const SizedBox(width: 8),
        date('Started', it.start, (v) => it.start = v),
        const SizedBox(width: 6),
        date('Finished', it.end, (v) => it.end = v),
        const SizedBox(width: 8),
        Drop<int>(
          value: it.rating ?? 0,
          prefix: 'Rating: ',
          items: [(0, 'none'), for (var n = 10; n >= 1; n--) (n, '$n/10')],
          onChanged: (v) => setState(() => it.rating = v == 0 ? null : v),
        ),
        if (isShow) ...[
          const SizedBox(width: 8),
          Btn('Season ${it.season ?? 1}', dense: true, onTap: () async {
            final v = await ask(context, 'Which season?', initial: '${it.season ?? 1}', confirmLabel: 'Use');
            final n = int.tryParse(v ?? '');
            if (n != null && n > 0) setState(() => it.season = n);
          }),
        ],
        if (r.local != null) Text('Already in your library: updated to these.', style: ts(c: lk.acc, size: 11.5)),
      ]),
    );
  }

  /// The phone: the match on top, the buttons and (for a log) its tab, dates and rating under it.
  Widget _phoneRow(MatchRow r, int i) {
    final local = r.local;
    final f = r.match;
    final logged = r.item.logged || r.item.group != null;
    return Opacity(
      opacity: r.skip ? 0.45 : 1,
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: i.isOdd ? tk.raised.withValues(alpha: 0.5) : tk.raised, borderRadius: BorderRadius.circular(lk.rControl)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            SizedBox(width: 40, height: 60, child: CoverImage(local?.coverUrl ?? f?.cover ?? '', media: local?.media ?? f?.media ?? '', small: true)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(local?.name ?? f?.name ?? (r.error ?? 'Nothing found'), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w600, c: local == null && f == null ? tk.danger : null)),
                Text('From the file: ${r.item.name}${r.item.season != null ? ' · Season ${r.item.season}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(c: tk.faint, size: 11.5)),
                if (f != null && local == null) Text([f.format ?? mediaOf(f.media).name, if (f.year != null) '${f.year}', if (r.confidence < 0.75) 'check this'].join(' · '), style: ts(c: r.confidence < 0.75 ? tk.warn : tk.faint, size: 11.5)),
              ]),
            ),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            if (r.others.length > 1) Builder(builder: (b) => Btn('Other matches', dense: true, onTap: () => _otherMatches(b, r))),
            Btn('Search again', dense: true, onTap: () => _searchAgain(r)),
            Btn.ghost(r.skip ? 'Add it' : 'Skip', dense: true, onTap: () => setState(() => r.skip = !r.skip)),
          ]),
          if (logged) ...[const SizedBox(height: 6), _logControls(r)],
        ]),
      ),
    );
  }

  void _add() {
    final todo = widget.rows.where((r) => !r.skip && (r.local != null || r.match != null)).toList();
    final status0 = status, cat = category, list = listId;
    Navigator.pop(context);
    Jobs.I.add(Job('Adding ${todo.length} titles', (j) async {
      final ids = <String>[];
      var failed = 0;
      var updated = 0;
      for (var i = 0; i < todo.length; i++) {
        if (!await j.checkpoint()) break;
        final it = todo[i].item;
        // From a log: its own tab, dates and rating.
        Map<String, Object?> logFields() => {
              if (it.start != null) 'start': it.start,
              if (it.end != null && it.status == S.completed) 'end': it.end,
              if (it.rating != null) 'rating': it.rating,
            };
        String addOne(Map<String, Object?> fields) => it.logged
            ? st.addTitle({...fields, ...logFields()}, status: it.status!, source: 'import', dates: false)
            : st.addTitle(fields, status: status0, category: cat, source: 'import');
        void updateOne(Title t) {
          if (!it.logged) return;
          st.batch(() {
            if (t.status != it.status) st.setStatus(st.title(t.id)!, it.status!);
            st.update(st.title(t.id)!, {...logFields(), if (it.status != S.completed) 'end': null}, kind: 'dates');
          });
          updated++;
        }

        final local = todo[i].local;
        if (local != null) {
          updateOne(local);
          ids.add(local.id);
          continue;
        }
        var f = todo[i].match!;
        j.progress(i, total: todo.length, detail: f.name);
        try {
          if (f.source == 'tmdb' && f.media == 'tv' && f.sourceId.split(':').length == 2) {
            f = await Lookup.I.tmdb.season(f.sourceId.split(':')[1], it.season ?? 1);
          } else if (!f.detailed) {
            f = await Lookup.I.details(f);
          }
          final have = st.findBySource(f.source, f.sourceId);
          if (have != null) {
            updateOne(have);
            ids.add(have.id);
            continue;
          }
          ids.add(addOne(f.toFields()));
        } catch (e) {
          failed++;
          // Added with what the search returned, so nothing is lost.
          ids.add(addOne(f.toFields()));
          j.setDetail('${f.name}: $e');
        }
      }
      final l = st.list(list);
      final added = todo.where((r) => r.local == null).length;
      if (l != null && ids.isNotEmpty) {
        // In the order written; ones already in the list move to their written place.
        final rest = l.items.where((i) => !ids.contains(i)).toList();
        st.setListOrder(l, [...rest, ...{...ids}]);
      }
      j.progress(todo.length, total: todo.length);
      final logged = todo.any((r) => r.item.logged);
      final msg = l != null
          ? '${ids.length} titles put in "${l.name}" ($added new to the library)'
          : logged
              ? '$added titles added with their dates and ratings${updated > 0 ? ', $updated updated' : ''}'
              : '$added titles added to ${S.tabName(status0)}';
      toast('$msg${failed > 0 ? ' · $failed with fewer details (their lookups failed)' : ''}');
      return msg;
    }, canPause: true));
  }
}
