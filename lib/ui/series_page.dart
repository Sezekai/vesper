import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:path/path.dart' as p;

import '../core/covers.dart';
import '../core/dates.dart';
import '../core/file_info.dart';
import '../core/lookup.dart';
import '../core/model.dart';
import '../core/platform.dart';
import 'app.dart';
import 'common.dart';
import 'cover.dart';
import 'edit_dialog.dart';
import 'file_add.dart' show pdfFirstPage;
import 'library_page.dart' show mediaIconForTab;
import 'title_panel.dart' show RatingBar, isNonLatin, latinNames, refreshTitle;
import 'widgets.dart';

/// A series' own page: what its parts share, and every part (volume, book,
/// season) with its own status, rating and dates.
class SeriesPanel extends StatefulWidget {
  const SeriesPanel({super.key, required this.x, this.wide = false});
  final Series x;
  final bool wide;
  @override
  State<SeriesPanel> createState() => _SeriesPanelState();
}

class _SeriesPanelState extends State<SeriesPanel> {
  Series get x => widget.x;
  final scroll = ScrollController();
  bool more = false;
  bool dropping = false;
  String? busy;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  String get word => partWord(x.media);
  String get words => '${word.toLowerCase()}s';

  @override
  Widget build(BuildContext context) {
    final parts = st.partsOf(x.id);
    Widget body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _topBar(parts),
      Expanded(
        child: Scrollbar(
          controller: scroll,
          child: SingleChildScrollView(
            controller: scroll,
            padding: EdgeInsets.fromLTRB(widget.wide ? 22 : 16, 18, widget.wide ? 22 : 16, 40),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1300),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _header(parts),
                  const SizedBox(height: 18),
                  _partsGrid(parts),
                  if (x.description.isNotEmpty || x.genres.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(height: 1, color: tk.line),
                    _about(),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    ]);
    if (isDesktop) {
      body = DropTarget(
        onDragEntered: (_) => setState(() => dropping = true),
        onDragExited: (_) => setState(() => dropping = false),
        onDragDone: (d) {
          setState(() => dropping = false);
          _fromFiles([for (final f in d.files) f.path]);
        },
        child: Stack(children: [
          body,
          if (dropping || busy != null)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  color: tk.panel.withValues(alpha: 0.9),
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.upload_file, size: 40 * sc, color: lk.acc),
                      const SizedBox(height: 10),
                      Text(busy ?? 'Drop to add these as $words', style: ts(size: 17, w: FontWeight.w700)),
                      if (busy == null) ...[
                        const SizedBox(height: 4),
                        Text('Each file\'s number ("Vol. 3", "v03", "Book 2") picks which one it is; its cover is used.', style: ts(c: tk.sec)),
                      ],
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      );
    }
    return body;
  }

  Widget _topBar(List<Title> parts) => Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.line))),
        child: Row(children: [
          if (isPhone) IconBtn(Icons.arrow_back, tooltip: 'Back', onTap: Nav.I.closeTitle),
          const SizedBox(width: 6),
          Icon(Icons.collections_bookmark_outlined, size: 16 * sc, color: lk.acc),
          const SizedBox(width: 6),
          Text('Series', style: ts(c: tk.sec, w: FontWeight.w600)),
          const Spacer(),
          IconBtn(x.favourite ? Icons.favorite : Icons.favorite_border,
              tooltip: x.favourite ? 'Favourite' : 'Make a favourite', color: x.favourite ? const Color(0xFFFF6B8B) : null, onTap: () => st.update(x, {'favourite': !x.favourite})),
          IconBtn(Icons.edit_outlined, tooltip: 'Edit the series', onTap: () => showEditDialog(context, x)),
          Builder(builder: (b) => IconBtn(Icons.more_horiz, tooltip: 'More', onTap: () => _more(b, parts))),
          if (!isPhone) IconBtn(Icons.close, tooltip: 'Close (Esc)', onTap: Nav.I.closeTitle),
        ]),
      );

  Future<void> _more(BuildContext b, List<Title> parts) async {
    final r = await menuAt(b, [
      ('Add the next $word', Icons.add, 'next'),
      ('Add $words up to…', Icons.playlist_add, 'upto'),
      ('Add $words from files…', Icons.upload_file, 'files'),
      ('Put titles from the library in it…', Icons.input, 'join'),
      ('', null, '-'),
      ('Change cover…', Icons.image_outlined, 'cover'),
      if (x.source != null) ('Refresh info', Icons.refresh, 'refresh'),
      if (x.sourceUrl != null) ('Open on ${Lookup.I.byId(x.source)?.name ?? 'the web'}', Icons.open_in_new, 'source'),
      ('', null, '-'),
      ('Remove the series (its $words stay)', Icons.delete_outline, 'delete'),
    ], width: 300);
    if (r == null || !mounted) return;
    switch (r) {
      case 'next':
        _addNext();
      case 'upto':
        await _addUpTo();
      case 'files':
        final files = await FilePicker.pickFiles(dialogTitle: 'Files for the $words', type: isPhone ? FileType.any : FileType.custom, allowedExtensions: isPhone ? null : titleFileTypes);
        await _fromFiles([for (final f in files) ?f.path]);
      case 'join':
        await _join();
      case 'cover':
        if (b.mounted) await changeCover(b, x);
      case 'refresh':
        refreshTitle(x);
      case 'source':
        openUrl(x.sourceUrl!);
      case 'delete':
        final ok = await confirm(context, 'Remove the series "${x.name}"?',
            'Its ${parts.length} $words stay in your library as separate titles, with everything you\'ve tracked. Only the series page goes.', confirmLabel: 'Remove', danger: true);
        if (!ok) return;
        st.delete(x);
        Nav.I.closeTitle();
        toastAction('Series removed', 'Undo', () => st.undo());
    }
  }

  void _addNext() {
    final n = st.nextPartNo(x.id);
    final ids = st.addParts(x.id, n, n);
    toastAction('Added ${partLabel(x.media, n)}', 'Undo', () => st.undo());
    if (ids.isNotEmpty) setState(() {});
  }

  Future<void> _addUpTo() async {
    final v = await ask(context, 'How many $words are there?', body: 'Adds the missing ones as Planned, each with the series\' details.', initial: '${x.volumes ?? st.nextPartNo(x.id)}', confirmLabel: 'Add');
    final n = int.tryParse(v ?? '');
    if (n == null) return;
    final from = st.nextPartNo(x.id);
    if (n < from) return toast('There are already $words up to $n.');
    st.addParts(x.id, from, n);
    toastAction('Added ${n - from + 1} $words', 'Undo', () => st.undo());
  }

  /// Library titles to put in this series (numbers taken from their names).
  Future<void> _join() async {
    final pool = st.titles.where((t) => t.seriesId == null && mediaOf(t.media).group == mediaOf(x.media).group).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final picked = await showDialog<List<Title>>(context: context, builder: (_) => _PickTitles(pool: pool, hint: x.name));
    if (picked == null || picked.isEmpty) return;
    st.batch(() {
      var next = st.nextPartNo(x.id);
      for (final t in picked) {
        st.joinSeries(t, x.id, partNumberIn(t.name) ?? next++);
      }
    });
    toastAction('${picked.length} put in "${x.name}"', 'Undo', () => st.undo());
  }

  /// Files become parts: a part with the file's number gets its cover;
  /// a new number becomes a new part.
  Future<void> _fromFiles(List<String> paths) async {
    paths = paths.where((f) => File(f).existsSync()).toList();
    if (paths.isEmpty) return;
    final started = DateTime.now();
    var made = 0, covered = 0;
    final keep = <(Title?, num, String?, FileInfo)>[];
    for (var i = 0; i < paths.length; i++) {
      setState(() => busy = 'Reading ${i + 1} of ${paths.length} · ${(i / paths.length * 100).floor()}% · ${DateTime.now().difference(started).inSeconds}s');
      final info = await readTitleFile(paths[i], pdfCover: pdfFirstPage);
      final n = partNumberIn('${p.basenameWithoutExtension(paths[i])} ${info.fields['name'] ?? ''}') ?? st.nextPartNo(x.id) + keep.where((k) => k.$1 == null).length;
      String? cover = info.coverFile;
      if (cover == null && info.coverBytes != null) {
        final tmp = p.join(Directory.systemTemp.path, 'vesper-${DateTime.now().microsecondsSinceEpoch}${info.coverExt}');
        await File(tmp).writeAsBytes(info.coverBytes!);
        cover = tmp;
      }
      final have = st.partsOf(x.id).where((t) => t.seriesNo == n).firstOrNull;
      keep.add((have, n, cover, info));
    }
    setState(() => busy = 'Keeping covers…');
    final covers = <int, String>{};
    for (var i = 0; i < keep.length; i++) {
      final c = keep[i].$3;
      if (c != null) {
        try {
          covers[i] = await Covers.I.keep(file: c, name: '${x.name} ${partLabel(x.media, keep[i].$2)}');
        } catch (_) {}
      }
    }
    st.batch(() {
      for (var i = 0; i < keep.length; i++) {
        final (have, n, _, info) = keep[i];
        if (have != null) {
          if (covers[i] != null) {
            st.update(have, {'customCover': covers[i]}, kind: 'cover');
            covered++;
          }
        } else {
          final id = st.addParts(x.id, n.floor(), n.floor()).first;
          final t = st.title(id)!;
          st.update(t, {
            if (n != n.floor()) 'seriesNo': n,
            if (covers[i] != null) 'customCover': covers[i],
            if (info.fields['total'] != null) 'total': info.fields['total'],
            if (info.fields['release'] != null) 'release': info.fields['release'],
          }, kind: 'edit');
          made++;
        }
      }
    });
    if (mounted) setState(() => busy = null);
    toastAction(
        [if (made > 0) 'Added $made ${made == 1 ? word.toLowerCase() : words}', if (covered > 0) 'new covers for $covered'].join(', ').ifEmpty('Nothing new in those files'), 'Undo', () => st.undo());
  }

  Widget _header(List<Title> parts) {
    final latin = latinNames(x);
    final native = [for (final a in x.altNames) if (isNonLatin(a)) a];
    final counts = <String, int>{};
    for (final t in parts) {
      counts[t.status] = (counts[t.status] ?? 0) + 1;
    }
    final w = widget.wide ? 170.0 : 120.0;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Builder(
        builder: (c) => GestureDetector(
          onTap: () => changeCover(c, x),
          child: MouseRegion(cursor: SystemMouseCursors.click, child: SizedBox(width: w, height: w * 1.5, child: CoverImage(x.customCover ?? x.cover ?? '', name: x.name, media: x.media))),
        ),
      ),
      const SizedBox(width: 18),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SelectableText(x.name, style: ts(size: widget.wide ? 24 : 18, w: FontWeight.w700)),
          if (latin.isNotEmpty) Text(latin.first, style: ts(c: tk.faint, size: 12.5)),
          if (native.isNotEmpty) Text(native.join(' · '), style: ts(c: tk.faint, size: 12)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            _chip(x.mt.name, icon: mediaIcon(x.media)),
            if (x.year != null) _chip('${x.year}'),
            if (x.creators.isNotEmpty) _chip(x.creators.join(', ')),
            _chip('${parts.length} ${parts.length == 1 ? word.toLowerCase() : words}${x.volumes != null && x.volumes! > parts.length ? ' of ${x.volumes}' : ''}'),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 14, runSpacing: 6, children: [
            for (final s in S.all)
              if (counts[s] != null)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(mediaIconForTab(s), size: 15 * sc, color: s == S.completed ? tk.ok : lk.acc),
                  const SizedBox(width: 5),
                  Text('${counts[s]} ${S.label(s, x.mt).toLowerCase()}', style: ts(c: tk.sec)),
                ]),
          ]),
          const SizedBox(height: 10),
          Text('Your rating for the whole ${x.media == 'tv' ? 'show' : 'series'}${x.rating == null ? '' : ': ${x.rating}/10'}', style: ts(c: tk.sec)),
          const SizedBox(height: 5),
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 380), child: RatingBar(value: x.rating, onChanged: (v) => st.update(x, {'rating': v}))),
          if (parts.any((t) => t.rating != null)) ...[
            const SizedBox(height: 6),
            Text('Average of your ${word.toLowerCase()} ratings: ${(parts.where((t) => t.rating != null).fold<int>(0, (a, t) => a + t.rating!) / parts.where((t) => t.rating != null).length).toStringAsFixed(1)}/10',
                style: ts(c: tk.sec)),
          ],
        ]),
      ),
    ]);
  }

  Widget _chip(String text, {IconData? icon}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(10), border: Border.all(color: tk.line)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 12 * sc, color: tk.sec), const SizedBox(width: 4)],
          Text(text, style: ts(size: 12, c: tk.sec)),
        ]),
      );

  Widget _partsGrid(List<Title> parts) {
    final cw = (isPhone ? 112 : 140) * sc;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Text('${word}s', style: ts(w: FontWeight.w700, size: 15)),
        const SizedBox(width: 8),
        Text('${parts.length}', style: ts(c: tk.faint, tab: true)),
        const Spacer(),
        if (!isPhone) Text('Drop files here to add $words or their covers', style: ts(c: tk.faint, size: 12)),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 12, runSpacing: 14, children: [
        for (final t in parts) SizedBox(width: cw, child: _PartCard(t: t, series: x)),
        SizedBox(
          width: cw,
          child: AspectRatio(
            aspectRatio: 2 / 3,
            child: Hoverable(
              builder: (h) => GestureDetector(
                onTap: _addNext,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Container(
                    decoration: BoxDecoration(
                      color: h ? tk.raised : null,
                      borderRadius: BorderRadius.circular(lk.rControl),
                      border: Border.all(color: h ? lk.acc : tk.line2),
                    ),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(Icons.add, color: lk.acc, size: 26 * sc),
                      const SizedBox(height: 6),
                      Text('Add ${partLabel(x.media, st.nextPartNo(x.id))}', style: ts(c: tk.sec)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ]),
    ]);
  }

  Widget _about() {
    final long = x.description.length > 600;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 14),
      Text('About the series', style: ts(w: FontWeight.w700)),
      const SizedBox(height: 6),
      if (x.description.isNotEmpty)
        SelectableText(long && !more ? '${x.description.substring(0, 600).trimRight()}…' : x.description, style: ts(c: tk.sec, size: 13).copyWith(height: 1.45)),
      if (long) Btn.ghost(more ? 'Less' : 'More', dense: true, onTap: () => setState(() => more = !more)),
      if (x.genres.isNotEmpty) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final g in x.genres) _chip(g)]),
      ],
    ]);
  }
}

