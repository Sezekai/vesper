import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart' hide Title;

import '../core/covers.dart';
import '../core/file_info.dart';
import '../core/platform.dart';
import '../core/model.dart';
import 'add_dialog.dart';
import 'app.dart';
import 'browser.dart';
import 'common.dart';
import 'cover.dart';
import 'widgets.dart';

/// Edit a title's details by hand. Fields you change are remembered as yours,
/// so refreshing the lookup never overwrites them.
Future<void> showEditDialog(BuildContext context, Title t, {bool isNew = false, bool browse = false}) =>
    showDialog<void>(context: context, barrierColor: Colors.black54, builder: (_) => EditDialog(t: t, isNew: isNew, browse: browse));

/// A title read from a file, waiting to be checked and added.
class FileDraft {
  FileDraft(this.info, {required this.status, this.category, this.listId, this.index = 1, this.count = 1, this.coverPath});
  final FileInfo info;
  String status;
  String? category;
  String? listId;
  final int index;
  final int count;

  /// The cover to show and keep: the image file, or one taken out of the file.
  final String? coverPath;
}

/// Check (and change) what was read from a file, then add it. Returns
/// 'added', 'skip' or 'stop' (the rest of the files), or null (closed).
Future<String?> showFileDraft(BuildContext context, FileDraft d) => showDialog<String>(
      context: context,
      barrierColor: Colors.black54,
      barrierDismissible: false,
      builder: (_) => EditDialog(t: Title('draft', {...d.info.fields, 'media': d.info.fields['media'] ?? 'book'}), draft: d),
    );

class EditDialog extends StatefulWidget {
  const EditDialog({super.key, required this.t, this.isNew = false, this.browse = false, this.draft});
  final Title t;
  final bool isNew;

  /// Adding from a file: nothing is in the library until you press Add.
  final FileDraft? draft;

  /// Presses Add on the file draft that's open (for the self-test).
  static Future<void> Function()? addOpenDraft;

