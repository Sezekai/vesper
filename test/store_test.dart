import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/dates.dart';
import 'package:vesper/core/model.dart';
import 'package:vesper/core/query.dart';
import 'package:vesper/core/store.dart';

Store fresh() {
  final dir = Directory.systemTemp.createTempSync('vesper-test');
  return Store.open('${dir.path}/v.db');
}

void main() {
  test('starting and finishing set the dates; a rewatch keeps the old run', () {
    final s = fresh();
    final id = s.addTitle({'name': 'Frieren', 'media': 'anime', 'total': 28});
    var t = s.title(id)!;
    expect(t.status, S.planned);
    expect(t.start, isNull);
    s.setStatus(t, S.progress);
    t = s.title(id)!;
    expect(t.start, Day.today());
    s.setProgress(t, 10);
    s.setStatus(s.title(id)!, S.completed);
    t = s.title(id)!;
    expect(t.end, Day.today());
    expect(t.progress, 28, reason: 'finishing fills the progress');
    expect(t.timesDone, 1);
    s.update(t, {'rating': 9});
    s.setStatus(s.title(id)!, S.progress);
    t = s.title(id)!;
    expect(t.runs.length, 1);
    expect(t.runs.first.rating, 9);
    expect(t.progress, 0);
    expect(t.end, isNull);
    expect(t.timesDone, 1);
    s.setStatus(t, S.completed);
    expect(s.title(id)!.timesDone, 2);
  });

  test('progress on a planned title starts it', () {
    final s = fresh();
    final id = s.addTitle({'name': 'Berserk', 'media': 'manga'});
    s.setProgress(s.title(id)!, 3);
    final t = s.title(id)!;
    expect(t.status, S.progress);
    expect(t.progress, 3);
    expect(t.start, isNotNull);
  });

  test('moving to a tab puts it in that tab\'s first category', () {
    final s = fresh();
    final now = s.create(T.category, {'name': 'Now', 'tab': S.progress, 'order': 1.0});
    s.create(T.category, {'name': 'Later', 'tab': S.progress, 'order': 2.0});
    final id = s.addTitle({'name': 'Dune', 'media': 'book'});
    s.setStatus(s.title(id)!, S.progress);
    expect(s.categoryIdOf(s.title(id)!), now);
  });

  test('undo takes back a group; undoing a history entry works too', () {
    final s = fresh();
    final id = s.addTitle({'name': 'Alien', 'media': 'movie'});
    s.setStatus(s.title(id)!, S.completed);
    expect(s.title(id)!.status, S.completed);
    s.undo();
    expect(s.title(id)!.status, S.planned);
    final ops = s.history(OpQuery(eid: id));
    expect(ops.first.extra['undo'], true);
    // Undo the undo, from the history.
    s.undoOps([ops.first]);
    expect(s.title(id)!.status, S.completed);
  });

  test('trash: deleted titles come back with their notes, and go after 30 days', () {
    final s = fresh();
    final id = s.addTitle({'name': 'Halo', 'media': 'game'});
    s.addNote(id, 'Play on hard');
    final list = s.create(T.list, {'name': 'Games', 'items': [id]});
    s.delete(s.title(id)!);
    expect(s.titles, isEmpty);
    expect(s.notesOf(id), isEmpty);
    s.restore(s.title(id)!);
    expect(s.titles.length, 1);
    expect(s.notesOf(id).length, 1);
    s.delete(s.title(id)!);
    expect(s.purgeTrash(), 0, reason: 'not 30 days yet');
    final later = DateTime.now().add(const Duration(days: 31)).millisecondsSinceEpoch;
    expect(s.purgeTrash(now: later), 2);
    expect(s.title(id), isNull);
    expect(s.list(list)!.items, isEmpty);
    expect(s.history(OpQuery(kinds: {'purge'})).length, 2);
  });

  test('lists keep their order and a title can be in many', () {
    final s = fresh();
    final a = s.addTitle({'name': 'Iron Man', 'media': 'movie', 'release': '2008-05-02'});
    final b = s.addTitle({'name': 'Thor', 'media': 'movie', 'release': '2011-04-21'});
    final l1 = s.create(T.list, {'name': 'MCU', 'items': <String>[]});
    final l2 = s.create(T.list, {'name': 'Favourites', 'ranked': true, 'items': <String>[]});
    s.addToList(s.list(l1)!, [b, a]);
    s.addToList(s.list(l2)!, [a]);
    expect(s.list(l1)!.items, [b, a]);
    s.setListOrder(s.list(l1)!, [a, b]);
    expect(s.list(l1)!.items, [a, b]);
    expect(s.listsWith(a).length, 2);
  });

  test('filters and sorts combine', () {
    final s = fresh();
    s.addTitle({'name': 'Short Film', 'media': 'movie', 'runtime': 80, 'genres': ['Action'], 'release': '2016', 'score': 70});
    s.addTitle({'name': 'Long Film', 'media': 'movie', 'runtime': 150, 'genres': ['Action'], 'release': '2019', 'score': 90});
    s.addTitle({'name': 'Old Comic', 'media': 'comic', 'genres': ['Action'], 'release': '2010'});
    s.addTitle({'name': 'New Comic', 'media': 'comic', 'genres': ['Action', 'Horror'], 'release': '2018'});
    final short = ViewSpec(media: TriSet({'movie'}), minutes: Range(null, 90));
    expect(short.apply(s.titles).map((t) => t.name), ['Short Film']);
    final comics = ViewSpec(media: TriSet({'comic'}), year: Range(2015), genres: TriSet({'Action'}, {'Horror'}));
    expect(comics.apply(s.titles), isEmpty);
    final comics2 = ViewSpec(media: TriSet({'comic'}), year: Range(2015));
    expect(comics2.apply(s.titles).map((t) => t.name), ['New Comic']);
    final byScore = ViewSpec(sort: 'score', desc: true);
    expect(byScore.apply(s.titles).first.name, 'Long Film');
    expect(byScore.apply(s.titles).last.score, isNull, reason: 'no score goes last');
    final json = ViewSpec.fromJson(comics.toJson());
    expect(json.genres.exc, {'Horror'});
  });

  test('custom order: dragging puts a title between two others', () {
    final s = fresh();
    final ids = [for (final n in ['A', 'B', 'C']) s.addTitle({'name': n, 'media': 'book'})];
    final shown = ViewSpec().apply(s.titles);
    expect(shown.map((t) => t.name), ['A', 'B', 'C']);
    s.reorder(s.title(ids[2])!, s.title(ids[0]), shown);
    expect(ViewSpec().apply(s.titles).map((t) => t.name), ['C', 'A', 'B']);
    s.reorder(s.title(ids[2])!, null, ViewSpec().apply(s.titles));
    expect(ViewSpec().apply(s.titles).map((t) => t.name), ['A', 'B', 'C']);
  });

  test('upcoming lists next episodes and future releases', () {
    final s = fresh();
    final in3 = Day.today().add(3).toString();
    s.addTitle({'name': 'Show', 'media': 'anime', 'next': {'date': in3, 'number': 5}}, status: S.progress);
    s.addTitle({'name': 'Game', 'media': 'game', 'release': Day.today().add(10).toString()});
    s.addTitle({'name': 'Old', 'media': 'movie', 'release': '2001-01-01'});
    final u = upcomingFor(s);
    expect(u.map((x) => x.what), ['Episode 5', 'Release']);
  });

  test('a light novel split into volumes: a series page, each volume its own title, one undo', () {
    final s = fresh();
    final id = s.addTitle({'name': 'Kounai Sandai Bijo', 'media': 'lightnovel', 'volumes': 3, 'description': 'Three beauties.', 'source': 'anilist', 'sourceId': '42', 'genres': ['Comedy']});
    s.setStatus(s.title(id)!, S.progress);
    final before = s.titles.length;
    final sid = s.batch(() {
      final sid = s.startSeries(s.title(id)!);
      s.addParts(sid, 2, 3);
      return sid;
    });
    final x = s.series(sid)!;
    expect(x.name, 'Kounai Sandai Bijo');
    expect(x.description, 'Three beauties.');
    final parts = s.partsOf(sid);
    expect(parts.map((t) => t.name), ['Kounai Sandai Bijo Vol. 1', 'Kounai Sandai Bijo Vol. 2', 'Kounai Sandai Bijo Vol. 3']);
    expect(parts.map((t) => t.status), [S.progress, S.planned, S.planned], reason: 'each volume has its own status');
    expect(parts[2].description, 'Three beauties.', reason: 'volumes start with the series\' details');
    expect(parts[2].source, isNull, reason: 'only the first keeps the lookup');
    expect(s.findBySource('anilist', '42')!.id, id);
    s.update(parts[1], {'rating': 8, 'description': 'Volume two.'});
    expect(s.series(sid)!.description, 'Three beauties.', reason: 'changing a volume leaves the series alone');
    s.undo();
    s.undo();
    expect(s.titles.length, before, reason: 'one undo takes the split back');
    expect(s.title(id)!.seriesId, isNull);
    expect(s.title(id)!.name, 'Kounai Sandai Bijo');
  });

  test('seasons join the show\'s series, found again by its lookup id', () {
    final s = fresh();
    final a = s.addTitle({'name': 'Severance — Season 1', 'media': 'tv', 'source': 'tmdb', 'sourceId': 'tv:95396:s1'});
    final sid = s.seriesFor({'name': 'Severance', 'media': 'tv', 'source': 'tmdb', 'sourceId': 'tv:95396'});
    expect(s.seriesFor({'name': 'Severance', 'source': 'tmdb', 'sourceId': 'tv:95396'}), sid);
    for (final t in s.seasonsOfShow('tmdb', 'tv:95396')) {
      s.joinSeries(t, sid, 1);
    }
    expect(s.partsOf(sid).single.id, a);
    expect(s.nextPartNo(sid), 2);
    s.leaveSeries(s.title(a)!);
    expect(s.partsOf(sid), isEmpty);
  });
}
