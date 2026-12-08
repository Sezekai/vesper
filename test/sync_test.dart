import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:vesper/core/model.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/core/sync.dart';
import 'package:flutter_test/flutter_test.dart';

/// A pretend Google: the token endpoint and Drive's app-data folder.
class FakeGoogle {
  late HttpServer server;
  final files = <String, (String, Uint8List)>{};
  final log = <String>[];
  int tokens = 0;
  var _n = 0;

  String get base => 'http://127.0.0.1:${server.port}';

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final b = BytesBuilder();
      await for (final c in req) {
        b.add(c);
      }
      final body = b.takeBytes();
      final path = req.uri.path;
      log.add('${req.method} $path');
      Object? out;
      if (path == '/token') {
        final f = Uri.splitQueryString(utf8.decode(body));
        if (f['grant_type'] == 'refresh_token' && f['refresh_token'] == 'rt-1') {
          tokens++;
          out = {'access_token': 'at-$tokens', 'expires_in': 3600};
        } else {
          req.response.statusCode = 400;
          out = {'error': 'invalid_grant'};
        }
      } else if (!(req.headers.value('authorization') ?? '').startsWith('Bearer at-')) {
        req.response.statusCode = 401;
        out = {'error': {'message': 'no'}};
      } else if (path == '/drive/v3/about') {
        out = {'user': {'emailAddress': 'me@example.com'}};
      } else if (path == '/drive/v3/files' && req.method == 'GET') {
        expect(req.uri.queryParameters['spaces'], 'appDataFolder');
        out = {'files': [for (final e in files.entries) {'id': e.key, 'name': e.value.$1, 'size': '${e.value.$2.length}'}]};
      } else if (path == '/upload/drive/v3/files' && req.method == 'POST') {
        final type = req.headers.contentType!;
        final boundary = type.parameters['boundary']!;
        // Split the multipart body into its two parts.
        final text = latin1.decode(body);
        final parts = text.split('--$boundary');
        final meta = jsonDecode(parts[1].split('\r\n\r\n')[1].trim()) as Map;
        expect(meta['parents'], ['appDataFolder']);
        final raw = parts[2].substring(parts[2].indexOf('\r\n\r\n') + 4);
        final content = Uint8List.fromList(latin1.encode(raw.substring(0, raw.length - 2)));
        final id = 'f${_n++}';
        files[id] = (meta['name'] as String, content);
        out = {'id': id};
      } else if (path.startsWith('/drive/v3/files/') && req.uri.queryParameters['alt'] == 'media') {
        final id = path.split('/').last;
        req.response.add(files[id]!.$2);
        await req.response.close();
        return;
      } else {
        req.response.statusCode = 404;
        out = {'error': {'message': 'not found'}};
      }
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(out));
      await req.response.close();
    });
  }
}

