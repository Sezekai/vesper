import 'package:material_ui/material_ui.dart' hide Title;

import '../core/platform.dart';
import '../core/dates.dart';
import '../core/jobs.dart';
import '../core/lookup.dart';
import '../core/model.dart';
import '../core/query.dart' show countryName;
import '../core/store.dart';
import 'add_dialog.dart';
import 'app.dart';
import 'browser.dart';
import 'common.dart';
import 'cover.dart';
import 'edit_dialog.dart';
import 'history_text.dart';
import 'library_page.dart';
import 'series_page.dart';
import 'widgets.dart';

/// The fields a lookup fills in (a refresh replaces these, unless you edited them).
const metaFields = [
  'name', 'altNames', 'cover', 'banner', 'description', 'genres', 'release', 'score', 'releaseStatus', 'total', 'volumes',
  'runtime', 'creators', 'studios', 'platforms', 'country', 'language', 'next', 'relations', 'sourceUrl', 'format',
];

/// Applies what a lookup found to a title, keeping your own edits.
void applyFound(Title t, Found f, {bool rematch = false}) {
  final edited = rematch ? <String>{} : t.strs('edited').toSet();
  final fields = f.toFields();
  final changes = <String, Object?>{};
  for (final k in metaFields) {
    if (edited.contains(k)) continue;
    if (fields.containsKey(k)) {
      changes[k] = fields[k];
    } else if (rematch) {
      changes[k] = null;
    }
  }
  if (rematch) {
    changes['source'] = f.source;
    changes['sourceId'] = f.sourceId;
    changes['media'] = f.media;
    changes['edited'] = null;
  }
  changes['lookedUp'] = DateTime.now().millisecondsSinceEpoch;
  if (t.next != null && f.next != null && t.next!['date'] != f.next!['date']) {
    changes['next'] = {...f.next!, 'changed': true};
  }
  if (t.release != null && f.release != null && t.release != f.release && (t.releaseDay?.isAfter(Day.today()) ?? false)) {
    changes['releaseChanged'] = true;
  }
  st.update(t, changes, kind: rematch ? 'rematch' : 'refresh');
}

/// Looks a title up again (in the background, with progress).
void refreshTitle(Title t) {
  if (t.source == null || t.sourceId == null || Lookup.I.byId(t.source) == null) {
    toast('"${t.name}" wasn\'t added from a lookup, so there\'s nothing to refresh. Use Edit → Look it up.', ToastKind.info);
    return;
  }
  Jobs.I.add(Job('Refreshing "${t.name}"', (j) async {
    j.progress(0, total: 1, detail: 'Asking ${Lookup.I.byId(t.source)!.name}');
    final f = await Lookup.I.details(Found(source: t.source!, sourceId: t.sourceId!, name: t.name, media: t.media));
    final cur = st.title(t.id);
    if (cur == null) return 'Nothing to refresh';
    applyFound(cur, f);
    j.progress(1, total: 1);
    return 'Refreshed "${t.name}"';
  }));
}

class TitlePanel extends StatelessWidget {
  /// The open title's cover (the self-test clicks it).
  static final coverKey = GlobalKey();

  const TitlePanel({super.key, required this.id, this.wide = false});
  final String id;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        final x = st.series(id);
        if (x != null) return Container(color: tk.panel, child: SeriesPanel(x: x, wide: wide, key: ValueKey(id)));
        final t = st.title(id);
        if (t == null) return const SizedBox();
        return Container(
          color: tk.panel,
          child: _Body(t: t, wide: wide, key: ValueKey(id)),
        );
      },
    );
  }
}

