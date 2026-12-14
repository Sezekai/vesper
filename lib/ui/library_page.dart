import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Title;

import '../core/model.dart';
import '../core/platform.dart';
import '../core/query.dart';
import '../core/settings.dart';
import '../core/store.dart';
import 'add_dialog.dart';
import 'app.dart';
import 'common.dart';
import 'cover.dart';
import 'filter_panel.dart';
import 'phone.dart' show PhoneSyncIcon;
import 'widgets.dart';

// ---------------------------------------------------------------- shared actions

/// The space either side of the covers. Category names line up with the
/// covers' left edge; their arrows sit in the space to the left.
/// Whether a section (a category id, or 'status:<id>') is closed. Empty
/// ones start closed; others start open.
bool isClosed(String key, int count) => count == 0 ? !cfg.opened.contains(key) : cfg.collapsed.contains(key);

void toggleSection(String key, int count) {
  final closed = isClosed(key, count);
  if (count == 0) {
    closed ? cfg.opened.add(key) : cfg.opened.remove(key);
  } else {
    closed ? cfg.collapsed.remove(key) : cfg.collapsed.add(key);
  }
  cfg.save();
}

/// Space either side of the library (less on the phone).
double get gutter => isPhone ? 12.0 : 36.0;

/// The Library's first tab: everything, grouped by status, then category.
const allTab = 'all';

String tabLabel(String t) => t == allTab ? 'All' : S.tabName(t);

/// A part of the Library: a status heading (All tab), or a category's titles.
class _Section {
  _Section(this.status, this.category, this.titles, this.view, {this.showHeader = true})
      : isHeading = false,
        count = titles.length;
  _Section.heading(this.status, this.count)
      : isHeading = true,
        category = null,
        titles = const [],
        view = ViewSpec(),
        showHeader = true;
  final String status;
  final MediaCategory? category;
  final List<Title> titles;
  final ViewSpec view;
  final bool showHeader;
  final bool isHeading;
  final int count;
}

/// Moves a dragged title to a status and category, and (in your own order)
/// to just before [before].
void moveTo(String id, String status, String? category, Title? before, List<Title> shown, {bool custom = false}) {
  final x = st.title(id);
  if (x == null) return;
  st.batch(() {
    if (x.status != status) {
      st.setStatus(x, status, category: category);
    } else if (st.categoryIdOf(x) != category) {
      st.moveTitle(x, category: category);
    }
    if (custom && before != null) st.reorder(st.title(id)!, before, shown);
  });
  if (x.status != status) toastAction('"${x.name}" moved to ${S.tabName(status)}', 'Undo', () => st.undo());
}

/// The strip after a category's titles: drop here to put a title at its end.
class DropZone extends StatelessWidget {
  const DropZone({super.key, required this.status, this.category});
  final String status;
  final String? category;
  @override
  Widget build(BuildContext context) => DragTarget<String>(
        onWillAcceptWithDetails: (d) => st.title(d.data) != null,
        onAcceptWithDetails: (d) {
          final x = st.title(d.data);
          if (x == null) return;
          st.batch(() {
            if (x.status != status) {
              st.setStatus(x, status, category: category);
            } else {
              st.moveTitle(x, category: category);
            }
          });
        },
        builder: (context, cand, _) => Container(
          height: 14,
          margin: EdgeInsets.symmetric(horizontal: gutter),
          alignment: Alignment.center,
          child: cand.isEmpty ? null : Container(height: 3, decoration: BoxDecoration(gradient: lk.grad, borderRadius: BorderRadius.circular(2))),
        ),
      );
}

/// The types along the top: click one to show only that type, Ctrl+click to
/// add another, click it again (or "All types") to show everything.
class TypeBar extends StatelessWidget {
  const TypeBar({super.key, required this.spec, required this.pool, required this.onChanged});
  final ViewSpec spec;
  final Iterable<Title> pool;
  final ValueChanged<ViewSpec> onChanged;
  @override
  Widget build(BuildContext context) {
    final counts = <String, int>{};
    for (final t in pool) {
      counts[t.media] = (counts[t.media] ?? 0) + 1;
    }
    final types = mediaTypes.where((m) => counts.containsKey(m.id) || spec.media.inc.contains(m.id)).toList();
    if (types.length < 2 && spec.media.isEmpty) return const SizedBox.shrink();
    final pills = <Widget>[
        Pill('All types', active: spec.media.isEmpty, onTap: () => onChanged(spec.copy()..media = TriSet())),
        for (final m in types)
          Pill(
            '${m.plural}  ${counts[m.id] ?? 0}',
            active: spec.media.inc.contains(m.id),
            negative: spec.media.exc.contains(m.id),
            onTap: () {
              final c = spec.copy();
              if (ctrlDown) {
                if (!c.media.inc.remove(m.id)) c.media.inc.add(m.id);
                c.media.exc.remove(m.id);
              } else if (c.media.inc.length == 1 && c.media.inc.contains(m.id)) {
                c.media = TriSet();
              } else {
                c.media = TriSet({m.id});
              }
              onChanged(c);
            },
          ),
    ];
    if (isPhone) {
      return SizedBox(
        height: 34 * sc + 8,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 8),
          itemCount: pills.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (_, i) => Center(child: pills[i]),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 8),
      child: Wrap(spacing: 6, runSpacing: 6, children: pills),
    );
  }
}

/// One more (or one less) episode, chapter, page… Offers to finish it at the end.
void bumpProgress(BuildContext context, Title t, int by) {
  if (t.mt.isMovie) {
    if (by > 0 && t.status != S.completed) {
      st.setStatus(t, S.completed);
      toastAction('"${t.name}" marked watched', 'Undo', () => st.undo());
    }
    return;
  }
  final v = (t.progress + by).clamp(0, t.total ?? 1 << 30);
  st.setProgress(t, v);
  final nt = st.title(t.id)!;
  final tot = nt.total;
  if (by > 0 && tot != null && v >= tot && nt.status != S.completed && cfg.offerComplete) {
    toastAction('That was the last ${t.mt.unit} of "${t.name}"', 'Mark completed', () => st.setStatus(st.title(t.id)!, S.completed));
  }
}

