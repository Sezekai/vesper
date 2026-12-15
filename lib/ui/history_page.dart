import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Title;

import '../core/dates.dart';
import '../core/model.dart';
import '../core/store.dart';
import 'app.dart';
import 'common.dart';
import 'cover.dart';
import 'history_text.dart';
import 'title_panel.dart';
import 'widgets.dart';

/// Everything that was ever added, changed, finished, moved or deleted, newest
/// first, each with Undo.
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  String kind = 'all';
  String type = 'all';
  String range = 'all';
  String text = '';
  int limit = 300;
  Timer? _deb;
  String? selectedOp;
  String? owner = historyFilterTitle;

  @override
  void initState() {
    super.initState();
    historyFilterTitle = null;
  }

  static const kinds = {
    'all': ('Everything', <String>{}),
    'added': ('Added', {'create'}),
    'status': ('Started and finished', {'status', 'rewatch'}),
    'progress': ('Progress', {'progress'}),
    'ratings': ('Ratings', {'rating'}),
    'changed': ('Changed', {'update', 'edit', 'dates', 'cover', 'move', 'reading', 'view', 'watchOrder'}),
    'lists': ('Lists', {'listAdd', 'listRemove'}),
    'deleted': ('Deleted', {'delete', 'purge'}),
    'restored': ('Restored', {'restore'}),
    'lookups': ('Lookups', {'refresh', 'rematch'}),
  };

  (int?, int?) get _range {
    final today = Day.today();
    int ms(Day d) => d.dt.millisecondsSinceEpoch;
    return switch (range) {
      'today' => (ms(today), null),
      'yesterday' => (ms(today.add(-1)), ms(today)),
      '7' => (ms(today.add(-6)), null),
      '30' => (ms(today.add(-29)), null),
      'year' => (ms(Day(today.y, 1, 1)), null),
      _ => (null, null),
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([st, Nav.I]),
      builder: (context, _) {
        final (from, to) = _range;
        final ops = st.history(OpQuery(
          kinds: kinds[kind]!.$2,
          types: type == 'all' ? null : {type},
          owner: owner,
          text: text.isEmpty ? null : text,
          from: from,
          to: to,
          limit: limit,
        ));
        final total = st.historyCount();
        final items = <Widget>[];
        Day? last;
        for (final o in ops) {
          final d = Day.of(o.when);
          if (d != last) {
            items.add(Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
              child: Text([fullDayLabel(d), if (nearDayWord(d).isNotEmpty) nearDayWord(d)].join(' · '), style: ts(w: FontWeight.w700)),
            ));
            last = d;
          }
          items.add(_line(o));
        }
        if (ops.length >= limit) {
          items.add(Padding(
            padding: const EdgeInsets.all(12),
            child: Center(child: Btn('Show more', onTap: () => setState(() => limit += 300))),
          ));
        }
        final trashN = st.trash.length;
        final ownerTitle = st.title(owner);
        return Container(
          color: tk.ground,
          alignment: Alignment.topCenter,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            PageHeader('History', '$total changes recorded. Every one can be undone, and undoing is recorded too.', trailing: [
              Btn('Trash${trashN == 0 ? '' : ' · $trashN'}', icon: Icons.delete_outline, onTap: () => Nav.I.go(PageId.trash)),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final e in kinds.entries) Pill(e.value.$1, active: kind == e.key, onTap: () => setState(() => kind = e.key)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                SizedBox(
                  width: 320,
                  child: Field(
                    hint: 'Search the history',
                    icon: Icons.search,
                    onChanged: (v) {
                      _deb?.cancel();
                      _deb = Timer(const Duration(milliseconds: 250), () => setState(() => text = v.trim()));
                    },
                  ),
                ),
                Drop<String>(
                  value: type,
                  prefix: 'What: ',
                  items: const [('all', 'Everything'), (T.title, 'Titles'), (T.list, 'Lists'), (T.note, 'Notes'), (T.category, 'Categories'), (T.preset, 'Presets')],
                  onChanged: (v) => setState(() => type = v),
                ),
                Drop<String>(
                  value: range,
                  prefix: 'When: ',
                  items: const [('all', 'Any time'), ('today', 'Today'), ('yesterday', 'Yesterday'), ('7', 'Last 7 days'), ('30', 'Last 30 days'), ('year', 'This year')],
                  onChanged: (v) => setState(() => range = v),
                ),
                if (owner != null) Pill('Only "${ownerTitle?.name ?? 'one title'}"', active: true, onClose: () => setState(() => owner = null)),
              ]),
            ),
            Expanded(
              child: ops.isEmpty
                  ? EmptyState(icon: Icons.history, text: total == 0 ? 'Nothing has happened yet. Everything you do will be listed here.' : 'Nothing matches.')
                  : ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 40), children: items),
            ),
          ]),
          ),
        );
      },
    );
  }

  Widget _line(Op o) {
    final (icon, color) = opIcon(o);
    final (lead, name, rest) = describeOp(o);
    final sel = selectedOp == o.id;
    final rec = st.get(o.type, o.eid);
    final titleId = o.type == T.title ? o.eid : (o.type == T.note ? (rec as Note?)?.owner : null);
    final canUndo = rec != null && !o.histOnly && (o.set.isNotEmpty);
    return Hoverable(
      builder: (h) => GestureDetector(
        onTap: () {
          setState(() => selectedOp = o.id);
          if (titleId != null && st.title(titleId) != null && !st.title(titleId)!.deleted) {
            Nav.I.openTitle(titleId);
          } else if (o.type == T.list && rec != null && !rec.deleted) {
            Nav.I.openList(o.eid);
          }
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: sel ? lk.tint(tk.ground, 0.12) : (h ? tk.panel : null),
              borderRadius: BorderRadius.circular(lk.rControl),
            ),
            child: Row(children: [
              SizedBox(width: 48, child: Text(_time(o.ts), style: ts(c: tk.faint, size: 12, tab: true))),
              _thumb(o, titleId),
              const SizedBox(width: 10),
              Icon(icon, size: 16 * sc, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: '$lead ', style: ts(c: tk.sec)),
                  TextSpan(text: name, style: ts(w: FontWeight.w600)),
                  TextSpan(text: rest, style: ts(c: tk.sec)),
                ])),
              ),
              if (o.extra['undo'] == true) ...[const SizedBox(width: 8), TagChip('Undo', tk.faint)],
              if (o.source == 'import') ...[const SizedBox(width: 8), TagChip('Imported', tk.faint)],
              if (canUndo && (h || sel)) ...[
                const SizedBox(width: 8),
                Btn('Undo', dense: true, icon: Icons.undo, onTap: () {
                  final ops = o.group == null ? [o] : st.opsInGroup(o.group!);
                  final what = st.undoOps(ops.isEmpty ? [o] : ops);
                  toast(what.isEmpty ? 'Undone' : what);
                }),
              ],
              if (rec != null && rec.deleted && o.kind == 'delete') ...[
                const SizedBox(width: 8),
                Btn('Restore', dense: true, icon: Icons.restore, onTap: () {
                  st.restore(rec);
                  toast('"${rec.title}" restored');
                }),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  /// A small cover for the title the change was about (a list or other change gets an icon).
  Widget _thumb(Op o, String? titleId) {
    final t = st.title(titleId);
    return SizedBox(
      width: 30 * sc,
      height: 44 * sc,
      child: t != null
          ? CoverImage(t.coverUrl, media: t.media, small: true, radius: 4)
          : Container(
              decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(4)),
              child: Icon(switch (o.type) { T.list => Icons.format_list_numbered, T.category => Icons.folder_outlined, T.preset => Icons.bookmark_outline, _ => Icons.local_movies_outlined },
                  size: 15 * sc, color: tk.faint),
            ),
    );
  }

  String _time(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
}