  /// Open the in-app browser straight away (adding something no source has).
  final bool browse;
  @override
  State<EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<EditDialog> {
  Title get t => widget.t;
  late String media = t.media;
  late String? cover = widget.draft?.coverPath ?? t.customCover ?? t.cover;
  FileDraft? get draft => widget.draft;

  /// Details from a result picked online, under what's in the form.
  Map<String, Object?> online = {};
  String? onlineName;
  late String? relStatus = t.releaseStatus;
  late final c = <String, TextEditingController>{
    'name': TextEditingController(text: t.name),
    'altNames': TextEditingController(text: t.altNames.join('; ')),
    'description': TextEditingController(text: t.description),
    'genres': TextEditingController(text: t.genres.join(', ')),
    'release': TextEditingController(text: t.release ?? ''),
    'total': TextEditingController(text: t.total?.toString() ?? ''),
    'volumes': TextEditingController(text: t.volumes?.toString() ?? ''),
    'runtime': TextEditingController(text: t.runtime?.toString() ?? ''),
    'creators': TextEditingController(text: t.creators.join(', ')),
    'studios': TextEditingController(text: t.studios.join(', ')),
    'platforms': TextEditingController(text: t.platforms.join(', ')),
    'score': TextEditingController(text: t.score?.toString() ?? ''),
    'readUrl': TextEditingController(text: t.readUrl ?? ''),
    'sourceUrl': TextEditingController(text: t.sourceUrl ?? ''),
  };

  @override
  void initState() {
    super.initState();
    if (widget.browse) WidgetsBinding.instance.addPostFrameCallback((_) => _browse());
    if (draft != null) EditDialog.addOpenDraft = _save;
  }

  @override
  void dispose() {
    if (EditDialog.addOpenDraft == _save) EditDialog.addOpenDraft = null;
    super.dispose();
  }

  Future<void> _browse() async {
    final got = await openLookupBrowser(context, t.name.isEmpty ? c['name']!.text : t.name, media: media);
    if (got == null || !mounted) return;
    setState(() {
      if (got.cover != null) cover = got.cover;
      for (final e in got.fields.entries) {
        final ctl = c[e.key];
        if (ctl != null && e.value.trim().isNotEmpty) ctl.text = e.value.trim();
      }
      if (got.url != null && c['sourceUrl']!.text.isEmpty) c['sourceUrl']!.text = got.url!;
    });
  }

  List<String> _split(String s, {String by = ','}) => [for (final x in s.split(by)) if (x.trim().isNotEmpty) x.trim()];

  Future<void> _save() async {
    final name = c['name']!.text.trim();
    if (name.isEmpty) return toast('A title needs a name.', ToastKind.error);
    final rel = c['release']!.text.trim();
    if (rel.isNotEmpty && !RegExp(r'^\d{4}(-\d{2}(-\d{2})?)?$').hasMatch(rel)) {
      return toast('Release date: use 2015, 2015-06 or 2015-06-30.', ToastKind.error);
    }
    final fields = <String, Object?>{
      'name': name,
      'media': media,
      'altNames': _split(c['altNames']!.text, by: ';'),
      'description': c['description']!.text.trim(),
      'genres': _split(c['genres']!.text),
      'release': rel.isEmpty ? null : rel,
      'total': int.tryParse(c['total']!.text.trim()),
      'volumes': int.tryParse(c['volumes']!.text.trim()),
      'runtime': int.tryParse(c['runtime']!.text.trim()),
      'creators': _split(c['creators']!.text),
      'studios': _split(c['studios']!.text),
      'platforms': _split(c['platforms']!.text),
      'score': int.tryParse(c['score']!.text.trim())?.clamp(0, 100),
      'releaseStatus': relStatus,
      'sourceUrl': c['sourceUrl']!.text.trim().isEmpty ? null : c['sourceUrl']!.text.trim(),
    };
    var read = c['readUrl']!.text.trim();
    if (read.isNotEmpty && !read.startsWith('http')) read = 'https://$read';
    if (draft != null) return _addDraft(fields, read);
    final changed = <String, Object?>{};
    for (final e in fields.entries) {
      final before = t.f[e.key];
      final a = before is List ? before.join('|') : before;
      final b = e.value is List ? (e.value as List).join('|') : e.value;
      final emptyA = a == null || a == '';
      final emptyB = b == null || b == '';
      if (emptyA && emptyB) continue;
      if (a != b) changed[e.key] = e.value is List && (e.value as List).isEmpty ? null : e.value;
    }
    // A cover picked here: a local file or a link (kept as yours).
    if (cover != (t.customCover ?? t.cover)) {
      if (cover == null) {
        changed['customCover'] = null;
      } else if (Covers.isLocal(cover!)) {
        changed['customCover'] = cover;
      } else {
        try {
          changed['customCover'] = await Covers.I.keep(url: cover, name: name);
        } catch (e) {
          changed['customCover'] = cover;
        }
      }
    }
    if ((t.readUrl ?? '') != read) changed['readUrl'] = read.isEmpty ? null : read;
    if (changed.isEmpty) {
      if (mounted) Navigator.pop(context);
      return;
    }
    final edited = {...t.strs('edited'), ...changed.keys.where((k) => fields.containsKey(k))}.toList();
    st.update(t, {...changed, if (!widget.isNew) 'edited': edited}, kind: 'edit');
    if (mounted) Navigator.pop(context);
    toast(widget.isNew ? 'Added "$name"' : 'Saved');
  }

  Future<void> _addDraft(Map<String, Object?> fields, String read) async {
    final d = draft!;
    final name = fields['name'] as String;
    final add = <String, Object?>{
      ...online,
      if (d.info.fields['language'] != null) 'language': d.info.fields['language'],
      for (final e in fields.entries)
        if (e.value != null && !(e.value is String && (e.value as String).isEmpty) && !(e.value is List && (e.value as List).isEmpty)) e.key: e.value,
      if (read.isNotEmpty) 'readUrl': read,
    };
    // Online details you changed here count as yours.
    if (online.isNotEmpty) {
      add['edited'] = [
        for (final e in fields.entries)
          if (online.containsKey(e.key) && '${online[e.key] is List ? (online[e.key] as List).join('|') : online[e.key]}' != '${e.value is List ? (e.value as List).join('|') : e.value}') e.key
      ];
    }
    final cv = cover;
    if (cv != null && cv != online['cover']) {
      try {
        add['customCover'] = Covers.isLocal(cv) ? cv : await Covers.I.keep(file: Covers.isPath(cv) ? cv : null, url: Covers.isPath(cv) ? null : cv, name: name);
      } catch (_) {
        if (!Covers.isPath(cv)) add['customCover'] = cv;
      }
    } else if (cv == null) {
      add.remove('cover');
    }
    final id = st.addTitle(add, status: d.status, category: d.category);
    final l = st.list(d.listId);
    if (l != null) st.addToList(l, [id]);
    if (!mounted) return;
    Navigator.pop(context, 'added');
    if (d.count == 1) Nav.I.openTitle(id);
    toastAction('Added "$name" to ${S.tabName(d.status)}', 'Undo', () => st.undo());
  }

  /// Search online with the name and fill in whatever the form doesn't have yet.
  Future<void> _findOnline() async {
    final f = await pickOnline(context, query: c['name']!.text.trim(), media: media);
    if (f == null || !mounted) return;
    setState(() {
      online = f.toFields();
      onlineName = f.name;
      media = f.media;
      relStatus ??= f.releaseStatus;
      cover ??= f.cover;
      void fill(String k, String? v) {
        if (v != null && v.trim().isNotEmpty && c[k]!.text.trim().isEmpty) c[k]!.text = v;
      }

      fill('altNames', f.altNames.join('; '));
      fill('description', f.description);
      fill('genres', f.genres.join(', '));
      fill('release', f.release);
      fill('total', f.total?.toString());
      fill('volumes', f.volumes?.toString());
      fill('runtime', f.runtime?.toString());
      fill('creators', f.creators.join(', '));
      fill('studios', f.studios.join(', '));
      fill('platforms', f.platforms.join(', '));
      fill('score', f.score?.toString());
      fill('sourceUrl', f.url);
    });
  }

  Widget _draftBanner() {
    final d = draft!;
    final i = d.info;
    const first = ['title', 'author', 'year'];
    final order = [...first.where(i.found.contains), ...i.found.where((f) => !first.contains(f))];
    final what = order.isEmpty ? 'only its name' : order.join(', ');
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(color: lk.tint(tk.panel, 0.08), borderRadius: BorderRadius.circular(lk.rControl), border: Border.all(color: tk.line2)),
      child: Flex(direction: isPhone ? Axis.vertical : Axis.horizontal, crossAxisAlignment: isPhone ? CrossAxisAlignment.start : CrossAxisAlignment.center, children: [
        if (!isPhone) ...[Icon(Icons.description_outlined, color: lk.acc, size: 20 * sc), const SizedBox(width: 10)],
        Flexible(
          fit: isPhone ? FlexFit.loose : FlexFit.tight,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${i.kind}: ${i.fileName}', style: ts(w: FontWeight.w600), overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text(
              onlineName != null
                  ? 'Read from the file: $what. The gaps were filled from "$onlineName" online. Check it, change anything, then add.'
                  : i.onlyName
                      ? 'Only $what came from this file. Find the rest online, or fill it in yourself.'
                      : 'Read from the file: $what. Check it, change anything, then add.',
              style: ts(size: 12.5, c: tk.sec),
            ),
          ]),
        ),
        const SizedBox(width: 8, height: 8),
        Btn(onlineName == null ? 'Find the rest online…' : 'Pick another…', icon: Icons.travel_explore, onTap: _findOnline),
      ]),
    );
  }

  Widget _draftTarget() {
    final d = draft!;
    final cats = st.categoriesOf(d.status);
    final ls = st.lists.toList();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('Add to', style: ts(c: tk.sec)),
        Drop<String>(
          value: d.status,
          items: [for (final s in S.all) (s, S.tabName(s))],
          onChanged: (v) => setState(() {
            d.status = v;
            d.category = st.defaultCategory(v);
          }),
        ),
        if (cats.isNotEmpty)
          Drop<String>(
            value: d.category ?? '',
            prefix: 'Category: ',
            items: [('', 'No category'), for (final x in cats) (x.id, x.name)],
            onChanged: (v) => setState(() => d.category = v.isEmpty ? null : v),
          ),
        if (ls.isNotEmpty)
          Drop<String>(
            value: d.listId ?? '',
            prefix: 'List: ',
            items: [('', 'No list'), for (final l in ls) (l.id, l.name)],
            onChanged: (v) => setState(() => d.listId = v.isEmpty ? null : v),
          ),
      ]),
    );
  }

  Widget _f(String key, String label, {String hint = '', int lines = 1, double? width}) => isPhone
      ? Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(label, style: ts(c: tk.sec, size: 12.5)),
            const SizedBox(height: 3),
            lines > 1
                ? TextField(controller: c[key], maxLines: lines, minLines: 3, style: ts(), decoration: fieldDeco(hint: hint))
                : Field(controller: c[key], hint: hint),
          ]),
        )
      : Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: lines > 1 ? CrossAxisAlignment.start : CrossAxisAlignment.center, children: [
          SizedBox(width: 150, child: Padding(padding: EdgeInsets.only(top: lines > 1 ? 8 : 0), child: Text(label, style: ts(c: tk.sec)))),
          if (lines > 1)
            Expanded(
              child: TextField(
                controller: c[key],
                maxLines: lines,
                minLines: 3,
                style: ts(),
                decoration: fieldDeco(hint: hint),
              ),
            )
          else if (width != null)
            SizedBox(width: width, child: Field(controller: c[key], hint: hint))
          else
            Expanded(child: Field(controller: c[key], hint: hint)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final m = mediaOf(media);
    final d = draft;
    final coverCol = Column(children: [
            SizedBox(width: isPhone ? 110 : 150, height: isPhone ? 165 : 225, child: CoverImage(cover ?? '', name: c['name']!.text, media: media)),
            const SizedBox(height: 8),
            SizedBox(width: 150, child: Builder(builder: (b) => Btn('Choose cover…', icon: Icons.image_outlined, onTap: () => _chooseCover(b)))),
            const SizedBox(height: 6),
            SizedBox(width: 150, child: Btn('Look it up…', icon: Icons.travel_explore, tooltip: 'Search Google or NovelUpdates in Vesper\'s browser and pick the cover and details', onTap: _browse)),
            if (t.source == null && !widget.isNew && draft == null) ...[
              const SizedBox(height: 6),
              SizedBox(
                width: 150,
                child: Btn('Match a result…', icon: Icons.find_replace, onTap: () {
                  Navigator.pop(context);
                  showAddDialog(context, rematch: t);
                }),
              ),
            ],
          ]);
    final fieldsCol = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _f('name', 'Title'),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Wrap(spacing: 0, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    SizedBox(width: isPhone ? 50 : 150, child: Text('Type', style: ts(c: tk.sec))),
                    Drop<String>(value: media, items: [for (final x in mediaTypes) (x.id, x.name)], onChanged: (v) => setState(() => media = v)),
                    const SizedBox(width: 16),
                    Text('Release', style: ts(c: tk.sec)),
                    const SizedBox(width: 8),
                    Drop<String>(
                      value: relStatus ?? '',
                      items: const [('', 'Not set'), ('releasing', 'Releasing'), ('finished', 'Finished'), ('upcoming', 'Not out yet'), ('hiatus', 'On hiatus'), ('cancelled', 'Cancelled')],
                      onChanged: (v) => setState(() => relStatus = v.isEmpty ? null : v),
                    ),
                  ]),
                ),
                _f('altNames', 'Other titles', hint: 'Separated by ;'),
                _f('release', 'Released', hint: '2015, 2015-06 or 2015-06-30', width: 220),
                if (!m.isMovie) _f('total', 'How many ${m.units}', hint: m.isGame ? 'Hours to finish' : 'Leave empty if not known', width: 220),
                if (m.id == 'manga' || m.id == 'lightnovel' || m.id == 'webnovel' || m.id == 'comic') _f('volumes', 'Volumes', width: 220),
                if (m.id == 'movie' || m.id == 'tv' || m.id == 'anime') _f('runtime', m.isMovie ? 'Runtime (min)' : 'Episode length (min)', width: 220),
                _f('description', 'Description', lines: 6),
                _f('genres', 'Genres', hint: 'Separated by commas'),
                _f('creators', switch (media) { 'movie' => 'Director', 'game' => 'Developer', 'tv' => 'Created by', 'anime' => 'Staff', _ => 'Author' }, hint: 'Separated by commas'),
                _f('studios', switch (media) { 'anime' || 'movie' => 'Studio', 'tv' => 'Network', _ => 'Publisher' }, hint: 'Separated by commas'),
                if (m.isGame) _f('platforms', 'Platforms', hint: 'PC, PS5, Switch…'),
                _f('score', 'Public rating', hint: '0–100', width: 220),
                _f('readUrl', 'Reading link', hint: 'Where you read it online (Read opens it in Vesper)'),
                _f('sourceUrl', 'Info page', hint: 'A page about it (NovelUpdates, Wikipedia…)'),
    ]);
    return AppDialog(
      title: d != null ? 'Add from a file${d.count > 1 ? ' · ${d.index} of ${d.count}' : ''}' : widget.isNew ? 'Add by hand' : 'Edit "${t.name}"',
      width: 900,
      body: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * (isPhone ? 0.78 : 0.72)),
        child: isPhone
            ? SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (d != null) _draftBanner(),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [coverCol]),
                  const SizedBox(height: 10),
                  fieldsCol,
                  if (d != null) _draftTarget(),
                ]),
              )
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (d != null) _draftBanner(),
                Flexible(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    coverCol,
                    const SizedBox(width: 18),
                    Expanded(child: SingleChildScrollView(child: fieldsCol)),
                  ]),
                ),
                if (d != null) _draftTarget(),
              ]),
      ),
      actions: [
        if (d != null) ...[
          if (d.count > 1) ...[
            Btn.ghost('Stop', tooltip: 'Don\'t add the rest of the files', onTap: () => Navigator.pop(context, 'stop')),
            Btn('Skip this one', onTap: () => Navigator.pop(context, 'skip')),
          ] else
            Btn('Cancel', onTap: () => Navigator.pop(context)),
          Btn.primary('Add to ${S.tabName(d.status)}', icon: Icons.add, onTap: _save),
        ] else ...[
          if (widget.isNew)
            Btn('Remove', kind: BtnKind.dangerGhost, onTap: () {
              st.delete(t);
              Navigator.pop(context);
            }),
          Btn('Cancel', onTap: () => Navigator.pop(context)),
          Btn.primary('Save', onTap: _save),
        ],
      ],
    );
  }

  Future<void> _chooseCover(BuildContext anchor) async {
    final r = await menuAt(anchor, [
      ('A picture on this PC…', Icons.folder_open, 'file'),
      ('A picture link…', Icons.link, 'url'),
      ('Look it up in the browser…', Icons.travel_explore, 'browse'),
      if (t.cover != null) ('Back to the looked-up cover', Icons.restart_alt, 'reset'),
      ('No cover', Icons.hide_image_outlined, 'none'),
    ]);
    if (r == null || !mounted) return;
    switch (r) {
      case 'file':
        final f = await FilePicker.pickFiles(type: FileType.image, dialogTitle: 'Choose a cover');
        final path = f.isEmpty ? null : f.first.path;
        if (path == null) return;
        final ref = await Covers.I.keep(file: path, name: c['name']!.text);
        setState(() => cover = ref);
      case 'url':
        final u = await ask(context, 'Picture link', body: 'Paste the link to the picture itself (it ends in .jpg, .png or .webp, usually).', confirmLabel: 'Use');
        if (u != null && u.startsWith('http')) setState(() => cover = u);
      case 'browse':
        await _browse();
      case 'reset':
        setState(() => cover = t.cover);
      case 'none':
        setState(() => cover = null);
    }
  }
}

