import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Where Vesper keeps things (STANDARDS.md section 3).
///
/// - Root (large things: the cover cache, your own covers, exports): the
///   folder above `App` when the program sits in a folder called `App`,
///   otherwise the program's own folder.
/// - Data (small things: the library database, settings, logs, backups):
///   `%LOCALAPPDATA%\Vesper`, unless a pointer file there says it was moved.
/// - `VESPER_ROOT` and `VESPER_DATA` override both, for tests and CI.
class AppPaths {
  AppPaths._(this.root, this.data, this.cache);

  final String root;
  final String data;

  /// Downloaded covers and banners (safe to clear: they download again).
  String cache;

  /// Covers you picked yourself (kept, and in backups).
  String get myCovers => p.join(root, 'Covers');
  String get coverCache => p.join(cache, 'Covers');
  String get browser => p.join(data, 'browser');

  static late AppPaths I;

  String get db => p.join(data, 'vesper.db');
  String get settingsFile => p.join(data, 'settings.json');
  String get appearanceFile => p.join(data, 'appearance.json');
  String get logs => p.join(data, 'logs');
  String get backups => p.join(data, 'backups');
  String get fonts => p.join(data, 'fonts');
  String get exports => p.join(root, 'Exports');

  static String pointerFileFor(String defaultData) => p.join(defaultData, 'location.json');

  static AppPaths resolve() {
    final env = Platform.environment;
    final exeDir = p.dirname(Platform.resolvedExecutable);
    String root;
    if (env['VESPER_ROOT'] != null && env['VESPER_ROOT']!.isNotEmpty) {
      root = env['VESPER_ROOT']!;
    } else if (p.basename(exeDir).toLowerCase() == 'app') {
      root = p.dirname(exeDir);
    } else if (Platform.resolvedExecutable.contains('flutter_tester') ||
        exeDir.contains('${p.separator}build${p.separator}')) {
      root = p.join(Directory.current.path, 'dev-root');
    } else {
      root = exeDir;
    }

    String data;
    if (env['VESPER_DATA'] != null && env['VESPER_DATA']!.isNotEmpty) {
      data = env['VESPER_DATA']!;
    } else {
      final base = env['LOCALAPPDATA'] ?? p.join(env['HOME'] ?? Directory.current.path, '.local', 'share');
      final defaultData = p.join(base, 'Vesper');
      data = defaultData;
      final pointer = File(pointerFileFor(defaultData));
      if (pointer.existsSync()) {
        try {
          final m = jsonDecode(pointer.readAsStringSync()) as Map;
          if (m['data'] is String && (m['data'] as String).isNotEmpty) data = m['data'] as String;
        } catch (_) {}
      }
    }

    var cache = p.join(root, 'Cache');
    final cp = File(p.join(data, 'cache_location.json'));
    if (cp.existsSync()) {
      try {
        final m = jsonDecode(cp.readAsStringSync()) as Map;
        if (m['cache'] is String) cache = m['cache'] as String;
      } catch (_) {}
    }

    final paths = AppPaths._(root, data, cache);
    for (final d in [data, paths.logs, paths.backups]) {
      try {
        Directory(d).createSync(recursive: true);
      } catch (_) {}
    }
    return paths;
  }

  /// For tests: everything inside one folder.
  static AppPaths at(String dir) {
    final paths = AppPaths._(p.join(dir, 'root'), p.join(dir, 'data'), p.join(dir, 'root', 'Cache'));
    for (final d in [paths.data, paths.logs, paths.backups, paths.cache]) {
      Directory(d).createSync(recursive: true);
    }
    return paths;
  }

  /// The phone: [data] is the app's own storage, [big] its folder for covers.
  static AppPaths phone(String data, String big) {
    final paths = AppPaths._(big, data, p.join(big, 'Cache'));
    for (final d in [data, paths.logs, paths.backups]) {
      try {
        Directory(d).createSync(recursive: true);
      } catch (_) {}
    }
    return paths;
  }

  /// Creates the cache and covers folders. False when their drive is missing,
  /// so the caller can say so instead of quietly creating them somewhere else.
  bool ensureBig() {
    final driveRoot = p.rootPrefix(cache);
    if (driveRoot.isNotEmpty && !Directory(driveRoot).existsSync()) return false;
    try {
      Directory(coverCache).createSync(recursive: true);
      Directory(myCovers).createSync(recursive: true);
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// Writes a file safely: a temporary file first, then a rename over the old
/// one, so a crash never leaves a half-written file.
Future<void> writeFileSafely(String path, List<int> bytes) async {
  final tmp = File('$path.${DateTime.now().microsecondsSinceEpoch}.tmp');
  await tmp.parent.create(recursive: true);
  await tmp.writeAsBytes(bytes, flush: true);
  await tmp.rename(path);
}

void writeStringSafelySync(String path, String text) {
  final tmp = File('$path.${DateTime.now().microsecondsSinceEpoch}.tmp');
  tmp.parent.createSync(recursive: true);
  tmp.writeAsStringSync(text, flush: true);
  tmp.renameSync(path);
}

/// A file name that doesn't overwrite anything: adds " (2)", " (3)"…
String uniquePath(String path) {
  if (!File(path).existsSync()) return path;
  final dir = p.dirname(path);
  final base = p.basenameWithoutExtension(path);
  final ext = p.extension(path);
  for (var i = 2;; i++) {
    final candidate = p.join(dir, '$base ($i)$ext');
    if (!File(candidate).existsSync()) return candidate;
  }
}

String safeFileName(String s) {
  var out = s.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), ' ');
  out = out.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (out.length > 150) out = out.substring(0, 150).trim();
  return out.isEmpty ? 'file' : out;
}

/// Sends a file to the Recycle Bin (never a permanent delete). Throws with a
/// plain explanation when the Recycle Bin can't take it.
Future<void> sendToRecycleBin(String path) async {
  if (!File(path).existsSync() && !Directory(path).existsSync()) return;
  if (Platform.isWindows) {
    final escaped = path.replaceAll("'", "''");
    final kind = Directory(path).existsSync() ? 'DeleteDirectory' : 'DeleteFile';
    final r = await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      "Add-Type -AssemblyName Microsoft.VisualBasic; [Microsoft.VisualBasic.FileIO.FileSystem]::$kind('$escaped', 'OnlyErrorDialogs', 'SendToRecycleBin')",
    ]);
    if (r.exitCode != 0 || File(path).existsSync()) {
      throw Exception('The Recycle Bin couldn\'t take ${p.basename(path)}, so it was left where it is.');
    }
    return;
  }
  if (Platform.isAndroid) {
    // The phone has no Recycle Bin: a Trash folder in Vesper's own storage.
    final bin = Directory(p.join(AppPaths.I.data, 'Trash'))..createSync(recursive: true);
    final to = uniquePath(p.join(bin.path, p.basename(path)));
    if (Directory(path).existsSync()) {
      await Directory(path).rename(to);
    } else {
      await File(path).rename(to);
    }
    return;
  }
  // Linux (tests): the desktop trash folder.
  final home = Platform.environment['HOME'] ?? '/tmp';
  final trash = Directory(p.join(home, '.local', 'share', 'Trash', 'files'))..createSync(recursive: true);
  final dest = uniquePath(p.join(trash.path, p.basename(path)));
  await File(path).rename(dest);
}
