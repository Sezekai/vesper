import 'package:material_ui/material_ui.dart' hide Title;

import '../core/dates.dart';
import '../core/jobs.dart';
import '../core/lookup.dart';
import '../core/model.dart';
import '../core/query.dart';
import '../core/settings.dart';
import '../core/store.dart';
import 'app.dart';
import 'common.dart';
import 'cover.dart';
import 'filter_panel.dart';
import 'title_panel.dart';
import 'widgets.dart';

/// How many things come out in the next 7 days (the rail's badge).
int upcomingSoonCount() {
  final v = viewFor('upcoming');
  return upcomingFor(st, days: 7).where((u) => v.matches(u.title)).length;
}

/// Looks up the next episodes, chapters and release dates for everything
/// being tracked (not Completed or Dropped). Runs once a day by itself.
void refreshUpcoming({bool quiet = false}) {
  if (Jobs.I.isQueued('Checking release dates')) return;
  Jobs.I.add(Job('Checking release dates', (j) async {
    final ts = st.titles.where((t) => t.status != S.dropped && t.status != S.completed && t.source != null && t.sourceId != null).toList();
    // Finished titles only matter for new seasons and sequels; that comes with a normal refresh.
    final ani = ts.where((t) => t.source == 'anilist' && t.media == 'anime').toList();
    final others = ts.where((t) => (t.source == 'tmdb' && Lookup.I.tmdb.ready) || (t.source == 'igdb' && Lookup.I.igdb.ready)).where((t) {
      // Only what can still change: not out yet, or still releasing.
      final rs = t.releaseStatus;
      return rs == null || rs == 'releasing' || rs == 'upcoming';
    }).toList();
    final total = (ani.isEmpty ? 0 : 1) + others.length;
    var done = 0;
    var changed = 0;
    j.progress(0, total: total == 0 ? 1 : total, detail: '${ts.length} tracked titles');
    if (ani.isNotEmpty) {
      j.setDetail('AniList: ${ani.length} anime');
      try {
        final next = await Lookup.I.anilist.nextEpisodes([for (final t in ani) t.sourceId!]);
        st.batch(() {
          for (final t in ani) {
            if (!next.containsKey(t.sourceId)) continue;
            final n = next[t.sourceId];
            final cur = st.title(t.id)!;
            final old = cur.next;
            if ((old?['date']) == (n?['date']) && (old?['number']) == (n?['number'])) continue;
            st.update(cur, {'next': n == null ? null : {...n, if (old != null && old['number'] == n['number'] && old['date'] != n['date']) 'changed': true}}, kind: 'refresh');
            changed++;
          }
        }, undoable: false);
      } catch (e) {
        j.setDetail('AniList: $e');
      }
      done++;
      j.progress(done, total: total);
    }
    for (final t in others) {
      if (!await j.checkpoint()) break;
      j.progress(done, total: total, detail: t.name);
      try {
        final f = await Lookup.I.details(Found(source: t.source!, sourceId: t.sourceId!, name: t.name, media: t.media));
        final cur = st.title(t.id);
        if (cur != null) {
          final before = '${cur.release}|${cur.next}|${cur.total}|${cur.releaseStatus}';
          applyFound(cur, f);
          final after = st.title(t.id)!;
          if (before != '${after.release}|${after.next}|${after.total}|${after.releaseStatus}') changed++;
        }
      } catch (e) {
        j.setDetail('${t.name}: $e');
      }
      done++;
      j.progress(done, total: total);
    }
    cfg.lastRefresh = DateTime.now().millisecondsSinceEpoch;
    cfg.save();
    return 'Release dates checked: $changed changed';
  }, canPause: true));
}

class UpcomingPage extends StatefulWidget {
  const UpcomingPage({super.key});
  @override
  State<UpcomingPage> createState() => _UpcomingPageState();
}

