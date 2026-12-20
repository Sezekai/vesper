import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../core/file_info.dart';
import '../core/imports.dart' show textList;
import '../core/jobs.dart';
import '../core/log.dart';
import '../core/model.dart';
import '../core/paths.dart';
import 'app.dart';
import 'edit_dialog.dart';
import 'import_page.dart' show matchThenReview;
import 'widgets.dart';

/// Reads [paths] (EPUB, PDF, images, notes…) and opens each one to check and
/// add. Several files are read first (with a progress bar), then shown one by one.
Future<void> addFromFiles(BuildContext context, List<String> paths,
    {String status = S.planned, String? category, String? listId, String? media}) async {
  // One drop can reach two drop areas at once (the Add dialog and the
  // Library under it): handle it once.
  final key = paths.join('|');
  if (_running.contains(key)) return;
  _running.add(key);
  try {
    await _addFromFiles(context, paths, status: status, category: category, listId: listId, media: media);
  } finally {
    _running.remove(key);
  }
}

final _running = <String>{};

Future<void> _addFromFiles(BuildContext context, List<String> paths, {required String status, String? category, String? listId, String? media}) async {
  var files = [for (final f in paths) if (File(f).existsSync()) f];
  if (files.isEmpty) return toast('Those files couldn\'t be opened.', ToastKind.error);
  // A text file that's a log of what you've watched or read ("[W] Title.
  // S:01/02/25. F:03/02/25. 8/10" per line): every entry, matched and checked.
  final logs = <String>[];
  for (final f in files) {
    if (!const {'.txt', '.md', '.markdown'}.contains(p.extension(f).toLowerCase())) continue;
    try {
      final b = textList(await File(f).readAsString());
      if (b.site == 'your log' && b.items.length >= 2) {
        logs.add(f);
        matchThenReview(b.items, from: p.basename(f), status: S.completed, listId: listId);
      }
    } catch (_) {}
  }
  files = files.where((f) => !logs.contains(f)).toList();
  if (files.isEmpty) return;

  final infos = await _readAll(context, files);
  if (infos == null || infos.isEmpty) return;
  final drafts = Directory(p.join(AppPaths.I.cache, 'Drafts'))..createSync(recursive: true);
  var added = 0;
  try {
    for (var i = 0; i < infos.length; i++) {
      final info = infos[i];
      // Nothing in the file said what it is: use the type picked in the Add dialog.
      if (info.fields['media'] == null && media != null) info.fields['media'] = media;
      String? coverPath = info.coverFile;
      if (coverPath == null && info.coverBytes != null) {
        coverPath = p.join(drafts.path, '${DateTime.now().microsecondsSinceEpoch}${info.coverExt}');
        await File(coverPath).writeAsBytes(info.coverBytes!);
      }
      if (coverPath == null && info.fields['cover'] is String) coverPath = info.fields['cover'] as String;
      final ctx = navKey.currentContext;
      if (ctx == null || !ctx.mounted) return;
      final r = await showFileDraft(
        ctx,
        FileDraft(info, status: status, category: category, listId: listId, index: i + 1, count: infos.length, coverPath: coverPath),
      );
      if (r == 'added') added++;
      if (r == 'stop' || (r == null && infos.length > 1)) break;
    }
  } finally {
    // Covers taken out of files were copied into Covers\ when added; the
    // working copies go.
    try {
      drafts.deleteSync(recursive: true);
    } catch (_) {}
  }
  if (infos.length > 1) toast('Added $added of ${infos.length} titles from files');
}

/// Reads every file, showing a bar, the percentage, time gone and time left.
Future<List<FileInfo>?> _readAll(BuildContext context, List<String> files) async {
  final progress = ValueNotifier<(int, String)>((0, p.basename(files.first)));
  final started = DateTime.now();
  final out = <FileInfo>[];
  var cancelled = false;
  final nav = navKey.currentState!;
  // The progress window is its own route, so closing it never closes
  // anything else (and it can't be left behind).
  DialogRoute<void>? route;
  void show() {
    if (route != null) return;
    route = DialogRoute<void>(
      context: navKey.currentContext!,
      barrierDismissible: false,
      barrierColor: Colors.black54,
      builder: (c) => _ReadingDialog(progress: progress, total: files.length, started: started, onStop: () => cancelled = true),
    );
    nav.push(route!);
  }

  // One quick file doesn't need a progress window; anything slower gets one.
  final showTimer = Timer(Duration(milliseconds: files.length > 1 ? 0 : 350), show);
  try {
    for (var i = 0; i < files.length; i++) {
      if (cancelled) break;
      progress.value = (i, p.basename(files[i]));
      try {
        out.add(await readTitleFile(files[i], pdfCover: pdfFirstPage).timeout(const Duration(seconds: 60)));
      } catch (e, s) {
        AppLog.I.error('Couldn\'t read ${files[i]}', e, s);
        toast('Couldn\'t read ${p.basename(files[i])}: $e', ToastKind.error);
      }
    }
    progress.value = (files.length, '');
  } finally {
    showTimer.cancel();
    final r = route;
    if (r != null && r.isActive) nav.removeRoute(r);
  }
  if (cancelled && out.isEmpty) return null;
  return out;
}

