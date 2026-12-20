import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/model.dart';
import 'package:vesper/core/site_import.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('vesper-sites'));
  tearDown(() => dir.deleteSync(recursive: true));
  String file(String name, String text) {
    final f = File('${dir.path}/$name')..writeAsStringSync(text);
    return f.path;
  }

  test('IMDb: ratings, check-ins and the watchlist, merged by title', () async {
    final ratings = file('ratings.csv', 'Const,Your Rating,Date Rated,Title,Original Title,URL,Title Type,IMDb Rating,Runtime (mins),Year,Genres,Num Votes,Release Date,Directors\n'
        'tt0137523,9,2024-03-02,Fight Club,Fight Club,https://www.imdb.com/title/tt0137523,Movie,8.8,139,1999,Drama,2000000,1999-10-15,David Fincher\n'
        'tt0903747,10,2023-01-05,Breaking Bad,Breaking Bad,https://x,TV Series,9.5,49,2008,Crime,2000000,2008-01-20,\n');
    final checkins = file('checkins.csv', 'Position,Const,Created,Modified,Description,Title,Original Title,URL,Title Type,IMDb Rating,Runtime (mins),Year,Genres,Num Votes,Release Date,Directors,Your Rating,Date Rated\n'
        '1,tt0137523,2024-02-28,2024-02-28,,Fight Club,Fight Club,https://x,Movie,8.8,139,1999,Drama,1,1999-10-15,David Fincher,9,2024-03-02\n');
    final watch = file('watchlist.csv', 'Position,Const,Created,Modified,Description,Title,Original Title,URL,Title Type,IMDb Rating,Runtime (mins),Year,Genres,Num Votes,Release Date,Directors,Your Rating,Date Rated\n'
        '1,tt1375666,2022-06-01,2022-06-01,,Inception,Inception,https://x,Movie,8.8,148,2010,Sci-Fi,1,2010-07-16,Christopher Nolan,,\n');
    final b = await readSiteFiles('imdb', [ratings, checkins, watch]);
    final by = {for (final e in b.entries) e.key: e};
    final fc = by['tt0137523']!;
    expect((fc.status, fc.rating, fc.start, fc.end, fc.ref), (S.completed, 9, '2024-02-28', '2024-02-28', 'imdb:tt0137523'));
    expect(fc.dates.map((d) => d.label), ['your IMDb check-in', 'the day you rated it on IMDb'], reason: 'check-in first, both offered');
    final bb = by['tt0903747']!;
    expect((bb.media, bb.start, bb.end), ('tv', '2023-01-05', '2023-01-05'));
    expect((by['tt1375666']!.status, by['tt1375666']!.start), (S.planned, null));
  });

  test('Letterboxd: the export zip, rewatches from the diary, stars to /10', () async {
    final a = Archive();
    void add(String n, String t) => a.addFile(ArchiveFile(n, utf8.encode(t).length, utf8.encode(t)));
    add('diary.csv', 'Date,Name,Year,Letterboxd URI,Rating,Rewatch,Tags,Watched Date\n'
        '2023-01-02,Paprika,2006,https://boxd.it/a,4.5,,,2023-01-01\n'
        '2024-05-06,Paprika,2006,https://boxd.it/b,5,Yes,,2024-05-05\n');
    add('ratings.csv', 'Date,Name,Year,Letterboxd URI,Rating\n2024-05-06,Paprika,2006,https://boxd.it/x,5\n2020-01-01,Heat,1995,https://boxd.it/y,3.5\n');
    add('watched.csv', 'Date,Name,Year,Letterboxd URI\n2020-01-01,Heat,1995,https://boxd.it/y\n');
    add('watchlist.csv', 'Date,Name,Year,Letterboxd URI\n2021-01-01,Arrival,2016,https://boxd.it/z\n');
    add('lists/favs.csv', 'Letterboxd list export v7\nDate,Name,Tags,URL,Description\n');
    final zip = File('${dir.path}/letterboxd-me.zip')..writeAsBytesSync(ZipEncoder().encode(a));
    final b = await readSiteFiles('letterboxd', [zip.path]);
    final by = {for (final e in b.entries) e.name: e};
    final p = by['Paprika']!;
    expect((p.status, p.rating, p.start, p.end, p.runs.length), (S.completed, 10, '2024-05-05', '2024-05-05', 1));
    expect(p.runs.single.end.toString(), '2023-01-01');
    expect((by['Heat']!.rating, by['Heat']!.end), (7, '2020-01-01'));
    expect(by['Arrival']!.status, S.planned);
  });

  test('Serializd and Backloggd: columns found by name', () async {
    final s = file('serializd.csv', 'Show Name,Season,Status,Rating,Date Started,Date Finished,TMDB ID\n'
        'Severance,2,Watched,4.5,2025-01-17,2025-03-21,95396\nThe Bear,,Watching,,2025-06-01,,136315\nShogun,1,Watchlist,,,,126308\n');
    final b = await readSiteFiles('serializd', [s]);
    final sv = b.entries.firstWhere((e) => e.name == 'Severance');
    expect((sv.season, sv.status, sv.rating, sv.start, sv.end, sv.ref), (2, S.completed, 9, '2025-01-17', '2025-03-21', 'tmdb:tv:95396'));
    expect(b.entries.firstWhere((e) => e.name == 'The Bear').status, S.progress);
    expect(b.entries.firstWhere((e) => e.name == 'Shogun').status, S.planned);
    final g = file('backloggd.json', jsonEncode({
      'games': [
        {'name': 'Outer Wilds', 'status': 'Completed', 'rating': 5, 'platform': 'PC', 'finished': '2024-08-01'},
        {'name': 'Hades II', 'status': 'Playing', 'rating': null},
        {'name': 'Silksong', 'status': 'Wishlist'},
      ]
    }));
    final bg = await readSiteFiles('backloggd', [g]);
    final ow = bg.entries.firstWhere((e) => e.name == 'Outer Wilds');
    expect((ow.media, ow.status, ow.rating, ow.start, ow.end, ow.platform), ('game', S.completed, 10, '2024-08-01', '2024-08-01', 'PC'));
    expect(bg.entries.firstWhere((e) => e.name == 'Hades II').status, S.progress);
    expect(bg.entries.firstWhere((e) => e.name == 'Silksong').status, S.planned);
  });
}