/// One part: its own cover, number, status, rating and dates.
class _PartCard extends StatelessWidget {
  const _PartCard({required this.t, required this.series});
  final Title t;
  final Series series;

  Future<void> _menu(BuildContext c) async {
    final r = await menuAt(c, [
      ('Open', Icons.open_in_new, 'open'),
      ('Change cover…', Icons.image_outlined, 'cover'),
      ('Change its number…', Icons.pin_outlined, 'number'),
      ('', null, '-'),
      for (final s in S.all)
        if (s != t.status) (S.label(s, t.mt), mediaIconForTab(s), 'status:$s'),
      ('', null, '-'),
      ('Take it out of the series', Icons.link_off, 'leave'),
    ], width: 260);
    if (r == null || !c.mounted) return;
    if (r.startsWith('status:')) {
      st.setStatus(t, r.substring(7));
      return;
    }
    switch (r) {
      case 'open':
        Nav.I.openTitle(t.id);
      case 'cover':
        await changeCover(c, t);
      case 'number':
        final v = await ask(c, 'Its number in the series', initial: '${t.seriesNo ?? ''}', confirmLabel: 'Save');
        final n = num.tryParse(v ?? '');
        if (n != null) st.joinSeries(t, series.id, n);
      case 'leave':
        st.leaveSeries(t);
        toastAction('"${t.name}" is a separate title now', 'Undo', () => st.undo());
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = t.seriesNo == null ? '' : partLabel(t.media, t.seriesNo!);
    final dates = [
      if (t.start != null) 'Started ${fullDayLabel(t.start!)}',
      if (t.end != null) 'Finished ${fullDayLabel(t.end!)}',
    ];
    return Builder(
      builder: (c) => GestureDetector(
        onTap: () => Nav.I.openTitle(t.id),
        onSecondaryTap: () => _menu(c),
        onLongPress: () => _menu(c),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AspectRatio(aspectRatio: 2 / 3, child: TitleCover(t)),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: Text(label, style: ts(w: FontWeight.w700))),
              if (t.rating != null) ...[
                Icon(Icons.star_rounded, size: 14 * sc, color: const Color(0xFFFFD166)),
                Text(' ${t.rating}', style: ts(size: 12, w: FontWeight.w600, tab: true)),
              ],
            ]),
            Builder(
              builder: (b) => GestureDetector(
                onTap: () async {
                  final r = await menuAt(b, [for (final s in S.all) (S.label(s, t.mt), mediaIconForTab(s), s)]);
                  if (r != null && r != t.status) st.setStatus(t, r);
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Row(children: [
                    Icon(mediaIconForTab(t.status), size: 13 * sc, color: t.status == S.completed ? tk.ok : lk.acc),
                    const SizedBox(width: 4),
                    Flexible(child: Text(S.label(t.status, t.mt), style: ts(size: 12, c: tk.sec), overflow: TextOverflow.ellipsis)),
                    Icon(Icons.expand_more, size: 14 * sc, color: tk.faint),
                  ]),
                ),
              ),
            ),
            for (final d in dates) Text(d, style: ts(size: 11.5, c: tk.faint), overflow: TextOverflow.ellipsis),
          ]),
        ),
      ),
    );
  }
}

