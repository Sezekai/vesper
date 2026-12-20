import 'package:material_ui/material_ui.dart' hide Title;

import '../core/lookup.dart';
import '../core/model.dart';
import '../core/platform.dart';
import '../core/recs.dart';
import 'add_dialog.dart';
import 'app.dart';
import 'common.dart';
import 'cover.dart';
import 'widgets.dart';

/// What to watch, read or play next.
class RecsPage extends StatefulWidget {
  const RecsPage({super.key});
  @override
  State<RecsPage> createState() => _RecsPageState();
}

class _RecsPageState extends State<RecsPage> {
  String where = 'all'; // all, library, new
  final media = <String>{};
  final kinds = <RecKind>{};
  final genres = <String>{};
  String length = 'any';
  int? fromYear;
  int? toYear;
  int minScore = 0;
  String status = 'any'; // released, releasing, upcoming
  String sort = 'match';
  String text = '';
  bool filtersOpen = false;

  static const lengths = [
    ('any', 'Any length'),
    ('short', 'Under 3 hours'),
    ('medium', '3 to 20 hours'),
    ('long', 'Over 20 hours'),
  ];
  static const sorts = [
    ('match', 'Best match'),
    ('score', 'Highest rated'),
    ('new', 'Newest'),
    ('old', 'Oldest'),
    ('short', 'Shortest'),
    ('long', 'Longest'),
    ('name', 'Name'),
  ];

  @override
  void initState() {
    super.initState();
    Recs.I.load();
  }

  bool get _filtered =>
      where != 'all' || media.isNotEmpty || kinds.isNotEmpty || genres.isNotEmpty || length != 'any' || fromYear != null || toYear != null || minScore > 0 || status != 'any' || text.isNotEmpty;

  void _clear() => setState(() {
        where = 'all';
        media.clear();
        kinds.clear();
        genres.clear();
        length = 'any';
        fromYear = null;
        toYear = null;
        minScore = 0;
        status = 'any';
      });

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Listenable.merge([st, Recs.I]), builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final all = Recs.I.build(st);
    final allGenres = <String, int>{};
    final years = <int>{};
    final types = <String>{};
    for (final r in all) {
      for (final g in r.f.genres) {
        allGenres[g] = (allGenres[g] ?? 0) + 1;
      }
      if (r.f.year != null) years.add(r.f.year!);
      types.add(r.f.media);
    }
    final genreList = allGenres.keys.toList()..sort((a, b) => allGenres[b]!.compareTo(allGenres[a]!));
    final yearList = years.toList()..sort((a, b) => b.compareTo(a));
    final q = text.toLowerCase();
    final shown = all.where((r) {
      final f = r.f;
      if (where == 'library' && r.local == null) return false;
      if (where == 'new' && r.local != null) return false;
      if (media.isNotEmpty && !media.contains(f.media)) return false;
      if (kinds.isNotEmpty && !r.kinds.any(kinds.contains)) return false;
      if (genres.isNotEmpty && !genres.every((g) => f.genres.contains(g))) return false;
      if (length != 'any') {
        final m = r.minutes;
        if (m == null) return false;
        if (length == 'short' && m >= 180) return false;
        if (length == 'medium' && (m < 180 || m > 1200)) return false;
        if (length == 'long' && m <= 1200) return false;
      }
      if (fromYear != null && (f.year == null || f.year! < fromYear!)) return false;
      if (toYear != null && (f.year == null || f.year! > toYear!)) return false;
      if (minScore > 0 && (f.score ?? 0) < minScore) return false;
      if (status != 'any') {
        final s = f.releaseStatus;
        if (status == 'released' && s != 'finished') return false;
        if (status == 'releasing' && s != 'releasing') return false;
        if (status == 'upcoming' && s != 'upcoming') return false;
      }
      if (q.isNotEmpty && !f.name.toLowerCase().contains(q) && !r.reasons.any((x) => x.toLowerCase().contains(q))) return false;
      return true;
    }).toList();
    int byYear(RecItem a, RecItem b) => (a.f.year ?? 0).compareTo(b.f.year ?? 0);
    switch (sort) {
      case 'score':
        shown.sort((a, b) => (b.f.score ?? 0).compareTo(a.f.score ?? 0));
      case 'new':
        shown.sort((a, b) => byYear(b, a));
      case 'old':
        shown.sort((a, b) => a.f.year == null ? 1 : (b.f.year == null ? -1 : byYear(a, b)));
      case 'short':
        shown.sort((a, b) => (a.minutes ?? 1 << 30).compareTo(b.minutes ?? 1 << 30));
      case 'long':
        shown.sort((a, b) => (b.minutes ?? -1).compareTo(a.minutes ?? -1));
      case 'name':
        shown.sort((a, b) => a.f.name.toLowerCase().compareTo(b.f.name.toLowerCase()));
    }
    final at = Recs.I.fetchedAt;
    final when = at == null ? 'not yet' : _ago(at);
    final refresh = Btn(Recs.I.running ? 'Looking…' : 'Find more', icon: Icons.auto_awesome_outlined, onTap: Recs.I.running ? null : () => Recs.I.refresh(st));

