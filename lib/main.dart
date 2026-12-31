// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/window_manager.dart';

import 'core/backup.dart';
import 'core/dates.dart';
import 'core/file_info.dart';
import 'core/covers.dart';
import 'core/jobs.dart';
import 'core/log.dart';
import 'core/model.dart';
import 'core/crash_report.dart';
import 'core/net.dart';
import 'core/paths.dart';
import 'core/platform.dart';
import 'core/query.dart';
import 'core/samples.dart';
import 'core/settings.dart';
import 'core/recs.dart';
import 'core/site_import.dart';
import 'core/lookup.dart';
import 'core/store.dart';
import 'core/app_updater.dart';
import 'core/version.dart';
import 'core/sync.dart';
import 'core/sync_service.dart';
import 'core/win_screen.dart';
import 'ui/common.dart' show ToastKind, toast;
import 'ui/add_dialog.dart';
import 'ui/app.dart';
import 'ui/app_icon.dart';
import 'ui/common.dart';
import 'ui/edit_dialog.dart';
import 'ui/file_add.dart';
import 'ui/import_page.dart';
import 'ui/library_page.dart' show allTab, moveTo, showRandomPick;
import 'ui/look.dart';
import 'ui/phone.dart';
import 'ui/settings_page.dart';
import 'ui/site_import_page.dart';
import 'ui/title_panel.dart';
import 'ui/upcoming_page.dart';
import 'ui/update_ui.dart';


const _instancePort = 47661;
final GlobalKey _shotKey = GlobalKey();

