import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'log.dart';
import 'net.dart';
import 'paths.dart';

/// Covers: downloaded once into the cache on the hard drive, then shown from
/// there. Covers you pick yourself live in `Covers\` and are kept.
class Covers {
  Covers._();
  static final Covers I = Covers._();

  final Map<String, Future<File?>> _inFlight = {};
  final Map<String, String?> _known = {};
  final Queue<Completer<void>> _waiting = Queue();
  int _running = 0;
  static const _max = 6;

  /// True when the cache's drive can't be reached (covers then show as blanks).
  bool offline = false;

  static bool isLocal(String ref) => ref.startsWith('file:');

  /// A plain file path (not a URL or a kept cover).
  static bool isPath(String ref) => !ref.startsWith('http') && !isLocal(ref) && p.isAbsolute(ref);

  /// The file for a cover reference: a URL (cached) or `file:<name>` (your own).
  String? cachedPath(String ref) {
    if (ref.isEmpty) return null;
    if (isLocal(ref)) return p.join(AppPaths.I.myCovers, ref.substring(5));
    // A file not kept yet (a cover read from a file, before the title is added).
    if (isPath(ref)) return ref;
    return _known[ref] ?? _pathFor(ref);
  }

  String _pathFor(String url) {
    final h = sha1.convert(url.codeUnits).toString();
    var ext = p.extension(Uri.tryParse(url)?.path ?? '').toLowerCase();
    if (!const {'.jpg', '.jpeg', '.png', '.webp', '.gif'}.contains(ext)) ext = '.jpg';
    return p.join(AppPaths.I.coverCache, h.substring(0, 2), '$h$ext');
  }

  /// The local file for [ref], downloading it if needed.
  Future<File?> get(String ref) {
    if (ref.isEmpty) return Future.value(null);
    final path = cachedPath(ref)!;
    final f = File(path);
    if (f.existsSync()) return Future.value(f);
    if (isLocal(ref) || isPath(ref)) return Future.value(null);
    return _inFlight[ref] ??= _download(ref, f).whenComplete(() {
      _inFlight.remove(ref);
    });
  }

  Future<File?> _download(String url, File f) async {
    if (_running >= _max) {
      final c = Completer<void>();
      _waiting.add(c);
      await c.future;
    }
    _running++;
    try {
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.hasScheme) return null;
      final bytes = await Net.I.bytes(uri);
      if (bytes.length < 200) return null;
      try {
        await f.parent.create(recursive: true);
        await writeFileSafely(f.path, bytes);
        offline = false;
      } on FileSystemException {
        offline = true;
        return null;
      }
      _known[url] = f.path;
      return f;
    } catch (e) {
      AppLog.I.fileOnly('Cover not downloaded ($url): $e');
      return null;
    } finally {
      _running--;
      if (_waiting.isNotEmpty) _waiting.removeFirst().complete();
    }
  }

  /// Keeps a cover you picked: copies a file (or downloads a URL) into
  /// `Covers\` and returns its reference (`file:<name>`).
  Future<String> keep({String? file, String? url, required String name}) async {
    final dir = Directory(AppPaths.I.myCovers)..createSync(recursive: true);
    var ext = p.extension(file ?? Uri.tryParse(url ?? '')?.path ?? '').toLowerCase();
    if (!const {'.jpg', '.jpeg', '.png', '.webp', '.gif'}.contains(ext)) ext = '.jpg';
    final dest = uniquePath(p.join(dir.path, '${safeFileName(name)}$ext'));
    if (file != null) {
      await File(file).copy(dest);
    } else {
      final bytes = await Net.I.bytes(Uri.parse(url!));
      await writeFileSafely(dest, bytes);
    }
    return 'file:${p.basename(dest)}';
  }

  /// Bytes the cache uses.
  int cacheSize() {
    final d = Directory(AppPaths.I.coverCache);
    if (!d.existsSync()) return 0;
    var n = 0;
    for (final f in d.listSync(recursive: true).whereType<File>()) {
      n += f.lengthSync();
    }
    return n;
  }

  void clearCache() {
    final d = Directory(AppPaths.I.coverCache);
    if (d.existsSync()) d.deleteSync(recursive: true);
    _known.clear();
  }
}