void zoomCovers(int dir) {
  cfg.coverWidth = (cfg.coverWidth + dir * 15).clamp(90, 320);
  cfg.save();
}

/// R: a random title from what the current screen shows.
Future<void> randomPickFromShown(BuildContext context) async {
  final shown = [for (final id in Nav.I.visible) st.title(id)].whereType<Title>().toList();
  if (shown.isEmpty) return toast('Nothing shown to pick from.', ToastKind.info);
  await showRandomPick(context, shown);
}

Future<void> trashTicked(BuildContext context) async {
  final ids = Nav.I.ticked.toList();
  if (ids.isEmpty) return;
  final ok = await confirm(context, 'Move ${ids.length} titles to the trash?', 'They stay in the trash for 30 days and can be restored. Ctrl+Z brings them back now.',
      confirmLabel: 'Move to trash', danger: true);
  if (!ok) return;
  st.batch(() {
    for (final id in ids) {
      final t = st.title(id);
      if (t != null) st.delete(t);
    }
  });
  Nav.I.clearTicks();
  toastAction('${ids.length} titles moved to the trash', 'Undo', () => st.undo());
}

/// The quick actions on right-click (or the … button).
Future<void> titleMenu(BuildContext anchor, Title t) async {
  final cats = st.categoriesOf(t.status);
  final r = await menuAt(anchor, [
    if (!t.mt.isMovie) ('One more ${t.mt.unit}', Icons.add, 'plus'),
    if (t.mt.isMovie && t.status != S.completed) ('Mark watched', Icons.check, 'plus'),
    ('', null, '-'),
    for (final s in S.all)
      if (s != t.status) ('Move to ${S.tabName(s)}', s == S.completed ? Icons.check_circle_outline : Icons.arrow_forward, 'status:$s'),
    ('', null, '-'),
    if (cats.isNotEmpty) ('Category…', Icons.folder_outlined, 'category'),
    ('Add to a list…', Icons.playlist_add, 'list'),
    (t.favourite ? 'Not a favourite' : 'Favourite', t.favourite ? Icons.favorite : Icons.favorite_border, 'fav'),
    if (isPhone) ('Select', Icons.check_circle_outline, 'tick') else ('Open', Icons.open_in_new, 'wide'),
    ('', null, '-'),
    ('Move to trash', Icons.delete_outline, 'delete'),
  ], width: 240);
  if (r == null || !anchor.mounted) return;
  if (r == 'plus') bumpProgress(anchor, t, 1);
  if (r.startsWith('status:')) {
    st.setStatus(t, r.substring(7));
    toastAction('"${t.name}" moved to ${S.tabName(r.substring(7))}', 'Undo', () => st.undo());
  }
  if (r == 'category') await pickCategoryFor(anchor, [t]);
  if (r == 'list') await addToListMenu(anchor, [t.id]);
  if (r == 'fav') st.update(t, {'favourite': !t.favourite});
  if (r == 'wide') Nav.I.openTitle(t.id);
  if (r == 'tick') Nav.I.tick(t.id);
  if (r == 'delete' && anchor.mounted) await deleteWithConfirm(anchor, t);
}

Future<void> pickCategoryFor(BuildContext anchor, List<Title> ts) async {
  if (ts.isEmpty) return;
  final tab = ts.first.status;
  final cats = st.categoriesOf(tab);
  final r = await menuAt(anchor, [
    ('No category', Icons.inbox_outlined, ''),
    for (final c in cats) (c.name, Icons.folder_outlined, c.id),
  ]);
  if (r == null) return;
  st.batch(() {
    for (final t in ts) {
      if (t.status == tab) st.moveTitle(t, category: r.isEmpty ? null : r);
    }
  });
}

Future<void> addToListMenu(BuildContext anchor, List<String> ids) async {
  final ls = st.lists.toList()..sort((a, b) => a.order.compareTo(b.order));
  final r = await menuAt(anchor, [
    for (final l in ls) (l.name, l.ranked ? Icons.format_list_numbered : Icons.list, l.id),
    if (ls.isNotEmpty) ('', null, '-'),
    ('New list…', Icons.add, 'new'),
  ], width: 260);
  if (r == null || !anchor.mounted) return;
  String? id = r;
  if (r == 'new') {
    final name = await ask(anchor, 'New list', confirmLabel: 'Make list');
    if (name == null || name.isEmpty) return;
    id = st.create(T.list, {'name': name, 'items': <String>[], 'order': st.nextOrder(st.lists)});
  }
  final l = st.list(id);
  if (l == null) return;
  st.addToList(l, ids);
  toastAction('Added to "${l.name}"', 'Undo', () => st.undo());
}