class _Body extends StatefulWidget {
  const _Body({super.key, required this.t, required this.wide});
  final Title t;
  final bool wide;
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  Title get t => widget.t;
  bool moreText = false;
  final note = TextEditingController();
  final scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final main = [
      _header(),
      if (t.seriesId != null) SeriesStrip(t: t),
      _statusRow(),
      _progress(),
      _rating(),
      _dates(),
      if (t.readUrl != null || t.media == 'webnovel') _reading(),
      _lists(),
      _notes(),
    ];
    final info = [
      _description(),
      _info(),
      _tags(),
      _related(),
      _timeline(),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _topBar(),
      Expanded(
        child: Scrollbar(
          controller: scroll,
          child: SingleChildScrollView(
            controller: scroll,
            padding: EdgeInsets.fromLTRB(widget.wide ? 22 : 16, widget.wide ? 18 : 0, widget.wide ? 22 : 16, 40),
            child: widget.wide
                ? Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1300),
                      // Two columns, both starting at the same line, with a rule between.
                      child: LayoutBuilder(builder: (context, box) {
                        const gap = 44.0;
                        final x = (box.maxWidth - gap) * 5 / 11 + gap / 2;
                        return Stack(children: [
                          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(flex: 5, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: main)),
                            const SizedBox(width: gap),
                            Expanded(flex: 6, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: info)),
                          ]),
                          Positioned(left: x, top: 0, bottom: 0, width: 1, child: Container(color: tk.line)),
                        ]);
                      }),
                    ),
                  )
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...main, ...info]),
          ),
        ),
      ),
    ]);
  }

  Widget _topBar() => Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.line))),
        child: Row(children: [
          if (isPhone)
            IconBtn(Icons.arrow_back, tooltip: 'Back', onTap: Nav.I.closeTitle)
          else ...[
            IconBtn(Icons.chevron_left, tooltip: 'Previous (←)', onTap: () => Nav.I.step(-1)),
            IconBtn(Icons.chevron_right, tooltip: 'Next (→)', onTap: () => Nav.I.step(1)),
          ],
          const Spacer(),
          IconBtn(t.favourite ? Icons.favorite : Icons.favorite_border,
              tooltip: t.favourite ? 'Favourite' : 'Make a favourite', color: t.favourite ? const Color(0xFFFF6B8B) : null, onTap: () => st.update(t, {'favourite': !t.favourite})),
          IconBtn(Icons.edit_outlined, tooltip: 'Edit', onTap: () => showEditDialog(context, t)),
          Builder(builder: (b) => IconBtn(Icons.more_horiz, tooltip: 'More', onTap: () => _more(b))),
          if (!isPhone) ...[
            IconBtn(Nav.I.wide ? Icons.close_fullscreen : Icons.open_in_full, tooltip: Nav.I.wide ? 'Back to its own size (Enter)' : 'Fill the window (Enter)', onTap: () => Nav.I.openTitle(t.id, wide: !Nav.I.wide)),
            IconBtn(Icons.close, tooltip: 'Close (Esc)', onTap: Nav.I.closeTitle),
          ],
        ]),
      );

  Future<void> _more(BuildContext b) async {
    final src = Lookup.I.byId(t.source);
    final r = await menuAt(b, [
      ('Refresh info', Icons.refresh, 'refresh'),
      ('Match to a different result…', Icons.find_replace, 'rematch'),
      ('Look it up in the browser…', Icons.travel_explore, 'browse'),
      if (t.sourceUrl != null) ('Open on ${src?.name ?? 'the web'}', Icons.open_in_new, 'source'),
      ('Change cover…', Icons.image_outlined, 'cover'),
      ('Add to a list…', Icons.playlist_add, 'list'),
      ('Watch order…', Icons.account_tree_outlined, 'franchise'),
      ('', null, '-'),
      if (st.seriesOf(t) != null) ...[
        ('Open the series page', Icons.collections_bookmark_outlined, 'series-open'),
        ('Take it out of the series', Icons.link_off, 'series-leave'),
      ] else ...[
        if ((t.volumes ?? 0) > 1 && t.media != 'tv' && t.media != 'anime') ('Split into ${t.volumes} ${partWord(t.media).toLowerCase()}s', Icons.view_module_outlined, 'series-split'),
        ('Start a series from this', Icons.collections_bookmark_outlined, 'series-start'),
        if (st.allSeries.isNotEmpty) ('Put it in a series…', Icons.input, 'series-join'),
      ],
      ('', null, '-'),
      ('Move to trash', Icons.delete_outline, 'delete'),
    ], width: 260);
    if (r == null || !mounted) return;
    switch (r) {
      case 'refresh':
        refreshTitle(t);
      case 'rematch':
        await showAddDialog(context, rematch: t);
      case 'browse':
        await lookupInBrowser(context, t);
      case 'source':
        openUrl(t.sourceUrl!);
      case 'cover':
        await changeCover(b, t);
      case 'list':
        await addToListMenu(b, [t.id]);
      case 'franchise':
        await showFranchise(context, t);
      case 'delete':
        await deleteWithConfirm(context, t);
      case 'series-open':
        Nav.I.openTitle(t.seriesId);
      case 'series-leave':
        st.leaveSeries(t);
        toastAction('Taken out of the series', 'Undo', () => st.undo());
      case 'series-split':
        final n = t.volumes!;
        final sid = st.batch(() {
          final sid = st.startSeries(t);
          st.addParts(sid, 2, n);
          return sid;
        });
        Nav.I.openTitle(sid);
        toastAction('Split into $n ${partWord(t.media).toLowerCase()}s. Each has its own status, rating and dates.', 'Undo', () => st.undo());
      case 'series-start':
        final sid = st.startSeries(t, number: partNumberIn(t.name) ?? 1);
        Nav.I.openTitle(sid);
        toastAction('Series made. Add the other ${partWord(t.media).toLowerCase()}s on its page.', 'Undo', () => st.undo());
      case 'series-join':
        if (!b.mounted) return;
        final all = st.allSeries.toList()..sort((a, b) => a.name.compareTo(b.name));
        final pick = await menuAt(b, [for (final x in all) (x.name, Icons.collections_bookmark_outlined, x.id)], width: 320);
        if (pick == null) return;
        st.joinSeries(t, pick, partNumberIn(t.name) ?? st.nextPartNo(pick));
        toastAction('Put in "${st.series(pick)?.name}"', 'Undo', () => st.undo());
    }
  }

  Widget _header() {
    final banner = t.banner;
    return Padding(
      padding: EdgeInsets.only(top: widget.wide ? 0 : 14),
      child: Stack(children: [
        if (banner != null && widget.wide)
          Positioned.fill(
            child: Opacity(
              opacity: 0.18,
              child: CoverImage(banner, radius: lk.rPanel),
            ),
          ),
        Padding(
          padding: EdgeInsets.all(banner != null && widget.wide ? 14 : 0),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Builder(key: TitlePanel.coverKey, builder: (coverCtx) => GestureDetector(
              onTap: () => changeCover(coverCtx, t),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: SizedBox(width: widget.wide ? 180 : 128, height: (widget.wide ? 180 : 128) * 1.5, child: TitleCover(t, progressLine: false)),
              ),
            )),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SelectableText(t.name, style: ts(size: widget.wide ? 24 : 18, w: FontWeight.w700)),
                // Under the title: its romanised name (romaji or similar). Names in
                // other scripts are with the details.
                if (latinNames(t).isNotEmpty) ...[
                  const SizedBox(height: 2),
                  SelectableText(latinNames(t).first, maxLines: 2, style: ts(c: tk.faint, size: 12.5)),
                ],
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  _chip(t.mt.name, icon: mediaIcon(t.media)),
                  if (t.s('format') != null && t.s('format') != t.mt.name) _chip(t.s('format')!),
                  if (t.year != null) _chip('${t.year}'),
                  if (t.releaseStatus != null) _chip(_relStatus(t.releaseStatus!)),
                  if (t.score != null) _chip('${t.score}%', icon: Icons.public),
                ]),
                const SizedBox(height: 10),
                Text(_lengthText(t), style: ts(c: tk.sec)),
                if (t.next != null && t.next!['date'] != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Next: ${_nextText(t)}${t.next!['changed'] == true ? ' (date changed)' : ''}',
                    style: ts(c: lk.acc, w: FontWeight.w600),
                  ),
                ],
              ]),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _chip(String text, {IconData? icon}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(10), border: Border.all(color: tk.line)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 12 * sc, color: tk.sec), const SizedBox(width: 4)],
          Text(text, style: ts(size: 12, c: tk.sec)),
        ]),
      );

  Widget _label(String s, {bool first = false}) => Padding(padding: EdgeInsets.only(top: first ? 0 : 16, bottom: 6), child: Text(s, style: ts(w: FontWeight.w700)));

  Widget _statusRow() {
    final cats = st.categoriesOf(t.status);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label('Status'),
      SingleChildScrollView(scrollDirection: Axis.horizontal, child: Seg<String>(
        value: t.status,
        items: [for (final s in S.all) (s, S.label(s, t.mt))],
        onChanged: (s) {
          final from = t.status;
          st.setStatus(t, s);
          if (from == S.completed && s == S.progress) {
            toastAction('Started again: a new ${t.mt.group == 'read' ? 'read' : t.mt.group == 'play' ? 'play-through' : 'watch'}. The last one is kept.', 'Undo', () => st.undo());
          }
        },
      )),
      if (cats.isNotEmpty) ...[
        const SizedBox(height: 8),
        Row(children: [
          Text('Category', style: ts(c: tk.sec)),
          const SizedBox(width: 10),
          Drop<String>(
            value: st.categoryIdOf(t) ?? '',
            items: [('', 'No category'), for (final c in cats) (c.id, c.name)],
            onChanged: (v) => st.moveTitle(t, category: v.isEmpty ? null : v),
          ),
        ]),
      ],
    ]);
  }

  Widget _progress() {
    if (t.mt.isMovie) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _label('Watched'),
        Row(children: [
          if (t.status == S.completed)
            Text(t.timesDone > 1 ? 'Watched ${t.timesDone} times' : 'Watched', style: ts(c: tk.ok, w: FontWeight.w600))
          else
            Btn.primary('Mark watched', icon: Icons.check, onTap: () => bumpProgress(context, t, 1)),
          if (t.runtime != null) ...[const SizedBox(width: 12), Text('${t.runtime} min', style: ts(c: tk.faint))],
        ]),
      ]);
    }
    final tot = t.total;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label('Progress'),
      Row(children: [
        IconBtn(Icons.remove, tooltip: 'One less (−)', box: lk.hControl, onTap: t.progress > 0 ? () => bumpProgress(context, t, -1) : null),
        const SizedBox(width: 6),
        SizedBox(
          width: 78,
          child: _ProgressBox(value: t.progress, onSet: (v) => st.setProgress(t, tot == null ? v : v.clamp(0, tot))),
        ),
        const SizedBox(width: 6),
        Text(tot == null ? t.mt.units : 'of $tot ${tot == 1 ? t.mt.unit : t.mt.units}', style: ts(c: tk.sec)),
        const SizedBox(width: 6),
        IconBtn(Icons.add, tooltip: 'One more (+)', box: lk.hControl, onTap: tot != null && t.progress >= tot ? null : () => bumpProgress(context, t, 1)),
        const Spacer(),
        if (tot != null && t.progress < tot) Btn.ghost('All done', dense: true, onTap: () => st.setStatus(t, S.completed)),
      ]),
      if (t.fraction != null) ...[const SizedBox(height: 8), Progress(value: t.fraction, height: 6)],
      if (t.volumes != null && t.media != 'tv' && t.media != 'anime')
        Padding(padding: const EdgeInsets.only(top: 4), child: Text('${t.volumes} volumes', style: ts(c: tk.faint, size: 12))),
    ]);
  }

  Widget _rating() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label('Your rating'),
      RatingBar(value: t.rating, onChanged: (v) => st.update(t, {'rating': v}, kind: 'rating')),
    ]);
  }

  Widget _dates() {
    Widget date(String label, Day? d, String field) => Expanded(
          child: Builder(
            builder: (b) => GestureDetector(
              onTap: () async {
                final r = await pickDate(b, d, label);
                if (r == null) return;
                st.update(t, {field: r.$1 ? null : r.$2.toString()}, kind: 'dates');
              },
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Container(
                  height: lk.hControl + 6,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(color: tk.field, borderRadius: BorderRadius.circular(lk.rControl), border: Border.all(color: tk.line)),
                  child: Row(children: [
                    Text(label, style: ts(c: tk.faint, size: 12)),
                    const Spacer(),
                    Text(d == null ? 'Not set' : fullDayLabel(d), style: ts(c: d == null ? tk.faint : tk.text, tab: true)),
                    const SizedBox(width: 6),
                    Icon(Icons.edit_calendar_outlined, size: 14 * sc, color: tk.faint),
                  ]),
                ),
              ),
            ),
          ),
        );
    final runs = t.runs;
    final word = t.mt.group == 'read' ? 'read' : t.mt.group == 'play' ? 'played' : 'watched';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label('Dates'),
      if (isPhone) ...[
        Row(children: [date('Started', t.start, 'start')]),
        const SizedBox(height: 6),
        Row(children: [date('Finished', t.end, 'end')]),
      ] else
        Row(children: [date('Started', t.start, 'start'), const SizedBox(width: 8), date('Finished', t.end, 'end')]),
      const SizedBox(height: 6),
      Text(t.timesDone == 0 ? 'Not $word yet' : '${t.mt.verb == 'Play' ? 'Finished' : '${word[0].toUpperCase()}${word.substring(1)}'} ${t.timesDone} ${t.timesDone == 1 ? 'time' : 'times'}',
          style: ts(c: tk.sec)),
      if (runs.isNotEmpty) ...[
        const SizedBox(height: 6),
        Text('Earlier', style: ts(c: tk.faint, size: 12, w: FontWeight.w600)),
        for (var i = runs.length - 1; i >= 0; i--) _run(runs, i),
      ],
    ]);
  }

  Widget _run(List<Run> runs, int i) {
    final r = runs[i];
    String d(Day? x) => x == null ? '?' : fullDayLabel(x);
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(lk.rControl)),
      child: Row(children: [
        Text('#${i + 1}', style: ts(c: tk.faint, w: FontWeight.w700, tab: true)),
        const SizedBox(width: 10),
        Expanded(child: Text('${d(r.start)} → ${d(r.end)}', style: ts(tab: true, size: 12.5))),
        if (r.rating != null) ...[Icon(Icons.star_rounded, size: 14 * sc, color: const Color(0xFFFFD166)), Text(' ${r.rating}', style: ts(size: 12.5))],
        const SizedBox(width: 6),
        Builder(
          builder: (b) => IconBtn(Icons.more_horiz, size: 14, tooltip: 'Change', onTap: () async {
            final a = await menuAt(b, [
              ('Change start date…', Icons.event, 'start'),
              ('Change end date…', Icons.event_available, 'end'),
              ('Remove this one', Icons.delete_outline, 'delete'),
            ]);
            if (a == null || !b.mounted) return;
            final list = [for (final x in runs) x.toJson()];
            if (a == 'delete') {
              list.removeAt(i);
            } else {
              final cur = a == 'start' ? r.start : r.end;
              final p = await pickDate(b, cur, a == 'start' ? 'Started' : 'Finished');
              if (p == null) return;
              list[i] = {...list[i], a: p.$1 ? null : p.$2.toString()}..removeWhere((k, v) => v == null);
            }
            st.update(t, {'runs': list}, kind: 'dates');
          }),
        ),
      ]),
    );
  }

  Widget _reading() {
    final place = t.readPlace ?? t.readUrl;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label('Reading'),
      if (place == null)
        Row(children: [
          Expanded(child: Text('Add the link to where you read it, and Read opens it here, where you left off.', style: ts(c: tk.sec))),
          const SizedBox(width: 8),
          Btn('Add link', icon: Icons.link, onTap: () => _setReadLink()),
        ])
      else ...[
        Row(children: [
          Expanded(child: Btn.primary(t.readPlace == null ? 'Read' : 'Carry on reading', icon: Icons.chrome_reader_mode_outlined, big: true, onTap: () => readInBrowser(context, t))),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: Text(t.readPlace != null ? 'Left off at: ${t.readPlace}' : 'Starts at: ${t.readUrl}', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(c: tk.faint, size: 12))),
          Btn.ghost('Change link', dense: true, onTap: () => _setReadLink()),
        ]),
      ],
    ]);
  }

  Future<void> _setReadLink() async {
    final v = await ask(context, 'Reading link', body: 'Where you read it: the first chapter, or wherever you are now.', initial: t.readUrl ?? '', confirmLabel: 'Save');
    if (v == null) return;
    final url = v.trim().isEmpty ? null : (v.trim().startsWith('http') ? v.trim() : 'https://${v.trim()}');
    st.update(t, {'readUrl': url, if (url == null) 'readPlace': null}, kind: 'reading');
  }

  Widget _lists() {
    final ls = st.listsWith(t.id);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label('Lists'),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final l in ls)
          Pill(
            l.ranked ? '${l.name}  #${l.items.where((i) => st.title(i)?.deleted == false).toList().indexOf(t.id) + 1}' : l.name,
            onTap: () => Nav.I.openList(l.id),
            onClose: () {
              st.removeFromList(l, [t.id]);
              toastAction('Removed from "${l.name}"', 'Undo', () => st.undo());
            },
          ),
        Builder(builder: (b) => Btn.ghost(ls.isEmpty ? 'Add to a list' : 'Add', icon: Icons.playlist_add, dense: true, onTap: () => addToListMenu(b, [t.id]))),
      ]),
    ]);
  }

  Widget _notes() {
    final ns = st.notesOf(t.id);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label('Notes'),
      Row(children: [
        Expanded(child: Field(controller: note, hint: 'Add a note…', onSubmitted: (_) => _addNote())),
        const SizedBox(width: 6),
        Btn('Add', onTap: _addNote),
      ]),
      for (final n in ns)
        Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
          decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(lk.rControl), border: Border.all(color: tk.line)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SelectableText.rich(markdownSpan(n.text, ts())),
                const SizedBox(height: 4),
                Text(fullWhen(n.created), style: ts(c: tk.faint, size: 11.5)),
              ]),
            ),
            IconBtn(Icons.edit_outlined, size: 14, tooltip: 'Edit', onTap: () async {
              final v = await ask(context, 'Edit note', initial: n.text, confirmLabel: 'Save');
              if (v != null && v.isNotEmpty) st.update(n, {'text': v});
            }),
            IconBtn(Icons.close, size: 14, tooltip: 'Delete note', onTap: () {
              st.delete(n);
              toastAction('Note deleted', 'Undo', () => st.undo());
            }),
          ]),
        ),
    ]);
  }

  void _addNote() {
    final v = note.text.trim();
    if (v.isEmpty) return;
    st.addNote(t.id, v);
    note.clear();
  }

  Widget _description() {
    if (t.description.isEmpty) return const SizedBox();
    final long = t.description.length > 420;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label('About', first: widget.wide),
      SelectableText(
        long && !moreText ? '${t.description.substring(0, 420).trimRight()}…' : t.description,
        style: ts(c: tk.sec, size: 13).copyWith(height: 1.45),
      ),
      if (long) Btn.ghost(moreText ? 'Less' : 'More', dense: true, onTap: () => setState(() => moreText = !moreText)),
    ]);
  }

  Widget _info() {
    final latin = latinNames(t);
    final native = [for (final a in t.altNames) if (isNonLatin(a)) a];
    final rows = <(String, String)>[
      if (native.isNotEmpty) ('Native title', native.join('\n')),
      if (latin.length > 1) ('Also known as', latin.skip(1).join('\n')),
      if (t.release != null) ('Released', _releaseText(t.release!)),
      if (t.creators.isNotEmpty) (switch (t.media) { 'movie' => 'Director', 'tv' => 'Created by', 'game' => 'Developer', 'anime' => 'Staff', _ => 'Author' }, t.creators.join(', ')),
      if (t.studios.isNotEmpty) (switch (t.media) { 'anime' => 'Studio', 'tv' => 'Network', 'movie' => 'Studio', _ => 'Publisher' }, t.studios.join(', ')),
      if (t.platforms.isNotEmpty) ('Platforms', t.platforms.join(', ')),
      if (t.country != null) ('Country', countryName(t.country!)),
      if (t.language != null) ('Language', t.language!),
      ('Added', fullWhen(t.created)),
      if (t.statusAt != null) ('In this tab since', fullWhen(t.statusAt!)),
      if (t.source != null) ('Looked up on', Lookup.I.byId(t.source)?.name ?? t.source!),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label('Details', first: widget.wide && t.description.isEmpty),
      if (t.genres.isNotEmpty) ...[
        Wrap(spacing: 6, runSpacing: 6, children: [for (final g in t.genres) _chip(g)]),
        const SizedBox(height: 8),
      ],
      for (final r in rows)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 130, child: Text(r.$1, style: ts(c: tk.faint))),
            Expanded(child: SelectableText(r.$2, style: ts(c: tk.sec))),
          ]),
        ),
      if (t.media == 'game')
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            SizedBox(width: 130, child: Text('Yours on', style: ts(c: tk.faint))),
            Drop<String>(
              value: t.myPlatform ?? '',
              items: [('', 'Not set'), for (final p in {...t.platforms, 'PC', 'PS5', 'Xbox', 'Switch', 'Phone'}) (p, p)],
              onChanged: (v) => st.update(t, {'myPlatform': v.isEmpty ? null : v}),
            ),
          ]),
        ),
      if (t.sourceUrl != null) Align(alignment: Alignment.centerLeft, child: Btn.ghost('Open on ${Lookup.I.byId(t.source)?.name ?? 'the web'}', icon: Icons.open_in_new, dense: true, onTap: () => openUrl(t.sourceUrl!))),
      for (final l in t.links) Align(alignment: Alignment.centerLeft, child: Btn.ghost('${l['label'] ?? l['url']}', icon: Icons.link, dense: true, onTap: () => openUrl('${l['url']}'))),
    ]);
  }

  Widget _tags() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label('Your tags'),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final g in t.tags) Pill(g, onClose: () => st.update(t, {'tags': t.tags.where((x) => x != g).toList()})),
        Btn.ghost('Add tag', icon: Icons.sell_outlined, dense: true, onTap: () async {
          final v = await ask(context, 'Add a tag', body: 'Tags are your own labels to filter by, like "with friends" or "comfort".', confirmLabel: 'Add');
          if (v == null || v.isEmpty || t.tags.contains(v)) return;
          st.update(t, {'tags': [...t.tags, v]});
        }),
      ]),
    ]);
  }

  Widget _related() {
    final rels = relatedOf(t);
    if (rels.isEmpty) return const SizedBox();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: _label('Related')),
        Padding(padding: const EdgeInsets.only(top: 10), child: Btn.ghost('Watch order', icon: Icons.account_tree_outlined, dense: true, onTap: () => showFranchise(context, t))),
      ]),
      SizedBox(
        height: 210 * sc,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: rels.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (context, i) => RelatedCard(rel: rels[i].$1, local: rels[i].$2, from: t),
        ),
      ),
    ]);
  }

  Widget _timeline() {
    final ops = st.history(OpQuery(owner: t.id, limit: 30));
    if (ops.isEmpty) return const SizedBox();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label('Its history'),
      for (final o in ops)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 150, child: Text(whenText(o.ts), style: ts(c: tk.faint, size: 12, tab: true))),
            Expanded(child: Text(describeOpShort(o), style: ts(c: tk.sec, size: 12.5))),
          ]),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: Btn.ghost('See it all in History', dense: true, onTap: () {
          historyFilterTitle = t.id;
          Nav.I.go(PageId.history);
        }),
      ),
    ]);
  }
}