/// Changes just the cover (from the title panel).
Future<void> changeCover(BuildContext context, Title t) async {
  final r = await menuAt(context, [
    ('A picture on this PC…', Icons.folder_open, 'file'),
    ('A picture link…', Icons.link, 'url'),
    ('Look it up in the browser…', Icons.travel_explore, 'browse'),
    if (t.customCover != null && t.cover != null) ('Back to the looked-up cover', Icons.restart_alt, 'reset'),
  ]);
  if (r == null || !context.mounted) return;
  String? ref;
  switch (r) {
    case 'file':
      final f = await FilePicker.pickFiles(type: FileType.image, dialogTitle: 'Choose a cover');
      final path = f.isEmpty ? null : f.first.path;
      if (path == null) return;
      ref = await Covers.I.keep(file: path, name: t.name);
    case 'url':
      final u = await ask(context, 'Picture link', body: 'Paste the link to the picture itself.', confirmLabel: 'Use');
      if (u == null || !u.startsWith('http')) return;
      try {
        ref = await Covers.I.keep(url: u, name: t.name);
      } catch (e) {
        return toast('That picture couldn\'t be downloaded: $e', ToastKind.error);
      }
    case 'browse':
      final got = await openLookupBrowser(context, t.name, media: t.media, coverOnly: true);
      if (got?.cover == null) return;
      try {
        ref = await Covers.I.keep(url: got!.cover!, name: t.name);
      } catch (_) {
        ref = got!.cover;
      }
    case 'reset':
      st.update(t, {'customCover': null}, kind: 'cover');
      return;
  }
  if (ref != null) st.update(t, {'customCover': ref}, kind: 'cover');
}
