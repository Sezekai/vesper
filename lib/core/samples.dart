import 'dates.dart';
import 'model.dart';
import 'store.dart';

/// A small library for the self-test's screenshots (no network needed).
void addSamples(Store s) {
  if (s.titles.isNotEmpty) return;
  final today = Day.today();
  String ago(int d) => today.add(-d).toString();
  s.batch(() {
    var o = 1.0;
    for (final (tab, names) in [
      (S.progress, ['Now', 'Next']),
      (S.planned, ['Next up', 'Later', 'Eventually']),
    ]) {
      for (final n in names) {
        s.create(T.category, {'name': n, 'tab': tab, 'order': o++});
      }
    }
    final now = s.categoriesOf(S.progress).first.id;
    final later = s.categoriesOf(S.planned)[1].id;
    final frieren = s.addTitle({
      'name': 'Frieren: Beyond Journey\'s End',
      'media': 'anime',
      'release': '2023-09-29',
      'total': 28,
      'runtime': 24,
      'genres': ['Adventure', 'Drama', 'Fantasy'],
      'score': 89,
      'releaseStatus': 'finished',
      'studios': ['Madhouse'],
      'description': 'An elf mage outlives the hero she travelled with and sets out to understand the people she lost.',
    }, status: S.progress, category: now);
    s.setProgress(s.title(frieren)!, 17);
    final dune = s.addTitle({'name': 'Dune', 'media': 'book', 'release': '1965', 'total': 617, 'creators': ['Frank Herbert'], 'genres': ['Science Fiction'], 'score': 85}, status: S.progress, category: now);
    s.setProgress(s.title(dune)!, 240);
    s.addTitle({'name': 'Omniscient Reader\'s Viewpoint', 'media': 'webnovel', 'release': '2018', 'total': 551, 'creators': ['singNsong'], 'genres': ['Action', 'Fantasy'], 'readUrl': 'https://example.com/orv/chapter-1'},
        status: S.progress);
    s.addTitle({'name': 'Hades II', 'media': 'game', 'release': '2025-09-25', 'total': 40, 'platforms': ['PC', 'Switch'], 'genres': ['Roguelike', 'Action'], 'score': 92}, status: S.progress);
    final show = s.addTitle({
      'name': 'Severance — Season 2',
      'media': 'tv',
      'release': '2025-01-17',
      'total': 10,
      'runtime': 50,
      'genres': ['Drama', 'Mystery', 'Sci-Fi'],
      'score': 84,
      'next': {'date': today.add(3).toString(), 'number': 4},
    }, status: S.progress);
    s.setProgress(s.title(show)!, 3);
    for (final (n, m, y, len, g) in [
      ('Arrival', 'movie', '2016-11-11', 116, ['Sci-Fi', 'Drama']),
      ('Paprika', 'movie', '2006-11-25', 90, ['Animation', 'Sci-Fi']),
      ('Saga', 'comic', '2012', 66, ['Fantasy', 'Space opera']),
      ('Berserk', 'manga', '1989', 380, ['Action', 'Dark fantasy']),
      ('Spice and Wolf', 'lightnovel', '2006', 24, ['Romance', 'Fantasy']),
      ('Project Hail Mary', 'book', '2021', 496, ['Science Fiction']),
      ('Outer Wilds', 'game', '2019-05-28', 22, ['Adventure', 'Puzzle']),
      ('Thunderbolts*', 'movie', today.add(12).toString(), 127, ['Action']),
    ]) {
      s.addTitle({'name': n, 'media': m, 'release': y, if (m == 'movie') 'runtime': len else 'total': len, 'genres': g}, status: S.planned, category: n == 'Berserk' ? later : null);
    }
    for (final (n, m, r, d) in [
      ('Spirited Away', 'movie', 10, 40),
      ('Cowboy Bebop', 'anime', 9, 95),
      ('The Name of the Wind', 'book', 8, 160),
      ('Celeste', 'game', 9, 210),
    ]) {
      final id = s.addTitle({'name': n, 'media': m, 'total': m == 'anime' ? 26 : (m == 'book' ? 662 : null), 'runtime': m == 'movie' ? 125 : (m == 'anime' ? 24 : null), 'genres': ['Classic']},
          status: S.completed);
      s.update(s.title(id)!, {'rating': r, 'start': ago(d + 10), 'end': ago(d)});
    }
    s.addTitle({'name': 'Twin Peaks — Season 2', 'media': 'tv', 'total': 22, 'runtime': 47}, status: S.hold);
    final mcu = s.create(T.list, {'name': 'MCU watch order', 'items': <String>[], 'order': 1.0});
    s.addToList(s.list(mcu)!, [for (final t in s.titles.where((t) => t.media == 'movie')) t.id]);
    s.create(T.list, {'name': 'All-time favourites', 'ranked': true, 'items': [for (final t in s.inTab(S.completed)) t.id], 'order': 2.0});
    s.addNote(frieren, 'Episode 10 onwards is where it really gets going.');
  });
}
