import 'app_updater.dart';

/// The version this copy is (set when it's built; "dev" for a local build).
const appVersion = String.fromEnvironment('VESPER_VERSION', defaultValue: 'dev');

/// What's new since [current], from release notes stacked newest first under
/// "Vesper 1.8.0" headings. The newest version's own heading is left out.
String notesSince(String notes, String current) {
  final heading = RegExp(r'^#*\s*Vesper (\d+\.\d+\.\d+)\s*$');
  final out = <String>[];
  var first = true;
  for (final l in notes.replaceAll('\r', '').split('\n')) {
    final v = heading.firstMatch(l.trim())?.group(1);
    if (v != null) {
      if (!first && (current == 'dev' || !AppUpdater.newer(v, current))) break;
      if (first) {
        first = false;
        continue;
      }
    }
    out.add(l.replaceAll('**', ''));
  }
  return out.join('\n').trim();
}
