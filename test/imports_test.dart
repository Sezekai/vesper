import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/imports.dart';
import 'package:vesper/core/lookup.dart';

void main() {
  test('a pasted list keeps years and drops bullets', () {
    final b = textList('- Dune (2021)\n2. Saga\n\n# a comment\nThe Sandman, 1989\n• Arrival');
    expect([for (final i in b.items) i.name], ['Dune', 'Saga', 'The Sandman', 'Arrival']);
    expect(b.items.first.year, 2021);
    expect(b.items[2].year, 1989);
  });

  test('export files are recognised', () async {
    final dir = Directory.systemTemp.createTempSync('vesper-imp');
    Future<ImportBatch> read(String name, String text) async {
      final f = File('${dir.path}/$name')..writeAsStringSync(text);
      return importFile(f.path);
    }

    final lb = await read('watchlist.csv', 'Date,Name,Year,Letterboxd URI\n2024-01-01,Arrival,2016,https://boxd.it/x\n');
    expect(lb.site, 'Letterboxd');
    expect(lb.items.single.media, 'movie');
    final imdb = await read('imdb.csv', 'Const,Your Rating,Date Rated,Title,Original Title,URL,Title Type,IMDb Rating,Runtime (mins),Year\ntt0903747,,,Breaking Bad,,,TV Series,9.5,49,2008\n');
    expect(imdb.items.single.media, 'tv');
    expect(imdb.items.single.ref, 'imdb:tt0903747');
    final gr = await read('goodreads.csv', 'Book Id,Title,Author,ISBN13,Original Publication Year,Exclusive Shelf\n1,Dune,Frank Herbert,="9780441013593",1965,to-read\n');
    expect(gr.site, 'Goodreads');
    expect(gr.items.single.ref, 'isbn:9780441013593');
    final mal = await read('animelist.xml', '<myanimelist><anime><series_animedb_id>9253</series_animedb_id><series_title><![CDATA[Steins;Gate]]></series_title><my_status>Plan to Watch</my_status></anime></myanimelist>');
    expect(mal.items.single.name, 'Steins;Gate');
    expect(mal.items.single.ref, 'mal-anime:9253');
    final trakt = await read('watchlist.json', '[{"type":"show","show":{"title":"Severance","year":2022,"ids":{"tmdb":95396}}}]');
    expect(trakt.items.single.ref, 'tmdb:tv:95396');
  });

  test('matching prefers the closest name and year', () {
    Found f(String n, int y) => Found(source: 'x', sourceId: n + '$y', name: n, media: 'movie', release: '$y');
    final (best, conf) = bestMatch('Dune', [f('Dune: Part Two', 2024), f('Dune', 1984), f('Dune', 2021)], year: 2021);
    expect(best!.year, 2021);
    expect(conf, greaterThan(0.9));
    final (_, low) = bestMatch('Something else', [f('Dune', 2021)]);
    expect(low, lessThan(0.5));
  });
}