class _UpcomingPageState extends State<UpcomingPage> {
  late Day month = Day(Day.today().y, Day.today().m, 1);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Store.I, Settings.I, Jobs.I]),
      builder: (context, _) {
        final v = viewFor('upcoming');
        final all = upcomingFor(st, days: cfg.upcomingMode == 'month' ? 400 : cfg.upcomingDays);
        final items = all.where((u) => v.matches(u.title)).toList();
        Nav.I.visible = {for (final u in items) u.title.id}.toList();
        final last = cfg.lastRefresh == 0 ? 'never' : whenText(cfg.lastRefresh);
        return Container(
          color: tk.ground,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            PageHeader('Upcoming', 'Next episodes, chapters and release dates for what you track · checked $last', trailing: [
              Btn('Check now', icon: Icons.refresh, onTap: () => refreshUpcoming()),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 12, 8),
              child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Seg<String>(
                  value: cfg.upcomingMode,
                  items: const [('list', 'List'), ('month', 'Month')],
                  onChanged: (m) {
                    cfg.upcomingMode = m;
                    cfg.save();
                  },
                ),
                if (cfg.upcomingMode == 'list')
                  Drop<int>(
                    value: cfg.upcomingDays,
                    items: const [(14, 'Next 2 weeks'), (30, 'Next month'), (90, 'Next 3 months'), (365, 'Next year')],
                    onChanged: (d) {
                      cfg.upcomingDays = d;
                      cfg.save();
                    },
                  ),
                FilterButton(spec: v, pool: st.titles, showStatus: true, onChanged: (nv) => saveView('upcoming', nv)),
                Text('${items.length} coming up', style: ts(c: tk.faint)),
              ]),
            ),
            ActiveFilters(spec: v, onChanged: (nv) => saveView('upcoming', nv)),
            Expanded(child: cfg.upcomingMode == 'month' ? _month(items) : _list(items)),
          ]),
        );
      },
    );
  }

  Widget _list(List<Upcoming> items) {
    if (items.isEmpty) {
      return const EmptyState(
        icon: Icons.event_available,
        text: 'Nothing coming up. Shows that are airing, and films, games and books not out yet, show here with their dates.',
      );
    }
    final byDay = <Day, List<Upcoming>>{};
    for (final u in items) {
      (byDay[u.day] ??= []).add(u);
    }
    final days = byDay.keys.toList()..sort();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
      children: [
        for (final d in days) ...[
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 6),
            child: Row(children: [
              Text(dayLabel(d), style: ts(size: 15, w: FontWeight.w700, c: d == Day.today() ? lk.acc : tk.text)),
              const SizedBox(width: 8),
              if (nearDayWord(d).isNotEmpty) Text(fullDayLabel(d), style: ts(c: tk.faint, size: 12)),
              const SizedBox(width: 10),
              Expanded(child: Container(height: 1, color: tk.line)),
            ]),
          ),
          Wrap(spacing: 10, runSpacing: 10, children: [for (final u in byDay[d]!) _card(u)]),
        ],
      ],
    );
  }

  Widget _card(Upcoming u) {
    final t = u.title;
    return GestureDetector(
      onTap: () => Nav.I.openTitle(t.id),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          width: 330,
          height: 92,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Nav.I.title == t.id ? lk.tint(tk.panel, 0.12) : tk.panel,
            borderRadius: BorderRadius.circular(lk.rPanel),
            border: Border.all(color: Nav.I.title == t.id ? lk.outline : tk.line),
          ),
          child: Row(children: [
            SizedBox(width: 50, child: CoverImage(t.coverUrl, media: t.media, small: true)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(u.what, style: ts(c: lk.acc, w: FontWeight.w600, size: 12.5)),
                Text('${t.mt.name} · ${S.tabName(t.status)}${u.changed ? ' · date changed' : ''}', style: ts(c: u.changed ? tk.warn : tk.faint, size: 11.5)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _month(List<Upcoming> items) {
    final first = month;
    final startPad = (first.weekday - 1) % 7;
    final days = daysInMonth(first.y, first.m);
    final byDay = <Day, List<Upcoming>>{};
    for (final u in items) {
      if (u.day.y == first.y && u.day.m == first.m) (byDay[u.day] ??= []).add(u);
    }
    final cells = startPad + days;
    final rows = (cells / 7).ceil();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(children: [
        Row(children: [
          IconBtn(Icons.chevron_left, tooltip: 'Previous month', onTap: () => setState(() => month = month.addMonths(-1))),
          IconBtn(Icons.chevron_right, tooltip: 'Next month', onTap: () => setState(() => month = month.addMonths(1))),
          const SizedBox(width: 8),
          Text('${'${first.m}'.padLeft(2, '0')}/${first.y}', style: ts(size: 16, w: FontWeight.w700)),
          const SizedBox(width: 10),
          Btn.ghost('This month', dense: true, onTap: () => setState(() => month = Day(Day.today().y, Day.today().m, 1))),
        ]),
        const SizedBox(height: 6),
        Row(children: [for (final w in weekdayShort) Expanded(child: Padding(padding: const EdgeInsets.only(left: 6, bottom: 4), child: Text(w, style: ts(c: tk.faint, size: 12))))]),
        Expanded(
          child: Column(children: [
            for (var r = 0; r < rows; r++)
              Expanded(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var c = 0; c < 7; c++) Expanded(child: _cell(r * 7 + c - startPad + 1, days, byDay)),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _cell(int dayNum, int days, Map<Day, List<Upcoming>> byDay) {
    if (dayNum < 1 || dayNum > days) return Container(margin: const EdgeInsets.all(1), color: tk.panel.withValues(alpha: 0.3));
    final d = Day(month.y, month.m, dayNum);
    final us = byDay[d] ?? const [];
    final today = d == Day.today();
    return Container(
      margin: const EdgeInsets.all(1),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: tk.panel, border: Border.all(color: today ? lk.acc : tk.line), borderRadius: BorderRadius.circular(4)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$dayNum', style: ts(size: 12, w: today ? FontWeight.w700 : null, c: today ? lk.acc : tk.sec)),
        Expanded(
          child: ListView(padding: EdgeInsets.zero, children: [
            for (final u in us)
              GestureDetector(
                onTap: () => Nav.I.openTitle(u.title.id),
                child: Container(
                  margin: const EdgeInsets.only(top: 2),
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  decoration: BoxDecoration(color: lk.tint(tk.raised, 0.15), borderRadius: BorderRadius.circular(3)),
                  child: Text('${u.title.name} · ${u.what}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 11)),
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}