Future<void> main(List<String> args) async {
  final selftest = args.contains('--selftest') || Platform.environment['VESPER_SELFTEST'] == '1';
  // "Vesper.exe --quit" asks the copy that's running to close properly (Tether
  // does this before an update), and never opens a window itself.
  final quitOther = args.contains('--quit');
  final updateTest = args.contains('--selftest-update');
  WidgetsFlutterBinding.ensureInitialized();

  // One window only: a second start brings the first one forward.
  ServerSocket? instance;
  if (!selftest && isDesktop) {
    try {
      instance = await ServerSocket.bind(InternetAddress.loopbackIPv4, _instancePort);
    } catch (_) {
      try {
        final s = await Socket.connect(InternetAddress.loopbackIPv4, _instancePort, timeout: const Duration(seconds: 2));
        s.add(utf8.encode(quitOther ? 'quit' : 'show'));
        await s.flush();
        await s.close();
      } catch (_) {}
      WinScreen.terminate(0);
    }
    if (quitOther) {
      await instance.close();
      WinScreen.terminate(0); // Nothing was running.
    }
  }

  if (Platform.isAndroid) {
    // The phone: the library and settings in the app's own storage; covers in
    // its folder on the phone's storage.
    final data = await getApplicationSupportDirectory();
    final ext = await getExternalStorageDirectory();
    AppPaths.I = AppPaths.phone(data.path, ext?.path ?? data.path);
  } else {
    AppPaths.I = AppPaths.resolve();
  }
  AppLog.I.init(AppPaths.I.logs);
  // Updates from inside the app (app-standards updates/UPDATES.md). The update
  // test in GitHub Actions pretends to be older and uses a local "GitHub".
  final env = Platform.environment;
  AppUpdater.setUp(UpdateConfig(
    appName: 'Vesper',
    repo: 'Sezekai/vesper',
    current: updateTest ? (env['VESPER_PRETEND_VERSION'] ?? '0.0.1') : appVersion,
    log: (m, {warn = false}) => warn ? AppLog.I.warn(m) : AppLog.I.info(m),
  ));
  if (args.contains('--selftest-update-done')) {
    // Started by apply-update.ps1 after the update test: report and stop.
    File(p.join(AppPaths.I.logs, 'update-selftest.txt')).writeAsStringSync('UPDATED $appVersion ${Platform.resolvedExecutable}\n');
    WinScreen.terminate(0);
  }
  if (updateTest) {
    AppUpdater.I.api = env['VESPER_UPDATE_API'] ?? '';
    await _runUpdateSelftest();
  }
  AppLog.I.info('Vesper $appVersion starting. Data: ${AppPaths.I.data} · Covers: ${AppPaths.I.cache}');
  _finishDataMove();
  FlutterError.onError = (d) {
    AppLog.I.error('Interface error', d.exception, d.stack);
    AppLog.I.writeCrash('drawing the interface', d.exception, d.stack);
  };
  ui.PlatformDispatcher.instance.onError = (e, st) {
    AppLog.I.error('Unexpected error', e, st);
    AppLog.I.writeCrash('running', e, st);
    return true;
  };

  Settings.I.load();
  Look.I.load();
  final lastVersion = Settings.I.lastVersion;
  if (!selftest && appVersion != 'dev' && lastVersion != appVersion) {
    Settings.I.lastVersion = appVersion;
    Settings.I.save();
  }

  // Safe mode after two unclean exits in a row: the background checks stay off.
  final marker = File(p.join(AppPaths.I.data, 'running.marker'));
  var unclean = 0;
  WindowsCrash? crash;
  if (marker.existsSync()) {
    unclean = (int.tryParse(marker.readAsStringSync().trim()) ?? 0) + 1;
    // The marker was written when that run started.
    crash = WindowsCrash.latest(marker.lastModifiedSync());
  }
  marker.writeAsStringSync('$unclean');
  final safeMode = unclean >= 2 && !selftest;
  if (unclean >= 1) AppLog.I.warn('Vesper didn\'t close properly last time.${crash == null ? '' : ' Windows says it stopped in ${crash.text}.'}');
  if (safeMode) {
    AppLog.I.warn('Vesper didn\'t close properly twice in a row, so automatic backups and release-date checks are off for this run. '
        'They come back next time Vesper starts after closing normally.');
  }

  Store.I = Store.open(AppPaths.I.db);
  Store.I.dailyBackup(AppPaths.I.backups);
  final purged = Store.I.purgeTrash();
  if (purged > 0) AppLog.I.info('$purged things had been in the trash for ${Store.trashDays} days and went for good.');
  if (!AppPaths.I.ensureBig()) {
    AppLog.I.warn('The covers folder ${AppPaths.I.cache} can\'t be reached. Is its drive connected? Covers show as placeholders until it is.');
  }
  // Sync with Google Drive (VESPER_SYNC_DIR: a plain folder instead, for tests).
  SyncService.I.load();
  final syncDir = Platform.environment['VESPER_SYNC_DIR'];
  if (syncDir != null && syncDir.isNotEmpty) SyncService.I.backendOverride = FolderBackend(syncDir);
  if (!selftest || SyncService.I.backendOverride != null) SyncService.I.start(Store.I);
  if (selftest) {
    addSamples(Store.I);
    final font = double.tryParse(Platform.environment['VESPER_SHOT_FONT'] ?? '');
    if (font != null) Look.I.cur.fontSize = font;
  }
  Nav.I.tab = S.all.contains(Settings.I.lastTab) || Settings.I.lastTab == allTab ? Settings.I.lastTab : S.progress;

  if (isPhone && !Platform.isAndroid) {
    // The phone app on a computer (for tests): a phone-shaped window.
    await windowManager.ensureInitialized();
    await windowManager.waitUntilReadyToShow(
        WindowOptions(size: Size(412, double.tryParse(Platform.environment['VESPER_PHONE_H'] ?? '') ?? 892), title: 'Vesper (phone)', backgroundColor: Look.I.t.ground), () async {
      await windowManager.show();
    });
  }

  if (isDesktop) {
    await windowManager.ensureInitialized();
    final ws = Settings.I.windowState;
    final shotW = double.tryParse(Platform.environment['VESPER_SHOT_WIDTH'] ?? '');
    final opts = WindowOptions(
      size: selftest ? Size(shotW ?? 1440, ((shotW ?? 1440) * 0.6).clamp(680, 1200)) : Size((ws['w'] as num?)?.toDouble() ?? 1440, (ws['h'] as num?)?.toDouble() ?? 900),
      minimumSize: const Size(1100, 680),
      center: ws['x'] == null || selftest,
      title: 'Vesper',
      titleBarStyle: TitleBarStyle.hidden,
      backgroundColor: Look.I.t.ground,
    );
    await windowManager.waitUntilReadyToShow(opts, () async {
      if (!selftest && ws['x'] != null) {
        await windowManager.setPosition(Offset((ws['x'] as num).toDouble(), (ws['y'] as num).toDouble()));
      }
      await windowManager.show();
      if (!selftest && ws['max'] == true) await windowManager.maximize();
      await windowManager.focus();
    });
    windowManager.addListener(_WindowKeeper(marker));
    await windowManager.setPreventClose(true);
  }

  quitVesper = () => windowManager.close();
  instance?.listen((s) {
    final said = <int>[];
    s.listen(said.addAll, onDone: () async {
      if (utf8.decode(said, allowMalformed: true).trim() == 'quit') {
        AppLog.I.info('Asked to close by another program (Vesper.exe --quit).');
        quitVesper?.call();
        return;
      }
      if (await windowManager.isMinimized()) await windowManager.restore();
      await windowManager.show();
      await windowManager.focus();
    });
  });

  watchPointer();
  runApp(RepaintBoundary(key: _shotKey, child: ExcludeSemantics(child: isPhone ? const PhoneApp() : const VesperApp())));

  WidgetsBinding.instance.addPostFrameCallback((_) async {
    if (selftest) {
      await (isPhone ? _runPhoneSelftest() : _runSelftest());
      return;
    }
    if (!isPhone) AppIcon.I.start();
    if (graphicsCard() case final card?) AppLog.I.info('Drawing with: $card');
    if (crash?.driver case final d?) {
      Timer(const Duration(seconds: 3), () => toast('Vesper closed last time because the $d graphics driver failed. If it keeps happening, update that driver.', ToastKind.info));
    }
    watchForUpdates();
    afterUpdate(lastVersion: lastVersion);
    if (!safeMode) {
      // Release dates once a day; a backup when one is due.
      Timer(const Duration(seconds: 20), () {
        if (DateTime.now().millisecondsSinceEpoch - Settings.I.lastRefresh > 20 * 3600 * 1000) refreshUpcoming(quiet: true);
        autoBackupIfDue();
      });
      Timer.periodic(const Duration(hours: 6), (_) {
        autoBackupIfDue();
        Store.I.purgeTrash();
      });
    }
    Timer.periodic(const Duration(minutes: 30), (_) => Store.I.dailyBackup(AppPaths.I.backups));
    Timer.periodic(const Duration(seconds: 60), (_) {
      final j = Jobs.I.current;
      AppLog.I.fileOnly('Heartbeat · memory ${ProcessInfo.currentRss ~/ (1024 * 1024)} MB${j == null ? ' · idle' : ' · ${j.name}'} · ${Nav.I.screenName}');
    });
  });
}