// ---------------------------------------------------------------- the library

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  final search = TextEditingController(text: Nav.I.search);
  final scroll = ScrollController();

  String get tab => Nav.I.tab;
  String get tabKey => 'tab:$tab';

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Store.I, Settings.I, Nav.I]),
      builder: (context, _) => Container(color: tk.ground, child: _build(context)),
    );
  }

  Widget _build(BuildContext context) {
    final spec = viewFor(tabKey)..text = Nav.I.search;
    final all = tab == allTab;
    final inTab = all ? st.titles.toList() : st.inTab(tab).toList();
    // Sections, in order: (status heading?, category, titles, view, status).
    final sections = <_Section>[];
    for (final status in all ? S.all : [tab]) {
      final cats = st.categoriesOf(status);
      final mine = inTab.where((t) => t.status == status).toList();
      final byCat = <String?, List<Title>>{};
      for (final t in mine) {
        (byCat[st.categoryIdOf(t)] ??= []).add(t);
      }
      final statusKey = 'status:$status';
      final statusCount = mine.where(spec.matches).length;
      final statusHidden = all && isClosed(statusKey, statusCount);
      if (all) sections.add(_Section.heading(status, statusCount));
      if (statusHidden) continue;
      for (final c in cats) {
        final own = hasOwnView(c) ? (viewFor('cat:${c.id}')..text = Nav.I.search) : spec;
        sections.add(_Section(status, c, own.apply(byCat[c.id] ?? const []), own, showHeader: true));
      }
      final loose = byCat[null] ?? const <Title>[];
      if (loose.isNotEmpty || cats.isEmpty) sections.add(_Section(status, null, spec.apply(loose), spec, showHeader: cats.isNotEmpty));
    }
    bool open(_Section s) => s.category == null || !isClosed(s.category!.id, s.titles.length);
    Nav.I.visible = [
      for (final s in sections)
        if (!s.isHeading && open(s)) ...s.titles.map((t) => t.id),
    ];
    final shownCount = sections.where((s) => !s.isHeading).fold<int>(0, (n, s) => n + s.titles.length);
    final list = cfg.display == 'list';

    Widget content = Scrollbar(
      controller: scroll,
      child: CustomScrollView(
        controller: scroll,
        physics: ctrlDown ? const NeverScrollableScrollPhysics() : null,
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 6)),
          for (final s in sections)
            if (s.isHeading)
              SliverToBoxAdapter(child: _statusHeading(s.status, s.count))
            else ...[
              if (s.showHeader) SliverToBoxAdapter(child: _sectionHeader(s.category, s.titles.length, s.view, s.status)),
              if (open(s))
                if (s.titles.isEmpty)
                  SliverToBoxAdapter(child: _dropHere(s.category, s.status))
                else ...[
                  TitleGrid(titles: s.titles, custom: s.view.sort == 'custom', category: s.category?.id, status: s.status),
                  SliverToBoxAdapter(child: DropZone(status: s.status, category: s.category?.id)),
                ],
            ],
          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    );
    if (list) content = Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1240), child: content));

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _tabs(),
      _toolbar(spec, inTab, shownCount),
      TypeBar(spec: spec, pool: inTab, onChanged: (v) => saveView(tabKey, v)),
      ActiveFilters(spec: spec, hideMedia: true, onChanged: (v) => saveView(tabKey, v)),
      if (Nav.I.ticked.isNotEmpty) TickBar(ids: Nav.I.ticked.toList()),
      Expanded(
        child: inTab.isEmpty
            ? _empty()
            : Listener(
                onPointerSignal: (e) {
                  if (e is PointerScrollEvent && ctrlDown) {
                    zoomCovers(e.scrollDelta.dy > 0 ? -1 : 1);
                  }
                },
                child: content,
              ),
      ),
    ]);
  }

  /// In the All tab: one heading per status, above its categories.
  Widget _statusHeading(String status, int count) {
    final key = 'status:$status';
    final hidden = isClosed(key, count);
    void flip() => toggleSection(key, count);
    final chevron = IconBtn(hidden ? Icons.chevron_right : Icons.expand_more, tooltip: hidden ? 'Show' : 'Hide', onTap: flip);
    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => st.title(d.data) != null && st.title(d.data)!.status != status,
      onAcceptWithDetails: (d) => moveTo(d.data, status, st.defaultCategory(status), null, const []),
      builder: (context, cand, _) => Container(
        margin: isPhone ? const EdgeInsets.fromLTRB(4, 12, 4, 4) : EdgeInsets.fromLTRB(gutter - 34, 14, gutter - 16, 4),
        padding: EdgeInsets.fromLTRB(isPhone ? 8 : 0, 6, isPhone ? 0 : 10, 6),
        decoration: BoxDecoration(
          color: cand.isNotEmpty ? lk.tint(tk.panel, 0.2) : tk.panel,
          borderRadius: BorderRadius.circular(lk.rControl),
        ),
        child: _clickable(flip, Row(children: [
          if (!isPhone) ...[chevron, const SizedBox(width: 4)],
          Text(S.tabName(status), style: ts(size: 17, w: FontWeight.w700)),
          const SizedBox(width: 8),
          Text('$count', style: ts(c: tk.faint, tab: true)),
          const SizedBox(width: 10),
          Icon(mediaIconForTab(status), size: 16 * sc, color: lk.acc),
          const Spacer(),
          Btn.ghost(isPhone ? 'Open' : 'Open the tab', dense: true, onTap: () => Nav.I.openTab(status)),
          if (isPhone) chevron,
        ])),
      ),
    );
  }

  /// A heading bar you can click anywhere to open or close.
  Widget _clickable(VoidCallback? onTap, Widget child) => onTap == null
      ? child
      : MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: child),
        );

  Widget _tabs() {
    return Container(
      padding: EdgeInsets.fromLTRB(isPhone ? 4 : 12, isPhone ? 4 : 10, isPhone ? 4 : 12, 0),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.line))),
      child: LayoutBuilder(
        builder: (context, box) {
          if (isPhone) {
            return SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [for (final s in [allTab, ...S.all]) _tab(s)]));
          }
          final narrow = box.maxWidth < 640;
          return Row(children: [for (final s in [allTab, ...S.all]) Flexible(child: _tab(s, narrow: narrow))]);
        },
      ),
    );
  }

  Widget _tab(String s, {bool narrow = false}) {
    final on = s == tab;
    final n = s == allTab ? st.titles.length : st.inTab(s).length;
    return Hoverable(
      builder: (h) => GestureDetector(
        onTap: () => Nav.I.openTab(s),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            padding: EdgeInsets.fromLTRB(narrow ? 8 : 14, 8, narrow ? 8 : 14, 9),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: on ? lk.acc : Colors.transparent, width: 2))),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: Text(tabLabel(s), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 14, w: on ? FontWeight.w700 : FontWeight.w500, c: on ? tk.text : (h ? tk.text : tk.sec)))),
              if (!narrow) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: on ? lk.tint(tk.raised, 0.25) : tk.raised, borderRadius: BorderRadius.circular(9)),
                  child: Text('$n', style: ts(size: 11, w: FontWeight.w600, c: on ? tk.text : tk.faint, tab: true)),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  Widget _toolbar(ViewSpec spec, List<Title> inTab, int shown) {
    if (isPhone) return _phoneToolbar(spec, inTab, shown);
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 10, gutter - 8, 8),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          SizedBox(
            width: 260,
            child: Field(
              controller: search,
              focusNode: Nav.I.searchFocus,
              hint: 'Search ${tabLabel(tab)}  ( / )',
              icon: Icons.search,
              onChanged: (s) {
                Nav.I.search = s;
                Nav.I.changed();
              },
              onClear: () {
                Nav.I.search = '';
                Nav.I.changed();
              },
            ),
          ),
          FilterButton(spec: spec, pool: inTab, onChanged: (v) => saveView(tabKey, v)),
          SortControls(spec: spec, onChanged: (v) => saveView(tabKey, v)),
          PresetsButton(onPick: (v) => saveView(tabKey, v)),
          Seg<String>(
            value: cfg.display,
            items: const [('grid', 'Grid'), ('compact', 'Compact'), ('list', 'List')],
            onChanged: (v) {
              cfg.display = v;
              cfg.save();
            },
          ),
          if (cfg.display != 'list')
            SizedBox(
              width: 110,
              child: Slider(
                value: cfg.coverWidth,
                min: 90,
                max: 320,
                onChanged: (v) {
                  cfg.coverWidth = v;
                  cfg.changed();
                },
                onChangeEnd: (_) => cfg.save(),
              ),
            ),
          Btn('Random', icon: Icons.casino_outlined, tooltip: 'Pick something at random from what\'s shown (R)', onTap: () => randomPickFromShown(context)),
          Text(
            spec.hasFilters || Nav.I.search.isNotEmpty ? '$shown of ${inTab.length} shown' : '${inTab.length} titles',
            style: ts(c: tk.faint, tab: true),
          ),
          Builder(builder: (bctx) => Btn.ghost('Categories', icon: Icons.folder_outlined, onTap: () => showCategoriesDialog(bctx, tab == allTab ? S.progress : tab))),
          Btn.primary('Add title', icon: Icons.add, tooltip: 'Add a title (N)', onTap: () => showAddDialog(context, status: tab == allTab ? S.planned : tab)),
        ],
      ),
    );
  }

  /// The phone: search on its own line, then filter, sort and the rest.
  Widget _phoneToolbar(ViewSpec spec, List<Title> inTab, int shown) {
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 10, 4, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Field(
              controller: search,
              focusNode: Nav.I.searchFocus,
              hint: 'Search ${tabLabel(tab)}',
              icon: Icons.search,
              onChanged: (s) {
                Nav.I.search = s;
                Nav.I.changed();
              },
              onClear: () {
                Nav.I.search = '';
                Nav.I.changed();
              },
            ),
          ),
          const PhoneSyncIcon(),
          Builder(builder: (b) => IconBtn(Icons.more_vert, tooltip: 'More', onTap: () => _phoneMore(b))),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          FilterButton(spec: spec, pool: inTab, onChanged: (v) => saveView(tabKey, v)),
          const SizedBox(width: 6),
          Flexible(child: SortControls(spec: spec, onChanged: (v) => saveView(tabKey, v))),
          const Spacer(),
          IconBtn(Icons.casino_outlined, tooltip: 'Random pick', onTap: () => randomPickFromShown(context)),
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 8),
            child: Text(spec.hasFilters || Nav.I.search.isNotEmpty ? '$shown/${inTab.length}' : '${inTab.length}', style: ts(c: tk.faint, tab: true)),
          ),
        ]),
      ]),
    );
  }

  Future<void> _phoneMore(BuildContext b) async {
    final r = await menuAt(b, [
      ('Grid', cfg.display == 'grid' ? Icons.radio_button_checked : Icons.radio_button_off, 'grid'),
      ('Compact grid', cfg.display == 'compact' ? Icons.radio_button_checked : Icons.radio_button_off, 'compact'),
      ('List', cfg.display == 'list' ? Icons.radio_button_checked : Icons.radio_button_off, 'list'),
      ('', null, '-'),
      if (cfg.phoneCols > 2) ('Bigger covers', Icons.zoom_in, 'bigger'),
      if (cfg.phoneCols < 5) ('Smaller covers', Icons.zoom_out, 'smaller'),
      ('', null, '-'),
      ('Presets…', Icons.bookmarks_outlined, 'presets'),
      ('Categories…', Icons.folder_outlined, 'cats'),
    ], width: 240);
    if (r == null || !b.mounted) return;
    switch (r) {
      case 'grid' || 'compact' || 'list':
        cfg.display = r;
      case 'bigger':
        cfg.phoneCols--;
      case 'smaller':
        cfg.phoneCols++;
      case 'presets':
        await showPresets(b, (v) => saveView(tabKey, v));
      case 'cats':
        await showCategoriesDialog(b, tab == allTab ? S.progress : tab);
    }
    cfg.save();
  }

  Widget _sectionHeader(MediaCategory? c, int count, ViewSpec v, String status) {
    final collapsed = c != null && isClosed(c.id, count);
    final VoidCallback? flip = c == null ? null : () => toggleSection(c.id, count);
    final chevron = IconBtn(collapsed ? Icons.chevron_right : Icons.expand_more, tooltip: collapsed ? 'Show' : 'Hide', onTap: flip);
    final header = _clickable(flip, Padding(
      padding: EdgeInsets.fromLTRB(isPhone ? gutter : gutter - 34, 10, isPhone ? 0 : gutter, 6),
      child: Row(children: [
        if (!isPhone) ...[chevron, const SizedBox(width: 4)],
        Text(c?.name ?? 'No category', style: ts(size: 15, w: FontWeight.w700, c: c == null ? tk.sec : tk.text)),
        const SizedBox(width: 8),
        Text('$count', style: ts(c: tk.faint, tab: true)),
        if (c != null && hasOwnView(c)) ...[
          const SizedBox(width: 10),
          Text('${sortNames[v.sort] ?? v.sort}${v.desc ? ' ↓' : ''}${v.hasFilters ? ' · ${v.filterCount} filters' : ''}', style: ts(c: lk.acc, size: 12)),
        ],
        const SizedBox(width: 8),
        Expanded(child: Container(height: 1, color: tk.line)),
        if (c != null)
          Builder(
            builder: (bctx) => IconBtn(Icons.more_horiz, tooltip: 'Category options', onTap: () => _categoryMenu(bctx, c)),
          ),
        if (isPhone && c != null) chevron,
      ]),
    ));
    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => st.title(d.data) != null,
      onAcceptWithDetails: (d) => moveTo(d.data, status, c?.id, null, const []),
      builder: (context, cand, _) => Container(
        color: cand.isNotEmpty ? lk.tint(tk.ground, 0.12) : null,
        child: header,
      ),
    );
  }

  Widget _dropHere(MediaCategory? c, String status) => DragTarget<String>(
        onWillAcceptWithDetails: (d) => st.title(d.data) != null,
        onAcceptWithDetails: (d) => moveTo(d.data, status, c?.id, null, const []),
        builder: (context, cand, _) => Container(
          margin: EdgeInsets.fromLTRB(gutter, 2, gutter, 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(
            color: cand.isNotEmpty ? lk.tint(tk.panel, 0.2) : null,
            borderRadius: BorderRadius.circular(lk.rControl),
            border: Border.all(color: cand.isNotEmpty ? lk.acc : tk.line),
          ),
          child: Text(Nav.I.search.isNotEmpty || viewFor(tabKey).hasFilters ? 'Nothing here matches.' : 'Empty. Drag titles here.', style: ts(c: tk.faint, size: 12)),
        ),
      );

  Future<void> _categoryMenu(BuildContext anchor, MediaCategory c) async {
    final cats = st.categoriesOf(c.tab);
    final i = cats.indexWhere((x) => x.id == c.id);
    final r = await menuAt(anchor, [
      ('Rename…', Icons.edit_outlined, 'rename'),
      ('Its own sort and filters…', Icons.tune, 'view'),
      if (hasOwnView(c)) ('Use the tab\'s sort and filters', Icons.restart_alt, 'noview'),
      if (i > 0) ('Move up', Icons.arrow_upward, 'up'),
      if (i < cats.length - 1) ('Move down', Icons.arrow_downward, 'down'),
      ('', null, '-'),
      ('Delete category', Icons.delete_outline, 'delete'),
    ]);
    if (r == null || !anchor.mounted) return;
    switch (r) {
      case 'rename':
        final n = await ask(anchor, 'Rename category', initial: c.name, confirmLabel: 'Rename');
        if (n != null && n.isNotEmpty) st.update(c, {'name': n});
      case 'view':
        await showCategoryView(anchor, c);
      case 'noview':
        st.update(c, {'view': null}, kind: 'view');
      case 'up':
      case 'down':
        final j = r == 'up' ? i - 1 : i + 1;
        st.batch(() {
          final a = cats[i].order, b = cats[j].order;
          st.update(cats[i], {'order': b});
          st.update(cats[j], {'order': a == b ? b + (r == 'up' ? 1 : -1) : a});
        });
      case 'delete':
        await deleteWithConfirm(anchor, c);
    }
  }

  Widget _empty() => EmptyState(
        icon: mediaIconForTab(tab),
        text: switch (tab) {
          allTab => 'Your library is empty. Add titles you want to watch, read or play.',
          S.progress => 'Nothing in progress. Start something from Planned, or add a title.',
          S.planned => 'Nothing planned yet. Add titles you want to watch, read or play.',
          S.hold => 'Nothing on hold.',
          S.completed => 'Nothing finished yet.',
          _ => 'Nothing dropped.',
        },
        action: Btn.primary('Add title', icon: Icons.add, onTap: () => showAddDialog(context, status: tab == allTab ? S.planned : tab)),
      );
}

