import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vesper/core/app_updater.dart';
import 'package:vesper/core/version.dart';

void main() {
  test('what\'s new covers every version since this one', () {
    const n = 'Vesper 1.9.0\n\n- **Nine**\n\nVesper 1.8.1\n\n- Eight\n\nVesper 1.8.0\n\n- Old';
    expect(notesSince(n, '1.8.0'), '- Nine\n\n\nVesper 1.8.1\n\n- Eight'.replaceFirst('\n\n\n', '\n\n'));
    expect(notesSince(n, '1.8.1'), '- Nine');
    expect(notesSince(n, 'dev'), '- Nine');
  });

  test('the notes in this repo start with the version being built', () {
    final v = RegExp(r'^version: ([\d.]+)', multiLine: true).firstMatch(File('pubspec.yaml').readAsStringSync())!.group(1);
    expect(File('RELEASE_NOTES.md').readAsLinesSync().first, 'Vesper $v');
  });

  group('downloading', () {
    late Directory dir;
    late HttpServer srv;
    late List<int> zip;
    var digest = '';
    Future<AppUpdater> updater({String infoVersion = '1.8.0'}) async {
      dir = Directory.systemTemp.createTempSync('vesper-update');
      final app = Directory(p.join(dir.path, 'App'))..createSync();
      File(p.join(app.path, 'app-info.json')).writeAsStringSync('{}');
      final a = Archive();
      void add(String n, String s) => a.addFile(ArchiveFile.bytes('Vesper/App/$n', utf8.encode(s)));
      add('app-info.json', jsonEncode({'version': infoVersion}));
      add('apply-update.ps1', '# swap');
      add(p.basename(Platform.resolvedExecutable), 'exe');
      zip = ZipEncoder().encode(a);
      digest = sha256.convert(zip).toString();
      srv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      srv.listen((r) {
        if (r.uri.path == '/latest') {
          r.response.write(jsonEncode({
            'tag_name': 'v1.8.0',
            'assets': [
              {'name': 'Vesper-v1.8.0-windows.zip', 'size': zip.length, 'digest': 'sha256:$digest', 'browser_download_url': 'http://127.0.0.1:${srv.port}/z'}
            ]
          }));
        } else {
          r.response.add(zip);
        }
        r.response.close();
      });
      return AppUpdater.setUp(const UpdateConfig(appName: 'Vesper', repo: 'Sezekai/vesper', current: '1.7.5'))
        ..testAppFolder = app.path
        ..api = 'http://127.0.0.1:${srv.port}/latest';
    }

    tearDown(() async {
      await srv.close(force: true);
      dir.deleteSync(recursive: true);
    });

    test('a good release is staged beside App', () async {
      final u = await updater();
      await u.check();
      expect(u.available, isTrue);
      expect(await u.download(), isTrue, reason: u.error);
      expect(u.ready, isTrue);
      expect(File(p.join(dir.path, '.update', 'App', 'apply-update.ps1')).existsSync(), isTrue);
    });
    test('a damaged download is refused', () async {
      final u = await updater();
      digest = '0' * 64;
      await u.check();
      expect(await u.download(), isFalse);
      expect(u.error, contains('fingerprint'));
    });
    test('a release that says it\'s another version is refused', () async {
      final u = await updater(infoVersion: '1.7.9');
      await u.check();
      expect(await u.download(), isFalse);
      expect(u.error, contains('1.7.9'));
    });
  });
}
