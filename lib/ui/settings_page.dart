import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:path/path.dart' as p;

import 'dart:typed_data';

import '../core/backup.dart';
import '../core/covers.dart';
import '../core/jobs.dart';
import '../core/log.dart';
import '../core/lookup.dart';
import '../core/model.dart';
import '../core/net.dart';
import '../core/paths.dart';
import '../core/settings.dart';
import '../core/store.dart';
import '../core/platform.dart';
import '../core/site_import.dart' show importSites;
import '../core/sync.dart';
import '../core/sync_service.dart';
import '../core/updates.dart';
import 'app.dart';
import 'common.dart' hide FormRow;
import 'import_page.dart';
import 'look_page.dart';
import 'stats_page.dart';
import 'upcoming_page.dart';
import 'widgets.dart';

const settingsParts = <(String, String, IconData)>[
  ('stats', 'Stats', Icons.insights_outlined),
  ('sync', 'Sync', Icons.cloud_sync_outlined),
  ('library', 'Library', Icons.video_library_outlined),
  ('lookup', 'Lookup', Icons.travel_explore),
  ('data', 'Backups and import', Icons.import_export),
  ('storage', 'Storage', Icons.folder_outlined),
  ('look', 'Appearance', Icons.palette_outlined),
  ('about', 'About and updates', Icons.info_outline),
  ('reset', 'Reset', Icons.restart_alt),
];

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final Map<String, int?> sizes = {};

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    Future<int> size(String path) async {
      var n = 0;
      final d = Directory(path);
      if (!await d.exists()) return 0;
      await for (final e in d.list(recursive: true, followLinks: false)) {
        if (e is File) n += await e.length();
      }
      return n;
    }

    final places = {
      'data': AppPaths.I.data,
      'cache': AppPaths.I.coverCache,
      'covers': AppPaths.I.myCovers,
      'backups': backupFolder,
      'browser': AppPaths.I.browser,
      'exports': AppPaths.I.exports,
    };
    for (final e in places.entries) {
      sizes[e.key] = null;
      try {
        final n = await size(e.value);
        if (mounted) setState(() => sizes[e.key] = n);
      } catch (_) {
        if (mounted) setState(() => sizes[e.key] = 0);
      }
    }
  }

  Widget _section(String title, String desc, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: tk.panel, borderRadius: BorderRadius.circular(lk.rPanel), border: Border.all(color: tk.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: ts(w: FontWeight.w700)),
          Text(desc, style: ts(c: tk.faint, size: 12)),
          const SizedBox(height: 10),
          ...children,
        ]),
      );

  Widget row(String label, Widget child, {String? help}) => isPhone
      ? Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: ts(c: tk.sec)),
            const SizedBox(height: 4),
            SingleChildScrollView(scrollDirection: Axis.horizontal, child: child),
            if (help != null) ...[const SizedBox(height: 2), Text(help, style: ts(c: tk.faint, size: 12))],
          ]),
        )
      : Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          SizedBox(width: 220, child: Text(label, style: ts(c: tk.sec))),
          Flexible(child: Align(alignment: Alignment.centerLeft, child: child)),
          if (help != null) ...[const SizedBox(width: 10), Flexible(child: Text(help, style: ts(c: tk.faint, size: 12)))],
        ]),
      );

  void _set(VoidCallback f) {
    f();
    cfg.save();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([cfg, Nav.I, Jobs.I, SyncService.I, Updates.I]),
      builder: (context, _) {
        final part = Nav.I.settingsPart;
        // The phone shows one part at a time (its list of parts is PhoneSettings).
        if (isPhone) return Container(color: tk.ground, child: _part(part));
        return Container(
          color: tk.ground,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              width: 210,
              color: tk.panel,
              padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 12), child: Text('Settings', style: ts(size: 20, w: FontWeight.w700))),
                for (final (id, name, icon) in settingsParts)
                  MenuRow(name, icon: icon, selected: id == part, onTap: () => Nav.I.openSettings(id)),
              ]),
            ),
            Container(width: 1, color: tk.line),
            Expanded(child: part == 'look' ? const LookPage() : _part(part)),
          ]),
        );
      },
    );
  }

  Widget _part(String part) {
    final (title, desc) = switch (part) {
      'stats' => ('Stats', 'What you\'ve watched, read and played, and a year in review'),
      'sync' => ('Sync', 'Keeps Vesper the same on your PC and phone through your Google Drive'),
      'library' => ('Library', 'How titles look and behave. Changes apply straight away.'),
      'lookup' => ('Lookup', 'Where Vesper finds covers, descriptions, episodes and release dates'),
      'data' => ('Backups and import', 'Move everything to a new PC or phone, and bring titles in from other sites'),
      'storage' => ('Storage', 'Everything Vesper keeps, and where'),
      'about' => ('About and updates', 'Which version this is, and whether there\'s a newer one'),
      _ => ('Reset', 'Each one asks first and says what it clears'),
    };
    final body = switch (part) {
      'stats' => const StatsView(),
      'sync' => _sync(),
      'library' => _library(),
      'lookup' => _lookup(),
      'data' => _data(),
      'storage' => _storage(),
      'about' => const AboutPart(),
      _ => _reset(),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title, desc),
      Expanded(
        child: part == 'stats'
            ? Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: body)
            : ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 40), children: [ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1000), child: body)]),
      ),
    ]);
  }

  /// What imports from other sites remember: forget it to import those titles again.
  Widget _importMemory() {
    final memo = st.importMemo().values.toList();
    final sites = {for (final r in memo) '${r.f['site']}'}.toList()..sort();
    return _section('Imports from other sites',
        'Each import remembers the titles it added or changed, and the ones you left out, so the next import from that site skips them. Forget them here to be offered them again.', [
      if (sites.isEmpty) Text('Nothing imported yet.', style: ts(c: tk.faint)),
      for (final site in sites)
        Builder(builder: (context) {
          final mine = memo.where((r) => r.f['site'] == site);
          int n(String d) => mine.where((r) => r.f['decision'] == d).length;
          final name = importSites[site] ?? site;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(width: 110, child: Text(name, style: ts(w: FontWeight.w600))),
              Text('${n('added')} added · ${n('updated')} updated · ${n('same')} already there · ${n('skipped')} left out', style: ts(c: tk.sec)),
              if (n('skipped') > 0)
                Btn('Forget left out', dense: true, onTap: () {
                  final k = st.forgetImports(site, decisions: {'skipped'});
                  toastAction('Forgot $k left-out titles from $name', 'Undo', () => st.undo());
                  setState(() {});
                }),
              if (n('added') + n('updated') + n('same') > 0)
                Btn('Forget added and updated', dense: true, onTap: () {
                  final k = st.forgetImports(site, decisions: {'added', 'updated', 'same'});
                  toastAction('Forgot $k imported titles from $name (they stay in your library)', 'Undo', () => st.undo());
                  setState(() {});
                }),
              Btn.ghost('Forget all', dense: true, onTap: () {
                final k = st.forgetImports(site);
                toastAction('Forgot all $k from $name', 'Undo', () => st.undo());
                setState(() {});
              }),
            ]),
          );
        }),
      if (sites.isNotEmpty)
        Text('Forgetting never removes titles from your library; it only lets the next import offer them again.', style: ts(c: tk.faint, size: 12)),
    ]);
  }

  // ---------------------------------------------------------------- sync

  bool connecting = false;

  Widget _sync() {
    final sv = SyncService.I;
    final pr = sv.prefs;
    final needClient = !GoogleClient.builtIn;
    final status = Row(children: [
      Icon(sv.connected ? Icons.cloud_done_outlined : Icons.cloud_off_outlined, size: 20 * sc, color: sv.connected ? lk.acc : tk.faint),
      const SizedBox(width: 8),
      Expanded(child: Text(sv.connected ? 'Connected${pr.account == null ? '' : ' as ${pr.account}'} · ${sv.status()}' : 'Not connected', style: ts(w: FontWeight.w600))),
    ]);
    final buttons = Wrap(spacing: 8, runSpacing: 8, children: [
      if (sv.connected) ...[
        Btn('Sync now', icon: Icons.sync, onTap: sv.running ? null : () => sv.syncNow(manual: true)),
        Btn.ghost('Disconnect', onTap: () {
          sv.disconnect();
          toast('Sync is off on this device. Nothing was deleted.');
        }),
      ] else
        Btn.primary(connecting ? 'Waiting for the browser…' : 'Connect Google Drive', icon: Icons.cloud_outlined, onTap: connecting || (needClient && pr.clientId.isEmpty) ? null : () async {
          setState(() => connecting = true);
          try {
            await sv.connect();
            toast('Connected to Google Drive');
          } catch (e) {
            toast('$e', ToastKind.error);
          } finally {
            if (mounted) setState(() => connecting = false);
          }
        }),
    ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _section('Google Drive', 'Only Vesper\'s own hidden Drive folder is used: it can\'t see your other files. Connect it on the PC and on the phone with the same Google account.', [
        status,
        const SizedBox(height: 10),
        buttons,
        if (sv.running) ...[
          const SizedBox(height: 10),
          const SyncProgress(),
        ],
        if (pr.lastError != null) ...[
          const SizedBox(height: 8),
          Text(pr.lastError!, style: ts(size: 12, c: tk.danger)),
        ] else if (pr.lastResult.isNotEmpty && sv.connected) ...[
          const SizedBox(height: 8),
          Text('Last sync: ${pr.lastResult}', style: ts(size: 12, c: tk.faint)),
        ],
        if (sv.connected) ...[
          const SizedBox(height: 6),
          row('Check for changes', Seg<int>(value: pr.intervalMin, items: const [(1, 'Every minute'), (5, 'Every 5 min'), (15, 'Every 15 min')], onChanged: (v) {
            pr.intervalMin = v;
            sv.save();
            sv.start(st);
          })),
          Text('Changes made here are sent a few seconds after you make them. Covers you picked yourself go too; downloaded covers are fetched again on each device.',
              style: ts(size: 12, c: tk.faint)),
        ],
      ]),
      if (needClient && !sv.connected)
        _section('Vesper\'s Google sign-in details', 'This copy of Vesper was built without them. Paste the client ID (and secret, if it has one) of a Google Cloud "Desktop app" OAuth client that has the Drive API switched on.', [
          _keyBox('Client ID', pr.clientId, (v) {
            pr.clientId = v.trim();
            sv.save();
            setState(() {});
          }),
          _keyBox('Client secret', pr.clientSecret, (v) {
            pr.clientSecret = v.trim();
            sv.save();
          }, secret: true),
        ]),
    ]);
  }

  // ---------------------------------------------------------------- library

  Widget _library() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _section('Titles', 'Names and what lookups return', [
          row('Title language', Seg<String>(
            value: cfg.titleLanguage,
            items: const [('english', 'English first'), ('romaji', 'Romaji'), ('native', 'Native')],
            onChanged: (v) => _set(() => cfg.titleLanguage = v),
          ), help: 'For anime, manga and novels. Applies to titles added or refreshed from now on.'),
          row('Adult titles in search results', Switch(value: cfg.adultResults, onChanged: (v) => _set(() => cfg.adultResults = v))),
        ]),
        _section('Covers', 'How the library shows titles', [
          row('Show', Seg<String>(value: cfg.display, items: const [('grid', 'Grid'), ('compact', 'Compact'), ('list', 'List')], onChanged: (v) => _set(() => cfg.display = v))),
          row('Cover size', SizedBox(width: 260, child: Slider(value: cfg.coverWidth, min: 90, max: 320, onChanged: (v) => _set(() => cfg.coverWidth = v)))),
          row('Badges on covers', Switch(value: cfg.coverBadges, onChanged: (v) => _set(() => cfg.coverBadges = v)), help: 'Type, progress, your rating, favourite, times watched'),
          row('Progress line under covers', Switch(value: cfg.showProgressBar, onChanged: (v) => _set(() => cfg.showProgressBar = v))),
        ]),
        _section('Tracking', 'What happens as you go', [
          row('At the last episode or chapter', Switch(value: cfg.offerComplete, onChanged: (v) => _set(() => cfg.offerComplete = v)), help: 'Offer to mark it Completed'),
          Text('Starting a title (moving it to In Progress) sets its start date to today; finishing it sets the end date. Adding progress to something Planned or On Hold starts it. Starting something Completed again begins a new watch or read and keeps the old one.',
              style: ts(c: tk.faint, size: 12)),
        ]),
        _section('Upcoming', 'Next episodes and release dates', [
          row('Look ahead', Drop<int>(
            value: cfg.upcomingDays,
            items: const [(14, '2 weeks'), (30, '1 month'), (90, '3 months'), (365, '1 year')],
            onChanged: (v) => _set(() => cfg.upcomingDays = v),
          )),
          row('Check release dates', Btn('Check now', icon: Icons.refresh, onTap: () => refreshUpcoming()), help: 'Also checked once a day by itself'),
        ]),
      ]);

  // ---------------------------------------------------------------- lookup

  Widget _keyBox(String label, String value, ValueChanged<String> set, {bool secret = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          SizedBox(width: 160, child: Text(label, style: ts(c: tk.sec))),
          Expanded(child: _KeyField(value: value, onChanged: set, secret: secret)),
        ]),
      );

  Widget _status(bool ready) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(ready ? Icons.check_circle : Icons.radio_button_unchecked, size: 16 * sc, color: ready ? tk.ok : tk.faint),
        const SizedBox(width: 6),
        Text(ready ? 'Set up' : 'Not set up', style: ts(c: ready ? tk.ok : tk.faint, w: FontWeight.w600)),
      ]);

  Future<void> _test(Source s, String query) async {
    try {
      final r = await s.search(query);
      toast(r.isEmpty ? '${s.name} answered, but found nothing for "$query".' : '${s.name} works: found "${r.first.name}".');
    } catch (e) {
      toast(e is NetError ? e.message : '$e', ToastKind.error);
    }
  }

  Widget _steps(List<String> steps) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 22, child: Text('${i + 1}.', style: ts(c: tk.faint, tab: true))),
                Expanded(child: SelectableText.rich(markdownSpan(steps[i], ts(c: tk.sec, size: 12.5)))),
              ]),
            ),
        ]),
      );

  Widget _lookup() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _section('Free, no setup', 'These work straight away', [
          Text('AniList (anime, manga, light novels), MangaUpdates (manga and web novels), Open Library and Google Books (books).', style: ts(c: tk.sec)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            Btn('Test AniList', dense: true, onTap: () => _test(Lookup.I.anilist, 'Frieren')),
            Btn('Test MangaUpdates', dense: true, onTap: () => _test(Lookup.I.mangaUpdates, 'Omniscient Reader')),
            Btn('Test Open Library', dense: true, onTap: () => _test(Lookup.I.openLibrary, 'Dune')),
          ]),
        ]),
        _section('TMDB: films and TV', 'A free key from The Movie Database', [
          _status(Lookup.I.tmdb.ready),
          _steps([
            'Sign up or sign in at [themoviedb.org](https://www.themoviedb.org/signup).',
            'Open [Settings → API](https://www.themoviedb.org/settings/api) and ask for a Developer key (personal use; any website will do, such as github.com).',
            'Copy the "API Read Access Token" (the long one) or the "API Key" (the short one) and paste it here.',
          ]),
          _keyBox('Key or token', cfg.tmdbKey, (v) => _set(() => cfg.tmdbKey = v.trim()), secret: true),
          Align(alignment: Alignment.centerLeft, child: Btn('Test TMDB', dense: true, onTap: Lookup.I.tmdb.ready ? () => _test(Lookup.I.tmdb, 'Dune') : null)),
        ]),
        _section('IGDB: games', 'IGDB is run by Twitch, so its key is a free Twitch app', [
          _status(Lookup.I.igdb.ready),
          _steps([
            'Sign in at [dev.twitch.tv/console](https://dev.twitch.tv/console). Twitch asks for two-factor authentication to be on first ([turn it on here](https://www.twitch.tv/settings/security)).',
            'Choose **Register Your Application**. Name: anything (like "Vesper Sezekai"). OAuth Redirect URL: `http://localhost` (exactly that). Category: Application Integration. Client type: Confidential.',
            'Open the app (**Manage**), copy the **Client ID**, then press **New Secret** and copy the **Client Secret**.',
          ]),
          _keyBox('Client ID', cfg.igdbId, (v) => _set(() => cfg.igdbId = v.trim())),
          _keyBox('Client secret', cfg.igdbSecret, (v) => _set(() => cfg.igdbSecret = v.trim()), secret: true),
          Align(alignment: Alignment.centerLeft, child: Btn('Test IGDB', dense: true, onTap: Lookup.I.igdb.ready ? () => _test(Lookup.I.igdb, 'Hades') : null)),
        ]),
        _section('Comic Vine: comics', 'A free key from Comic Vine (personal use only)', [
          _status(Lookup.I.comicVine.ready),
          _steps([
            'Sign up or sign in at [comicvine.gamespot.com](https://comicvine.gamespot.com/).',
            'Open [comicvine.gamespot.com/api](https://comicvine.gamespot.com/api/): your key is shown there. Copy it and paste it here.',
          ]),
          _keyBox('API key', cfg.comicVineKey, (v) => _set(() => cfg.comicVineKey = v.trim()), secret: true),
          Align(alignment: Alignment.centerLeft, child: Btn('Test Comic Vine', dense: true, onTap: Lookup.I.comicVine.ready ? () => _test(Lookup.I.comicVine, 'Saga') : null)),
        ]),
        _section('Anything else', 'Web novels and titles no source has', [
          Text('Add it by hand, then use "Look it up…" to search Google Images or NovelUpdates in Vesper\'s browser and click the cover and select the details you want.', style: ts(c: tk.sec)),
        ]),
      ]);

  // ---------------------------------------------------------------- backups and import

  String get backupFolder => cfg.backupFolder.isEmpty ? p.join(AppPaths.I.root, 'Backups') : cfg.backupFolder;

  Widget _data() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _importMemory(),
        _section('Full backup', 'Everything: titles, lists, notes, the whole history, your covers and settings. Restoring it on a new PC or phone brings it all back; restoring the same backup twice adds nothing.', [
          Wrap(spacing: 8, runSpacing: 8, children: [
            Btn.primary('Make a backup…', icon: Icons.save_alt, onTap: _exportBackup),
            Btn('Restore a backup…', icon: Icons.settings_backup_restore, onTap: _importBackup),
          ]),
        ]),
        _section('Automatic backups', 'A full backup made by itself every few days', [
          row('Make them', Switch(value: cfg.autoBackup, onChanged: (v) => _set(() => cfg.autoBackup = v))),
          row('Every', Drop<int>(value: cfg.backupEvery, items: const [(1, 'Day'), (3, '3 days'), (7, 'Week'), (14, '2 weeks'), (30, 'Month')], onChanged: (v) => _set(() => cfg.backupEvery = v))),
          row('Keep the last', Drop<int>(value: cfg.backupKeep, items: const [(3, '3'), (5, '5'), (8, '8'), (12, '12'), (20, '20')], onChanged: (v) => _set(() => cfg.backupKeep = v))),
          row('Folder', Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: Text(backupFolder, style: ts(mono: true, size: 12, c: tk.sec), overflow: TextOverflow.ellipsis)),
            const SizedBox(width: 8),
            Btn('Choose…', dense: true, onTap: () async {
              final d = await FilePicker.getDirectoryPath(dialogTitle: 'Where automatic backups go');
              if (d != null) _set(() => cfg.backupFolder = d);
            }),
            const SizedBox(width: 6),
            Btn('Open', dense: true, onTap: () {
              Directory(backupFolder).createSync(recursive: true);
              openPath(backupFolder);
            }),
          ])),
          row('Last one', Text(cfg.lastAutoBackup == 0 ? 'Not made yet' : whenText(cfg.lastAutoBackup), style: ts(c: tk.sec))),
        ]),
        _section('Bring titles in', 'From your lists on other sites, or a list of names. You pick which titles to add; nothing is ever sent back to those sites.', [
          Wrap(spacing: 8, runSpacing: 8, children: [
            Btn.primary('Import from another site…', icon: Icons.download, onTap: () => showImport(context)),
            Btn('Add many by name…', icon: Icons.playlist_add, onTap: () => showBulkAdd(context)),
          ]),
          const SizedBox(height: 6),
          Text('AniList (by username), MyAnimeList (export file), Trakt, Letterboxd, IMDb and Goodreads (their export files), a Steam wishlist (profile link), or any spreadsheet or text file of titles.', style: ts(c: tk.faint, size: 12)),
        ]),
        _section('Export', 'For spreadsheets or other apps (a backup is the way to move to a new device)', [
          Wrap(spacing: 8, runSpacing: 8, children: [
            Btn('Library as CSV…', icon: Icons.table_chart_outlined, onTap: () => _saveText('Vesper library.csv', libraryCsv(st))),
            Btn('Lists as CSV…', icon: Icons.format_list_numbered, onTap: () => _saveText('Vesper lists.csv', listsCsv(st))),
            Btn('Everything as JSON…', icon: Icons.data_object, onTap: () => _saveText('Vesper library.json', libraryJson(st))),
          ]),
        ]),
      ]);

  Future<void> _saveText(String name, String text) async {
    Directory(AppPaths.I.exports).createSync(recursive: true);
    final dest = await FilePicker.saveFile(dialogTitle: 'Save as', fileName: name, initialDirectory: AppPaths.I.exports, bytes: Uint8List.fromList(utf8.encode(text)));
    if (dest == null) return;
    final path = dest.toFilePath();
    toastAction('Saved ${p.basename(path)}', 'Open folder', () => openPath(p.dirname(path)));
  }

  Future<void> _exportBackup() async {
    Directory(AppPaths.I.exports).createSync(recursive: true);
    final stamp = DateTime.now().toIso8601String().substring(0, 10);
    final dir = await FilePicker.getDirectoryPath(dialogTitle: 'Choose where the backup goes', initialDirectory: AppPaths.I.exports);
    if (dir == null) return;
    final dest = uniquePath(p.join(dir, 'Vesper backup $stamp.vesper.zip'));
    Jobs.I.add(Job('Making a backup', (j) async {
      final out = await exportBackup(st, dest, j);
      toastAction('Backup saved: ${p.basename(out)}', 'Open folder', () => openPath(p.dirname(out)));
      return 'Backup saved to $out';
    }, canPause: true));
  }

  Future<void> _importBackup() async {
    final f = await FilePicker.pickFiles(dialogTitle: 'Choose a Vesper backup', type: FileType.custom, allowedExtensions: ['zip']);
    final path = f.isEmpty ? null : f.first.path;
    if (path == null || !mounted) return;
    final withSettings = await confirm(context, 'Restore its settings too?',
        'The titles, lists, notes, history and covers are merged in either way. Its settings (lookup keys, how the library looks) can replace the ones here too.',
        confirmLabel: 'Yes, its settings too');
    Jobs.I.add(Job('Restoring a backup', (j) async {
      final r = await importBackup(st, path, j, settings: withSettings);
      if (withSettings) cfg.load();
      toast('Backup restored: $r');
      return 'Backup restored: $r';
    }, canPause: true));
  }

  // ---------------------------------------------------------------- storage

  Widget _place(String what, String path, String key, {VoidCallback? onMove, VoidCallback? onClear}) {
    final n = sizes[key];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(what, style: ts(w: FontWeight.w600)),
            SelectableText(path, style: ts(size: 12, c: tk.sec, mono: true)),
          ]),
        ),
        SizedBox(width: 90, child: Text(n == null ? 'Working out…' : humanSize(n), textAlign: TextAlign.right, style: ts(c: tk.sec, tab: true))),
        const SizedBox(width: 8),
        Btn('Open folder', dense: true, onTap: () {
          Directory(path).createSync(recursive: true);
          openPath(path);
        }),
        if (onMove != null) ...[const SizedBox(width: 6), Btn('Move…', dense: true, onTap: onMove)],
        if (onClear != null) ...[const SizedBox(width: 6), Btn('Clear', kind: BtnKind.dangerGhost, dense: true, onTap: onClear)],
      ]),
    );
  }

  Widget _storage() {
    final ok = AppPaths.I.ensureBig();
    return _section('Storage', 'Small things are on the fast drive; covers and backups sit beside the program', [
      _place('Library, history and settings', AppPaths.I.data, 'data', onMove: () => _move('data')),
      _place('Downloaded covers (safe to clear: they download again)', AppPaths.I.coverCache, 'cache', onMove: () => _move('cache'), onClear: () async {
        final ok = await confirm(context, 'Clear the cover cache?', 'Downloaded covers (${humanSize(sizes['cache'] ?? 0)}) are deleted and download again when shown. Covers you picked yourself stay.',
            confirmLabel: 'Clear the cache', danger: true);
        if (!ok) return;
        Covers.I.clearCache();
        _measure();
        toast('Cover cache cleared');
      }),
      _place('Covers you picked yourself', AppPaths.I.myCovers, 'covers'),
      _place('Automatic backups', backupFolder, 'backups'),
      _place('Exports', AppPaths.I.exports, 'exports'),
      _place('Browser sign-ins and cookies (inside the data folder)', AppPaths.I.browser, 'browser'),
      if (!ok)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Banner1(
            icon: Icons.warning_amber,
            lead: 'Missing',
            text: 'The drive for ${AppPaths.I.cache} isn\'t connected, so covers show as placeholders.',
            action: Btn('Retry', dense: true, onTap: () => setState(() {})),
          ),
        ),
    ]);
  }

  Future<void> _move(String which) async {
    if (Jobs.I.current != null) return toast('Moving waits until the running job has finished.', ToastKind.info);
    final dest = await FilePicker.getDirectoryPath(dialogTitle: 'Choose the new place');
    if (dest == null) return;
    final from = which == 'data' ? AppPaths.I.data : AppPaths.I.cache;
    final to = p.join(dest, which == 'data' ? 'Vesper data' : 'Vesper cache');
    if (p.isWithin(from, to) || p.equals(from, to)) return toast('Choose a place outside the current folder.', ToastKind.error);
    Jobs.I.add(Job(which == 'data' ? 'Moving the data folder' : 'Moving the cover cache', (j) async {
      if (which == 'data') st.db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
      final files = Directory(from).existsSync()
          ? Directory(from).listSync(recursive: true).whereType<File>().where((f) => !f.path.endsWith('-shm') && !f.path.endsWith('.marker')).toList()
          : <File>[];
      final total = files.fold<int>(0, (s, f) => s + f.lengthSync());
      var done = 0;
      final started = DateTime.now();
      for (var i = 0; i < files.length; i++) {
        if (!await j.checkpoint()) return 'Stopped: nothing was switched over';
        final rel = p.relative(files[i].path, from: from);
        final target = File(p.join(to, rel));
        await target.parent.create(recursive: true);
        await files[i].copy(target.path);
        done += files[i].lengthSync();
        final secs = DateTime.now().difference(started).inMilliseconds / 1000;
        j.progress(total == 0 ? i + 1 : (1000 * done / total).round(), total: total == 0 ? files.length : 1000,
            detail: '${humanSize(done)} of ${humanSize(total)}${secs > 0 ? ' · ${humanSize(done / secs)}/s' : ''}');
      }
      final copied = Directory(to).existsSync() ? Directory(to).listSync(recursive: true).whereType<File>().fold<int>(0, (s, f) => s + f.lengthSync()) : 0;
      if (copied < total) throw Exception('The copy is smaller than the original, so nothing was switched over.');
      if (which == 'cache') {
        writeStringSafelySync(p.join(AppPaths.I.data, 'cache_location.json'), jsonEncode({'cache': to}));
        final old = AppPaths.I.cache;
        AppPaths.I.cache = to;
        try {
          Directory(old).deleteSync(recursive: true);
        } catch (_) {}
        if (mounted) _measure();
        return 'Cover cache moved to $to';
      }
      final base = Platform.environment['LOCALAPPDATA'] ?? p.join(Platform.environment['HOME'] ?? '.', '.local', 'share');
      writeStringSafelySync(AppPaths.pointerFileFor(p.join(base, 'Vesper')), jsonEncode({'data': to, 'old': from}));
      if (mounted) {
        await confirm(context, 'Restart Vesper', 'The data folder has been copied to $to. Close Vesper and open it again to finish; the old copy is removed then.', confirmLabel: 'OK');
      }
      return 'Data copied to $to · restart to finish';
    }));
  }

  // ---------------------------------------------------------------- reset

  Widget _resetRow(String text, String button, Future<void> Function() onTap) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(text, style: ts(c: tk.sec))),
          Btn(button, kind: BtnKind.dangerGhost, dense: true, onTap: onTap),
        ]),
      );

  Widget _reset() => _section('Reset', 'Each one asks first and says what it clears', [
        _resetRow('Settings back to how they started. Your lookup keys, the library, history and the look stay.', 'Reset settings', () async {
          if (await confirm(context, 'Reset settings?', 'Settings go back to how they started. Lookup keys, the backup folder, titles, lists, history and the look stay.', confirmLabel: 'Reset settings', danger: true)) {
            cfg.resetToDefaults();
            toast('Settings reset');
          }
        }),
        _resetRow('Forget the lookup keys (TMDB, IGDB, Comic Vine).', 'Forget keys', () async {
          if (await confirm(context, 'Forget the lookup keys?', 'Films, TV, games and comics can\'t be looked up until keys are added again. Nothing else changes.', confirmLabel: 'Forget keys', danger: true)) {
            _set(() {
              cfg.tmdbKey = '';
              cfg.igdbId = '';
              cfg.igdbSecret = '';
              cfg.comicVineKey = '';
            });
          }
        }),
        _resetRow('Clear the log.', 'Clear the log', () async => AppLog.I.clear()),
        _resetRow('Empty the trash now (titles in it go for good).', 'Empty the trash', () async {
          final n = st.trash.length;
          if (n == 0) return toast('The trash is already empty.', ToastKind.info);
          if (await confirm(context, 'Empty the trash?', '$n titles go for good and can\'t be brought back.', confirmLabel: 'Empty the trash', danger: true)) {
            st.purgeTrash(all: true);
          }
        }),
        _resetRow('Every title, list, note and the whole history. Covers you picked stay on disk. Make a backup first.', 'Forget everything', () async {
          final typed = await ask(context, 'Forget everything?',
              body: 'Every title, category, list, note and the whole history is cleared from Vesper. Today\'s automatic database copy stays in ${AppPaths.I.backups}. Type FORGET to go ahead.',
              confirmLabel: 'Forget everything');
          if (typed != 'FORGET') return;
          st.dailyBackup(AppPaths.I.backups);
          st.wipe();
          Nav.I.openTab(S.progress);
          toast('Everything was cleared');
        }),
      ]);
}