IconData mediaIconForTab(String tab) => switch (tab) {
      S.progress => Icons.play_circle_outline,
      S.planned => Icons.bookmark_border,
      S.hold => Icons.pause_circle_outline,
      S.completed => Icons.check_circle_outline,
      _ => Icons.block,
    };

/// A category's own sort and filters, in a small dialog.
Future<void> showCategoryView(BuildContext context, MediaCategory c) async {
  var v = viewFor('cat:${c.id}');
  if (!hasOwnView(c)) v = viewFor('tab:${c.tab}');
  await showDialog<void>(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (dc, set) => AppDialog(
        title: '"${c.name}": its own sort and filters',
        width: 520,
        body: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('This category keeps these, whatever the tab uses.', style: ts(c: tk.sec)),
          const SizedBox(height: 12),
          Row(children: [
            SortControls(spec: v, onChanged: (nv) => set(() => v = nv)),
            const SizedBox(width: 8),
            FilterButton(spec: v, pool: st.titles.where((t) => t.category == c.id), onChanged: (nv) => set(() => v = nv)),
          ]),
          const SizedBox(height: 8),
          ActiveFilters(spec: v, onChanged: (nv) => set(() => v = nv)),
        ]),
        actions: [
          Btn('Cancel', onTap: () => Navigator.pop(dc)),
          Btn.primary('Use these', onTap: () {
            saveView('cat:${c.id}', v);
            Navigator.pop(dc);
          }),
        ],
      ),
    ),
  );
}