    return Container(
      color: tk.ground,
      alignment: Alignment.topCenter,
      padding: EdgeInsets.symmetric(horizontal: isPhone ? 8 : 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1240),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!isPhone)
            PageHeader('For you', 'From your plan list, sequels and series, people behind what you liked, and what fans of your best-rated titles enjoyed. Last looked up $when.', trailing: [
              if (Recs.I.hidden.isNotEmpty) Btn.ghost('Show ${Recs.I.hidden.length} hidden', onTap: Recs.I.unhideAll),
              refresh,
            ]),
          if (isPhone)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(children: [
                Expanded(child: Text('${shown.length} suggestions · looked up $when', style: ts(c: tk.faint, size: 12))),
                Btn(filtersOpen ? 'Hide filters' : 'Filters', icon: Icons.tune, dense: true, onTap: () => setState(() => filtersOpen = !filtersOpen)),
                const SizedBox(width: 6),
                refresh,
              ]),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Seg<String>(value: where, items: const [('all', 'Everything'), ('library', 'In my library'), ('new', 'Not in my library')], onChanged: (v) => setState(() => where = v)),
              for (final k in RecKind.values)
                Pill(recKindNames[k]!, active: kinds.contains(k), onTap: () => setState(() => kinds.contains(k) ? kinds.remove(k) : kinds.add(k))),
            ]),
          ),
          if (!isPhone || filtersOpen) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(width: isPhone ? double.infinity : 240, child: Field(hint: 'Search', icon: Icons.search, onChanged: (v) => setState(() => text = v.trim()))),
              Drop<String>(value: sort, prefix: 'Sort: ', items: sorts, onChanged: (v) => setState(() => sort = v)),
              Drop<String>(value: length, items: lengths, onChanged: (v) => setState(() => length = v)),
              Drop<int>(value: fromYear ?? 0, prefix: 'From: ', items: [(0, 'Any year'), for (final y in yearList) (y, '$y')], onChanged: (v) => setState(() => fromYear = v == 0 ? null : v)),
              Drop<int>(value: toYear ?? 0, prefix: 'To: ', items: [(0, 'Any year'), for (final y in yearList) (y, '$y')], onChanged: (v) => setState(() => toYear = v == 0 ? null : v)),
              Drop<int>(value: minScore, prefix: 'Rated: ', items: const [(0, 'Any'), (60, '6+'), (70, '7+'), (75, '7.5+'), (80, '8+'), (85, '8.5+')], onChanged: (v) => setState(() => minScore = v)),
              Drop<String>(value: status, prefix: 'Release: ', items: const [('any', 'Any'), ('released', 'Out'), ('releasing', 'Still coming out'), ('upcoming', 'Not out yet')], onChanged: (v) => setState(() => status = v)),
              if (genreList.isNotEmpty)
                Builder(
                  builder: (b) => Btn(genres.isEmpty ? 'Genres' : 'Genres · ${genres.length}', icon: Icons.local_offer_outlined, dense: true, onTap: () => _genreMenu(b, genreList, allGenres)),
                ),
              if (_filtered) Btn.ghost('Clear filters', dense: true, onTap: _clear),
            ]),
          ),
          if (types.length > 1 || genres.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final m in mediaTypes)
                  if (types.contains(m.id)) Pill(m.plural, active: media.contains(m.id), onTap: () => setState(() => media.contains(m.id) ? media.remove(m.id) : media.add(m.id))),
                for (final g in genres) Pill(g, active: true, onClose: () => setState(() => genres.remove(g))),
              ]),
            ),
          ],
          if (!isPhone)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 12, 6),
              child: Text('${shown.length} of ${all.length} suggestions', style: ts(c: tk.faint, size: 12)),
            ),
          Expanded(
            child: shown.isEmpty
                ? EmptyState(
                    icon: Icons.auto_awesome_outlined,
                    text: all.isEmpty
                        ? 'Nothing to suggest yet. Rate or finish a few titles, then press Find more.'
                        : 'Nothing matches these filters.')
                : isPhone
                    ? ListView.builder(padding: const EdgeInsets.fromLTRB(8, 0, 8, 40), itemCount: shown.length, itemBuilder: (_, i) => _row(shown[i]))
                    : LayoutBuilder(builder: (context, box) {
                        final w = box.maxWidth - 24;
                        final cols = ((w + 14) / (184 * sc + 14)).ceil().clamp(2, 12);
                        final colW = (w - 14 * (cols - 1)) / cols;
                        return GridView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 40),
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 18, crossAxisSpacing: 14, mainAxisExtent: colW * 1.5 + 128 * sc),
                          itemCount: shown.length,
                          itemBuilder: (_, i) => _card(shown[i]),
                        );
                      }),
          ),
        ]),
      ),
    );
  }

  void _genreMenu(BuildContext b, List<String> list, Map<String, int> counts) {
    popupAt<void>(
      b,
      (ctx) => StatefulBuilder(
        builder: (ctx, set) => ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 6), children: [
          for (final g in list.take(60))
            MenuRow(
              g,
              icon: genres.contains(g) ? Icons.check_box : Icons.check_box_outline_blank,
              iconColor: genres.contains(g) ? lk.acc : null,
              trailing: Text('${counts[g]}', style: ts(c: tk.faint, size: 12, tab: true)),
              onTap: () {
                setState(() => genres.contains(g) ? genres.remove(g) : genres.add(g));
                set(() {});
              },
            ),
        ]),
      ),
      width: 260,
      height: 420,
    );
  }

  String _meta(RecItem r) {
    final f = r.f;
    final m = r.minutes;
    return [
      f.format ?? mediaOf(f.media).name,
      if (f.year != null) '${f.year}',
      if (m != null) m >= 120 ? '${(m / 60).round()} h' : '$m min',
      if (f.score != null) '★ ${(f.score! / 10).toStringAsFixed(1)}',
    ].join(' · ');
  }

  String _why(RecItem r) {
    final parts = <String>[];
    for (final k in RecKind.values) {
      final rs = r.why[k];
      if (rs == null) continue;
      final more = rs.length > 2 ? ' +${rs.length - 2}' : '';
      parts.add(switch (k) {
        RecKind.similar => 'Fans of ${rs.take(2).join(', ')}$more',
        RecKind.people => 'By ${rs.take(2).join(', ')}$more',
        _ => rs.take(2).join(' · '),
      });
    }
    return parts.join(' · ');
  }

  void _open(RecItem r) {
    if (r.local != null) {
      Nav.I.openTitle(r.local!);
    } else {
      showAddDialog(context, preset: r.f, status: S.planned);
    }
  }

  Widget _addBtn(RecItem r) => Builder(
        builder: (b) => r.local != null
            ? TagChip(S.tabName(st.title(r.local)?.status ?? S.planned), tk.faint)
            : Btn('Add', icon: Icons.add, dense: true, onTap: () => _addMenu(b, r)),
      );

  void _addMenu(BuildContext b, RecItem r) {
    final mt = mediaOf(r.f.media);
    popupAt<void>(
      b,
      (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(height: 6),
        for (final s in [S.planned, S.progress, S.hold, S.completed, S.dropped])
          MenuRow(S.label(s, mt), icon: Icons.add, onTap: () {
            Navigator.pop(ctx);
            _quickAdd(r, s);
          }),
        MenuRow('Look at it first…', icon: Icons.open_in_new, onTap: () {
          Navigator.pop(ctx);
          showAddDialog(context, preset: r.f, status: S.planned);
        }),
        const SizedBox(height: 6),
      ]),
      width: 240,
      height: 260,
    );
  }

  Future<void> _quickAdd(RecItem r, String status) async {
    // A TV show adds season by season: let the add window do that.
    if (r.f.source == 'tmdb' && r.f.media == 'tv') {
      showAddDialog(context, preset: r.f, status: status);
      return;
    }
    var f = r.f;
    try {
      if (!f.detailed && f.source.isNotEmpty) f = await Lookup.I.details(f);
    } catch (_) {}
    final id = st.addTitle(f.toFields(), status: status);
    toastAction('Added "${f.name}" to ${S.tabName(status)}', 'Undo', () => st.undo());
    if (!isPhone) Nav.I.openTitle(id);
  }

  Widget _hideBtn(RecItem r) => IconBtn(Icons.visibility_off_outlined, tooltip: 'Not interested', onTap: () {
        Recs.I.hide(r.key);
        toastAction('Hidden "${r.f.name}"', 'Undo', () => Recs.I.unhide(r.key));
      });

  Widget _card(RecItem r) => Hoverable(
        builder: (h) => GestureDetector(
          onTap: () => _open(r),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              AspectRatio(
                aspectRatio: 2 / 3,
                child: Stack(fit: StackFit.expand, children: [
                  CoverImage(r.f.cover ?? '', media: r.f.media, radius: lk.rControl),
                  if (h) Positioned(top: 4, right: 4, child: Container(decoration: BoxDecoration(color: tk.panel.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(8)), child: _hideBtn(r))),
                ]),
              ),
              const SizedBox(height: 6),
              Text(r.f.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w600, size: 13)),
              const SizedBox(height: 2),
              Text(_meta(r), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(c: tk.faint, size: 11.5)),
              const SizedBox(height: 3),
              Text(_why(r), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(c: lk.acc, size: 11.5)),
              const SizedBox(height: 6),
              Align(alignment: Alignment.centerLeft, child: _addBtn(r)),
            ]),
          ),
        ),
      );

  Widget _row(RecItem r) => GestureDetector(
        onTap: () => _open(r),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 56, height: 84, child: CoverImage(r.f.cover ?? '', media: r.f.media, small: true, radius: 6)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.f.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(_meta(r), style: ts(c: tk.faint, size: 12)),
                const SizedBox(height: 3),
                Text(_why(r), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(c: lk.acc, size: 12)),
                const SizedBox(height: 6),
                Row(children: [_addBtn(r), const Spacer(), _hideBtn(r)]),
              ]),
            ),
          ]),
        ),
      );

  static String _ago(int ms) {
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (d.inMinutes < 2) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} minutes ago';
    if (d.inDays < 1) return '${d.inHours} hours ago';
    return '${d.inDays} day${d.inDays == 1 ? '' : 's'} ago';
  }
}