/// Pick library titles (with a search box).
class _PickTitles extends StatefulWidget {
  const _PickTitles({required this.pool, required this.hint});
  final List<Title> pool;
  final String hint;
  @override
  State<_PickTitles> createState() => _PickTitlesState();
}

class _PickTitlesState extends State<_PickTitles> {
  late final q = TextEditingController(text: widget.hint.split(RegExp(r'\s+')).take(2).join(' '));
  final picked = <String>{};
  @override
  Widget build(BuildContext context) {
    final words = q.text.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final shown = widget.pool.where((t) => words.every((w) => t.name.toLowerCase().contains(w) || t.altNames.any((a) => a.toLowerCase().contains(w)))).toList();
    return AppDialog(
      title: 'Put titles in the series',
      width: 560,
      body: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Field(controller: q, hint: 'Search your library', icon: Icons.search, onChanged: (_) => setState(() {})),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 380),
          child: shown.isEmpty
              ? Padding(padding: const EdgeInsets.all(16), child: Text('Nothing in your library matches.', style: ts(c: tk.faint)))
              : ListView(shrinkWrap: true, children: [
                  for (final t in shown)
                    MenuRow(t.name,
                        icon: picked.contains(t.id) ? Icons.check_box : Icons.check_box_outline_blank,
                        iconColor: picked.contains(t.id) ? lk.acc : null,
                        onTap: () => setState(() => picked.contains(t.id) ? picked.remove(t.id) : picked.add(t.id))),
                ]),
        ),
        const SizedBox(height: 6),
        Text('Numbers come from their names ("Season 2", "Vol. 3"); the rest go after the last one.', style: ts(c: tk.faint, size: 12)),
      ]),
      actions: [
        Btn('Cancel', onTap: () => Navigator.pop(context)),
        Btn.primary('Put ${picked.length} in', onTap: picked.isEmpty ? null : () => Navigator.pop(context, [for (final t in widget.pool) if (picked.contains(t.id)) t])),
      ],
    );
  }
}