class _KeyField extends StatefulWidget {
  const _KeyField({required this.value, required this.onChanged, this.secret = false});
  final String value;
  final ValueChanged<String> onChanged;
  final bool secret;
  @override
  State<_KeyField> createState() => _KeyFieldState();
}

class _KeyFieldState extends State<_KeyField> {
  late final c = TextEditingController(text: widget.value);
  late bool hide = widget.secret && widget.value.isNotEmpty;
  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: TextField(
            controller: c,
            obscureText: hide,
            style: ts(mono: true, size: 12.5),
            onChanged: widget.onChanged,
            decoration: fieldDeco(hint: 'Paste it here'),
          ),
        ),
        if (widget.secret) IconBtn(hide ? Icons.visibility_outlined : Icons.visibility_off_outlined, tooltip: hide ? 'Show' : 'Hide', onTap: () => setState(() => hide = !hide)),
      ]);
}

/// Makes an automatic backup when one is due (on start, then twice a day).
void autoBackupIfDue() {
  final s = Settings.I;
  if (!s.autoBackup) return;
  final due = s.lastAutoBackup + s.backupEvery * 86400000;
  if (DateTime.now().millisecondsSinceEpoch < due) return;
  if (Jobs.I.isQueued('Automatic backup')) return;
  final dir = s.backupFolder.isEmpty ? p.join(AppPaths.I.root, 'Backups') : s.backupFolder;
  Jobs.I.add(Job('Automatic backup', (j) async {
    final drive = p.rootPrefix(dir);
    if (drive.isNotEmpty && !Directory(drive).existsSync()) {
      AppLog.I.warn('Automatic backup skipped: the drive for $dir isn\'t connected.');
      return 'Automatic backup skipped (drive not connected)';
    }
    Directory(dir).createSync(recursive: true);
    final stamp = DateTime.now().toIso8601String().substring(0, 10);
    final out = await exportBackup(Store.I, p.join(dir, 'Vesper auto $stamp.vesper.zip'), j);
    s.lastAutoBackup = DateTime.now().millisecondsSinceEpoch;
    s.save();
    // Keep only the last few.
    final old = Directory(dir).listSync().whereType<File>().where((f) => p.basename(f.path).startsWith('Vesper auto ')).toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    for (final f in old.skip(s.backupKeep)) {
      try {
        await sendToRecycleBin(f.path);
      } catch (e) {
        AppLog.I.warn('An old automatic backup couldn\'t go to the Recycle Bin: $e');
      }
    }
    return 'Automatic backup saved: ${p.basename(out)}';
  }));
}