class _WindowKeeper with WindowListener {
  _WindowKeeper(this.marker);
  final File marker;
  Timer? _save;

  void _remember() {
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 600), () async {
      final max = await windowManager.isMaximized();
      final ws = Settings.I.windowState;
      ws['max'] = max;
      if (!max && !await windowManager.isFullScreen()) {
        final b = await windowManager.getBounds();
        ws['x'] = b.left;
        ws['y'] = b.top;
        ws['w'] = b.width;
        ws['h'] = b.height;
      }
      Settings.I.save();
    });
  }

  @override
  void onWindowResized() => _remember();
  @override
  void onWindowMoved() => _remember();
  @override
  void onWindowMaximize() => _remember();
  @override
  void onWindowUnmaximize() => _remember();

  bool _closing = false;

  @override
  void onWindowClose() async {
    if (_closing) return;
    _closing = true;
    try {
      await windowManager.hide();
    } catch (_) {}
    Jobs.I.stop();
    // "When I quit": the downloaded update goes in once this copy has closed.
    if (installOnQuit && AppUpdater.I.ready) await AppUpdater.I.install(restart: false);
    try {
      Store.I.close();
    } catch (_) {}
    try {
      marker.deleteSync();
    } catch (_) {}
    AppLog.I.info('Closed');
    await AppLog.I.flush();
    WinScreen.terminate(0);
  }
}