/// Add, rename, reorder and delete a tab's categories.
Future<void> showCategoriesDialog(BuildContext context, String tab) => showDialog<void>(
      context: context,
      builder: (dc) => ListenableBuilder(
        listenable: Store.I,
        builder: (dc, _) {
          final cats = st.categoriesOf(tab);
          return AppDialog(
            title: 'Categories in ${S.tabName(tab)}',
            width: 520,
            body: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Group this tab\'s titles, like Now, Next, Later and Eventually. A title is in one category at a time; moving it to another tab puts it in that tab\'s first category.',
                  style: ts(c: tk.sec)),
              const SizedBox(height: 10),
              if (cats.isEmpty) Text('No categories yet.', style: ts(c: tk.faint)),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: ReorderableListView(
                  shrinkWrap: true,
                  buildDefaultDragHandles: false,
                  onReorder: (a, b) {
                    if (b > a) b--;
                    final l = [...cats];
                    final x = l.removeAt(a);
                    l.insert(b, x);
                    st.batch(() {
                      for (var i = 0; i < l.length; i++) {
                        if (l[i].order != i + 1) st.update(l[i], {'order': (i + 1).toDouble()});
                      }
                    });
                  },
                  children: [
                    for (var i = 0; i < cats.length; i++)
                      Container(
                        key: ValueKey(cats[i].id),
                        height: lk.hRow + 6,
                        child: Row(children: [
                          ReorderableDragStartListener(index: i, child: Icon(Icons.drag_indicator, size: 18 * sc, color: tk.faint)),
                          const SizedBox(width: 8),
                          Expanded(child: Text(cats[i].name, style: ts(w: FontWeight.w600))),
                          Text('${st.titles.where((t) => st.categoryIdOf(t) == cats[i].id).length}', style: ts(c: tk.faint, tab: true)),
                          const SizedBox(width: 8),
                          IconBtn(Icons.edit_outlined, tooltip: 'Rename', onTap: () async {
                            final n = await ask(dc, 'Rename category', initial: cats[i].name, confirmLabel: 'Rename');
                            if (n != null && n.isNotEmpty) st.update(cats[i], {'name': n});
                          }),
                          IconBtn(Icons.delete_outline, tooltip: 'Delete', onTap: () => deleteWithConfirm(dc, cats[i])),
                        ]),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 6, children: [
                Btn('New category', icon: Icons.add, onTap: () async {
                  final n = await ask(dc, 'New category', confirmLabel: 'Add');
                  if (n == null || n.isEmpty) return;
                  st.create(T.category, {'name': n, 'tab': tab, 'order': st.nextOrder(st.categoriesOf(tab))});
                }),
                if (cats.isEmpty)
                  Btn.ghost('Add Now, Next, Later, Eventually', onTap: () {
                    st.batch(() {
                      var o = 1.0;
                      for (final n in ['Now', 'Next', 'Later', 'Eventually']) {
                        st.create(T.category, {'name': n, 'tab': tab, 'order': o++});
                      }
                    });
                  }),
              ]),
            ]),
            actions: [Btn.primary('Done', onTap: () => Navigator.pop(dc))],
            onEnter: () => Navigator.pop(dc),
          );
        },
      ),
    );

