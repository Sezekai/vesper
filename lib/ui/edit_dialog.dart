import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart' hide Title;

import '../core/covers.dart';
import '../core/model.dart';
import 'add_dialog.dart';
import 'browser.dart';
import 'common.dart';
import 'cover.dart';
import 'widgets.dart';

/// Edit a title's details by hand. Fields you change are remembered as yours,
/// so refreshing the lookup never overwrites them.
Future<void> showEditDialog(BuildContext context, Title t, {bool isNew = false, bool browse = false}) =>
    showDialog<void>(context: context, barrierColor: Colors.black54, builder: (_) => EditDialog(t: t, isNew: isNew, browse: browse));

class EditDialog extends StatefulWidget {
  const EditDialog({super.key, required this.t, this.isNew = false, this.browse = false});
  final Title t;
  final bool isNew;

  /// Open the in-app browser straight away (adding something no source has).
  final bool browse;
  @override
  State<EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<EditDialog> {
  Title get t => widget.t;
  late String media = t.media;
  late String? cover = t.customCover ?? t.cover;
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

  Widget _f(String key, String label, {String hint = '', int lines = 1, double? width}) => Padding(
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
    return AppDialog(
      title: widget.isNew ? 'Add by hand' : 'Edit "${t.name}"',
      width: 900,
      body: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.72),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Column(children: [
            SizedBox(width: 150, height: 225, child: CoverImage(cover ?? '', name: c['name']!.text, media: media)),
            const SizedBox(height: 8),
            SizedBox(width: 150, child: Btn('Choose cover…', icon: Icons.image_outlined, onTap: _chooseCover)),
            const SizedBox(height: 6),
            SizedBox(width: 150, child: Btn('Look it up…', icon: Icons.travel_explore, tooltip: 'Search Google or NovelUpdates in Vesper\'s browser and pick the cover and details', onTap: _browse)),
            if (t.source == null && !widget.isNew) ...[
              const SizedBox(height: 6),
              SizedBox(
                width: 150,
                child: Btn('Match a result…', icon: Icons.find_replace, onTap: () {
                  Navigator.pop(context);
                  showAddDialog(context, rematch: t);
                }),
              ),
            ],
          ]),
          const SizedBox(width: 18),
          Expanded(
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _f('name', 'Title'),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    SizedBox(width: 150, child: Text('Type', style: ts(c: tk.sec))),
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
              ]),
            ),
          ),
        ]),
      ),
      actions: [
        if (widget.isNew)
          Btn('Remove', kind: BtnKind.dangerGhost, onTap: () {
            st.delete(t);
            Navigator.pop(context);
          }),
        Btn('Cancel', onTap: () => Navigator.pop(context)),
        Btn.primary('Save', onTap: _save),
      ],
    );
  }

  Future<void> _chooseCover() async {
    final r = await menuAt(context, [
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
