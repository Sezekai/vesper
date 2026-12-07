import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import 'csvx.dart';
import 'jobs.dart';
import 'model.dart';
import 'paths.dart';
import 'store.dart';

const backupVersion = 1;

/// A full Vesper backup: every change ever made (so the history comes too),
/// your settings and every cover you picked yourself. Importing one merges it: nothing is duplicated.
Future<String> exportBackup(Store store, String path, Job job) async {
  final tmpDir = await Directory.systemTemp.createTemp('vesper-export');
  try {
    job.progress(0, total: 1000, detail: 'Writing the change history');
    final total = store.historyCount();
    final opsFile = File(p.join(tmpDir.path, 'ops.jsonl'));
    final sink = opsFile.openWrite();
    var n = 0;
    for (final op in store.allOps()) {
      sink.writeln(jsonEncode(op.toJson()));
      n++;
      if (n % 2000 == 0) {
        job.progress((400 * n / (total == 0 ? 1 : total)).round(), total: 1000, detail: 'Writing the change history: $n of $total');
        await Future<void>.delayed(Duration.zero);
        if (!await job.checkpoint()) break;
      }
    }
    await sink.close();
    final manifest = {
      'app': 'Vesper',
      'version': backupVersion,
      'exported': DateTime.now().toIso8601String(),
      'device': store.device,
      'changes': n,
      'titles': store.titles.length,
      'lists': store.lists.length,
    };
    File(p.join(tmpDir.path, 'vesper-backup.json')).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(manifest));

    // Your own covers, and the settings (without the lookup keys? they're kept: it's your own backup).
    final files = <(File, String)>[];
    final root = Directory(AppPaths.I.myCovers);
    if (root.existsSync()) {
      for (final f in root.listSync(recursive: true).whereType<File>()) {
        if (f.path.endsWith('.part')) continue;
        files.add((f, p.relative(f.path, from: root.path)));
      }
    }
    final totalBytes = files.fold<int>(0, (s, f) => s + f.$1.lengthSync());
    final enc = ZipFileEncoder();
    final part = '$path.part';
    enc.create(part);
    await enc.addFile(File(p.join(tmpDir.path, 'vesper-backup.json')), 'vesper-backup.json');
    await enc.addFile(opsFile, 'ops.jsonl');
    final settings = File(AppPaths.I.settingsFile);
    if (settings.existsSync()) await enc.addFile(settings, 'settings.json');
    var done = 0;
    for (var i = 0; i < files.length; i++) {
      if (!await job.checkpoint()) break;
      final (f, rel) = files[i];
      job.progress(400 + (590 * (totalBytes == 0 ? i / files.length : done / totalBytes)).round(),
          total: 1000, detail: 'Cover ${i + 1} of ${files.length} · ${humanSize(done)} of ${humanSize(totalBytes)}');
      await enc.addFile(f, 'covers/${rel.replaceAll('\\', '/')}');
      done += f.lengthSync();
    }
    await enc.close();
    final dest = uniquePath(path);
    await File(part).rename(dest);
    return dest;
  } finally {
    try {
      tmpDir.deleteSync(recursive: true);
    } catch (_) {}
  }
}