class _ReadingDialog extends StatefulWidget {
  const _ReadingDialog({required this.progress, required this.total, required this.started, required this.onStop});
  final ValueNotifier<(int, String)> progress;
  final int total;
  final DateTime started;
  final VoidCallback onStop;
  @override
  State<_ReadingDialog> createState() => _ReadingDialogState();
}

class _ReadingDialogState extends State<_ReadingDialog> {
  late final Timer _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  bool stopping = false;
  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<(int, String)>(
        valueListenable: widget.progress,
        builder: (context, v, _) {
          final (done, name) = v;
          final f = done / widget.total;
          final gone = DateTime.now().difference(widget.started);
          final left = done == 0 ? null : Duration(milliseconds: (gone.inMilliseconds / done * (widget.total - done)).round());
          return AppDialog(
            title: 'Reading files',
            width: 460,
            body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Text(name.isEmpty ? 'Done' : 'File ${done + 1} of ${widget.total}: $name', style: ts(c: tk.sec), overflow: TextOverflow.ellipsis),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: Progress(value: f)),
                const SizedBox(width: 10),
                Text('${(f * 100).floor()}%', style: ts(tab: true, w: FontWeight.w600)),
              ]),
              const SizedBox(height: 6),
              Text('${formatDuration(gone)} gone${left == null ? '' : ' · ${formatDuration(left)} left'}', style: ts(size: 12, c: tk.faint, tab: true)),
            ]),
            actions: [
              Btn(stopping ? 'Stopping…' : 'Stop', onTap: stopping
                  ? null
                  : () {
                      setState(() => stopping = true);
                      widget.onStop();
                    }),
            ],
          );
        },
      );
}

/// A PDF's first page as a PNG, about the size of a large cover.
Future<Uint8List?> pdfFirstPage(String path) async {
  await pdfrxFlutterInitialize();
  final doc = await PdfDocument.openFile(path);
  try {
    if (doc.pages.isEmpty) return null;
    final page = doc.pages.first;
    const w = 600.0;
    final h = w * page.height / page.width;
    final img = await page.render(fullWidth: w, fullHeight: h, width: w.round(), height: h.round(), backgroundColor: 0xffffffff);
    if (img == null) return null;
    try {
      final c = Completer<ui.Image>();
      ui.decodeImageFromPixels(img.pixels, img.width, img.height, ui.PixelFormat.bgra8888, c.complete);
      final image = await c.future;
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return png?.buffer.asUint8List();
    } finally {
      img.dispose();
    }
  } finally {
    await doc.dispose();
  }
}

/// Files dropped on the Library (or a list) open as new titles to check and add.
class FileDropArea extends StatefulWidget {
  const FileDropArea({super.key, required this.child, this.status, this.listId});
  final Widget child;
  final String? status;
  final String? listId;
  @override
  State<FileDropArea> createState() => _FileDropAreaState();
}

class _FileDropAreaState extends State<FileDropArea> {
  bool over = false;
  @override
  Widget build(BuildContext context) => DropTarget(
        onDragEntered: (_) => setState(() => over = true),
        onDragExited: (_) => setState(() => over = false),
        onDragDone: (d) {
          setState(() => over = false);
          final paths = [for (final f in d.files) f.path];
          if (paths.isNotEmpty) addFromFiles(context, paths, status: widget.status ?? S.planned, listId: widget.listId);
        },
        child: Stack(children: [
          widget.child,
          if (over)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  margin: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: tk.ground.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(lk.rPanel),
                    border: Border.all(color: lk.acc, width: 2),
                  ),
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.upload_file, size: 44 * sc, color: lk.acc),
                      const SizedBox(height: 10),
                      Text('Drop to add titles from these files', style: ts(size: 18, w: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text('You check each one before it\'s added${widget.status == null ? '' : ' to ${S.tabName(widget.status!)}'}.', style: ts(c: tk.sec)),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      );
}