void main() {
  late Directory dir;
  late Store pc, phone;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('vesper-sync');
    pc = Store.open('${dir.path}/pc.db');
    phone = Store.open('${dir.path}/phone.db');
  });
  tearDown(() {
    pc.close();
    phone.close();
    dir.deleteSync(recursive: true);
  });

  test('two devices swap changes and merge field by field', () async {
    final cloud = FolderBackend('${dir.path}/cloud');
    final a = pc.addTitle({'name': 'Frieren', 'media': 'anime', 'total': 28});
    pc.addTitle({'name': 'Dune', 'media': 'book', 'total': 617});
    final r1 = await SyncEngine(pc).run(cloud);
    expect(r1.sent, greaterThan(0));
    final r2 = await SyncEngine(phone).run(cloud);
    expect(r2.got, r1.sent);
    expect(phone.title(a)!.name, 'Frieren');
    expect(phone.titles.length, 2);

    // Each changes a different field of the same title, offline.
    phone.setProgress(phone.title(a)!, 5);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    pc.update(pc.title(a)!, {'rating': 9});
    await SyncEngine(phone).run(cloud);
    await SyncEngine(pc).run(cloud);
    await SyncEngine(phone).run(cloud);
    for (final s in [pc, phone]) {
      expect(s.title(a)!.progress, 5);
      expect(s.title(a)!.rating, 9);
      expect(s.title(a)!.status, S.progress);
    }

    // The same field on both: the later change wins everywhere.
    pc.update(pc.title(a)!, {'rating': 6});
    await Future<void>.delayed(const Duration(milliseconds: 5));
    phone.update(phone.title(a)!, {'rating': 10});
    await SyncEngine(pc).run(cloud);
    await SyncEngine(phone).run(cloud);
    await SyncEngine(pc).run(cloud);
    expect(pc.title(a)!.rating, 10);
    expect(phone.title(a)!.rating, 10);

    // Nothing new: nothing sent, nothing fetched.
    final idle = await SyncEngine(pc).run(cloud);
    expect(idle.sent + idle.got, 0);
  });

  test('a title emptied from the trash goes everywhere and stays gone', () async {
    final cloud = FolderBackend('${dir.path}/cloud');
    final a = pc.addTitle({'name': 'Gone soon', 'media': 'movie'});
    await SyncEngine(pc).run(cloud);
    await SyncEngine(phone).run(cloud);
    // The phone changes it while the PC empties the trash.
    pc.delete(pc.title(a)!);
    pc.purgeTrash(all: true);
    phone.update(phone.title(a)!, {'rating': 7});
    await SyncEngine(pc).run(cloud);
    await SyncEngine(phone).run(cloud);
    await SyncEngine(pc).run(cloud);
    expect(phone.allTitles.where((t) => t.id == a), isEmpty);
    expect(pc.allTitles.where((t) => t.id == a), isEmpty, reason: 'a late change doesn\'t bring it back');
  });

  test('covers picked by hand travel too', () async {
    final cloud = FolderBackend('${dir.path}/cloud');
    final pcCovers = Directory('${dir.path}/pc-covers')..createSync();
    final phoneCovers = '${dir.path}/phone-covers';
    File('${pcCovers.path}/Dune.jpg').writeAsBytesSync(List.filled(500, 7));
    pc.addTitle({'name': 'Dune', 'media': 'book', 'customCover': 'file:Dune.jpg'});
    final r = await (SyncEngine(pc)..coversDir = pcCovers.path).run(cloud);
    expect(r.coversUp, 1);
    final r2 = await (SyncEngine(phone)..coversDir = phoneCovers).run(cloud);
    expect(r2.coversDown, 1);
    expect(File('$phoneCovers/Dune.jpg').lengthSync(), 500);
    final again = await (SyncEngine(phone)..coversDir = phoneCovers).run(cloud);
    expect(again.coversUp + again.coversDown, 0);
  });

  test('big histories go up in several files', () async {
    final cloud = FolderBackend('${dir.path}/cloud');
    pc.batch(() {
      for (var i = 0; i < 250; i++) {
        pc.addTitle({'name': 'Title $i', 'media': 'movie'});
      }
    });
    final r = await SyncEngine(pc, chunk: 100).run(cloud);
    expect(r.filesUp, greaterThanOrEqualTo(3));
    final got = await SyncEngine(phone).run(cloud);
    expect(got.filesDown, r.filesUp);
    expect(phone.titles.length, 250);
  });

  test('Google Drive: refreshes the sign-in and keeps to its own files', () async {
    final g = FakeGoogle();
    await g.start();
    try {
      DriveBackend drive(Store s) => DriveBackend(
            DriveAuth(GoogleClient('id', 'secret'), tokenUrl: '${g.base}/token', refreshToken: 'rt-1'),
            api: g.base,
          );
      // Docket's files in the same hidden folder are left alone.
      g.files['docket'] = ('ops.abc.000001.gz', Uint8List.fromList([1, 2, 3]));
      final a = pc.addTitle({'name': 'From the PC', 'media': 'game'});
      final d1 = drive(pc);
      expect(await d1.account(), 'me@example.com');
      final r = await SyncEngine(pc).run(d1);
      expect(r.filesUp, 1);
      expect(g.files.values.where((f) => f.$1.startsWith('vesper.ops.${pc.device}.')).length, 1);
      await SyncEngine(phone).run(drive(phone));
      expect(phone.title(a)!.name, 'From the PC');

      final bad = DriveBackend(DriveAuth(GoogleClient('id', 'secret'), tokenUrl: '${g.base}/token', refreshToken: 'nope'), api: g.base);
      await expectLater(bad.list(), throwsA(isA<SyncError>().having((e) => e.signIn, 'signIn', true)));
    } finally {
      await g.server.close(force: true);
    }
  });
}