/// Merges a backup into this Vesper (a new PC or phone: everything comes
/// back; the same backup twice adds nothing). Returns a summary.
Future<String> importBackup(Store store, String path, Job job, {bool settings = false}) async {
  job.progress(0, total: 1000, detail: 'Opening ${p.basename(path)}');
  final input = InputFileStream(path);
  final zip = ZipDecoder().decodeStream(input);
  try {
    final manifest = zip.findFile('vesper-backup.json');
    final ops = zip.findFile('ops.jsonl');
    if (manifest == null || ops == null) throw Exception('That file isn\'t a Vesper backup.');
    final lines = const LineSplitter().convert(utf8.decode(ops.content));
    var added = 0;
    for (var start = 0; start < lines.length; start += 1000) {
      if (!await job.checkpoint()) break;
      job.progress((700 * start / (lines.isEmpty ? 1 : lines.length)).round(), total: 1000,
          detail: 'Merging changes: $start of ${lines.length}');
      store.batch(() {
        for (final l in lines.skip(start).take(1000)) {
          if (l.trim().isEmpty) continue;
          if (store.apply(Op.fromJson(jsonDecode(l) as Map), notify: false)) added++;
        }
      }, undoable: false);
      await Future<void>.delayed(Duration.zero);
    }
    final atts = zip.files.where((f) => f.isFile && f.name.startsWith('covers/')).toList();
    var copied = 0;
    if (atts.isNotEmpty && AppPaths.I.ensureBig()) {
      for (var i = 0; i < atts.length; i++) {
        if (!await job.checkpoint()) break;
        job.progress(700 + (290 * i / atts.length).round(), total: 1000, detail: 'Cover ${i + 1} of ${atts.length}');
        final rel = atts[i].name.substring('covers/'.length);
        final dest = File(p.join(AppPaths.I.myCovers, rel));
        if (dest.existsSync()) continue;
        dest.parent.createSync(recursive: true);
        await writeFileSafely(dest.path, atts[i].content);
        copied++;
      }
    }
    final st = zip.findFile('settings.json');
    if (settings && st != null) {
      writeStringSafelySync(AppPaths.I.settingsFile, utf8.decode(st.content));
    }
    store.changed();
    return '$added new changes merged${copied > 0 ? ', $copied covers added' : ''}';
  } finally {
    await input.close();
  }
}


String _csvLine(List<Object?> row) => row.map((c) => csvCell('${c ?? ''}')).join(',');

/// The whole library as a spreadsheet-friendly CSV.
String libraryCsv(Store store, {Iterable<Title>? only}) {
  final rows = <List<Object?>>[
    ['Title', 'Type', 'Status', 'Category', 'Progress', 'Total', 'Your rating', 'Favourite', 'Started', 'Finished', 'Times finished',
      'Release', 'Public score', 'Genres', 'Your tags', 'Creators', 'Studios / publishers', 'Platforms', 'Lists', 'Source', 'Link', 'Added'],
  ];
  for (final t in (only ?? store.titles)) {
    rows.add([
      t.name, t.mt.name, S.tabName(t.status), store.category(store.categoryIdOf(t))?.name ?? '', t.progress, t.total ?? '', t.rating ?? '',
      t.favourite ? 'yes' : '', t.start?.toString() ?? '', t.end?.toString() ?? '', t.timesDone, t.release ?? '', t.score ?? '',
      t.genres.join('; '), t.tags.join('; '), t.creators.join('; '), t.studios.join('; '), [...t.platforms].join('; '),
      store.listsWith(t.id).map((l) => l.name).join('; '), t.source ?? '', t.sourceUrl ?? '',
      DateTime.fromMillisecondsSinceEpoch(t.created).toIso8601String().substring(0, 10),
    ]);
  }
  return rows.map(_csvLine).join('\r\n');
}

/// Every list, one row per entry, in each list's order.
String listsCsv(Store store) {
  final rows = <List<Object?>>[
    ['List', 'Ranked', 'Place', 'Title', 'Type', 'Status', 'Your rating'],
  ];
  for (final l in store.lists.toList()..sort((a, b) => a.order.compareTo(b.order))) {
    var i = 0;
    for (final id in l.items) {
      final t = store.title(id);
      if (t == null || t.deleted) continue;
      i++;
      rows.add([l.name, l.ranked ? 'yes' : '', i, t.name, t.mt.name, S.tabName(t.status), t.rating ?? '']);
    }
  }
  return rows.map(_csvLine).join('\r\n');
}

/// Library, lists and notes as JSON.
String libraryJson(Store store) => const JsonEncoder.withIndent('  ').convert({
      'app': 'Vesper',
      'exported': DateTime.now().toIso8601String(),
      'titles': [for (final t in store.titles) {'id': t.id, ...t.f}..remove('clk')],
      'categories': [for (final c in store.categories) {'id': c.id, ...c.f}],
      'lists': [for (final l in store.lists) {'id': l.id, ...l.f}],
      'notes': [for (final n in store.notes) {'id': n.id, ...n.f}],
    });