// ---------------------------------------------------------------- the bar for ticked titles

class TickBar extends StatelessWidget {
  const TickBar({super.key, required this.ids, this.list});
  final List<String> ids;

  /// In a list: "Remove from list" too.
  final MediaList? list;

  @override
  Widget build(BuildContext context) {
    final ts0 = [for (final id in ids) st.title(id)].whereType<Title>().toList();
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(color: lk.tint(tk.panel, 0.12), borderRadius: BorderRadius.circular(lk.rControl), border: Border.all(color: lk.tint(tk.line, 0.4))),
      child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 6, children: [
        Text('${ids.length} ticked', style: ts(w: FontWeight.w700)),
        Builder(
          builder: (b) => Btn('Move to…', icon: Icons.arrow_forward, dense: true, onTap: () async {
            final r = await menuAt(b, [for (final s in S.all) (S.tabName(s), mediaIconForTab(s), s)]);
            if (r == null) return;
            st.batch(() {
              for (final t in ts0) {
                st.setStatus(st.title(t.id)!, r);
              }
            });
            Nav.I.clearTicks();
            toastAction('${ts0.length} titles moved to ${S.tabName(r)}', 'Undo', () => st.undo());
          }),
        ),
        if (ts0.map((t) => t.status).toSet().length == 1 && st.categoriesOf(ts0.first.status).isNotEmpty)
          Builder(builder: (b) => Btn('Category…', icon: Icons.folder_outlined, dense: true, onTap: () => pickCategoryFor(b, ts0))),
        Builder(builder: (b) => Btn('Add to a list…', icon: Icons.playlist_add, dense: true, onTap: () => addToListMenu(b, ids))),
        if (list != null)
          Btn('Remove from list', icon: Icons.playlist_remove, dense: true, onTap: () {
            st.removeFromList(list!, ids);
            Nav.I.clearTicks();
            toastAction('Removed from "${list!.name}"', 'Undo', () => st.undo());
          }),
        Btn('Move to trash', kind: BtnKind.dangerGhost, icon: Icons.delete_outline, dense: true, onTap: () => trashTicked(context)),
        Btn.ghost('Clear', dense: true, onTap: Nav.I.clearTicks),
      ]),
    );
  }
}

// ---------------------------------------------------------------- the grid of titles

/// Titles as a grid of covers (or a list), as a sliver.
class TitleGrid extends StatelessWidget {
  const TitleGrid({super.key, required this.titles, this.custom = false, this.category, this.status, this.ranks, this.onReorder});

  /// The status these titles are in (dropping one from another status moves it here).
  final String? status;
  final List<Title> titles;

  /// Sorted by your own order, so dragging reorders.
  final bool custom;

  /// The category they're in (dropping a title from elsewhere moves it here).
  final String? category;

  /// Ranks to show (ranked lists).
  final Map<String, int>? ranks;

  /// A list's own reordering (instead of the library's).
  final void Function(Title moved, Title? before)? onReorder;

  @override
  Widget build(BuildContext context) {
    final display = cfg.display;
    if (display == 'list') {
      return SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: gutter - 8),
        sliver: SliverList.builder(
          itemCount: titles.length,
          itemBuilder: (context, i) => TitleTile(t: titles[i], row: true, grid: this, index: i),
        ),
      );
    }
    final w = cfg.coverWidth;
    final compact = display == 'compact';
    final textH = compact ? 0.0 : 18 * sc * 2 + 38 * sc;
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 0),
      sliver: SliverGrid.builder(
        gridDelegate: _CoverGrid(w, textH, cols: isPhone ? cfg.phoneCols : null),
        itemCount: titles.length,
        itemBuilder: (context, i) => TitleTile(t: titles[i], grid: this, index: i),
      ),
    );
  }
}

