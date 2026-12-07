import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Title;

import '../core/lookup.dart';
import '../core/model.dart';
import '../core/net.dart';
import 'app.dart';
import 'common.dart';
import 'cover.dart';
import 'edit_dialog.dart';
import 'import_page.dart';
import 'title_panel.dart';
import 'widgets.dart';

/// Search, pick and add a title. With [rematch], the pick replaces that
/// title's looked-up details instead (your tracking stays). With [preset], it
/// opens straight on that result (a related title, say).
Future<void> showAddDialog(BuildContext context, {String status = S.planned, Title? rematch, Found? preset, String? query, String? media, String? list}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (_) => AddDialog(status: status, rematch: rematch, preset: preset, query: query, media: media, list: list),
  );
}

class AddDialog extends StatefulWidget {
  const AddDialog({super.key, this.status = S.planned, this.rematch, this.preset, this.query, this.media, this.list});
  final String? list;
  final String status;
  final Title? rematch;
  final Found? preset;
  final String? query;
  final String? media;
  @override
  State<AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<AddDialog> {
  late final q = TextEditingController(text: widget.query ?? widget.rematch?.name ?? '');
  late String? media = widget.media ?? widget.rematch?.media ?? cfg.lastAddMedia;
  List<Found> results = [];
  String? note;
  bool searching = false;
  Found? picked;
  Found? detail;
  bool loadingDetail = false;
  String? detailError;
  late String status = widget.status;
  String? category;
  late String? listId = widget.list;
  final Set<int> seasons = {};
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    category = st.defaultCategory(status);
    if (widget.preset != null) {
      results = [widget.preset!];
      _pick(widget.preset!);
    } else if (q.text.trim().isNotEmpty) {
      _search();
    }
  }

  Future<void> _search() async {
    final text = q.text.trim();
    if (text.isEmpty) return;
    final my = ++_seq;
    setState(() {
      searching = true;
      note = null;
    });
    try {
      final (r, n) = await Lookup.I.search(text, media: media);
      if (my != _seq || !mounted) return;
      setState(() {
        results = r;
        note = r.isEmpty ? (n ?? 'Nothing found for "$text". Try another spelling, another type, or add it by hand.') : null;
        picked = null;
        detail = null;
      });
    } catch (e) {
      if (my == _seq && mounted) setState(() => note = '$e');
    } finally {
      if (my == _seq && mounted) setState(() => searching = false);
    }
  }

  Future<void> _pick(Found f) async {
    setState(() {
      picked = f;
      detail = null;
      detailError = null;
      loadingDetail = true;
      seasons.clear();
    });
    try {
      final d = await Lookup.I.details(f);
      if (!mounted || picked != f) return;
      setState(() {
        detail = d;
        if (d.seasons.isNotEmpty) seasons.add(d.seasons.first.$1);
      });
    } catch (e) {
      if (mounted && picked == f) setState(() => detailError = e is NetError ? e.message : '$e');
    } finally {
      if (mounted && picked == f) setState(() => loadingDetail = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return Dialog(
      backgroundColor: tk.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(lk.rPanel), side: BorderSide(color: tk.line2)),
      child: SizedBox(
        width: (size.width - 48).clamp(600, 1300),
        height: (size.height - 48).clamp(480, 900),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text(widget.rematch != null ? 'Match "${widget.rematch!.name}" to a different result' : 'Add a title', style: ts(size: 16, w: FontWeight.w700)),
              const Spacer(),
              if (widget.rematch == null) ...[
                Btn.ghost('Add many at once…', icon: Icons.playlist_add, onTap: () {
                  Navigator.pop(context);
                  showBulkAdd(navKey.currentContext!, status: status);
                }),
                Btn.ghost('Add by hand', icon: Icons.edit_note, onTap: _byHand),
              ],
              IconBtn(Icons.close, tooltip: 'Close (Esc)', onTap: () => Navigator.pop(context)),
            ]),
            const SizedBox(height: 10),
            _searchBar(),
            const SizedBox(height: 10),
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: _results()),
                if (picked != null) ...[
                  const SizedBox(width: 12),
                  SizedBox(width: 400, child: _preview()),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _searchBar() {
    return Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Drop<String>(
        value: media ?? '',
        items: [('', 'Any type'), for (final m in mediaTypes) (m.id, m.name)],
        onChanged: (v) {
          setState(() => media = v.isEmpty ? null : v);
          cfg.lastAddMedia = media;
          cfg.save();
          _search();
        },
      ),
      SizedBox(
        width: 460,
        child: Field(controller: q, hint: 'Title to look up', autofocus: true, icon: Icons.search, onSubmitted: (_) => _search()),
      ),
      Btn.primary('Search', icon: Icons.search, onTap: _search),
      if (searching) SizedBox(width: 120, child: Progress(value: null, height: 4)),
      if (media != null && Lookup.I.forMedia(media!).every((s) => !s.ready))
        Btn('Set up ${Lookup.I.forMedia(media!).first.name}', icon: Icons.key, onTap: () {
          Navigator.pop(context);
          Nav.I.openSettings('lookup');
        }),
    ]);
  }

