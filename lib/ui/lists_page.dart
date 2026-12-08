import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart' hide Title;

import '../core/model.dart';
import '../core/platform.dart';
import '../core/settings.dart';
import '../core/store.dart';
import 'add_dialog.dart';
import 'app.dart';
import 'common.dart';
import 'cover.dart';
import 'filter_panel.dart';
import 'import_page.dart';
import 'library_page.dart';
import 'widgets.dart';

/// Your own lists: ordered or ranked, mixing any types. Every title in a list
/// is in your library too; lists only put them in an order or a group.
class ListsPage extends StatefulWidget {
  const ListsPage({super.key});
  @override
  State<ListsPage> createState() => _ListsPageState();
}

class _ListsPageState extends State<ListsPage> {
  final search = TextEditingController();
  final scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Store.I, Settings.I, Nav.I]),
      builder: (context, _) {
        final ls = st.lists.toList()..sort((a, b) => a.order.compareTo(b.order));
        var cur = st.list(Nav.I.list);
        if (isPhone) {
          // The phone: the lists, or one list over the whole screen.
          if (cur == null || cur.deleted) return Container(color: tk.panel, child: ls.isEmpty ? _none() : _side(ls, null));
          return Container(
            color: tk.ground,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 8, 0),
                child: Row(children: [
                  IconBtn(Icons.arrow_back, tooltip: 'All lists', onTap: () {
                    Nav.I.list = null;
                    Nav.I.changed();
                  }),
                  const SizedBox(width: 4),
                  Text('Lists', style: ts(c: tk.sec)),
                ]),
              ),
              Expanded(child: _list(cur)),
            ]),
          );
        }
        if (cur == null || cur.deleted) cur = ls.isEmpty ? null : ls.first;
        return Container(
          color: tk.ground,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(width: 260, child: _side(ls, cur)),
            Container(width: 1, color: tk.line),
            Expanded(child: cur == null ? _none() : _list(cur)),
          ]),
        );
      },
    );
  }

  Widget _side(List<MediaList> ls, MediaList? cur) {
    return Container(
      color: tk.panel,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 16, 10, 8),
          child: Row(children: [
            Expanded(child: Text('Lists', style: ts(size: 20, w: FontWeight.w700))),
            Btn('New', icon: Icons.add, dense: true, onTap: _newList),
          ]),
        ),
        Expanded(
          child: ReorderableListView.builder(
            buildDefaultDragHandles: false,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            itemCount: ls.length,
            onReorder: (a, b) {
              if (b > a) b--;
              final l = [...ls];
              final x = l.removeAt(a);
              l.insert(b, x);
              st.batch(() {
                for (var i = 0; i < l.length; i++) {
                  if (l[i].order != i + 1) st.update(l[i], {'order': (i + 1).toDouble()});
                }
              });
            },
            itemBuilder: (context, i) {
              final l = ls[i];
              final on = l.id == cur?.id;
              final n = l.items.where((id) => st.title(id)?.deleted == false).length;
              return ReorderableDragStartListener(
                key: ValueKey(l.id),
                index: i,
                child: DragTarget<String>(
                  onWillAcceptWithDetails: (d) => st.title(d.data) != null && !l.items.contains(d.data),
                  onAcceptWithDetails: (d) {
                    st.addToList(l, [d.data]);
                    toastAction('Added to "${l.name}"', 'Undo', () => st.undo());
                  },
                  builder: (context, cand, _) => Hoverable(
                    builder: (h) => GestureDetector(
                      onTap: () => Nav.I.openList(l.id),
                      child: Container(
                        height: 44 * sc,
                        margin: const EdgeInsets.only(bottom: 2),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: cand.isNotEmpty ? lk.tint(tk.panel, 0.25) : (on ? tk.raised : (h ? tk.raised.withValues(alpha: 0.5) : null)),
                          borderRadius: BorderRadius.circular(lk.rControl),
                        ),
                        child: Row(children: [
                          Icon(l.ranked ? Icons.format_list_numbered : Icons.list, size: 18 * sc, color: on ? lk.acc : tk.sec),
                          const SizedBox(width: 10),
                          Expanded(child: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(w: on ? FontWeight.w600 : null))),
                          Text('$n', style: ts(c: tk.faint, tab: true)),
                        ]),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (!isPhone)
          Padding(
            padding: const EdgeInsets.all(10),
            child: Text('Drag lists to reorder them. Drag a title from the open list onto another list to add it there too.', style: ts(c: tk.faint, size: 11.5)),
          ),
      ]),
    );
  }

  Future<void> _newList() async {
    final r = await showDialog<(String, bool)>(
      context: context,
      builder: (dc) {
        final name = TextEditingController();
        var ranked = false;
        return StatefulBuilder(
          builder: (dc, set) => AppDialog(
            title: 'New list',
            body: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Field(controller: name, hint: 'Name, like "MCU watch order" or "Favourite films"', autofocus: true, onSubmitted: (v) => Navigator.pop(dc, (v.trim(), ranked))),
              const SizedBox(height: 12),
              Seg<bool>(value: ranked, items: const [(false, 'Ordered'), (true, 'Ranked (#1, #2…)')], onChanged: (v) => set(() => ranked = v)),
              const SizedBox(height: 6),
              Text(ranked ? 'Titles are numbered in the order you drag them into.' : 'Titles keep the order you drag them into, with no numbers.', style: ts(c: tk.faint, size: 12)),
            ]),
            actions: [
              Btn('Cancel', onTap: () => Navigator.pop(dc)),
              Btn.primary('Make list', onTap: () => Navigator.pop(dc, (name.text.trim(), ranked))),
            ],
          ),
        );
      },
    );
    if (r == null || r.$1.isEmpty) return;
    final id = st.create(T.list, {'name': r.$1, 'ranked': r.$2, 'items': <String>[], 'order': st.nextOrder(st.lists)});
    Nav.I.openList(id);
  }

  Widget _none() => EmptyState(
        icon: Icons.format_list_numbered,
        text: 'No lists yet. Make one for a watch order, a top 10, or anything you want to keep together.',
        action: Btn.primary('New list', icon: Icons.add, onTap: _newList),
      );

  Widget _list(MediaList l) {
    final key = 'list:${l.id}';
    final spec = viewFor(key)..text = search.text;
    final all = [for (final id in l.items) st.title(id)].whereType<Title>().where((t) => !t.deleted).toList();
    final order = {for (var i = 0; i < all.length; i++) all[i].id: i};
    final ranks = l.ranked ? {for (final e in order.entries) e.key: e.value + 1} : null;
    final shown = spec.apply(all, customOrder: order);
    Nav.I.visible = shown.map((t) => t.id).toList();
    final custom = spec.sort == 'custom';
    final done = all.where((t) => t.status == S.completed).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: EdgeInsets.fromLTRB(16, isPhone ? 4 : 16, 12, 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.name, style: ts(size: isPhone ? 20 : 24, w: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                '${l.ranked ? 'Ranked' : 'Ordered'} · ${all.length} titles${all.isEmpty ? '' : ' · $done finished'}${l.description.isEmpty ? '' : ' · ${l.description}'}',
                style: ts(c: tk.faint),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ]),
          ),
          Builder(builder: (b) => isPhone ? IconBtn(Icons.playlist_add, tooltip: 'Add titles', onTap: () => _addMenu(b, l)) : Btn('Add titles', icon: Icons.playlist_add, onTap: () => _addMenu(b, l))),
          const SizedBox(width: 6),
          Builder(builder: (b) => IconBtn(Icons.more_horiz, tooltip: 'List options', onTap: () => _menu(b, l))),
        ]),
      ),
      if (all.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Progress(value: all.isEmpty ? 0 : done / all.length, height: 4),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 12, 8),
        child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
          SizedBox(
            width: isPhone ? double.infinity : 240,
            child: Field(controller: search, hint: 'Search this list', icon: Icons.search, onChanged: (_) => setState(() {}), onClear: () => setState(() {})),
          ),
          FilterButton(spec: spec, pool: all, onChanged: (v) => saveView(key, v), showStatus: true),
          SortControls(spec: spec, custom: l.ranked ? 'Rank' : 'List order', onChanged: (v) => saveView(key, v)),
          if (!isPhone) PresetsButton(onPick: (v) => saveView(key, v)),
          if (!isPhone) Seg<String>(
            value: cfg.display,
            items: const [('grid', 'Grid'), ('compact', 'Compact'), ('list', 'List')],
            onChanged: (v) {
              cfg.display = v;
              cfg.save();
            },
          ),
          if (isPhone)
            IconBtn(Icons.casino_outlined, tooltip: 'Random pick', onTap: () => randomPickFromShown(context))
          else
            Btn('Random', icon: Icons.casino_outlined, onTap: () => randomPickFromShown(context)),
          if (!custom && !isPhone) Text('Sorted, so dragging is off. Pick "${l.ranked ? 'Rank' : 'List order'}" to reorder.', style: ts(c: tk.faint, size: 12)),
        ]),
      ),
      TypeBar(spec: spec, pool: all, onChanged: (v) => saveView(key, v)),
      ActiveFilters(spec: spec, hideMedia: true, onChanged: (v) => saveView(key, v)),
      if (Nav.I.ticked.isNotEmpty) TickBar(ids: Nav.I.ticked.toList(), list: l),
      Expanded(
        child: all.isEmpty
            ? EmptyState(
                icon: Icons.playlist_add,
                text: 'This list is empty. Add titles from your library, or look up new ones.',
                action: Builder(builder: (b) => Btn.primary('Add titles', icon: Icons.add, onTap: () => _addMenu(b, l))),
              )
            : Listener(
                onPointerSignal: (e) {
                  if (e is PointerScrollEvent && ctrlDown) zoomCovers(e.scrollDelta.dy > 0 ? -1 : 1);
                },
                child: _centred(CustomScrollView(controller: scroll, slivers: [
                  TitleGrid(
                    titles: shown,
                    custom: custom,
                    ranks: ranks,
                    onReorder: (moved, before) {
                      final items = l.items.where((i) => i != moved.id).toList();
                      final at = before == null ? items.length : items.indexOf(before.id);
                      items.insert(at < 0 ? items.length : at, moved.id);
                      st.setListOrder(l, items);
                    },
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 40)),
                ])),
              ),
      ),
    ]);
  }

  /// The list view sits in the middle with space either side, like History.
  Widget _centred(Widget w) => cfg.display == 'list' ? Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1240), child: w)) : w;

  Future<void> _addMenu(BuildContext b, MediaList l) async {
    final r = await menuAt(b, [
      ('From your library…', Icons.video_library_outlined, 'library'),
      ('Look up a new title…', Icons.search, 'lookup'),
      ('From a list of names or a .txt file…', Icons.format_list_numbered, 'text'),
    ]);
    if (r == null || !mounted) return;
    if (r == 'text') {
      await showBulkAdd(context, listId: l.id);
    } else if (r == 'lookup') {
      await showAddDialog(context, list: l.id);
    } else {
      await pickFromLibrary(context, l);
    }
  }

  Future<void> _menu(BuildContext b, MediaList l) async {
    final r = await menuAt(b, [
      ('Rename…', Icons.edit_outlined, 'rename'),
      ('Description…', Icons.notes, 'desc'),
      (l.ranked ? 'Make it ordered (no numbers)' : 'Make it ranked (#1, #2…)', Icons.format_list_numbered, 'ranked'),
      ('Sort the list order by release date', Icons.event, 'byRelease'),
      ('', null, '-'),
      ('Delete list', Icons.delete_outline, 'delete'),
    ], width: 280);
    if (r == null || !mounted) return;
    switch (r) {
      case 'rename':
        final n = await ask(context, 'Rename list', initial: l.name, confirmLabel: 'Rename');
        if (n != null && n.isNotEmpty) st.update(l, {'name': n});
      case 'desc':
        final n = await ask(context, 'Description', initial: l.description, confirmLabel: 'Save');
        if (n != null) st.update(l, {'description': n});
      case 'ranked':
        st.update(l, {'ranked': !l.ranked});
      case 'byRelease':
        final ts = [for (final id in l.items) st.title(id)].whereType<Title>().toList()
          ..sort((a, b) => (a.releaseDay?.toString() ?? '9999').compareTo(b.releaseDay?.toString() ?? '9999'));
        st.setListOrder(l, [for (final t in ts) t.id]);
        toastAction('List order set by release date', 'Undo', () => st.undo());
      case 'delete':
        await deleteWithConfirm(context, l);
    }
  }
}