/// Written in a non-Latin script (Japanese, Korean, Chinese, Cyrillic…).
bool isNonLatin(String s) => RegExp(r'[\u0370-\u03FF\u0400-\u04FF\u0590-\u06FF\u0E00-\u0E7F\u1100-\u11FF\u3040-\u30FF\u3400-\u9FFF\uAC00-\uD7AF\uF900-\uFAFF\uFF66-\uFF9F]').hasMatch(s);

/// A title's other names in Latin letters (romaji first, as the lookups give them).
List<String> latinNames(Title t) => [for (final a in t.altNames) if (!isNonLatin(a) && a.toLowerCase() != t.name.toLowerCase()) a];

String _relStatus(String s) => switch (s) {
      'releasing' => 'Releasing',
      'finished' => 'Finished',
      'upcoming' => 'Not out yet',
      'hiatus' => 'On hiatus',
      'cancelled' => 'Cancelled',
      _ => s,
    };

String _releaseText(String r) {
  final d = Day.tryParse(r);
  if (d != null) return fullDayLabel(d);
  final parts = r.split('-');
  if (parts.length == 2) return '${parts[1].padLeft(2, '0')}/${parts[0]}';
  return r;
}

String _lengthText(Title t) {
  final parts = <String>[];
  if (t.mt.isMovie) {
    if (t.runtime != null) parts.add('${t.runtime! ~/ 60 > 0 ? '${t.runtime! ~/ 60} h ' : ''}${t.runtime! % 60} min');
  } else if (t.media == 'game') {
    if (t.total != null) parts.add('About ${t.total} hours to finish');
  } else {
    if (t.total != null) parts.add('${t.total} ${t.total == 1 ? t.mt.unit : t.mt.units}');
    if (t.runtime != null && (t.media == 'tv' || t.media == 'anime')) parts.add('${t.runtime} min each');
    if (t.totalMinutes != null && (t.media == 'tv' || t.media == 'anime')) parts.add('${(t.totalMinutes! / 60).toStringAsFixed(t.totalMinutes! < 600 ? 1 : 0)} h in all');
  }
  return parts.isEmpty ? 'Length not known' : parts.join(' · ');
}

