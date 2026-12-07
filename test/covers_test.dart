import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/covers.dart';
import 'package:vesper/core/paths.dart';

void main() {
  test('a cover downloads once into the cache and is found again', () async {
    final dir = Directory.systemTemp.createTempSync('vesper-covers');
    AppPaths.I = AppPaths.at(dir.path);
    var hits = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) {
      hits++;
      r.response.add(List.filled(5000, 7));
      r.response.close();
    });
    final url = 'http://127.0.0.1:${server.port}/cover.jpg';
    final both = await Future.wait([Covers.I.get(url), Covers.I.get(url)]).timeout(const Duration(seconds: 10));
    expect(both.first?.existsSync(), true);
    expect(hits, 1, reason: 'two requests at once share one download');
    final again = await Covers.I.get(url).timeout(const Duration(seconds: 5));
    expect(again?.path, both.first?.path);
    expect(hits, 1);
    await server.close(force: true);
  });
}
