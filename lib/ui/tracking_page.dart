import 'package:material_ui/material_ui.dart' hide Title;

import '../core/dates.dart';
import '../core/model.dart';
import '../core/platform.dart';
import 'app.dart';
import 'common.dart';
import 'cover.dart';
import 'title_panel.dart' show pickDate;
import 'widgets.dart';

/// What you started and finished, newest first: each title once, by its
/// later date (finished if it has one, else started).
class TrackingPage extends StatefulWidget {
  const TrackingPage({super.key});
  @override
  State<TrackingPage> createState() => _TrackingPageState();
}

class _TrackingPageState extends State<TrackingPage> {
  String group = 'month';
  String which = 'all'; // all, finished, started
  int? year;
  Day? from;
  Day? to;
  final media = <String>{};
  String text = '';
  int? minRating;
  bool oldestFirst = false;
  bool filtersOpen = false;

  static const groups = [('all', 'All'), ('day', 'Day'), ('week', 'Week'), ('month', 'Month'), ('year', 'Year')];

  /// A title's entry: the day, whether it was finished or started.
  (Day, bool)? _when(Title t) {
    if (t.end != null) return (t.end!, true);
    if (t.start != null) return (t.start!, false);
    return null;
  }

  String _groupLabel(Day d) => switch (group) {
        'day' => [fullDayLabel(d), if (nearDayWord(d).isNotEmpty) nearDayWord(d)].join(' · '),
        'week' => 'Week of ${fullDayLabel(d.add(-((d.dt.weekday + 6) % 7)))}',
        'month' => '${'${d.m}'.padLeft(2, '0')}/${d.y}',
        'year' => '${d.y}',
        _ => '',
      };

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Listenable.merge([st, Nav.I]), builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final all = <(Title, Day, bool)>[];
    for (final t in st.titles) {
      final w = _when(t);
      if (w != null) all.add((t, w.$1, w.$2));
    }
    final years = {for (final e in all) e.$2.y}.toList()..sort((a, b) => b.compareTo(a));
    final types = {for (final e in all) e.$1.media};
    final q = text.toLowerCase();
    final shown = all.where((e) {
      final (t, d, done) = e;
      if (which == 'finished' && !done) return false;
      if (which == 'started' && done) return false;
      if (year != null && d.y != year) return false;
      if (from != null && d.diff(from!) < 0) return false;
      if (to != null && d.diff(to!) > 0) return false;
      if (media.isNotEmpty && !media.contains(t.media)) return false;
      if (minRating != null && (t.rating ?? 0) < minRating!) return false;
      if (q.isNotEmpty && !t.name.toLowerCase().contains(q) && !t.altNames.any((a) => a.toLowerCase().contains(q))) return false;
      return true;
    }).toList()
      ..sort((a, b) => oldestFirst ? a.$2.diff(b.$2) : b.$2.diff(a.$2));

