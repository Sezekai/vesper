import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide Title;

import '../core/dates.dart';
import '../core/jobs.dart';
import '../core/model.dart';
import '../core/store.dart';
import 'app.dart';
import 'common.dart';
import 'cover.dart';
import 'widgets.dart';

/// Something finished: a title's current finish, or an earlier run's.
class Finish {
  Finish(this.t, this.day, this.rating);
  final Title t;
  final Day day;
  final int? rating;
}

List<Finish> finishes(Store s) {
  final out = <Finish>[];
  for (final t in s.titles) {
    for (final r in t.runs) {
      if (r.end != null) out.add(Finish(t, r.end!, r.rating));
    }
    if (t.status == S.completed && t.end != null) out.add(Finish(t, t.end!, t.rating));
  }
  out.sort((a, b) => a.day.compareTo(b.day));
  return out;
}

/// Time spent and amounts gone through, worked out from every progress change
/// (so undoing one takes it back off), plus films watched.
class Spent {
  int watchMinutes = 0;
  int episodes = 0;
  int chapters = 0;
  int pages = 0;
  int issues = 0;
  int gameHours = 0;
  int films = 0;
  final Map<String, int> minutesByType = {};
}

Spent spentBetween(Store s, {int? from, int? to}) {
  final sp = Spent();
  final ops = s.history(OpQuery(kinds: {'progress', 'status', 'edit', 'update'}, from: from, to: to, limit: 1 << 30, newestFirst: false));
  for (final o in ops) {
    if (o.type != T.title) continue;
    final t = s.title(o.eid);
    if (t == null) continue;
    if (o.kind == 'status' && o.set['status'] == S.completed && t.mt.isMovie && o.extra['undo'] != true) {
      sp.films++;
      final m = t.runtime ?? 0;
      sp.watchMinutes += m;
      sp.minutesByType[t.media] = (sp.minutesByType[t.media] ?? 0) + m;
      continue;
    }
    if (!o.set.containsKey('progress')) continue;
    final a = (o.old['progress'] as num?)?.toInt() ?? 0;
    final b = (o.set['progress'] as num?)?.toInt() ?? 0;
    var d = b - a;
    if (o.kind == 'status' && d < 0) continue;
    switch (t.mt.unit) {
      case 'episode':
        sp.episodes += d;
        final m = d * (t.runtime ?? 0);
        sp.watchMinutes += m;
        sp.minutesByType[t.media] = (sp.minutesByType[t.media] ?? 0) + m;
      case 'chapter':
        sp.chapters += d;
      case 'page':
        sp.pages += d;
      case 'issue':
        sp.issues += d;
      case 'hour':
        sp.gameHours += d;
        d = 0;
    }
  }
  return sp;
}

class StatsView extends StatefulWidget {
  const StatsView({super.key});
  @override
  State<StatsView> createState() => _StatsViewState();
}

