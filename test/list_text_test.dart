import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/imports.dart';
import 'package:vesper/core/model.dart';
import 'package:vesper/core/store.dart';
import 'package:vesper/ui/import_page.dart';

void main() {
  test('names already in the library are found without looking them up', () async {
    final dir = Directory.systemTemp.createTempSync('vesper-lt');
    Store.I = Store.open('${dir.path}/v.db');
    final a = Store.I.addTitle({'name': 'Iron Man', 'media': 'movie', 'release': '2008'});
    final b = Store.I.addTitle({'name': 'Thor', 'media': 'movie', 'release': '2011'});
    final rows = [for (final i in textList('Thor\nIron Man (2008)').items) MatchRow(i)];
    for (final r in rows) {
      await matchOne(r);
    }
    expect([for (final r in rows) r.local?.id], [b, a]);
    expect(rows.every((r) => r.confidence == 1), true);
    expect(S.all.length, 5);
  });
}
