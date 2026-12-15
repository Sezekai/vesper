import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart' hide Title;

import '../core/file_info.dart';
import '../core/lookup.dart';
import '../core/platform.dart';
import '../core/model.dart';
import '../core/net.dart';
import 'app.dart';
import 'common.dart';
import 'cover.dart';
import 'edit_dialog.dart';
import 'file_add.dart';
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

/// Search and pick a result, and hand back its details (for filling in a
/// title read from a file) instead of adding it.
Future<Found?> pickOnline(BuildContext context, {String? query, String? media}) => showDialog<Found>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => AddDialog(query: query, media: media, pickOnly: true),
    );

class AddDialog extends StatefulWidget {
  const AddDialog({super.key, this.status = S.planned, this.rematch, this.preset, this.query, this.media, this.list, this.pickOnly = false});
  final bool pickOnly;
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
  bool get _choosing => widget.rematch != null || widget.pickOnly;
  bool dropping = false;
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
        child: _dropArea(
          Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(widget.pickOnly ? 'Find the details online' : widget.rematch != null ? 'Match "${widget.rematch!.name}" to a different result' : 'Add a title', style: ts(size: 16, w: FontWeight.w700), overflow: TextOverflow.ellipsis)),
              if (!_choosing && !isPhone) ..._headerButtons(),
              IconBtn(Icons.close, tooltip: 'Close (Esc)', onTap: () => Navigator.pop(context)),
            ]),
            if (!_choosing && isPhone) Wrap(children: _headerButtons()),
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
      ),
    );
  }

  List<Widget> _headerButtons() => [
        Btn.ghost(isPhone ? 'Many at once' : 'Add many at once…', icon: Icons.playlist_add, onTap: () {
          Navigator.pop(context);
          showBulkAdd(navKey.currentContext!, status: status);
        }),
        Btn.ghost(isPhone ? 'From a file' : 'From a file…', icon: Icons.upload_file, tooltip: 'Read the details (and cover) from an EPUB, PDF, image, notes and more. You can also drop files here.', onTap: _fromFile),
        Btn.ghost(isPhone ? 'By hand' : 'Add by hand', icon: Icons.edit_note, onTap: _byHand),
      ];

  /// Files dropped anywhere on the dialog are read into new titles.
  Widget _dropArea(Widget child) {
    if (_choosing || !isDesktop) return child;
    return DropTarget(
      onDragEntered: (_) => setState(() => dropping = true),
      onDragExited: (_) => setState(() => dropping = false),
      onDragDone: (d) {
        setState(() => dropping = false);
        final paths = [for (final f in d.files) f.path];
        if (paths.isNotEmpty) _fromPaths(paths);
      },
      child: Stack(children: [
        child,
        if (dropping)
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  color: tk.panel.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(lk.rPanel),
                  border: Border.all(color: lk.acc, width: 2),
                ),
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.upload_file, size: 40 * sc, color: lk.acc),
                    const SizedBox(height: 10),
                    Text('Drop to add from these files', style: ts(size: 17, w: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text('EPUB, PDF, comic archives, images, notes (.txt, .md, .docx) and more. You check everything before it\'s added.', style: ts(c: tk.sec)),
                  ]),
                ),
              ),
            ),
          ),
      ]),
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
          if (!_choosing)
            Wrap(spacing: 8, children: [
              Btn('Add by hand', icon: Icons.edit_note, onTap: _byHand),
              Btn('Look it up in the browser', icon: Icons.travel_explore, onTap: _byHandBrowser),
            ]),
        ]),
      );
    }
    if (results.isEmpty) {
      return Center(
        child: Text(
          searching
              ? 'Looking…'
              : 'Type a title and press Enter. Pick a type first for better matches.${_choosing ? '' : isPhone ? '\n\nOr use From a file to read an EPUB, PDF, image or notes.' : '\n\nOr drop files here (EPUB, PDF, comic archives, images, notes) to read their details and covers.'}',
          textAlign: TextAlign.center,
          style: ts(c: tk.faint),
        ),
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
            if (detail == null || !mounted) return;
            if (widget.pickOnly) {
              Navigator.pop(context, detail);
            } else if (!_choosing) {
              _add();
            }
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
              if (f.seasons.isNotEmpty && !_choosing) ...[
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
              if (!_choosing) ...[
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
        if (have != null && !_choosing)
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
        if (widget.pickOnly)
          Btn.primary('Use these details', icon: Icons.check, big: true, onTap: detail == null ? null : () => Navigator.pop(context, detail))
        else if (_choosing)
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
      // The show gets a series page; its seasons (new and already added) go in it.
      final sid = st.seriesFor(d.toFields());
      for (final old in st.seasonsOfShow(d.source, d.sourceId)) {
        if (old.seriesId == null) st.joinSeries(old, sid, int.tryParse(old.sourceId!.split(':s').last) ?? st.nextPartNo(sid));
      }
      for (final n in chosen) {
        try {
          final s = await Lookup.I.tmdb.season(showId, n);
          if (st.findBySource(s.source, s.sourceId) != null) continue;
          ids.add(st.addTitle({...s.toFields(), 'series': sid, 'seriesNo': n}, status: status, category: category));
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

  Future<void> _fromFile() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Choose files to add titles from',
      // Android's picker only knows file types by MIME type, so it shows all files.
      type: isPhone ? FileType.any : FileType.custom,
      allowedExtensions: isPhone ? null : titleFileTypes,
    );
    final paths = [for (final f in files) ?f.path];
    if (paths.isEmpty || !mounted) return;
    _fromPaths(paths);
  }

  void _fromPaths(List<String> paths) {
    // Close this dialog itself (not whatever is on top by now).
    final me = ModalRoute.of(context);
    if (me != null && me.isActive) Navigator.of(context).removeRoute(me);
    addFromFiles(navKey.currentContext!, paths, status: status, category: category, listId: listId, media: media);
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