String _nextText(Title t) {
  final n = t.next!;
  final d = Day.tryParse(n['date'] as String?);
  final number = (n['number'] as num?)?.toInt();
  final what = n['what'] as String? ?? (number == null ? '' : '${t.mt.unit[0].toUpperCase()}${t.mt.unit.substring(1)} $number');
  return [what, if (d != null) dayLabel(d)].where((x) => x.isNotEmpty).join(' · ');
}

/// A related title: the relation and, when it's in your library, that title.
List<(Relation, Title?)> relatedOf(Title t) {
  final out = <(Relation, Title?)>[];
  final seen = <String>{};
  for (final r in t.relations) {
    final local = r.local != null ? st.title(r.local) : st.findBySource(r.source, r.sourceId);
    final key = local?.id ?? r.key;
    if (!seen.add(key)) continue;
    out.add((r, local));
  }
  // Titles that point at this one (manual links made from the other side).
  for (final o in st.titles) {
    if (o.id == t.id || seen.contains(o.id)) continue;
    if (o.relations.any((r) => r.local == t.id || (r.source == t.source && r.sourceId == t.sourceId && t.source != null))) {
      if (seen.add(o.id)) out.add((Relation(kind: 'other', name: o.name, local: o.id, type: o.media), o));
    }
  }
  return out;
}