  Widget _results() {
    if (note != null && results.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.search_off, size: 28 * sc, color: tk.faint),
          const SizedBox(height: 8),
          SizedBox(width: 460, child: Text(note!, textAlign: TextAlign.center, style: ts(c: tk.sec))),
          const SizedBox(height: 12),
          if (widget.rematch == null)
            Wrap(spacing: 8, children: [
              Btn('Add by hand', icon: Icons.edit_note, onTap: _byHand),
              Btn('Look it up in the browser', icon: Icons.travel_explore, onTap: _byHandBrowser),
            ]),
        ]),
      );
    }
    if (results.isEmpty) {
      return Center(
        child: Text(searching ? 'Looking…' : 'Type a title and press Enter. Pick a type first for better matches.', style: ts(c: tk.faint)),
      );
    }
    return GridView.builder(
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 150 * sc, childAspectRatio: 0.48, crossAxisSpacing: 10, mainAxisSpacing: 10),
      itemCount: results.length,
      itemBuilder: (context, i) {
        final f = results[i];
        final have = st.findBySource(f.source, f.sourceId);
        final on = picked == f;
        return GestureDetector(
          onTap: () => _pick(f),
          onDoubleTap: () async {
            await _pick(f);
            if (detail != null && widget.rematch == null) _add();
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              AspectRatio(
                aspectRatio: 2 / 3,
                child: Container(
                  decoration: BoxDecoration(border: Border.all(color: on ? lk.outline : Colors.transparent, width: 2), borderRadius: BorderRadius.circular(lk.rControl + 1)),
                  child: Stack(fit: StackFit.expand, children: [
                    CoverImage(f.cover ?? '', name: f.name, media: f.media),
                    if (have != null)
                      Positioned(
                        left: 4,
                        top: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: lk.acc, borderRadius: BorderRadius.circular(5)),
                          child: Text('In ${S.tabName(have.status)}', style: ts(size: 10.5, w: FontWeight.w700, c: lk.onAcc)),
                        ),
                      ),
                  ]),
                ),
              ),
              const SizedBox(height: 5),
              Text(f.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(size: 12.5, w: FontWeight.w600)),
              Text([f.format ?? mediaOf(f.media).name, if (f.year != null) '${f.year}', Lookup.I.byId(f.source)?.name ?? ''].where((x) => x.isNotEmpty).join(' · '),
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(size: 11, c: tk.faint)),
            ]),
          ),
        );
      },
    );
  }

  Widget _preview() {
    final f = detail ?? picked!;
    final have = st.findBySource(f.source, f.sourceId);
    final cats = st.categoriesOf(status);
    if (category != null && !cats.any((c) => c.id == category)) category = st.defaultCategory(status);
    final ls = st.lists.toList()..sort((a, b) => a.order.compareTo(b.order));
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(lk.rPanel), border: Border.all(color: tk.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 100, height: 150, child: CoverImage(f.cover ?? '', name: f.name, media: f.media)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(f.name, style: ts(size: 15, w: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text([mediaOf(f.media).name, f.format, f.release].whereType<String>().join(' · '), style: ts(c: tk.sec, size: 12)),
                    if (f.total != null || f.runtime != null)
                      Text(
                        [
                          if (f.total != null) '${f.total} ${f.media == 'game' ? 'hours' : mediaOf(f.media).units}',
                          if (f.runtime != null) '${f.runtime} min${f.media == 'movie' ? '' : ' each'}',
                        ].join(' · '),
                        style: ts(c: tk.sec, size: 12),
                      ),
                    if (f.genres.isNotEmpty) Text(f.genres.take(5).join(', '), style: ts(c: tk.faint, size: 12)),
                    if (f.creators.isNotEmpty) Text(f.creators.take(3).join(', '), style: ts(c: tk.faint, size: 12)),
                    if (loadingDetail) ...[const SizedBox(height: 8), Progress(value: null, height: 3)],
                  ]),
                ),
              ]),
              if (detailError != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(detailError!, style: ts(c: tk.danger, size: 12))),
              const SizedBox(height: 8),
              Text(f.description.isEmpty ? 'No description.' : f.description, maxLines: 9, overflow: TextOverflow.ellipsis, style: ts(c: tk.sec, size: 12.5)),
              if (f.seasons.isNotEmpty && widget.rematch == null) ...[
                const SizedBox(height: 10),
                Text('Seasons to add (each is its own title, linked to the others)', style: ts(w: FontWeight.w700, size: 12.5)),
                const SizedBox(height: 4),
                for (final s in f.seasons)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: seasons.contains(s.$1),
                    onChanged: (v) => setState(() => v == true ? seasons.add(s.$1) : seasons.remove(s.$1)),
                    title: Text('${s.$2}${s.$3 == null ? '' : ' · ${s.$3} episodes'}${s.$4 == null ? '' : ' · ${s.$4}'}', style: ts(size: 12.5)),
                  ),
              ],
              if (widget.rematch == null) ...[
                const SizedBox(height: 12),
                Text('Add to', style: ts(w: FontWeight.w700, size: 12.5)),
                const SizedBox(height: 6),
                Seg<String>(
                  value: status,
                  items: [for (final s in S.all) (s, S.label(s, mediaOf(f.media)))],
                  onChanged: (v) => setState(() {
                    status = v;
                    category = st.defaultCategory(v);
                  }),
                ),
                if (cats.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Drop<String>(
                    value: category ?? '',
                    prefix: 'Category: ',
                    items: [('', 'No category'), for (final c in cats) (c.id, c.name)],
                    onChanged: (v) => setState(() => category = v.isEmpty ? null : v),
                  ),
                ],
                if (ls.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Drop<String>(
                    value: listId ?? '',
                    prefix: 'List: ',
                    items: [('', 'No list'), for (final l in ls) (l.id, l.name)],
                    onChanged: (v) => setState(() => listId = v.isEmpty ? null : v),
                  ),
                ],
              ],
            ]),
          ),
        ),
        const SizedBox(height: 10),
        if (have != null && widget.rematch == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              Expanded(child: Text('Already in your library (${S.tabName(have.status)}).', style: ts(c: tk.warn, size: 12))),
              Btn.ghost('Open it', dense: true, onTap: () {
                Navigator.pop(context);
                Nav.I.openTitle(have.id);
              }),
            ]),
          ),
        if (widget.rematch != null)
          Btn.primary('Use this', icon: Icons.check, big: true, onTap: detail == null ? null : _rematch)
        else
          Btn.primary(
            f.seasons.isNotEmpty && seasons.length > 1 ? 'Add ${seasons.length} seasons' : 'Add to ${S.tabName(status)}',
            icon: Icons.add,
            big: true,
            onTap: detail == null || (f.seasons.isNotEmpty && seasons.isEmpty) ? null : _add,
          ),
      ]),
    );
  }

  Future<void> _add() async {
    final d = detail;
    if (d == null) return;
    final ids = <String>[];
    if (d.seasons.isNotEmpty) {
      final showId = d.sourceId.split(':')[1];
      final chosen = seasons.toList()..sort();
      Navigator.pop(context);
      for (final n in chosen) {
        try {
          final s = await Lookup.I.tmdb.season(showId, n);
          if (st.findBySource(s.source, s.sourceId) != null) continue;
          ids.add(st.addTitle(s.toFields(), status: status, category: category));
        } catch (e) {
          toast('Season $n couldn\'t be added: $e', ToastKind.error);
        }
      }
    } else {
      ids.add(st.addTitle(d.toFields(), status: status, category: category));
      if (mounted) Navigator.pop(context);
    }
    if (ids.isEmpty) return;
    final l = st.list(listId);
    if (l != null) st.addToList(l, ids);
    Nav.I.openTitle(ids.first);
    toastAction('Added "${d.name}" to ${S.tabName(status)}', 'Undo', () => st.undo());
  }

  void _rematch() {
    final t = widget.rematch!;
    applyFound(t, detail!, rematch: true);
    Navigator.pop(context);
    toastAction('"${t.name}" now matched to ${detail!.name}', 'Undo', () => st.undo());
  }

  Future<void> _byHand() async {
    final name = q.text.trim();
    Navigator.pop(context);
    final ctx = navKey.currentContext!;
    final id = st.addTitle({'name': name.isEmpty ? 'New title' : name, 'media': media ?? 'book'}, status: status, category: category);
    Nav.I.openTitle(id);
    await showEditDialog(ctx, st.title(id)!, isNew: true);
  }

  Future<void> _byHandBrowser() async {
    final name = q.text.trim();
    Navigator.pop(context);
    final ctx = navKey.currentContext!;
    final id = st.addTitle({'name': name.isEmpty ? 'New title' : name, 'media': media ?? 'webnovel'}, status: status, category: category);
    Nav.I.openTitle(id);
    await showEditDialog(ctx, st.title(id)!, isNew: true, browse: true);
  }
}
