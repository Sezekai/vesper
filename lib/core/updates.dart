import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'log.dart';
import 'net.dart';

/// The version this copy is (set when it's built; "dev" for a local build).
const appVersion = String.fromEnvironment('VESPER_VERSION', defaultValue: 'dev');

/// A newer release on GitHub.
class Update {
  const Update(this.version, this.page, this.notes, this.published);
  final String version;

  /// The release's page, with its downloads.
  final String page;
  final String notes;
  final DateTime? published;
}

/// Checks GitHub for a newer Vesper (at start-up and when asked). It never
/// downloads anything: the update button opens the release page.
class Updates extends ChangeNotifier {
  Updates._();
  static final Updates I = Updates._();

  static const repo = 'Sezekai/vesper';

  Update? available;
  bool checking = false;
  DateTime? checkedAt;
  String? error;

  /// The file this kind of device installs ("…-windows.zip" or "…-android.apk").
  static String get assetEnding => Platform.isAndroid ? '-android.apk' : '-windows.zip';

  /// Whether [a] is a later version than [b] ("1.10.0" > "1.9.2").
  static bool newer(String a, String b) {
    List<int> parts(String v) => [for (final x in v.replaceFirst(RegExp(r'^v'), '').split(RegExp(r'[.+-]')).take(3)) int.tryParse(x) ?? 0];
    final x = parts(a), y = parts(b);
    for (var i = 0; i < 3; i++) {
      final ai = i < x.length ? x[i] : 0, bi = i < y.length ? y[i] : 0;
      if (ai != bi) return ai > bi;
    }
    return false;
  }

  /// Shows [u] as available (the self-test's pretend update).
  void pretend(Update? u) {
    available = u;
    checkedAt = DateTime.now();
    notifyListeners();
  }

  /// Looks for the newest release that has this device's download.
  Future<Update?> check() async {
    if (checking) return available;
    checking = true;
    error = null;
    notifyListeners();
    try {
      final list = await Net.I.getJson(Uri.parse('https://api.github.com/repos/$repo/releases?per_page=15'), headers: const {'Accept': 'application/vnd.github+json'});
      Update? best;
      for (final r in (list as List? ?? const []).whereType<Map>()) {
        if (r['draft'] == true || r['prerelease'] == true) continue;
        final assets = (r['assets'] as List? ?? const []).whereType<Map>();
        if (!assets.any((a) => '${a['name']}'.endsWith(assetEnding))) continue;
        final v = '${r['tag_name']}'.replaceFirst(RegExp(r'^v'), '');
        if (best == null || newer(v, best.version)) {
          best = Update(v, '${r['html_url']}', '${r['body'] ?? ''}', DateTime.tryParse('${r['published_at']}'));
        }
      }
      available = best != null && (appVersion == 'dev' ? false : newer(best.version, appVersion)) ? best : null;
      checkedAt = DateTime.now();
      if (available != null) AppLog.I.info('Vesper ${available!.version} is out (this is $appVersion)');
      return available;
    } catch (e) {
      error = '$e';
      AppLog.I.warn('Couldn\'t check for updates: $e');
      return null;
    } finally {
      checking = false;
      notifyListeners();
    }
  }
}