/// The number in a name: "Vol. 3", "Volume 03", "v3", "Book 2", "Season 1", "#4", or a number at the end.
num? partNumberIn(String s) {
  final m = RegExp(r'(?:\bvol(?:ume)?\.?|\bv(?=\d)|\bbook|\bseason|\bpart|\bs(?=\d)|#)\s*(\d+(?:\.\d+)?)', caseSensitive: false).firstMatch(s) ??
      RegExp(r'(?:^|\s)(\d{1,3}(?:\.\d)?)\s*$').firstMatch(s.trim());
  return m == null ? null : num.tryParse(m.group(1)!);
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// The series strip on a part's own page: which one it is, a link to the
/// series page, and the other parts.
class SeriesStrip extends StatelessWidget {
  const SeriesStrip({super.key, required this.t});
  final Title t;
  @override
  Widget build(BuildContext context) {
    final x = st.seriesOf(t);
    if (x == null) return const SizedBox();
    final parts = st.partsOf(x.id);
    final i = parts.indexWhere((p) => p.id == t.id);
    final prev = i > 0 ? parts[i - 1] : null;
    final next = i >= 0 && i < parts.length - 1 ? parts[i + 1] : null;
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(lk.rControl), border: Border.all(color: tk.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.collections_bookmark_outlined, size: 16 * sc, color: lk.acc),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: t.seriesNo == null ? 'Part of ' : '${partLabel(t.media, t.seriesNo!)} of ${parts.length} in ', style: ts(c: tk.sec)),
                TextSpan(text: x.name, style: ts(w: FontWeight.w600)),
              ]),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (prev != null) IconBtn(Icons.chevron_left, tooltip: 'Previous: ${prev.name}', onTap: () => Nav.I.openTitle(prev.id)),
          if (next != null) IconBtn(Icons.chevron_right, tooltip: 'Next: ${next.name}', onTap: () => Nav.I.openTitle(next.id)),
          Btn.ghost('Series page', icon: Icons.open_in_new, dense: true, onTap: () => Nav.I.openTitle(x.id)),
        ]),
        const SizedBox(height: 8),
        SizedBox(
          height: 112 * sc,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: parts.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, k) {
              final o = parts[k];
              final me = o.id == t.id;
              return GestureDetector(
                onTap: me ? null : () => Nav.I.openTitle(o.id),
                child: MouseRegion(
                  cursor: me ? SystemMouseCursors.basic : SystemMouseCursors.click,
                  child: Tooltip(
                    message: '${o.name} · ${S.label(o.status, o.mt)}',
                    child: SizedBox(
                      width: 60 * sc,
                      child: Column(children: [
                        Container(
                          height: 84 * sc,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: me ? lk.acc : Colors.transparent, width: 2),
                          ),
                          child: Opacity(opacity: me ? 1 : 0.85, child: CoverImage(o.customCover ?? o.cover ?? '', name: o.name, media: o.media, small: true, radius: 4)),
                        ),
                        const SizedBox(height: 3),
                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(mediaIconForTab(o.status), size: 10 * sc, color: o.status == S.completed ? tk.ok : tk.faint),
                          const SizedBox(width: 2),
                          Flexible(
                            child: Text(o.seriesNo == null ? '?' : partLabel(o.media, o.seriesNo!).replaceFirst('Season ', 'S').replaceFirst('Book ', 'B'),
                                style: ts(size: 11, c: me ? lk.acc : tk.sec, w: me ? FontWeight.w700 : null), overflow: TextOverflow.ellipsis),
                          ),
                        ]),
                      ]),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}
