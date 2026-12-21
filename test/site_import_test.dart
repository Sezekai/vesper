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

  test('Serializd: the file the Firefox exporter saves', () async {
    final s = file('serializd-sam-2026-12-21.csv', '\uFEFFTitle,Year,Season,Status,Rating out of 10,Started,Finished,Episodes watched,Rewatches,Review,TMDB ID,Serializd ID,Date added\r\nBreaking Bad,2008,1,Watched,9,2024-02-10,2024-02-10,,,Great season,1396,1396,\r\nBreaking Bad,2008,2,Watching,,2024-03-01,,2,,,1396,1396,\r\nSeverance,2022,1,Watched,7,2023-05-02,2023-05-02,,,,95396,95396,\r\nStranger Things,2016,,Watchlist,,,,,,,66732,66732,2024-01-01\r\n');
    file('serializd-sam-2026-12-21-raw.json', '{"diary": [{"showName": "Ignored"}]}');
    final b = await readSiteFiles('serializd', [s, '${dir.path}/serializd-sam-2026-12-21-raw.json']);
    expect(b.entries.length, 4);
    final s1 = b.entries.firstWhere((e) => e.name == 'Breaking Bad' && e.season == 1);
    expect((s1.status, s1.rating, s1.start, s1.end, s1.ref, s1.note), (S.completed, 9, '2024-02-10', '2024-02-10', 'tmdb:tv:1396', 'Great season'));
    final s2 = b.entries.firstWhere((e) => e.name == 'Breaking Bad' && e.season == 2);
    expect((s2.status, s2.start, s2.end, s2.progress), (S.progress, '2024-03-01', null, 2));
    expect(b.entries.firstWhere((e) => e.name == 'Severance').rating, 7, reason: 'out of 10 stays out of 10, even when every rating is 5 or under');
    expect(b.entries.firstWhere((e) => e.name == 'Stranger Things').status, S.planned);
  });

  test('Backloggd: the export extension\'s .json and .csv, merged', () async {
    final j = file('backloggd-me.json', jsonEncode([
      {
        'id': '55080',
        'name': 'Donut County',
        'game_log': {'status': 'completed', 'rating': 8, 'is_play': true, 'is_playing': false, 'is_backlog': false, 'is_wishlist': false, 'game_liked': true},
        'playthroughs': {
          '1': {'rating': 8, 'review': '', 'platform': 6, 'played_platform': null, 'hours_played': 2, 'mins_played': 0, 'is_master': false, 'is_replay': false, 'title': 'First', 'play_dates': [], 'start_date': '2023-01-28', 'finish_date': '2023-01-29'},
          '2': {'rating': 0, 'review': 'Fun', 'platform': 6, 'played_platform': null, 'hours_played': 2, 'mins_played': 30, 'is_master': true, 'is_replay': true, 'title': '100%', 'play_dates': [], 'start_date': '2023-01-30', 'finish_date': '2023-01-31'},
        },
      },
      {
        'id': '152257',
        'name': 'Wartales',
        'game_log': {'status': 'abandoned', 'rating': 4, 'is_play': true, 'is_playing': false, 'is_backlog': false, 'is_wishlist': false},
        'playthroughs': {},
      },
      {
        'id': '151665',
        'name': 'Palworld',
        'game_log': {'status': 'completed', 'rating': 8, 'is_play': false, 'is_playing': true, 'is_backlog': false, 'is_wishlist': false},
        'playthroughs': {
          '3': {'rating': 8, 'platform': 6, 'title': 'Log', 'play_dates': [{'start_date': '2024-01-31', 'finish_date': null}], 'start_date': null, 'finish_date': null},
        },
      },
    ]));
    final c = file('backloggd-me.csv',
        'ID,Game Name,Played,Currently Playing,In Backlog,In Wishlist,Liked,Rating,Mastered,Start Date,Finish Date,Total Hours,Total Minutes,Review,Backloggd URL\n'
        '14593,Hollow Knight,false,false,true,false,false,,,,,0,0,,https://backloggd.com/games/hollow-knight/\n'
        '1942,The Witcher 3: Wild Hunt,true,false,false,false,false,9,false,2020-01-02,2020-03-04,0,0,,https://backloggd.com/games/the-witcher-3-wild-hunt/\n'
        '152257,Wartales,true,false,false,false,false,,,,,0,0,,https://backloggd.com/games/wartales/\n');
    final b = await readSiteFiles('backloggd', [c, j]);
    expect(b.entries.length, 5);
    final dc = b.entries.firstWhere((e) => e.name == 'Donut County');
    expect((dc.status, dc.rating, dc.start, dc.end, dc.runs.length, dc.ref, dc.platform, dc.favourite), (S.completed, 8, '2023-01-30', '2023-01-31', 1, 'igdb:55080', 'PC', true));
    expect(dc.note, contains('review: Fun'));
    expect(b.entries.firstWhere((e) => e.name == 'Wartales').status, S.dropped, reason: 'the .json wins over the .csv');
    final pw = b.entries.firstWhere((e) => e.name == 'Palworld');
    expect((pw.status, pw.start, pw.end), (S.progress, '2024-01-31', null));
    expect(b.entries.firstWhere((e) => e.name == 'Hollow Knight').status, S.planned);
    final w3 = b.entries.firstWhere((e) => e.name == 'The Witcher 3: Wild Hunt');
    expect((w3.status, w3.rating, w3.start, w3.end, w3.ref), (S.completed, 9, '2020-01-02', '2020-03-04', 'igdb:1942'));
  });

  test('Serializd: seasons by TMDB id, "next" seasons, every date offered, ratings and likes', () async {
    const head = 'Title,Year,Season,Status,Rating out of 10,Liked,Started,Finished,Earlier watches,Whole show rating,Whole show liked,Whole show rated on,Review date,Date rated,Added to Watched,Added to Currently watching,TMDB ID,TMDB season ID\n';
    final f = file('serializd-me-seasons.csv', '$head'
        'Arcane,2021,2,Watched,9,yes,2024-11-24,2024-11-24,2023-01-02,,,,,2024-11-25,2024-11-24,,94605,351997\n'
        'Friends,1994,,Watched,5,,,,,8,yes,2025-01-09,,2025-01-07,2025-01-06,2025-01-05,1668,4573\n'
        'Friends,1994,,Watched,,,,,,8,yes,2025-01-09,,,2025-01-06,2025-01-05,1668,4574\n'
        'Friends,1994,next,Watching,,,,,,,,,,,2025-01-06,2025-01-05,1668,\n'
        'Vikings,2013,,Watched,,,,,,,,,,,2024-05-17,2024-05-15,44217,53334\n'
        'Vikings,2013,next,Watching,,,,,,,,,,,2024-05-17,2024-05-15,44217,\n'
        'Gone,2013,,Watched,,,,,,,,,,,2024-05-17,,999,1\n');
    final b = await readSiteFiles('serializd', [f]);
    expect(b.entries.length, 7);
    await resolveSeasons(b.entries, (show) async => switch (show) {
          '1668' => {4572: 0, 4573: 1, 4574: 2, 4575: 3},
          '44217' => {53334: 1},
          '94605' => {134187: 1, 351997: 2},
          _ => throw 'offline',
        });
    expect(b.entries.length, 6, reason: 'watching a show with every season watched adds nothing');
    final a = b.entries.firstWhere((e) => e.name == 'Arcane');
    expect((a.season, a.rating, a.favourite, a.start, a.end, a.runs.single.end.toString()), (2, 9, true, '2024-11-24', '2024-11-24', '2023-01-02'));
    final fr = b.entries.where((e) => e.name == 'Friends').toList();
    expect([for (final e in fr) (e.season, e.status)], [(1, S.completed), (2, S.completed), (3, S.progress)]);
    expect((fr[0].rating, fr[0].start, fr[0].end), (5, null, null), reason: 'other dates are offered, not filled in');
    expect([for (final d in fr[0].dates) d.day], ['2025-01-07', '2025-01-09', '2025-01-06', '2025-01-05']);
    expect((fr[0].showRating, a.showRating, fr[0].showFavourite, a.showFavourite), (8, null, true, false));
    expect(b.entries.firstWhere((e) => e.name == 'Gone').unresolved, isNotNull);
  });
}