class RelatedCard extends StatelessWidget {
  const RelatedCard({super.key, required this.rel, required this.local, required this.from});
  final Relation rel;
  final Title? local;
  final Title from;
  @override
  Widget build(BuildContext context) {
    final l = local;
    return SizedBox(
      width: 110 * sc,
      child: GestureDetector(
        onTap: () => l != null ? Nav.I.openTitle(l.id, wide: Nav.I.wide) : addRelated(context, rel),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Stack(fit: StackFit.expand, children: [
                Opacity(opacity: l == null ? 0.55 : 1, child: l != null ? TitleCover(l, progressLine: false, badges: false) : CoverImage(rel.cover ?? '', name: rel.name, media: rel.type ?? '')),
                Positioned(
                  left: 4,
                  bottom: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(color: l == null ? const Color(0xCC0B0C0F) : lk.acc, borderRadius: BorderRadius.circular(5)),
                    child: Text(l == null ? '+ Add' : S.label(l.status, l.mt), style: ts(size: 10.5, w: FontWeight.w700, c: l == null ? Colors.white : lk.onAcc)),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 4),
            Text(Relation.kindNames[rel.kind] ?? 'Related', style: ts(size: 11, c: lk.acc, w: FontWeight.w600)),
            Text(l?.name ?? rel.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(size: 12, w: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}

/// Adds a related title that isn't in the library yet (looked up in full first).
Future<void> addRelated(BuildContext context, Relation rel) async {
  if (rel.source == null || rel.sourceId == null) return;
  await showAddDialog(context, preset: Lookup.I.fromRelation(rel));
}

// ---------------------------------------------------------------- watch order

Future<void> showFranchise(BuildContext context, Title t) => showDialog<void>(
      context: context,
      builder: (dc) => _FranchiseDialog(t: t),
    );

class _FranchiseDialog extends StatefulWidget {
  const _FranchiseDialog({required this.t});
  final Title t;
  @override
  State<_FranchiseDialog> createState() => _FranchiseDialogState();
}

class _FranchiseDialogState extends State<_FranchiseDialog> {
  /// 'release' or 'custom' (the order saved on the title).
  String order = 'release';

  /// Every title in the franchise, walked through the relations: (relation, local title, year).
  List<(Relation, Title?, int?)> _walk() {
    final out = <String, (Relation, Title?, int?)>{};
    final queue = <Title>[widget.t];
    final seen = <String>{};
    while (queue.isNotEmpty && out.length < 60) {
      final cur = queue.removeAt(0);
      if (!seen.add(cur.id)) continue;
      out[cur.id] = (Relation(kind: 'self', name: cur.name, source: cur.source, sourceId: cur.sourceId, type: cur.media, year: cur.year, cover: cur.coverUrl, local: cur.id), cur, cur.year);
      for (final (r, l) in relatedOf(cur)) {
        if (const {'other', 'alternative', 'dlc'}.contains(r.kind) && l == null) continue;
        if (l != null) {
          if (!seen.contains(l.id)) queue.add(l);
        } else {
          out.putIfAbsent(r.key, () => (r, null, r.year));
        }
      }
    }
    return out.values.toList();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        var items = _walk();
        final saved = widget.t.strs('watchOrder');
        if (order == 'custom' && saved.isNotEmpty) {
          int idx((Relation, Title?, int?) x) {
            final i = saved.indexOf(x.$2?.id ?? x.$1.key);
            return i < 0 ? 1 << 20 : i;
          }

          items.sort((a, b) => idx(a).compareTo(idx(b)));
        } else {
          items.sort((a, b) => (a.$3 ?? 9999).compareTo(b.$3 ?? 9999));
        }
        final inLib = items.where((x) => x.$2 != null).length;
        return AppDialog(
          title: 'Watch order',
          width: 900,
          body: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('${items.length} titles found through what\'s related to "${widget.t.name}" · $inLib in your library. Faded ones aren\'t: click to add them.', style: ts(c: tk.sec))),
              Seg<String>(value: order, items: const [('release', 'Release order'), ('custom', 'Your order')], onChanged: (v) => setState(() => order = v)),
            ]),
            const SizedBox(height: 4),
            if (order == 'custom') Text('Drag to put them in the order you want to watch them. It\'s saved with this title.', style: ts(c: tk.faint, size: 12)),
            const SizedBox(height: 10),
            SizedBox(
              height: 250 * sc,
              child: ReorderableListView.builder(
                scrollDirection: Axis.horizontal,
                buildDefaultDragHandles: order == 'custom',
                itemCount: items.length,
                onReorder: (a, b) {
                  if (b > a) b--;
                  final l = [...items];
                  final x = l.removeAt(a);
                  l.insert(b, x);
                  st.update(widget.t, {'watchOrder': [for (final y in l) y.$2?.id ?? y.$1.key]}, kind: 'watchOrder');
                },
                itemBuilder: (context, i) {
                  final it = items[i];
                  return Padding(
                    key: ValueKey(it.$2?.id ?? it.$1.key),
                    padding: const EdgeInsets.only(right: 10),
                    child: Column(children: [
                      Text('${i + 1}', style: ts(w: FontWeight.w700, c: lk.acc, tab: true)),
                      const SizedBox(height: 4),
                      Expanded(child: RelatedCard(rel: it.$1.kind == 'self' ? Relation(kind: 'other', name: it.$1.name, local: it.$2?.id) : it.$1, local: it.$2, from: widget.t)),
                      Text(it.$3?.toString() ?? '', style: ts(c: tk.faint, size: 11.5, tab: true)),
                    ]),
                  );
                },
              ),
            ),
          ]),
          actions: [
            Btn('Make a list from this', icon: Icons.playlist_add, onTap: () async {
              final ids = items.map((x) => x.$2?.id).whereType<String>().toList();
              if (ids.isEmpty) return toast('None of these are in your library yet.', ToastKind.info);
              final name = await ask(context, 'New list', initial: '${widget.t.name} watch order', confirmLabel: 'Make list');
              if (name == null || name.isEmpty) return;
              final id = st.create(T.list, {'name': name, 'items': ids, 'order': st.nextOrder(st.lists)});
              if (context.mounted) Navigator.pop(context);
              Nav.I.openList(id);
              toast('List "$name" made with ${ids.length} titles');
            }),
            Btn.primary('Close', onTap: () => Navigator.pop(context)),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------- small pieces

/// Your rating, 1 to 10. Clicking the current one clears it.
class RatingBar extends StatelessWidget {
  const RatingBar({super.key, required this.value, required this.onChanged});
  final int? value;
  final ValueChanged<int?> onChanged;
  @override
  Widget build(BuildContext context) {
    return Row(children: [
      for (var i = 1; i <= 10; i++)
        Expanded(
          child: Hoverable(
            builder: (h) => GestureDetector(
              onTap: () => onChanged(value == i ? null : i),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Container(
                  height: lk.hControl + 2,
                  margin: const EdgeInsets.only(right: 3),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    // One gradient across all ten boxes: each filled box is its slice.
                    gradient: value != null && i <= value! ? LinearGradient(colors: [_gradAt((i - 1) / 10), _gradAt(i / 10)]) : null,
                    color: value != null && i <= value! ? null : (h ? tk.raised2 : tk.raised),
                    borderRadius: BorderRadius.circular(lk.rControl),
                  ),
                  child: Text('$i', style: ts(w: FontWeight.w700, c: value != null && i <= value! ? lk.onAcc : tk.sec, tab: true)),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// The accent gradient's colour at [t] (0 to 1) along its whole length.
Color _gradAt(double t) {
  final cs = lk.accent.length == 1 ? [lk.acc, lk.acc] : lk.accent;
  final stops = [for (var i = 0; i < cs.length; i++) i / (cs.length - 1)];
  for (var i = 0; i < cs.length - 1; i++) {
    if (t <= stops[i + 1]) {
      final span = stops[i + 1] - stops[i];
      return Color.lerp(cs[i], cs[i + 1], span == 0 ? 0 : ((t - stops[i]) / span).clamp(0, 1))!;
    }
  }
  return cs.last;
}

class _ProgressBox extends StatefulWidget {
  const _ProgressBox({required this.value, required this.onSet});
  final int value;
  final ValueChanged<int> onSet;
  @override
  State<_ProgressBox> createState() => _ProgressBoxState();
}

class _ProgressBoxState extends State<_ProgressBox> {
  late final c = TextEditingController(text: '${widget.value}');
  final f = FocusNode();

  @override
  void initState() {
    super.initState();
    f.addListener(() {
      if (!f.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(_ProgressBox old) {
    super.didUpdateWidget(old);
    if (!f.hasFocus && c.text != '${widget.value}') c.text = '${widget.value}';
  }

  void _commit() {
    final v = int.tryParse(c.text.trim());
    if (v != null && v != widget.value) widget.onSet(v);
  }

  @override
  void dispose() {
    f.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Field(controller: c, focusNode: f, onSubmitted: (_) => _commit());
}

/// A day, or "not set". Returns (cleared, day).
Future<(bool, Day)?> pickDate(BuildContext context, Day? current, String title) async {
  final now = DateTime.now();
  final r = await showDialog<Object>(
    context: context,
    builder: (dc) => AppDialog(
      title: title,
      width: 380,
      body: SizedBox(height: 340, child: DayPicker(initial: current?.dt ?? now, onPicked: (d) => Navigator.pop(dc, d))),
      actions: [
        Btn('Today', onTap: () => Navigator.pop(dc, DateTime(now.year, now.month, now.day))),
        Btn.ghost('Clear', onTap: () => Navigator.pop(dc, 'clear')),
        Btn('Cancel', onTap: () => Navigator.pop(dc)),
      ],
    ),
  );
  if (r == null) return null;
  if (r == 'clear') return (true, Day.today());
  return (false, Day.of(r as DateTime));
}

/// A calendar: click the month and year to pick a year, then a month, then the day.
class DayPicker extends StatefulWidget {
  const DayPicker({super.key, required this.initial, required this.onPicked});
  final DateTime initial;
  final ValueChanged<DateTime> onPicked;
  @override
  State<DayPicker> createState() => _DayPickerState();
}

class _DayPickerState extends State<DayPicker> {
  late int y = widget.initial.year;
  late int m = widget.initial.month;
  String mode = 'day'; // day, year, month
  final years = ScrollController();

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  void dispose() {
    years.dispose();
    super.dispose();
  }

  void _step(int d) => setState(() {
        m += d;
        if (m < 1) {
          m = 12;
          y--;
        } else if (m > 12) {
          m = 1;
          y++;
        }
      });

  Widget _cell(String text, {required bool selected, bool today = false, bool faint = false, required VoidCallback onTap}) => Hoverable(
        builder: (h) => GestureDetector(
          onTap: onTap,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              alignment: Alignment.center,
              margin: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: selected ? lk.acc : (h ? tk.raised : null),
                borderRadius: BorderRadius.circular(lk.rControl),
                border: today && !selected ? Border.all(color: lk.acc) : null,
              ),
              child: Text(text, style: ts(tab: true, c: selected ? lk.onAcc : (faint ? tk.faint : tk.text), w: selected ? FontWeight.w700 : null)),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final head = Row(children: [
      Btn.ghost(
        mode == 'year' ? 'Pick a year' : (mode == 'month' ? 'Pick a month in $y' : '${'$m'.padLeft(2, '0')}/$y'),
        icon: mode == 'day' ? Icons.expand_more : Icons.expand_less,
        onTap: () {
          setState(() => mode = mode == 'day' ? 'year' : 'day');
          if (mode == 'year') {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (years.hasClients) years.jumpTo(((y - 1900) ~/ 4 * 48.0 - 120).clamp(0, years.position.maxScrollExtent));
            });
          }
        },
      ),
      const Spacer(),
      if (mode == 'day') ...[
        IconBtn(Icons.chevron_left, tooltip: 'Previous month', onTap: () => _step(-1)),
        IconBtn(Icons.chevron_right, tooltip: 'Next month', onTap: () => _step(1)),
      ],
    ]);
    Widget body;
    if (mode == 'year') {
      final all = [for (var i = 1900; i <= now.year + 20; i++) i];
      body = GridView.builder(
        controller: years,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisExtent: 48),
        itemCount: all.length,
        itemBuilder: (_, i) => _cell('${all[i]}', selected: all[i] == y, today: all[i] == now.year, onTap: () => setState(() {
          y = all[i];
          mode = 'month';
        })),
      );
    } else if (mode == 'month') {
      body = GridView.count(
        crossAxisCount: 3,
        childAspectRatio: 2,
        children: [
          for (var i = 1; i <= 12; i++)
            _cell(_months[i - 1], selected: i == m, today: i == now.month && y == now.year, onTap: () => setState(() {
              m = i;
              mode = 'day';
            })),
        ],
      );
    } else {
      final first = DateTime(y, m, 1);
      final days = DateTime(y, m + 1, 0).day;
      final lead = (first.weekday + 6) % 7; // weeks start on Monday
      final init = widget.initial;
      body = Column(children: [
        Row(children: [for (final d in ['M', 'T', 'W', 'T', 'F', 'S', 'S']) Expanded(child: Center(child: Text(d, style: ts(c: tk.faint, size: 12))))]),
        const SizedBox(height: 4),
        Expanded(
          child: GridView.count(
            crossAxisCount: 7,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (var i = 0; i < lead; i++) const SizedBox(),
              for (var d = 1; d <= days; d++)
                _cell('$d',
                    selected: init.year == y && init.month == m && init.day == d,
                    today: now.year == y && now.month == m && now.day == d,
                    onTap: () => widget.onPicked(DateTime(y, m, d))),
            ],
          ),
        ),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [head, const SizedBox(height: 6), Expanded(child: body)]);
  }
}

// The history filter set from a title's "See it all in History".
String? historyFilterTitle;