    final items = <Widget>[];
    String? last;
    final counts = <String, int>{};
    for (final e in shown) {
      final g = _groupLabel(e.$2);
      counts[g] = (counts[g] ?? 0) + 1;
    }
    for (final e in shown) {
      final g = _groupLabel(e.$2);
      if (group != 'all' && g != last) {
        items.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
          child: Row(children: [
            Text(g, style: ts(w: FontWeight.w700)),
            const SizedBox(width: 8),
            Text('${counts[g]}', style: ts(c: tk.faint, tab: true)),
          ]),
        ));
        last = g;
      }
      items.add(_line(e.$1, e.$2, e.$3));
    }
    final done = shown.where((e) => e.$3).length;
    final summary = '${shown.length} titles · $done finished · ${shown.length - done} started';

    return Container(
      color: tk.ground,
      alignment: Alignment.topCenter,
      padding: EdgeInsets.symmetric(horizontal: isPhone ? 8 : 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1040),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!isPhone) PageHeader('Tracking', 'Every title you\'ve started or finished, by its latest date. $summary.'),
          if (isPhone)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(children: [
                Expanded(child: Text(summary, style: ts(c: tk.faint, size: 12))),
                Btn(filtersOpen ? 'Hide filters' : 'Filters', icon: Icons.tune, dense: true, onTap: () => setState(() => filtersOpen = !filtersOpen)),
              ]),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Seg<String>(value: group, items: groups, onChanged: (v) => setState(() => group = v)),
              Seg<String>(value: which, items: const [('all', 'Both'), ('finished', 'Finished'), ('started', 'Started')], onChanged: (v) => setState(() => which = v)),
              IconBtn(oldestFirst ? Icons.arrow_upward : Icons.arrow_downward, tooltip: oldestFirst ? 'Oldest first' : 'Newest first', onTap: () => setState(() => oldestFirst = !oldestFirst)),
            ]),
          ),
          if (!isPhone || filtersOpen) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(width: isPhone ? double.infinity : 260, child: Field(hint: 'Search', icon: Icons.search, onChanged: (v) => setState(() => text = v.trim()))),
              Drop<int>(value: year ?? 0, prefix: 'Year: ', items: [(0, 'Any'), for (final y in years) (y, '$y')], onChanged: (v) => setState(() => year = v == 0 ? null : v)),
              _dateBtn('From', from, (d) => from = d),
              _dateBtn('To', to, (d) => to = d),
              Drop<int>(value: minRating ?? 0, prefix: 'Rating: ', items: [(0, 'Any'), for (var n = 10; n >= 1; n--) (n, '$n+')], onChanged: (v) => setState(() => minRating = v == 0 ? null : v)),
              if (year != null || from != null || to != null || media.isNotEmpty || minRating != null || text.isNotEmpty)
                Btn.ghost('Clear filters', dense: true, onTap: () => setState(() {
                      year = null;
                      from = null;
                      to = null;
                      media.clear();
                      minRating = null;
                    })),
            ]),
          ),
          if (types.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final m in mediaTypes)
                  if (types.contains(m.id))
                    Pill(m.plural, active: media.contains(m.id), onTap: () => setState(() => media.contains(m.id) ? media.remove(m.id) : media.add(m.id))),
              ]),
            ),
          ],
          Expanded(
            child: shown.isEmpty
                ? EmptyState(icon: Icons.event_available_outlined, text: all.isEmpty ? 'Titles show here once they have a start or finish date.' : 'Nothing matches.')
                : ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 40), children: items),
          ),
        ]),
      ),
    );
  }

  Widget _dateBtn(String label, Day? v, void Function(Day?) set) => Builder(
        builder: (b) => Btn('$label: ${v == null ? 'any' : fullDayLabel(v)}', icon: Icons.event_outlined, dense: true, onTap: () async {
          final got = await pickDate(b, v, label);
          if (got != null) setState(() => set(got.$1 ? null : got.$2));
        }),
      );

  Widget _line(Title t, Day d, bool finished) {
    final took = t.start != null && t.end != null ? t.end!.diff(t.start!) : null;
    return Hoverable(
      builder: (h) => GestureDetector(
        onTap: () => Nav.I.openTitle(t.id),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(color: h ? tk.panel : null, borderRadius: BorderRadius.circular(lk.rControl)),
            child: Row(children: [
              if (!isPhone) SizedBox(width: 86, child: Text(fullDayLabel(d), style: ts(c: tk.faint, size: 12, tab: true))),
              SizedBox(width: 30 * sc, height: 44 * sc, child: CoverImage(t.coverUrl, media: t.media, small: true, radius: 4)),
              const SizedBox(width: 10),
              Icon(finished ? Icons.check_circle_outline : Icons.play_circle_outline, size: 16 * sc, color: finished ? tk.ok : lk.acc),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(text: finished ? '${S.label(S.completed, t.mt)} ' : 'Started ', style: ts(c: tk.sec)),
                      TextSpan(text: t.name, style: ts(w: FontWeight.w600)),
                    ]),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    [
                      if (isPhone) fullDayLabel(d),
                      t.mt.name,
                      if (t.start != null && finished && t.start != t.end) 'started ${fullDayLabel(t.start!)}',
                      if (took != null && took > 0) '$took day${took == 1 ? '' : 's'}',
                      if (t.timesDone > 1) '${t.timesDone}×',
                    ].join(' · '),
                    style: ts(c: tk.faint, size: 11.5),
                  ),
                ]),
              ),
              if (t.rating != null) ...[
                Icon(Icons.star_rounded, size: 14 * sc, color: const Color(0xFFFFD166)),
                Text(' ${t.rating}', style: ts(size: 12.5, w: FontWeight.w600, tab: true)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