class _CoverGrid extends SliverGridDelegate {
  _CoverGrid(this.width, this.textH, {this.cols});
  final double width;
  final double textH;

  /// A fixed number across (the phone), instead of a width.
  final int? cols;
  @override
  SliverGridLayout getLayout(SliverConstraints c) {
    final gap = isPhone ? 8.0 : 10.0;
    final cols = this.cols ?? math.max(1, ((c.crossAxisExtent + gap) / (width + gap)).floor());
    final cw = (c.crossAxisExtent - gap * (cols - 1)) / cols;
    final h = cw * 1.5 + textH;
    return SliverGridRegularTileLayout(
      crossAxisCount: cols,
      mainAxisStride: h + gap,
      crossAxisStride: cw + gap,
      childMainAxisExtent: h,
      childCrossAxisExtent: cw,
      reverseCrossAxis: false,
    );
  }

  @override
  bool shouldRelayout(_CoverGrid old) => old.width != width || old.textH != textH || old.cols != cols;
}

/// One title in a grid or list: click opens, Ctrl/Shift-click ticks,
/// right-click shows quick actions, drag reorders or moves it.
class TitleTile extends StatelessWidget {
  const TitleTile({super.key, required this.t, required this.grid, required this.index, this.row = false});
  final Title t;
  final TitleGrid grid;
  final int index;
  final bool row;

  void _tap() {
    if (ctrlDown || shiftDown) {
      Nav.I.tick(t.id, range: shiftDown);
    } else if (Nav.I.ticked.isNotEmpty) {
      Nav.I.tick(t.id);
    } else {
      Nav.I.openTitle(t.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final open = Nav.I.title == t.id;
    final ticked = Nav.I.ticked.contains(t.id);
    final rank = grid.ranks?[t.id];
    final body = row ? _row(open, ticked, rank) : _card(open, ticked, rank);
    final interactive = Builder(
      builder: (ctx) => GestureDetector(
        onTap: _tap,
        onSecondaryTap: () => titleMenu(ctx, t),
        // The phone: hold for the quick actions (dragging would fight scrolling).
        onLongPress: isPhone ? () => titleMenu(ctx, t) : null,
        child: MouseRegion(cursor: SystemMouseCursors.click, child: body),
      ),
    );
    if (isPhone) return interactive;
    final feedback = Material(
      color: Colors.transparent,
      child: Opacity(opacity: 0.85, child: SizedBox(width: 90, height: 135, child: TitleCover(t, badges: false))),
    );
    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => d.data != t.id && _canDrop(d.data),
      onAcceptWithDetails: (d) => _drop(d.data),
      builder: (context, cand, _) => Stack(fit: row ? StackFit.loose : StackFit.expand, clipBehavior: Clip.none, children: [
        Draggable<String>(
          data: t.id,
          feedback: feedback,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          childWhenDragging: Opacity(opacity: 0.35, child: interactive),
          child: interactive,
        ),
        if (cand.isNotEmpty)
          Positioned(
            left: row ? 0 : -6,
            top: row ? -2 : 0,
            bottom: row ? null : 0,
            right: row ? 0 : null,
            child: Container(width: row ? null : 3, height: row ? 3 : null, decoration: BoxDecoration(gradient: lk.grad, borderRadius: BorderRadius.circular(2))),
          ),
      ]),
    );
  }

  bool _canDrop(String id) {
    final x = st.title(id);
    if (x == null) return false;
    if (grid.onReorder != null) return grid.custom;
    return grid.custom || x.status != t.status || st.categoryIdOf(x) != grid.category;
  }

  /// Dropped on this title: the dragged one goes just before it (in its
  /// category, and its status in the All tab).
  void _drop(String id) {
    final x = st.title(id);
    if (x == null) return;
    if (grid.onReorder != null) {
      grid.onReorder!(x, t);
      return;
    }
    moveTo(id, grid.status ?? t.status, grid.category, t, grid.titles, custom: grid.custom);
  }

  Widget _card(bool open, bool ticked, int? rank) {
    final compact = cfg.display == 'compact';
    final cover = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(lk.rControl + 1),
        border: Border.all(color: open ? lk.outline : (ticked ? lk.acc : Colors.transparent), width: open || ticked ? 2 : 0),
      ),
      child: Stack(fit: StackFit.expand, children: [
        TitleCover(t, badges: cfg.coverBadges, progressLine: cfg.showProgressBar, rank: rank),
        if (ticked)
          Container(
            decoration: BoxDecoration(color: lk.tint(Colors.black, 0.2).withValues(alpha: 0.35), borderRadius: BorderRadius.circular(lk.rControl)),
            alignment: Alignment.topRight,
            padding: const EdgeInsets.all(6),
            child: Icon(Icons.check_circle, color: lk.acc, size: 22 * sc),
          ),
        if (compact)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(8, 18, 8, 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(lk.rControl)),
                gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xE6000000)]),
              ),
              child: Text(t.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(size: 12.5, w: FontWeight.w600, c: Colors.white)),
            ),
          ),
      ]),
    );
    if (compact) return cover;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AspectRatio(aspectRatio: 2 / 3, child: cover),
      const SizedBox(height: 6),
      Text(t.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(size: 13, w: FontWeight.w600)),
      Text(_sub(), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 11.5, c: tk.faint)),
      Text(_time(), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 11.5, c: tk.sec)),
    ]);
  }

  String _sub() => [
        t.mt.name,
        if (t.year != null) '${t.year}',
        if (t.status == S.progress || t.status == S.hold) t.progressText(),
      ].where((x) => x.isNotEmpty).join(' · ');

  /// How long it takes, or (started) how long is left.
  String _time() {
    if ((t.status == S.progress || t.status == S.hold) && t.leftMinutes != null && t.progress > 0) {
      return t.timeIsEstimate ? 'about ${roughText(t.leftMinutes!)} left' : '${minutesText(t.leftMinutes!)} left';
    }
    return t.lengthLabel();
  }

  Widget _row(bool open, bool ticked, int? rank) {
    if (isPhone) return _phoneRow(open, ticked, rank);
    return Container(
      height: 84 * sc,
      margin: const EdgeInsets.only(bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: open ? lk.tint(tk.ground, 0.12) : (ticked ? lk.tint(tk.ground, 0.17) : (index.isOdd ? tk.panel.withValues(alpha: 0.4) : null)),
        borderRadius: BorderRadius.circular(lk.rControl),
      ),
      child: Row(children: [
        if (rank != null) SizedBox(width: 34, child: Text('#$rank', style: ts(w: FontWeight.w700, c: lk.acc, tab: true))),
        AspectRatio(aspectRatio: 2 / 3, child: CoverImage(t.coverUrl, name: '', media: t.media, small: true)),
        const SizedBox(width: 12),
        Expanded(
          flex: 5,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w600)),
            Text([t.mt.name, if (t.genres.isNotEmpty) t.genres.take(3).join(', ')].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 12, c: tk.faint)),
          ]),
        ),
        SizedBox(width: 90, child: Text(S.label(t.status, t.mt), style: ts(c: tk.sec, size: 12))),
        SizedBox(width: 170, child: Text(_time(), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(c: tk.sec, size: 12))),
        SizedBox(
          width: 140,
          child: Row(children: [
            Expanded(child: Text(t.status == S.planned && t.progress == 0 ? '' : t.progressText(), style: ts(c: tk.sec, size: 12, tab: true), overflow: TextOverflow.ellipsis)),
            if (t.fraction != null && t.progress > 0 && !t.mt.isMovie) SizedBox(width: 50, child: Progress(value: t.fraction, height: 4)),
          ]),
        ),
        const SizedBox(width: 12),
        SizedBox(width: 54, child: Text(t.year?.toString() ?? '', style: ts(c: tk.faint, size: 12, tab: true))),
        SizedBox(
          width: 56,
          child: t.rating == null
              ? const SizedBox()
              : Row(children: [Icon(Icons.star_rounded, size: 14 * sc, color: const Color(0xFFFFD166)), const SizedBox(width: 3), Text('${t.rating}', style: ts(tab: true, w: FontWeight.w600))]),
        ),
        SizedBox(width: 44, child: Text(t.score == null ? '' : '${t.score}%', style: ts(c: tk.faint, size: 12, tab: true))),
        if (ticked) Icon(Icons.check_circle, color: lk.acc, size: 18 * sc),
      ]),
    );
  }
}