/// Tick titles from the library to add to a list.
Future<void> pickFromLibrary(BuildContext context, MediaList l) async {
  final chosen = <String>{};
  final q = TextEditingController();
  await showDialog<void>(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (dc, set) {
        final text = q.text.trim().toLowerCase();
        final ts = st.titles.where((t) => !l.items.contains(t.id) && (text.isEmpty || t.name.toLowerCase().contains(text) || t.altNames.any((a) => a.toLowerCase().contains(text)))).toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return AppDialog(
          title: 'Add to "${l.name}"',
          width: 640,
          body: Column(mainAxisSize: MainAxisSize.min, children: [
            Field(controller: q, hint: 'Search your library', icon: Icons.search, autofocus: true, onChanged: (_) => set(() {})),
            const SizedBox(height: 8),
            SizedBox(
              height: 420,
              child: ListView.builder(
                itemCount: ts.length,
                itemBuilder: (context, i) {
                  final t = ts[i];
                  final on = chosen.contains(t.id);
                  return GestureDetector(
                    onTap: () => set(() => on ? chosen.remove(t.id) : chosen.add(t.id)),
                    child: Container(
                      height: 48,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      color: on ? lk.tint(tk.panel, 0.15) : null,
                      child: Row(children: [
                        Checkbox(value: on, onChanged: (_) => set(() => on ? chosen.remove(t.id) : chosen.add(t.id))),
                        SizedBox(width: 28, height: 42, child: CoverImage(t.coverUrl, media: t.media, small: true)),
                        const SizedBox(width: 10),
                        Expanded(child: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts0(w: FontWeight.w600))),
                        Text('${t.mt.name}${t.year == null ? '' : ' · ${t.year}'} · ${S.tabName(t.status)}', style: ts0(c: tk.faint, size: 12)),
                      ]),
                    ),
                  );
                },
              ),
            ),
          ]),
          actions: [
            Btn('Cancel', onTap: () => Navigator.pop(dc)),
            Btn.primary(chosen.isEmpty ? 'Add' : 'Add ${chosen.length}', onTap: chosen.isEmpty
                ? null
                : () {
                    final live = st.list(l.id)!;
                    // In the order they appear in the library (release order where known).
                    final ids = [for (final t in st.titles.where((t) => chosen.contains(t.id)).toList()..sort((a, b) => (a.releaseDay?.toString() ?? '9999').compareTo(b.releaseDay?.toString() ?? '9999'))) t.id];
                    st.addToList(live, ids);
                    Navigator.pop(dc);
                    toastAction('${ids.length} added to "${l.name}"', 'Undo', () => st.undo());
                  }),
          ],
        );
      },
    ),
  );
}

TextStyle ts0({double? size, FontWeight? w, Color? c}) => ts(size: size, w: w, c: c);