class _StatsViewState extends State<StatsView> {
  int? year;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        final all = finishes(st);
        final years = {for (final f in all) f.day.y, Day.today().y}.toList()..sort();
        return ListView(padding: const EdgeInsets.fromLTRB(4, 0, 4, 40), children: [
          Row(children: [
            Text('Show', style: ts(c: tk.sec)),
            const SizedBox(width: 8),
            Seg<int?>(
              value: year,
              items: [(null, 'All time'), for (final y in years.reversed.take(6)) (y, '$y')],
              onChanged: (v) => setState(() => year = v),
            ),
          ]),
          const SizedBox(height: 12),
          if (year == null) ..._allTime(all) else ..._year(all, year!),
        ]);
      },
    );
  }

  List<Widget> _allTime(List<Finish> all) {
    final lib = st.titles.toList();
    final sp = spentBetween(st);
    final rated = lib.where((t) => t.rating != null).toList();
    final avg = rated.isEmpty ? null : rated.fold<int>(0, (a, t) => a + t.rating!) / rated.length;
    return [
      _tiles([
        ('Titles', '${lib.length}', '${st.inTab(S.planned).length} planned'),
        ('In progress', '${st.inTab(S.progress).length}', '${st.inTab(S.hold).length} on hold'),
        ('Finished', '${all.length}', '${plural(all.map((f) => f.t.id).toSet().length, 'different title')}'),
        ('Watched', humanHours(sp.watchMinutes * 60), '${plural(sp.films, 'film')} · ${plural(sp.episodes, 'episode')}'),
        ('Read', plural(sp.chapters, 'chapter'), '${plural(sp.pages, 'page')} · ${plural(sp.issues, 'issue')}'),
        ('Played', '${sp.gameHours} h', '${plural(lib.where((t) => t.media == 'game' && t.timesDone > 0).length, 'game')} finished'),
        ('Average rating', avg == null ? '–' : avg.toStringAsFixed(1), '${rated.length} rated'),
      ]),
      _box('Finished each month', _monthBars(all, last: 12)),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _box('By type', _byType(lib))),
        const SizedBox(width: 12),
        Expanded(child: _box('Your ratings', _ratings(rated.map((t) => t.rating!).toList()))),
      ]),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _box('Top genres', _top(_count(all.map((f) => f.t), (t) => t.genres)))),
        const SizedBox(width: 12),
        Expanded(child: _box('Top creators and studios', _top(_count(all.map((f) => f.t), (t) => [...t.creators.take(2), ...t.studios.take(1)])))),
      ]),
      _box('Most rewatched and reread', _covers(lib.where((t) => t.timesDone > 1).toList()..sort((a, b) => b.timesDone.compareTo(a.timesDone)), label: (t) => '×${t.timesDone}')),
    ];
  }

  List<Widget> _year(List<Finish> all, int y) {
    final inYear = all.where((f) => f.day.y == y).toList();
    final from = DateTime(y).millisecondsSinceEpoch, to = DateTime(y + 1).millisecondsSinceEpoch;
    final sp = spentBetween(st, from: from, to: to);
    final started = st.titles.where((t) => t.start?.y == y || t.runs.any((r) => r.start?.y == y)).length;
    final added = st.titles.where((t) => DateTime.fromMillisecondsSinceEpoch(t.created).year == y).length;
    final best = [...inYear.where((f) => f.rating != null)]..sort((a, b) => b.rating!.compareTo(a.rating!));
    final byType = <String, int>{};
    for (final f in inYear) {
      byType[f.t.media] = (byType[f.t.media] ?? 0) + 1;
    }
    return [
      Text('$y in review', style: ts(size: 22, w: FontWeight.w700)),
      const SizedBox(height: 10),
      _tiles([
        ('Finished', '${inYear.length}', byType.entries.map((e) => '${e.value} ${e.value == 1 ? mediaOf(e.key).name.toLowerCase() : mediaOf(e.key).plural.toLowerCase()}').take(3).join(' · ')),
        ('Started', '$started', '$added added to the library'),
        ('Watched', humanHours(sp.watchMinutes * 60), '${plural(sp.films, 'film')} · ${plural(sp.episodes, 'episode')}'),
        ('Read', plural(sp.chapters, 'chapter'), '${plural(sp.pages, 'page')} · ${plural(sp.issues, 'issue')}'),
        ('Played', '${sp.gameHours} h', ''),
      ]),
      _box('Finished each month', _monthBars(inYear, year: y)),
      _box('Your best of $y', _covers(best.take(12).map((f) => f.t).toList(), label: (t) => '${best.firstWhere((f) => f.t.id == t.id).rating}/10')),
      _box('Everything you finished', _covers(inYear.map((f) => f.t).toList(), label: (t) => monthShort[inYear.firstWhere((f) => f.t.id == t.id).day.m - 1])),
      _box('Top genres', _top(_count(inYear.map((f) => f.t), (t) => t.genres))),
    ];
  }

  Widget _tiles(List<(String, String, String)> items) => Wrap(spacing: 10, runSpacing: 10, children: [
        for (final i in items)
          Container(
            width: 190,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: tk.panel, borderRadius: BorderRadius.circular(lk.rPanel), border: Border.all(color: tk.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(i.$1, style: ts(c: tk.sec, size: 12)),
              const SizedBox(height: 4),
              Text(i.$2, style: ts(size: 24, w: FontWeight.w700, tab: true)),
              if (i.$3.isNotEmpty) Text(i.$3, style: ts(c: tk.faint, size: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
      ]);

  Widget _box(String title, Widget child) => Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: tk.panel, borderRadius: BorderRadius.circular(lk.rPanel), border: Border.all(color: tk.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: ts(w: FontWeight.w700)),
          const SizedBox(height: 10),
          child,
        ]),
      );

  Widget _monthBars(List<Finish> fs, {int? year, int last = 12}) {
    final months = <(int, int)>[];
    if (year != null) {
      for (var m = 1; m <= 12; m++) {
        months.add((year, m));
      }
    } else {
      final now = Day.today();
      for (var i = last - 1; i >= 0; i--) {
        final d = Day(now.y, now.m, 1).addMonths(-i);
        months.add((d.y, d.m));
      }
    }
    final counts = [for (final (y, m) in months) fs.where((f) => f.day.y == y && f.day.m == m).length];
    final mx = counts.fold<int>(0, math.max);
    return SizedBox(
      height: 150,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < months.length; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Text(counts[i] == 0 ? '' : '${counts[i]}', style: ts(size: 11.5, c: tk.sec, tab: true)),
                const SizedBox(height: 3),
                Container(
                  height: mx == 0 ? 0 : 110 * counts[i] / mx,
                  decoration: BoxDecoration(gradient: lk.gradAt(180), borderRadius: const BorderRadius.vertical(top: Radius.circular(3))),
                ),
                const SizedBox(height: 4),
                Text(monthShort[months[i].$2 - 1], style: ts(size: 11, c: tk.faint)),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _byType(List<Title> lib) {
    final rows = <Widget>[];
    for (final m in mediaTypes) {
      final l = lib.where((t) => t.media == m.id).toList();
      if (l.isEmpty) continue;
      final rated = l.where((t) => t.rating != null).toList();
      final avg = rated.isEmpty ? null : rated.fold<int>(0, (a, t) => a + t.rating!) / rated.length;
      rows.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Icon(mediaIcon(m.id), size: 16 * sc, color: tk.sec),
          const SizedBox(width: 8),
          Expanded(child: Text(m.plural, style: ts())),
          SizedBox(width: 50, child: Text('${l.length}', textAlign: TextAlign.right, style: ts(tab: true, w: FontWeight.w600))),
          SizedBox(width: 90, child: Text('${l.where((t) => t.timesDone > 0).length} done', textAlign: TextAlign.right, style: ts(c: tk.sec, tab: true))),
          SizedBox(width: 80, child: Text(avg == null ? '' : '★ ${avg.toStringAsFixed(1)}', textAlign: TextAlign.right, style: ts(c: tk.sec, tab: true))),
        ]),
      ));
    }
    return rows.isEmpty ? Text('Nothing yet.', style: ts(c: tk.faint)) : Column(children: rows);
  }

  Widget _ratings(List<int> rs) {
    final counts = [for (var i = 1; i <= 10; i++) rs.where((r) => r == i).length];
    final mx = counts.fold<int>(0, math.max);
    return SizedBox(
      height: 130,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < 10; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Text(counts[i] == 0 ? '' : '${counts[i]}', style: ts(size: 11, c: tk.sec, tab: true)),
                Container(height: mx == 0 ? 0 : 90 * counts[i] / mx, decoration: BoxDecoration(gradient: lk.gradAt(180), borderRadius: const BorderRadius.vertical(top: Radius.circular(3)))),
                const SizedBox(height: 4),
                Text('${i + 1}', style: ts(size: 11, c: tk.faint)),
              ]),
            ),
          ),
      ]),
    );
  }

  Map<String, int> _count(Iterable<Title> ts, List<String> Function(Title) get) {
    final m = <String, int>{};
    for (final t in ts) {
      for (final v in get(t)) {
        if (v.trim().isNotEmpty) m[v] = (m[v] ?? 0) + 1;
      }
    }
    return m;
  }

  Widget _top(Map<String, int> m) {
    final l = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    if (l.isEmpty) return Text('Nothing finished yet.', style: ts(c: tk.faint));
    final mx = l.first.value;
    return Column(children: [
      for (final e in l.take(10))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            SizedBox(width: 160, child: Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 12.5))),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: e.value / mx,
                  child: Container(height: 10, decoration: BoxDecoration(gradient: lk.grad, borderRadius: BorderRadius.circular(3))),
                ),
              ),
            ),
            SizedBox(width: 36, child: Text('${e.value}', textAlign: TextAlign.right, style: ts(c: tk.sec, tab: true, size: 12))),
          ]),
        ),
    ]);
  }

  Widget _covers(List<Title> items, {required String Function(Title) label}) {
    if (items.isEmpty) return Text('Nothing yet.', style: ts0());
    return SizedBox(
      height: 190,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, i) {
          final t = items[i];
          return GestureDetector(
            onTap: () {
              Nav.I.go(PageId.library);
              Nav.I.openTitle(t.id);
            },
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: SizedBox(
                width: 100,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(height: 150, width: 100, child: TitleCover(t, badges: false, progressLine: false)),
                  const SizedBox(height: 3),
                  Text(label(t), style: ts(size: 11, c: lk.acc, w: FontWeight.w600)),
                  Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 11.5)),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }

  TextStyle ts0() => ts(c: tk.faint);
}

String plural(int n, String word) => '$n ${n == 1 ? word : '${word}s'}';