extension _PhoneRow on TitleTile {
  /// The list view on the phone: cover, name, then progress and rating under it.
  Widget _phoneRow(bool open, bool ticked, int? rank) => Container(
        height: 92 * sc,
        margin: const EdgeInsets.only(bottom: 2),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: ticked ? lk.tint(tk.ground, 0.17) : (index.isOdd ? tk.panel.withValues(alpha: 0.4) : null),
          borderRadius: BorderRadius.circular(lk.rControl),
        ),
        child: Row(children: [
          if (rank != null) SizedBox(width: 30, child: Text('#$rank', style: ts(w: FontWeight.w700, c: lk.acc, tab: true))),
          AspectRatio(aspectRatio: 2 / 3, child: CoverImage(t.coverUrl, name: '', media: t.media, small: true)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w600)),
              Text(_sub(), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 12, c: tk.faint)),
              Row(children: [
                Expanded(child: Text(_time(), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 12, c: tk.sec))),
                if (t.rating != null) ...[
                  Icon(Icons.star_rounded, size: 14 * sc, color: const Color(0xFFFFD166)),
                  const SizedBox(width: 2),
                  Text('${t.rating}', style: ts(tab: true, w: FontWeight.w600, size: 12)),
                ],
              ]),
              if (t.fraction != null && t.progress > 0 && !t.mt.isMovie) ...[const SizedBox(height: 4), Progress(value: t.fraction, height: 3)],
            ]),
          ),
          if (ticked) Padding(padding: const EdgeInsets.only(left: 6), child: Icon(Icons.check_circle, color: lk.acc, size: 18 * sc)),
        ]),
      );
}

// ---------------------------------------------------------------- random pick

Future<void> showRandomPick(BuildContext context, List<Title> pool) async {
  var pick = randomPick(pool);
  await showDialog<void>(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (dc, set) {
        final t = pick!;
        return AppDialog(
          title: 'Random pick',
          width: 560,
          body: SizedBox(height: 250, child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 160, height: 240, child: TitleCover(t, progressLine: false)),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t.name, style: ts(size: 18, w: FontWeight.w700)),
                const SizedBox(height: 4),
                Text([t.mt.name, if (t.year != null) '${t.year}'].join(' · '), style: ts(c: tk.sec)),
                const SizedBox(height: 8),
                Text(t.lengthLabel(), style: ts(c: tk.sec, size: 12.5)),
                const SizedBox(height: 6),
                Text(t.description, maxLines: 7, overflow: TextOverflow.ellipsis, style: ts(c: tk.sec, size: 12.5)),
                const SizedBox(height: 8),
                Text('From ${pool.length} shown', style: ts(c: tk.faint, size: 12)),
              ]),
            ),
          ])),
          actions: [
            Btn('Pick again', icon: Icons.casino_outlined, onTap: () => set(() => pick = randomPick(pool, avoid: t.id))),
            Btn('Open', onTap: () {
              Navigator.pop(dc);
              Nav.I.openTitle(t.id);
            }),
            if (t.status != S.progress)
              Btn.primary('Start it', icon: Icons.play_arrow, onTap: () {
                Navigator.pop(dc);
                st.setStatus(t, S.progress);
                Nav.I.openTitle(t.id);
                toastAction('"${t.name}" moved to In Progress', 'Undo', () => st.undo());
              }),
          ],
        );
      },
    ),
  );
}

/// Arrow keys in a text box shouldn't page through titles.
KeyEventResult passKeys(FocusNode n, KeyEvent e) => KeyEventResult.ignored;
