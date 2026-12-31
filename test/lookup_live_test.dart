// Live lookups (only when VESPER_LIVE=1, so CI never depends on the network).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vesper/core/goodreads.dart';
import 'package:vesper/core/lookup.dart';
import 'package:vesper/core/imports.dart';

void main() {
  final live = Platform.environment['VESPER_LIVE'] == '1';
  test('AniList finds Frieren with details and relations', () async {
    final (r, note) = await Lookup.I.search('Frieren', media: 'anime');
    expect(note, isNull);
    expect(r.first.name, contains('Frieren'));
    final d = await Lookup.I.details(r.first);
    expect(d.total, greaterThan(20));
    expect(d.relations, isNotEmpty);
    stdout.writeln('${d.name} · ${d.release} · ${d.total} eps · ${d.relations.length} relations · ${d.genres}');
  }, skip: !live);
  test('MangaUpdates finds a web novel', () async {
    final (r, note) = await Lookup.I.search("Omniscient Reader's Viewpoint", media: 'webnovel');
    expect(note, isNull);
    stdout.writeln([for (final x in r.take(3)) '${x.name} (${x.source}, ${x.media}, ${x.format})'].join(' | '));
    final d = await Lookup.I.details(r.first);
    stdout.writeln('${d.name} · ${d.creators} · ${d.releaseStatus} · ${d.relations.length} relations');
  }, skip: !live);
  test('Open Library finds a book', () async {
    final (r, _) = await Lookup.I.search('Project Hail Mary', media: 'book');
    final d = await Lookup.I.details(r.first);
    stdout.writeln('${d.name} · ${d.creators} · ${d.total} pages · ${d.genres} · ${d.description.length} chars');
    expect(d.name, contains('Hail Mary'));
  }, skip: !live);
  test('MAL id resolves through AniList', () async {
    final f = await resolveRef(ImportItem(name: 'Steins;Gate', ref: 'mal-anime:9253'));
    expect(f?.name, contains('Steins'));
  }, skip: !live);
  test('AniList user import', () async {
    final b = await importAniListUser('Josh');
    stdout.writeln('${b.items.length} items in ${b.lists.length} lists');
  }, skip: !live);

  test('Goodreads books are found on the real sites', () async {
    final books = [
      BookInfo(title: 'One Piece, Vol. 1: Romance Dawn', id: '1', author: 'Eiichiro Oda', isbns: ['9781569319017'], series: 'One Piece', part: 1, year: 1997),
      BookInfo(title: 'One Piece, Vol. 2: Buggy the Clown', id: '2', author: 'Eiichiro Oda', isbns: ['9781591160571'], series: 'One Piece', part: 2, year: 1998),
      BookInfo(title: 'Overlord, Vol. 1: The Undead King', id: '3', author: 'Kugane Maruyama', isbns: ['9780316272247'], series: 'Overlord', part: 1, year: 2012),
      BookInfo(title: 'Overlord, Vol. 3: The Bloody Valkyrie', id: '4', author: 'Kugane Maruyama', series: 'Overlord', part: 3),
      BookInfo(title: 'Dune', id: '5', author: 'Frank Herbert', year: 1965),
      BookInfo(title: 'Sapiens: A Brief History of Humankind', id: '6', author: 'Yuval Noah Harari', year: 2011),
      BookInfo(title: "The Wise Man's Fear", id: '7', author: 'Patrick Rothfuss', series: 'The Kingkiller Chronicle', part: 2, year: 2011),
      BookInfo(title: 'Harry Potter and the Chamber of Secrets', id: '8', author: 'J.K. Rowling', isbns: ['9780439064873'], series: 'Harry Potter', part: 2, year: 1998),
      BookInfo(title: 'Zzqx Nobody Wrote This Book', id: '9', author: 'Nemo Nullius'),
    ];
    for (final b in books) {
      final w = Stopwatch()..start();
      final m = await findBook(b);
      stdout.writeln('BOOK ${b.title} -> ${m.found?.source} ${m.found?.sourceId} "${m.found?.name}" ${m.found?.creators} ${m.found?.year} cover:${m.found?.cover} conf:${m.confidence.toStringAsFixed(2)} err:${m.error} ${w.elapsedMilliseconds}ms');
    }
  }, skip: !live, timeout: const Timeout(Duration(minutes: 5)));
}