/// The sync running now: bar, percentage, time gone and time left.
class SyncProgress extends StatefulWidget {
  const SyncProgress({super.key, this.compact = false});
  final bool compact;
  @override
  State<SyncProgress> createState() => _SyncProgressState();
}

class _SyncProgressState extends State<SyncProgress> {
  late final Timer _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sv = SyncService.I;
    final f = sv.fraction;
    final left = sv.timeLeft;
    final times = '${formatDuration(sv.elapsed)} gone${left == null ? '' : ' · ${formatDuration(left)} left'}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (!widget.compact) Text(sv.detail, style: ts(size: 12, c: tk.sec), overflow: TextOverflow.ellipsis),
      const SizedBox(height: 4),
      Row(children: [
        Expanded(child: Progress(value: f)),
        const SizedBox(width: 8),
        Text(f == null ? '…' : '${(f * 100).floor()}%', style: ts(tab: true, w: FontWeight.w600)),
        const SizedBox(width: 8),
        Text(times, style: ts(size: 12, c: tk.faint, tab: true)),
      ]),
    ]);
  }
}


/// Settings → About and updates.
class AboutPart extends StatelessWidget {
  const AboutPart({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Updates.I, cfg]),
        builder: (context, _) {
          final u = Updates.I;
          final up = u.available;
          final checked = u.checkedAt;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(lk.rPanel), border: Border.all(color: up != null ? lk.acc : tk.line)),
              child: Row(children: [
                VesperLogo(size: 52 * sc),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Vesper $appVersion', style: ts(size: 18, w: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(
                      u.checking
                          ? 'Checking for updates…'
                          : up != null
                              ? 'Vesper ${up.version} is out${up.published == null ? '' : ' (${up.published!.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][up.published!.month - 1]} ${up.published!.year})'}.'
                              : u.error != null
                                  ? 'Couldn\'t check for updates: ${u.error}'
                                  : checked != null
                                      ? 'Up to date · checked at ${checked.hour.toString().padLeft(2, '0')}:${checked.minute.toString().padLeft(2, '0')}'
                                      : 'Not checked yet',
                      style: ts(c: up != null ? lk.acc : (u.error != null ? tk.danger : tk.sec), w: up != null ? FontWeight.w600 : null),
                    ),
                  ]),
                ),
                const SizedBox(width: 12),
                if (up != null)
                  Btn.primary('Get ${up.version}', icon: Icons.system_update_alt, onTap: () => openUrl(up.page))
                else
                  Btn(u.checking ? 'Checking…' : 'Check now', icon: Icons.refresh, onTap: u.checking ? null : () => u.check()),
              ]),
            ),
            if (up != null && up.notes.trim().isNotEmpty) ...[
              const SizedBox(height: 14),
              Text("What's new in ${up.version}", style: ts(w: FontWeight.w700)),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: tk.ground, borderRadius: BorderRadius.circular(lk.rControl), border: Border.all(color: tk.line)),
                child: SelectableText(_firstSection(up.notes), style: ts(c: tk.sec, size: 13).copyWith(height: 1.45)),
              ),
              const SizedBox(height: 8),
              Text('The button opens the release page: download ${isPhone ? 'the .apk and open it to install over this one' : 'the .zip and replace your App folder with the one inside'}. Your library and settings stay.',
                  style: ts(c: tk.faint, size: 12)),
            ],
            const SizedBox(height: 16),
            Row(children: [
              Switch(value: cfg.checkUpdates, onChanged: (v) {
                cfg.checkUpdates = v;
                cfg.save();
              }),
              const SizedBox(width: 8),
              Expanded(child: Text('Check for a newer version when Vesper starts', style: ts())),
            ]),
            const SizedBox(height: 6),
            Text('Vesper only asks GitHub which versions exist; it never downloads or installs anything by itself.', style: ts(c: tk.faint, size: 12)),
          ]);
        },
      );

  /// The release notes of that version only (they're stacked, newest first).
  static String _firstSection(String notes) {
    final lines = notes.replaceAll('\r', '').split('\n');
    final out = <String>[];
    for (final l in lines) {
      if (out.isNotEmpty && RegExp(r'^Vesper \d+\.\d+').hasMatch(l.trim())) break;
      out.add(l);
    }
    return out.skipWhile((l) => l.trim().isEmpty || RegExp(r'^Vesper \d').hasMatch(l.trim())).join('\n').replaceAll('**', '').trim();
  }
}
