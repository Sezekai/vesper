import 'dart:io';

import 'package:path/path.dart' as p;

/// What Windows wrote down about a crash: a driver that shuts itself down ends
/// Vesper before Vesper can write its own report.
class WindowsCrash {
  WindowsCrash(this.at, this.module, this.version, this.code);
  final DateTime at;

  /// The file that failed ("nvwgf2umx.dll"), its version and the error code.
  final String module;
  final String version;
  final String code;

  /// Whose graphics driver it is, or null when it isn't one.
  String? get driver {
    final m = module.toLowerCase();
    if (m.startsWith('nv')) return 'NVIDIA';
    if (RegExp(r'^(ati|amd|aticfx|amdxx)').hasMatch(m)) return 'AMD';
    if (RegExp(r'^(ig[a-z]?\d|igd|igc|intel)').hasMatch(m)) return 'Intel';
    return null;
  }

  String get text => '$module $version, code $code${driver == null ? '' : ' (the $driver graphics driver)'}';

  /// Reads one Report.wer (UTF-16 "name=value" lines), or null if it isn't a crash.
  static WindowsCrash? parse(List<int> bytes, DateTime at) {
    final units = [for (var i = bytes.length > 1 && bytes[0] == 0xFF && bytes[1] == 0xFE ? 2 : 0; i + 1 < bytes.length; i += 2) bytes[i] | bytes[i + 1] << 8];
    final v = <String, String>{};
    for (final l in String.fromCharCodes(units).split('\n')) {
      final i = l.indexOf('=');
      if (i > 0) v[l.substring(0, i).trim()] = l.substring(i + 1).trim();
    }
    String? sig(String name) {
      for (var i = 0; i < 12; i++) {
        if (v['Sig[$i].Name'] == name) return v['Sig[$i].Value'];
      }
      return null;
    }

    final m = sig('Fault Module Name');
    return m == null ? null : WindowsCrash(at, m, sig('Fault Module Version') ?? '', sig('Exception Code') ?? '');
  }

  /// The newest crash of this program after [since], or null.
  static WindowsCrash? latest(DateTime since) {
    if (!Platform.isWindows) return null;
    final base = Platform.environment['ProgramData'];
    if (base == null) return null;
    WindowsCrash? best;
    try {
      for (final where in ['ReportArchive', 'ReportQueue']) {
        final dir = Directory(p.join(base, 'Microsoft', 'Windows', 'WER', where));
        if (!dir.existsSync()) continue;
        for (final d in dir.listSync().whereType<Directory>()) {
          if (!p.basename(d.path).toLowerCase().startsWith('appcrash_vesper.exe')) continue;
          final f = File(p.join(d.path, 'Report.wer'));
          if (!f.existsSync()) continue;
          final at = f.lastModifiedSync();
          if (at.isBefore(since) || (best != null && at.isBefore(best.at))) continue;
          best = parse(f.readAsBytesSync(), at) ?? best;
        }
      }
    } catch (_) {}
    return best;
  }
}

/// The graphics card Vesper is drawing with (written by the Windows runner).
String? graphicsCard() {
  if (!Platform.isWindows) return null;
  final env = Platform.environment;
  final base = env['VESPER_DATA'] ?? (env['LOCALAPPDATA'] == null ? null : p.join(env['LOCALAPPDATA']!, 'Vesper'));
  if (base == null) return null;
  try {
    return File(p.join(base, 'logs', 'graphics.txt')).readAsStringSync().replaceFirst('\uFEFF', '').trim();
  } catch (_) {
    return null;
  }
}
