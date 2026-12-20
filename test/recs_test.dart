import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/lookup.dart';
import 'package:vesper/core/model.dart';
import 'package:vesper/core/recs.dart';
import 'package:vesper/core/store.dart';

void main() {
  test('recommendations: plan list, sequels and source suggestions, finished ones left out', () {
    final dir = Directory.systemTemp.createTempSync('vesper-recs');
    final st = Store.open('${dir.path}/v.db');
    st.addTitle({'name': 'Dune Part Two', 'media': 'movie', 'release': '2024'}, status: S.planned);
    st.addTitle({
      'name': 'Dune',
      'media': 'movie',
      'release': '2021',
      'source': 'tmdb',
      'sourceId': 'movie:438631',
      'rating': 9,
      'relations': [
        {'kind': 'sequel', 'name': 'Dune Part Three', 'source': 'tmdb', 'sourceId': 'movie:1', 'type': 'movie', 'year': 2026},
      ],
    }, status: S.completed);
    st.addTitle({'name': 'Arrival', 'media': 'movie', 'release': '2016', 'source': 'tmdb', 'sourceId': 'movie:329865'}, status: S.completed);
    Recs.I.setFetched({
      'tmdb:movie:329865': (Found(source: 'tmdb', sourceId: 'movie:329865', name: 'Arrival', media: 'movie', release: '2016'), [(RecKind.similar, 'Dune', 0.8)]),
      'tmdb:movie:2': (Found(source: 'tmdb', sourceId: 'movie:2', name: 'Blade Runner 2049', media: 'movie', release: '2017', genres: ['Science Fiction']), [(RecKind.similar, 'Dune', 0.8)]),
    });
    final r = Recs.I.build(st);
    final names = r.map((x) => x.f.name).toList();
    expect(names, containsAll(['Dune Part Two', 'Dune Part Three', 'Blade Runner 2049']));
    expect(names, isNot(contains('Arrival')), reason: 'finished titles are never suggested');
    expect(names, isNot(contains('Dune')));
    final sequel = r.firstWhere((x) => x.f.name == 'Dune Part Three');
    expect(sequel.why[RecKind.related], ['Sequel to Dune']);
    expect(r.firstWhere((x) => x.f.name == 'Dune Part Two').local, isNotNull);
  });
}