/// After "Move…" of the data folder: the new place is in use, so the old copy goes.
void _finishDataMove() {
  try {
    final base = Platform.environment['LOCALAPPDATA'];
    if (base == null) return;
    final pointer = File(AppPaths.pointerFileFor(p.join(base, 'Vesper')));
    if (!pointer.existsSync()) return;
    final m = jsonDecode(pointer.readAsStringSync()) as Map;
    final old = m['old'] as String?;
    if (old == null || old == AppPaths.I.data) return;
    if (!File(p.join(AppPaths.I.data, 'vesper.db')).existsSync()) return;
    for (final name in ['vesper.db', 'vesper.db-wal', 'vesper.db-shm', 'settings.json', 'appearance.json', 'cache_location.json']) {
      final f = File(p.join(old, name));
      if (f.existsSync()) f.deleteSync();
    }
    for (final d in ['logs', 'backups', 'fonts', 'browser']) {
      final dir = Directory(p.join(old, d));
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
    m.remove('old');
    pointer.writeAsStringSync(jsonEncode(m));
    AppLog.I.info('Finished moving the data folder to ${AppPaths.I.data}');
  } catch (e) {
    AppLog.I.warn('Couldn\'t tidy up after moving the data folder: $e');
  }
}

// ---------------- self-test (CI) ----------------

/// The end-to-end update test: pretends to be an old version, finds the "new"
/// release on a local server, downloads, checks and installs it, and restarts
/// into it. tools/updates/test-update.ps1 then checks the App folder.
Future<void> _runUpdateSelftest() async {
  final u = AppUpdater.I;
  Future<Never> stop(int code, String m) async {
    AppLog.I.info('Update test: $m');
    await AppLog.I.flush();
    WinScreen.terminate(code);
  }

  AppLog.I.info('Update test: this copy pretends to be ${u.cfg.current}; asking ${u.api}');
  await u.check();
  if (!u.available) await stop(2, 'FAILED: no newer version found (${u.checkError ?? u.latest?.version})');
  if (!await u.download()) await stop(3, 'FAILED: ${u.error}');
  if (!await u.install(restart: true, restartArgs: '--selftest-update-done')) await stop(4, 'FAILED: ${u.error}');
  await stop(0, 'downloaded ${u.received} bytes in ${u.elapsed.inMilliseconds} ms; installing');
}

const _pretendNotes = 'Vesper 9.9.9\n\n- **Something new.**\n- And another thing.\n\nVesper 1.0.0\n\n- Old.';
Release _pretendUpdate(String ending) => Release(
    version: '9.9.9', page: 'https://github.com/Sezekai/vesper/releases', notes: _pretendNotes, asset: 'Vesper-v9.9.9$ending', size: 46 * 1048576, published: DateTime(2026, 12, 20));

Future<void> _screenshot(String name) async {
  await Future<void>.delayed(const Duration(milliseconds: 600));
  await WidgetsBinding.instance.endOfFrame;
  try {
    final b = _shotKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (b == null) return;
    final img = await b.toImage(pixelRatio: 1);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return;
    final suffix = Platform.environment['VESPER_SHOT_WIDTH'] ?? '';
    File(p.join(AppPaths.I.logs, 'selftest-$name${suffix.isEmpty ? '' : '-$suffix'}.png')).writeAsBytesSync(data.buffer.asUint8List());
  } catch (e) {
    AppLog.I.warn('Screenshot $name failed: $e');
  }
}

Future<void> _runSelftest() async {
  var ok = true;
  final out = StringBuffer();
  void check(bool c, String what) {
    out.writeln('${c ? 'OK  ' : 'FAIL'} $what');
    if (!c) ok = false;
  }

  final s = Store.I;
  final nav = Nav.I;
  try {
    check(s.titles.length >= 18, 'sample titles made (${s.titles.length})');
    final fr = s.titles.firstWhere((t) => t.name.startsWith('Frieren'));
    check(fr.start != null && fr.progress == 17, 'progress and start date recorded');
    s.setStatus(fr, S.completed);
    check(s.title(fr.id)!.end == Day.today() && s.title(fr.id)!.progress == 28, 'finishing sets the end date and the progress');
    s.undo();
    check(s.title(fr.id)!.status == S.progress, 'undo puts it back');
    final short = ViewSpec(media: TriSet({'movie'}), minutes: Range(null, 100)).apply(s.titles);
    check(short.length == 1 && short.first.name == 'Paprika', 'filters combine (${short.map((t) => t.name).join(', ')})');
    check(upcomingFor(s).isNotEmpty, 'upcoming finds the next episode and future releases');
    check(s.historyCount() > 20, 'history recorded (${s.historyCount()} changes)');

    // Backup round trip.
    final job = Job('test', (_) async => null);
    final path = p.join(AppPaths.I.root, 'selftest-backup.vesper.zip');
    final outFile = await exportBackup(s, path, job);
    check(File(outFile).existsSync(), 'a backup can be made');
    final again = await importBackup(s, outFile, job);
    check(again.startsWith('0 new'), 'restoring the same backup adds nothing ($again)');

    // Every screen, with screenshots.
    nav.openTab(allTab);
    await _screenshot('all');
    // Dragging into another status and category, at a place: Arrival goes before Dune in In Progress / Now.
    final arrival = s.titles.firstWhere((t) => t.name == 'Arrival');
    final duneT = s.titles.firstWhere((t) => t.name == 'Dune');
    final now = s.categoriesOf(S.progress).first;
    final shownNow = ViewSpec().apply(s.inTab(S.progress).where((t) => s.categoryIdOf(t) == now.id));
    moveTo(arrival.id, S.progress, now.id, duneT, shownNow, custom: true);
    final after = ViewSpec().apply(s.inTab(S.progress).where((t) => s.categoryIdOf(t) == now.id)).map((t) => t.name).toList();
    check(after.indexOf('Arrival') == after.indexOf('Dune') - 1 && s.title(arrival.id)!.start != null, 'dragging moves a title to another status and category, just before the one dropped on (${after.join(', ')})');
    s.undo();
    nav.openTab(S.progress);
    await _screenshot('library');
    nav.openTitle(fr.id);
    await _screenshot('title-popup');
    nav.openTitle(fr.id, wide: true);
    await _screenshot('title-wide');
    nav.openTitle(fr.id);
    await _screenshot('title-popup');
    final coverCtx = TitlePanel.coverKey.currentContext;
    if (coverCtx != null) {
      unawaited(changeCover(coverCtx, fr));
      await _screenshot('cover-menu');
      navKey.currentState?.pop();
      unawaited(pickDate(coverCtx, Day.today(), 'Started'));
      await _screenshot('date-picker');
      navKey.currentState?.pop();
    }

    // A light novel split into volumes: a series page, and each volume's page.
    final sw = s.titles.firstWhere((t) => t.name == 'Spice and Wolf');
    s.update(sw, {'volumes': 4, 'altNames': ['Ookami to Koushinryou', '狼と香辛料']});
    final swSeries = s.batch(() {
      final sid = s.startSeries(s.title(sw.id)!);
      s.addParts(sid, 2, 4);
      return sid;
    });
    final vols = s.partsOf(swSeries);
    s.setStatus(vols[0], S.completed);
    s.update(s.title(vols[0].id)!, {'rating': 9});
    s.setStatus(vols[1], S.progress);
    check(vols.length == 4 && vols[3].name == 'Spice and Wolf Vol. 4' && s.series(swSeries)!.name == 'Spice and Wolf', 'a light novel splits into a series with 4 volumes');
    nav.openTitle(swSeries, wide: true);
    await _screenshot('series');
    nav.openTitle(vols[1].id, wide: true);
    await _screenshot('volume');
    nav.closeTitle();
    nav.openTab(S.planned);
    await _screenshot('planned');
    Settings.I.display = 'list';
    Settings.I.changed();
    await _screenshot('planned-list');
    Settings.I.display = 'compact';
    Settings.I.changed();
    nav.openTab(S.completed);
    await _screenshot('completed-compact');
    Settings.I.display = 'grid';
    Settings.I.changed();
    nav.go(PageId.lists);
    await _screenshot('lists');
    nav.openList(s.lists.firstWhere((l) => l.ranked).id);
    await _screenshot('list-ranked');
    nav.go(PageId.upcoming);
    await _screenshot('upcoming');
    Settings.I.upcomingMode = 'month';
    Settings.I.changed();
    await _screenshot('upcoming-month');
    Settings.I.upcomingMode = 'list';
    nav.go(PageId.tracking);
    await _screenshot('tracking');
    final tracked = s.titles.where((t) => t.start != null || t.end != null).length;
    check(tracked > 0, 'tracking lists titles with a start or finish date ($tracked)');
    nav.go(PageId.recs);
    await _screenshot('recs-local');
    final before = Recs.I.build(s).length;
    // The sample titles aren't looked up: give one its AniList entry so the sources have something to go on.
    s.update(s.title(fr.id)!, {'source': 'anilist', 'sourceId': '154587', 'rating': 10, 'creators': ['Kanehito Yamada'], 'studios': ['MADHOUSE']});
    Recs.I.refresh(s);
    for (var n = 0; n < 240 && Recs.I.running; n++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    final recsAfter = Recs.I.build(s);
    check(recsAfter.length > before, 'recommendations find more from the sources ($before → ${recsAfter.length})');
    check(recsAfter.every((r) => r.local == null || s.title(r.local)!.status == S.planned || s.title(r.local)!.status == S.hold), 'recommendations never suggest what you\'ve finished or are on');
    await _screenshot('recs');
    nav.go(PageId.history);
    await _screenshot('history');
    final gone = s.titles.firstWhere((t) => t.name == 'Saga');
    s.delete(gone);
    nav.go(PageId.trash);
    await _screenshot('trash');
    s.restore(s.title(gone.id)!);
    check(AppUpdater.newer('1.10.0', '1.9.2') && !AppUpdater.newer('1.4.1', '1.4.1') && !AppUpdater.newer('1.4.0', '1.4.1'), 'versions compare correctly');
    final up = AppUpdater.I;
    await up.check();
    out.writeln('NOTE drawing with: ${graphicsCard() ?? 'not known'}');
    out.writeln('NOTE update check against GitHub: ${up.checkError ?? 'newest is ${up.latest?.version}'}');
    up.latest = _pretendUpdate('-windows.zip');
    nav.changed();
    for (final part in ['stats', 'sync', 'library', 'lookup', 'data', 'storage', 'look', 'about']) {
      nav.openSettings(part);
      await _screenshot('settings-$part');
    }
    // An update: asked about, then part-way through its download.
    final uctx = navKey.currentContext;
    if (uctx != null && uctx.mounted) {
      unawaited(showDialog<void>(context: uctx, builder: (_) => UpdateAsk(_pretendUpdate('-windows.zip'))));
      await _screenshot('update-ask');
      navKey.currentState?.pop();
    }
    up.showForScreenshot(_pretendUpdate('-windows.zip'), done: 18 * 1048576);
    await _screenshot('update-downloading');
    up.resetForScreenshot();
    nav.openTab(S.progress);
    final ctx = navKey.currentContext;
    if (ctx != null && ctx.mounted) {
      unawaited(showAddDialog(ctx, status: S.planned));
      await _screenshot('add');
      navKey.currentState?.pop();

      // Adding from files: an EPUB, a PDF and an image, each opened to check.
      final files = await _sampleFiles();
      final pdf = await readTitleFile(files[1], pdfCover: pdfFirstPage);
      check(pdf.coverBytes != null && pdf.coverBytes!.length > 1000, 'a PDF\'s first page becomes its cover (${pdf.coverBytes?.length ?? 0} bytes)');
      check(pdf.fields['name'] == 'A Sample Book' && (pdf.fields['creators'] as List?)?.first == 'Ada Writer', 'a PDF\'s title and author are read (${pdf.fields})');
      unawaited(addFromFiles(ctx, files, status: S.planned));
      await _screenshot('file-epub');
      navKey.currentState?.pop('skip');
      await _screenshot('file-pdf');
      navKey.currentState?.pop('skip');
      await _screenshot('file-image');
      final n0 = s.titles.length;
      await EditDialog.addOpenDraft?.call();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final got = s.titles.where((t) => t.name == 'Mushishi').firstOrNull;
      check(s.titles.length == n0 + 1 && got != null && got.release == '2005' && got.status == S.planned && (got.customCover ?? '').startsWith('file:'),
          'a title read from an image is added with its cover kept (${got?.f})');
      if (got != null) {
        s.delete(got);
        s.purgeTrash(all: true);
      }
      // A .txt log of what you've watched: matched, then every row's tab, dates and rating to check.
      final logFile = File(p.join(AppPaths.I.cache, 'selftest-files', 'Media Consumed.txt'))
        ..writeAsStringSync('Media Consumed\n'
            '• [W] Re:Monster. S:25/04/25. F:28/04/25. 8/10\n'
            '• [W] I Parry Everything. S:10/05/25. F:11/05/25. 8/10\n'
            '• [W] Tales of Wedding Rings.  S:14/08/25. F:07/09/25. 6/10\n'
            '• [W] Fate/Grand Order: First Order. F:23/09/25. 8/10\n'
            '• [W] The 100 Girlfriends Who Really, Really, Really, Really, Really Love You Season 2. S:29/09/25. F:06/10/25. 9/10\n'
            '• [W] Frieren. S:14/10/25.\n');
      unawaited(addFromFiles(ctx, [logFile.path]));
      for (var k = 0; k < 120 && (Jobs.I.current != null || Jobs.I.queue.isNotEmpty || !Jobs.I.lastResult.startsWith('Matched')); k++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      await _screenshot('log-review');
      out.writeln('NOTE log import: ${Jobs.I.lastResult}');
      if (Jobs.I.lastResult.contains('Matched')) {
        addOpenReview?.call();
        for (var k = 0; k < 120 && (Jobs.I.current != null || !Jobs.I.lastResult.contains('dates and ratings')); k++) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
        final tw = s.titles.where((t) => t.name.contains('Wedding Rings')).firstOrNull;
        check(tw != null && tw.status == S.completed && tw.start.toString() == '2025-08-14' && tw.end.toString() == '2025-09-07' && tw.rating == 6,
            'a log line is added to Completed with its dates and rating (${tw?.f})');
        final fz = s.titles.where((t) => t.name.startsWith('Frieren')).toList();
        check(fz.any((t) => t.status == S.progress), 'a log line with only a start goes to In Progress');
      } else {
        navKey.currentState?.pop();
      }
      unawaited(showImport(ctx));
      await _screenshot('import');
      navKey.currentState?.pop();

      // Bringing everything over from a site: a new title, more info for one you
      // have, one not found; then the same import again skips them all.
      Future<void> waitFor(String word) async {
        for (var k = 0; k < 160 && (Jobs.I.current != null || Jobs.I.queue.isNotEmpty || !Jobs.I.lastResult.contains(word)); k++) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }

      try {
        final (found, _) = await Lookup.I.search('Mushishi', media: 'anime');
        SiteEntry make(String key, String name, {Found? f, String? status, int? rating, String? end}) {
          final e = SiteEntry(site: 'letterboxd', key: key, name: name, media: f?.media ?? 'movie', found: f, status: status, rating: rating);
          if (end != null) e.dates.add(DateChoice('your Letterboxd diary', end: end, rank: 1));
          if (end != null) e.dates.add(DateChoice('your IMDb check-in', end: '2024-01-02', rank: 4));
          e.start = end;
          e.end = end;
          return e;
        }

        final batch = SiteBatch('letterboxd', [
          if (found.isNotEmpty) make('mushi', 'Mushishi', f: found.first, status: S.completed, rating: 9, end: '2024-03-01'),
          make('arrival', 'Arrival', status: S.completed, rating: 8, end: '2023-05-06'),
          make('zz', 'Qwxzv Nonexistent Film Title', status: S.completed),
        ]);
        startSiteImport(batch);
        await waitFor('Matched');
        await _screenshot('site-review');
        final n0 = s.titles.length;
        applyOpenSiteReview?.call();
        await waitFor('Imported from');
        final arrival = s.titles.firstWhere((t) => t.name == 'Arrival');
        check(arrival.rating == 8 && arrival.end.toString() == '2023-05-06', 'an import adds the missing rating and date to a title you have (${arrival.f})');
        if (found.isNotEmpty) {
          final mu = s.titles.where((t) => t.source == found.first.source && t.sourceId == found.first.sourceId).firstOrNull;
          check(s.titles.length == n0 + 1 && mu != null && mu.rating == 9 && mu.start.toString() == '2024-03-01' && mu.end.toString() == '2024-03-01',
              'an import adds a new title with one date as both start and finish (${mu?.f})');
        }
        check(s.importMemo().length == batch.entries.length, 'every entry is remembered (${s.importMemo().length})');
        startSiteImport(batch);
        await Future<void>.delayed(const Duration(milliseconds: 400));
        check(Jobs.I.current == null && Jobs.I.queue.isEmpty, 'importing the same again skips everything');
        // Seasons whose dates are only offered: filled in one go, planned ones left alone.
        final seasons = [
          for (final (n, status) in [(1, S.completed), (2, S.completed), (3, S.progress), (4, S.planned)])
            SiteEntry(site: 'serializd', key: 'demo:$n', name: 'Lanterns', media: 'tv', season: n, status: status, rating: n == 1 ? 8 : null, found: Found(source: 'tmdb', sourceId: 'tv:0:s$n', name: 'Lanterns — Season $n', media: 'tv', release: '2020'))
              ..showRating = 9
              ..showFavourite = true
              ..dates.addAll([
                const DateChoice('the day you rated it', end: '2025-02-03', rank: 21, auto: false),
                const DateChoice('the day it was added to Watched', end: '2025-02-01', rank: 23, auto: false),
              ]),
        ];
        startSiteImport(SiteBatch('serializd', seasons));
        await waitFor('from Serializd');
        await _screenshot('site-dates');
        fillOpenSiteReview?.call('the day it was added to Watched');
        await _screenshot('site-dates-filled');
        applyOpenSiteReview?.call();
        await waitFor('Imported from Serializd');
        String dates(int n) => s.titles.where((t) => t.sourceId == 'tv:0:s$n').map((t) => '${t.start}/${t.end}').join();
        check(dates(1) == '2025-02-01/2025-02-01' && dates(3) == '2025-02-01/null' && dates(4) == 'null/null', 'offered dates fill empty ones, and only when asked (${dates(1)}, ${dates(3)}, ${dates(4)})');
        final show = s.allSeries.where((x) => x.sourceId == 'tv:0').toList();
        check(show.length == 1 && show.first.rating == 9 && show.first.favourite && s.partsOf(show.first.id).length == 4 && s.partsOf(show.first.id).first.rating == 8, 'a show gets one page with its seasons and its own rating (${show.map((x) => x.rating)})');
        nav.openTitle(show.first.id, wide: true);
        await _screenshot('show-page');
        nav.openSettings('data');
        await _screenshot('settings-imports');
        nav.go(PageId.library);

        // Goodreads: two books of a series, one neither site has, and one you
        // have. The book sites are played by a stand-in, so it's the same every time.
        final csv = File(p.join(Directory.systemTemp.path, 'vesper-goodreads-test.csv'))
          ..writeAsStringSync('Book Id,Title,Author,ISBN,ISBN13,My Rating,Publisher,Number of Pages,Year Published,Original Publication Year,Date Read,Date Added,Bookshelves,Exclusive Shelf,My Review,Read Count\n'
              '1,"The Final Empire (Mistborn, #1)",Brandon Sanderson,"=""0765311785""","=""9780765311788""",5,DAW Books,662,2007,2007,2024/03/05,2023/12/01,"favourites, fantasy",read,Loved it<br/>twice,2\n'
              '2,"The Well of Ascension (Mistborn, #2)",Brandon Sanderson,"=""""","=""""",4,DAW Books,994,2011,2011,,2024/03/06,fantasy,read,,1\n'
              '3,Zine Nobody Catalogued,Some Friend,"=""""","=""""",0,,40,2020,,,2024/04/01,to-read,to-read,,0\n'
              '4,Dune,Frank Herbert,"=""""","=""""",5,Ace,617,1990,1965,2022/01/09,2021/01/01,,read,,1\n');
        final fake0 = Net.I.fake;
        Net.I.fake = (method, uri, body) async {
          if (uri.host == 'www.googleapis.com') return {'items': <Object>[]};
          if (uri.host != 'openlibrary.org') return fake0?.call(method, uri, body);
          final said = '${uri.queryParameters}';
          Map book(String key, String name, int year) => {'key': '/works/$key', 'title': name, 'author_name': ['Brandon Sanderson'], 'first_publish_year': year, 'number_of_pages_median': 700, 'subject': ['Fantasy']};
          if (said.contains('9780765311788')) return {'docs': [book('OLT1W', 'L\'empire ultime', 2007)]};
          if (said.contains('Well of Ascension')) return {'docs': [book('OLT2W', "The Well of Ascension", 2011)]};
          if (uri.path == '/search.json') return {'docs': <Object>[]};
          return {'description': 'From the stand-in.'};
        };
        try {
          startSiteImport(await readSiteFiles('goodreads', [csv.path]));
          await waitFor('from Goodreads');
          await _screenshot('goodreads-review');
          applyOpenSiteReview?.call();
          await waitFor('Imported from Goodreads');
        } finally {
          Net.I.fake = fake0;
          csv.deleteSync();
        }
        Title? bk(String n) => s.titles.where((t) => t.name == n && t.media == 'book').firstOrNull;
        final w1 = bk('The Final Empire'), w2 = bk("The Well of Ascension"), zine = bk('Zine Nobody Catalogued');
        check(w1 != null && w1.rating == 10 && w1.end.toString() == '2024-03-05' && w1.total == 662 && w1.runs.length == 1 && w1.favourite && s.notesOf(w1.id).single.text == 'Loved it\ntwice',
            'Goodreads: a book found by ISBN keeps its own name, date, pages, reread, favourite and review (${w1?.f})');
        check(w2 != null && w2.status == S.completed && w2.end == null && w2.start == null, 'Goodreads: a book with no date read has no dates (${w2?.start}, ${w2?.end})');
        final kk = w1 == null ? null : s.seriesOf(w1);
        check(kk?.name == 'Mistborn' && s.partsOf(kk!.id).map((t) => t.seriesNo).join(',') == '1,2', 'Goodreads: books of a series share a series page (${kk?.name})');
        check(zine != null && zine.status == S.planned && zine.creators.join() == 'Some Friend', 'Goodreads: a book neither site has is added from the file');
        check(s.titles.where((t) => t.name == 'Dune' && t.media == 'book').length == 1, 'Goodreads: a book you have isn\'t added twice');
      } catch (e) {
        out.writeln('NOTE site import test: $e');
      }
      unawaited(showBulkAdd(ctx));
      await _screenshot('bulk-add');
      navKey.currentState?.pop();
      unawaited(showRandomPick(ctx, s.inTab(S.planned).toList()));
      await _screenshot('random');
      navKey.currentState?.pop();
    }
    nav.toggle('keys');
    await _screenshot('keys');
    nav.toggle('keys');
    check(Covers.I.cachedPath('') == null, 'covers: an empty cover has no file');
    check(AppLog.I.errorCount == 0, 'no errors while drawing every screen (${AppLog.I.errorCount})');
  } catch (e, stack) {
    check(false, 'self-test crashed: $e');
    AppLog.I.error('Self-test crashed', e, stack);
  }
  final report = '${ok ? 'SELFTEST PASSED' : 'SELFTEST FAILED'}\n$out\n--- log ---\n${AppLog.I.lines.join('\n')}';
  File(p.join(AppPaths.I.logs, 'selftest.txt')).writeAsStringSync(report);
  await AppLog.I.flush();
  try {
    Store.I.close();
  } catch (_) {}
  WinScreen.terminate(ok ? 0 : 1);
}

/// The phone app's self-test: every screen at phone size, and a sync through a folder.
Future<void> _runPhoneSelftest() async {
  var ok = true;
  final out = StringBuffer();
  void check(bool c, String what) {
    out.writeln('${c ? 'OK  ' : 'FAIL'} $what');
    if (!c) ok = false;
  }

  final s = Store.I;
  final nav = Nav.I;
  try {
    check(s.titles.length >= 18, 'sample titles made (${s.titles.length})');
    final fr = s.titles.firstWhere((t) => t.name.startsWith('Frieren'));
    nav.openTab(allTab);
    await _screenshot('phone-all');
    nav.openTab(S.progress);
    await _screenshot('phone-library');
    nav.openTab(S.planned);
    Settings.I.display = 'compact';
    Settings.I.changed();
    await _screenshot('phone-planned-compact');
    Settings.I.display = 'list';
    Settings.I.changed();
    await _screenshot('phone-planned-list');
    Settings.I.display = 'grid';
    Settings.I.changed();
    nav.openTitle(fr.id);
    await _screenshot('phone-title');
    final sw = s.titles.firstWhere((t) => t.name == 'Spice and Wolf');
    final swS = s.batch(() {
      final sid = s.startSeries(sw);
      s.addParts(sid, 2, 3);
      return sid;
    });
    nav.openTitle(swS);
    await _screenshot('phone-series');
    nav.openTitle(s.partsOf(swS)[1].id);
    await _screenshot('phone-volume');
    nav.closeTitle();
    nav.go(PageId.lists);
    nav.list = null;
    nav.changed();
    await _screenshot('phone-lists');
    nav.openList(s.lists.firstWhere((l) => l.ranked).id);
    await _screenshot('phone-list');
    nav.go(PageId.upcoming);
    await _screenshot('phone-upcoming');
    nav.go(PageId.tracking);
    await _screenshot('phone-tracking');
    nav.go(PageId.recs);
    await _screenshot('phone-recs');
    nav.go(PageId.history);
    await _screenshot('phone-history');
    nav.go(PageId.settings);
    nav.settingsPart = '';
    nav.changed();
    AppUpdater.I.latest = _pretendUpdate('-android.apk');
    nav.changed();
    await _screenshot('phone-settings');
    for (final part in ['sync', 'stats', 'library', 'lookup', 'data', 'look', 'about']) {
      nav.openSettings(part);
      await _screenshot('phone-settings-$part');
    }
    AppUpdater.I.showForScreenshot(_pretendUpdate('-android.apk'), done: 18 * 1048576);
    await _screenshot('phone-update-downloading');
    AppUpdater.I.resetForScreenshot();
    nav.go(PageId.library);
    final ctx = navKey.currentContext;
    if (ctx != null && ctx.mounted) {
      unawaited(showAddDialog(ctx, status: S.planned));
      await _screenshot('phone-add');
      navKey.currentState?.pop();
      final files = await _sampleFiles();
      unawaited(addFromFiles(ctx, [files.first]));
      await _screenshot('phone-file');
      navKey.currentState?.pop();
      final logFile = File(p.join(AppPaths.I.cache, 'selftest-files', 'log.txt'))
        ..writeAsStringSync('• [W] Re:Monster. S:25/04/25. F:28/04/25. 8/10\n• [W] Frieren. S:14/10/25.\n• [W] Tales of Wedding Rings. F:07/09/25. 6/10\n');
      unawaited(addFromFiles(ctx, [logFile.path]));
      await _screenshot('phone-matching');
      for (var k = 0; k < 120 && (Jobs.I.current != null || !Jobs.I.lastResult.startsWith('Matched')); k++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      await _screenshot('phone-log-review');
      navKey.currentState?.pop();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }

    // Sync to a folder (VESPER_SYNC_DIR, as in CI): everything goes up.
    final sv = SyncService.I;
    if (sv.backendOverride != null) {
      await sv.syncNow();
      check(sv.prefs.lastError == null && SyncEngine(s).unsent == 0, 'sync sends every change (${sv.prefs.lastResult}${sv.prefs.lastError ?? ''})');
    }
    check(AppLog.I.errorCount == 0, 'no errors while drawing every phone screen (${AppLog.I.errorCount})');
  } catch (e, stack) {
    check(false, 'phone self-test crashed: $e');
    AppLog.I.error('Phone self-test crashed', e, stack);
  }
  final report = '${ok ? 'SELFTEST PASSED' : 'SELFTEST FAILED'}\n$out\n--- log ---\n${AppLog.I.lines.join('\n')}';
  File(p.join(AppPaths.I.logs, 'selftest.txt')).writeAsStringSync(report);
  await AppLog.I.flush();
  try {
    Store.I.close();
  } catch (_) {}
  WinScreen.terminate(ok ? 0 : 1);
}


/// Files to add titles from, for the self-test.
Future<List<String>> _sampleFiles() async {
  final dir = Directory(p.join(AppPaths.I.cache, 'selftest-files'))..createSync(recursive: true);
  final icon = (await rootBundle.load('assets/icon.png')).buffer.asUint8List();
  final a = Archive();
  void add(String n, List<int> b) => a.addFile(ArchiveFile(n, b.length, b));
  add('mimetype', utf8.encode('application/epub+zip'));
  add('META-INF/container.xml', utf8.encode('<?xml version="1.0"?><container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf"/></rootfiles></container>'));
  add('OEBPS/content.opf', utf8.encode('<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/">'
      '<dc:title>The Left Hand of Darkness</dc:title><dc:creator>Le Guin, Ursula K.</dc:creator><dc:date>1969-03-01</dc:date><dc:publisher>Ace Books</dc:publisher>'
      '<dc:subject>Science Fiction</dc:subject><dc:description>&lt;p&gt;An envoy visits a world where people have no fixed sex.&lt;/p&gt;</dc:description></metadata>'
      '<manifest><item id="c" href="cover.png" media-type="image/png" properties="cover-image"/></manifest></package>'));
  add('OEBPS/cover.png', icon);
  final epub = p.join(dir.path, 'left-hand.epub');
  File(epub).writeAsBytesSync(ZipEncoder().encode(a));

  // A one-page PDF with a coloured block and some text.
  const content = '0.2 0.5 0.4 rg 40 300 220 400 re f BT /F1 28 Tf 60 620 Td (A Sample Book) Tj ET';
  final pdf = p.join(dir.path, 'sample.pdf');
  File(pdf).writeAsStringSync('%PDF-1.4\n'
      '1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n'
      '2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj\n'
      '3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 300 750] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >> endobj\n'
      '4 0 obj << /Length ${content.length} >> stream\n$content\nendstream endobj\n'
      '5 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj\n'
      '6 0 obj << /Title (A Sample Book) /Author (Ada Writer) >> endobj\n'
      'trailer << /Root 1 0 R /Info 6 0 R >>\n%%EOF\n');

  final img = p.join(dir.path, '[Group] Mushishi (2005) [1080p].png');
  File(img).writeAsBytesSync(icon);
  return [epub, pdf, img];
}
